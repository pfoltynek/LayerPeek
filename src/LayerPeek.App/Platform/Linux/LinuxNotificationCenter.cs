using System.Net.Sockets;

using Microsoft.Extensions.Logging;

using LayerPeek.App.Notifications;

using Tmds.DBus.Protocol;

namespace LayerPeek.App.Platform.Linux;

/// <summary>
/// The notification server of the desktop (T-259, user decision 2026-11-28: <c>org.freedesktop.Notifications</c>, no portal)
/// as the <see cref="IUserNotificationCenter"/> of <see cref="UserNotificationService"/>, which builds the same texts as on
/// macOS and Windows. Specification: https://specifications.freedesktop.org/notification-spec/latest/.
/// <list type="bullet">
/// <item>A click (the action <c>default</c>) and the button of a print failure (an action of its own, only when the server
/// lists the capability <c>actions</c>) hand their argument to the click handler (<see cref="ToastActivationRouter"/>).
/// Servers send the signals only to the process that is still running: a click after the app ended does nothing.</item>
/// <item>An attachment is shown as the hint <c>image-path</c> (a file URI; the server reads the file, which
/// <see cref="AlarmNotificationImages"/> keeps for a while); the sound as <c>sound-name</c> /
/// <c>suppress-sound</c>; <c>desktop-entry</c> names the desktop file of the app (T-265), whose icon the server shows.</item>
/// <item>A notification with the identifier of an earlier one replaces it (<c>replaces_id</c>); <see cref="Remove"/>
/// closes it.</item>
/// <item>There is no permission: notifications are "allowed" whenever a server owns the name or the bus can start one,
/// "denied" otherwise (no server, no session bus).</item>
/// </list>
/// One connection for the life of the app (reconnected after a failure); calls never block the caller.
/// </summary>
internal sealed partial class LinuxNotificationCenter(ILogger<LinuxNotificationCenter> log, string desktopEntry = LinuxNotificationCenter.DefaultDesktopEntry) : IUserNotificationCenter, IDisposable
{
    public const string DefaultDesktopEntry = "LayerPeek";

    /// <summary>The <c>app_name</c> of every notification.</summary>
    internal const string AppName = "LayerPeek";

    internal const string ServiceName = "org.freedesktop.Notifications";
    private const string ObjectPath = "/org/freedesktop/Notifications";
    private const string Interface = "org.freedesktop.Notifications";

    /// <summary>The action of a click on the notification itself.</summary>
    internal const string DefaultAction = "default";

    /// <summary>The action of the button of a notification (T-154: "False alarm").</summary>
    internal const string ButtonAction = "button";

    /// <summary>The sound of the sound naming specification for a new message.</summary>
    internal const string SoundName = "message-new-instant";

    private readonly SemaphoreSlim _connectGate = new(1, 1);
    private readonly Lock _gate = new();

    // Guarded by _gate: what a notification id of the server stands for, and the id of an identifier (to replace it).
    private readonly Dictionary<uint, Shown> _shown = [];
    private readonly Dictionary<string, uint> _idByIdentifier = new(StringComparer.Ordinal);

    private DBusConnection? _connection;
    private string[] _capabilities = [];
    private List<IDisposable> _subscriptions = [];
    private Action<string>? _clicked;
    private bool _disposed;

    public string BundleIdentifier => desktopEntry;

    public NotificationSystem System => NotificationSystem.Freedesktop;

    /// <summary>Where a click and a button go (<see cref="ToastActivationRouter"/>, any thread).</summary>
    public void AttachClickHandler(Action<string> clicked)
    {
        ArgumentNullException.ThrowIfNull(clicked);
        Volatile.Write(ref _clicked, clicked);
    }

    public async Task<bool> RequestAuthorizationAsync(CancellationToken cancellationToken) =>
        await IsAvailableAsync(cancellationToken).ConfigureAwait(false);

    public async Task<NotificationPermission> GetPermissionAsync(CancellationToken cancellationToken) =>
        await IsAvailableAsync(cancellationToken).ConfigureAwait(false) ? NotificationPermission.Allowed : NotificationPermission.Denied;

    public void Post(UserNotificationRequest request)
    {
        ArgumentNullException.ThrowIfNull(request);
        _ = PostAsync(request);
    }

    public void Remove(string identifier)
    {
        ArgumentException.ThrowIfNullOrEmpty(identifier);
        uint id;
        lock (_gate)
        {
            if (!_idByIdentifier.TryGetValue(identifier, out id))
            {
                return;
            }
        }

        _ = CloseAsync(id);
    }

    public void RemoveAll()
    {
        uint[] ids;
        lock (_gate)
        {
            ids = [.. _shown.Keys];
        }

        foreach (uint id in ids)
        {
            _ = CloseAsync(id);
        }
    }

    public Task<int> CountDeliveredAsync(CancellationToken cancellationToken)
    {
        lock (_gate)
        {
            return Task.FromResult(_shown.Count);
        }
    }

    public void Dispose()
    {
        lock (_gate)
        {
            if (_disposed)
            {
                return;
            }

            _disposed = true;
        }

        foreach (IDisposable subscription in _subscriptions)
        {
            subscription.Dispose();
        }

        _connection?.Dispose();
        _connectGate.Dispose();
    }

    /// <summary>Whether a notification server owns the name or the bus can start one. Never throws.</summary>
    internal async Task<bool> IsAvailableAsync(CancellationToken cancellationToken)
    {
        try
        {
            DBusConnection connection = await ConnectAsync(cancellationToken).ConfigureAwait(false);
            string[] owned = await connection.ListServicesAsync().WaitAsync(cancellationToken).ConfigureAwait(false);
            if (owned.Contains(ServiceName, StringComparer.Ordinal))
            {
                return true;
            }

            string[] activatable = await connection.ListActivatableServicesAsync().WaitAsync(cancellationToken).ConfigureAwait(false);
            return activatable.Contains(ServiceName, StringComparer.Ordinal);
        }
        catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
        {
            throw;
        }
        catch (Exception ex) when (ex is DBusExceptionBase or IOException or SocketException or ObjectDisposedException)
        {
            LogNoBus(log, ex);
            ResetConnection();
            return false;
        }
    }

    /// <summary>The arguments of <c>Notify</c> for <paramref name="request"/> on a server with <paramref name="capabilities"/>.</summary>
    internal static NotifyCall BuildCall(UserNotificationRequest request, IReadOnlyCollection<string> capabilities, uint replacesId, string desktopEntry)
    {
        bool actions = capabilities.Contains("actions");
        List<string> actionList = [];
        if (actions && request.LaunchArgument is not null)
        {
            // The label of the default action is not shown by the servers; a click on the notification invokes it.
            actionList.AddRange([DefaultAction, string.Empty]);
        }

        if (actions && request.Action is { } button)
        {
            actionList.AddRange([ButtonAction, button.Title]);
        }

        string body = capabilities.Contains("body-markup") ? EscapeMarkup(request.Body) : request.Body;
        string? image = request.AttachmentPath is { } path ? new Uri(path).AbsoluteUri : null;
        return new NotifyCall(AppName, replacesId, request.Title, body, [.. actionList], desktopEntry, request.PlaySound, image);
    }

    /// <summary>The body as text in a server that reads it as markup (a subset of HTML).</summary>
    internal static string EscapeMarkup(string text) =>
        text.Replace("&", "&amp;", StringComparison.Ordinal).Replace("<", "&lt;", StringComparison.Ordinal).Replace(">", "&gt;", StringComparison.Ordinal);

    private async Task PostAsync(UserNotificationRequest request)
    {
        try
        {
            DBusConnection connection = await ConnectAsync(CancellationToken.None).ConfigureAwait(false);
            uint replaces;
            lock (_gate)
            {
                replaces = _idByIdentifier.GetValueOrDefault(request.Identifier);
            }

            NotifyCall call = BuildCall(request, _capabilities, replaces, desktopEntry);
            uint id = await connection.CallMethodAsync(
                NotifyMessage(connection, call),
                static (Message m, object? _) => m.GetBodyReader().ReadUInt32()).ConfigureAwait(false);
            lock (_gate)
            {
                if (replaces != 0 && replaces != id)
                {
                    _shown.Remove(replaces);
                }

                _shown[id] = new Shown(request.Identifier, request.LaunchArgument, request.Action?.Argument);
                _idByIdentifier[request.Identifier] = id;
            }
        }
        catch (Exception ex) when (ex is DBusExceptionBase or IOException or SocketException or ObjectDisposedException or InvalidOperationException)
        {
            ResetConnection();
            LogPostFailed(log, ex);
        }
    }

    private async Task CloseAsync(uint id)
    {
        try
        {
            DBusConnection connection = await ConnectAsync(CancellationToken.None).ConfigureAwait(false);
            await connection.CallMethodAsync(CloseMessage(connection, id)).ConfigureAwait(false);
        }
        catch (Exception ex) when (ex is DBusExceptionBase or IOException or SocketException or ObjectDisposedException)
        {
            LogCloseFailed(log, ex);
        }

        Forget(id);
    }

    private async Task<DBusConnection> ConnectAsync(CancellationToken cancellationToken)
    {
        await _connectGate.WaitAsync(cancellationToken).ConfigureAwait(false);
        try
        {
            ObjectDisposedException.ThrowIf(_disposed, this);
            if (_connection is { } connected)
            {
                return connected;
            }

            string address = DBusAddress.Session ?? throw new DBusConnectFailedException("No session bus address.");
            DBusConnection connection = new(new DBusConnectionOptions(address) { AutoConnect = false });
            try
            {
                await connection.ConnectAsync().ConfigureAwait(false);
                _subscriptions =
                [
                    await connection.AddMatchAsync(
                        SignalRule("ActionInvoked"),
                        static (Message m, object? _) =>
                        {
                            Reader reader = m.GetBodyReader();
                            return (reader.ReadUInt32(), reader.ReadString());
                        },
                        (Notification<(uint Id, string Action)> notification) =>
                        {
                            if (notification.HasValue)
                            {
                                OnActionInvoked(notification.Value.Id, notification.Value.Action);
                            }
                        },
                        emitOnCapturedContext: false).ConfigureAwait(false),
                    await connection.AddMatchAsync(
                        SignalRule("NotificationClosed"),
                        static (Message m, object? _) => m.GetBodyReader().ReadUInt32(),
                        (Notification<uint> notification) =>
                        {
                            if (notification.HasValue)
                            {
                                Forget(notification.Value);
                            }
                        },
                        emitOnCapturedContext: false).ConfigureAwait(false),
                ];
                _capabilities = await ReadCapabilitiesAsync(connection).ConfigureAwait(false);
            }
            catch
            {
                connection.Dispose();
                throw;
            }

            _connection = connection;
            return connection;
        }
        finally
        {
            _connectGate.Release();
        }
    }

    /// <summary>The capabilities of the server; none when it has no answer yet (it may be started later by the bus).</summary>
    private async Task<string[]> ReadCapabilitiesAsync(DBusConnection connection)
    {
        try
        {
            string[] capabilities = await connection.CallMethodAsync(
                CapabilitiesMessage(connection),
                static (Message m, object? _) => m.GetBodyReader().ReadArrayOfString()).ConfigureAwait(false);
            LogCapabilities(log, capabilities);
            return capabilities;
        }
        catch (DBusErrorReplyException ex)
        {
            LogNoCapabilities(log, ex.ErrorName);
            return [];
        }
    }

    private void ResetConnection()
    {
        lock (_gate)
        {
            if (_disposed)
            {
                return;
            }
        }

        foreach (IDisposable subscription in _subscriptions)
        {
            subscription.Dispose();
        }

        _subscriptions = [];
        _connection?.Dispose();
        _connection = null;
    }

    /// <summary>A click (<see cref="DefaultAction"/>) or the button (<see cref="ButtonAction"/>) of one of this app's notifications.</summary>
    internal void OnActionInvoked(uint id, string action)
    {
        string? argument;
        lock (_gate)
        {
            if (!_shown.TryGetValue(id, out Shown shown))
            {
                // A notification of another app (the signal is broadcast).
                return;
            }

            argument = action switch
            {
                DefaultAction => shown.LaunchArgument,
                ButtonAction => shown.ButtonArgument,
                _ => null,
            };
        }

        if (argument is not null && Volatile.Read(ref _clicked) is { } clicked)
        {
            try
            {
                clicked(argument);
            }
            catch (Exception ex)
            {
                LogClickFailed(log, ex);
            }
        }
    }

    /// <summary>The notification is gone (closed by the user, expired, replaced or closed by the app).</summary>
    internal void Forget(uint id)
    {
        lock (_gate)
        {
            if (_shown.Remove(id, out Shown shown) && _idByIdentifier.TryGetValue(shown.Identifier, out uint current) && current == id)
            {
                _idByIdentifier.Remove(shown.Identifier);
            }
        }
    }

    /// <summary>Remembers a shown notification (tests).</summary>
    internal void RememberForTests(uint id, string identifier, string? launchArgument, string? buttonArgument)
    {
        lock (_gate)
        {
            _shown[id] = new Shown(identifier, launchArgument, buttonArgument);
            _idByIdentifier[identifier] = id;
        }
    }

    /// <summary>
    /// The signals of the notification server only: the bus matches the well-known name against its current owner, so
    /// another process on the bus cannot fake a click.
    /// </summary>
    private static MatchRule SignalRule(string member) => new()
    {
        Type = MessageType.Signal,
        Sender = ServiceName,
        Interface = Interface,
        Member = member,
        Path = ObjectPath,
    };

    private static MessageBuffer NotifyMessage(DBusConnection connection, NotifyCall call)
    {
        MessageWriter writer = connection.GetMessageWriter();
        try
        {
            writer.WriteMethodCallHeader(ServiceName, ObjectPath, Interface, "Notify", "susssasa{sv}i");
            writer.WriteString(call.AppName);
            writer.WriteUInt32(call.ReplacesId);
            // The icon comes from the desktop entry (hint below).
            writer.WriteString(string.Empty);
            writer.WriteString(call.Summary);
            writer.WriteString(call.Body);
            writer.WriteArray(call.Actions);
            ArrayStart hints = writer.WriteDictionaryStart();
            writer.WriteDictionaryEntryStart();
            writer.WriteString("desktop-entry");
            writer.WriteVariantString(call.DesktopEntry);
            writer.WriteDictionaryEntryStart();
            writer.WriteString("urgency");
            writer.WriteVariantByte(1);
            if (call.PlaySound)
            {
                writer.WriteDictionaryEntryStart();
                writer.WriteString("sound-name");
                writer.WriteVariantString(SoundName);
            }
            else
            {
                writer.WriteDictionaryEntryStart();
                writer.WriteString("suppress-sound");
                writer.WriteVariantBool(true);
            }

            if (call.ImageUri is { } image)
            {
                writer.WriteDictionaryEntryStart();
                writer.WriteString("image-path");
                writer.WriteVariantString(image);
            }

            writer.WriteDictionaryEnd(hints);
            // The server's default timeout.
            writer.WriteInt32(-1);
            return writer.CreateMessage();
        }
        finally
        {
            writer.Dispose();
        }
    }

    private static MessageBuffer CloseMessage(DBusConnection connection, uint id)
    {
        using MessageWriter writer = connection.GetMessageWriter();
        writer.WriteMethodCallHeader(ServiceName, ObjectPath, Interface, "CloseNotification", "u");
        writer.WriteUInt32(id);
        return writer.CreateMessage();
    }

    private static MessageBuffer CapabilitiesMessage(DBusConnection connection)
    {
        using MessageWriter writer = connection.GetMessageWriter();
        writer.WriteMethodCallHeader(ServiceName, ObjectPath, Interface, "GetCapabilities");
        return writer.CreateMessage();
    }

    [LoggerMessage(Level = LogLevel.Information, Message = "No session bus, so no notification server in this session.")]
    private static partial void LogNoBus(ILogger logger, Exception exception);

    [LoggerMessage(Level = LogLevel.Information, Message = "The notification server supports: {Capabilities}.")]
    private static partial void LogCapabilities(ILogger logger, string[] capabilities);

    [LoggerMessage(Level = LogLevel.Information, Message = "The notification server did not list its capabilities ({ErrorName}); notifications have no buttons.")]
    private static partial void LogNoCapabilities(ILogger logger, string errorName);

    [LoggerMessage(Level = LogLevel.Warning, Message = "Handing a notification to the notification server failed.")]
    private static partial void LogPostFailed(ILogger logger, Exception exception);

    [LoggerMessage(Level = LogLevel.Debug, Message = "Closing a notification failed.")]
    private static partial void LogCloseFailed(ILogger logger, Exception exception);

    [LoggerMessage(Level = LogLevel.Error, Message = "Handling a click on a notification failed.")]
    private static partial void LogClickFailed(ILogger logger, Exception exception);

    /// <summary>What a notification id of the server stands for.</summary>
    private readonly record struct Shown(string Identifier, string? LaunchArgument, string? ButtonArgument);
}

/// <summary>The arguments of one <c>Notify</c> call (<see cref="LinuxNotificationCenter.BuildCall"/>).</summary>
/// <param name="Actions">Pairs of action key and label.</param>
/// <param name="ImageUri">The <c>image-path</c> hint; <see langword="null"/>: none.</param>
internal sealed record NotifyCall(string AppName, uint ReplacesId, string Summary, string Body, string[] Actions, string DesktopEntry, bool PlaySound, string? ImageUri);
