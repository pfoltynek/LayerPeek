using Microsoft.Extensions.Logging;

using Tmds.DBus.Protocol;

namespace LayerPeek.App.Platform.Linux;

/// <summary>What the session bus says about the hosts of tray icons (StatusNotifierItem).</summary>
internal enum TrayHostState
{
    /// <summary>A watcher runs and a host (a panel that shows the icons) is registered with it.</summary>
    Available,

    /// <summary>No watcher, or a watcher without a host: a panel may still come (autostart before the panel).</summary>
    Missing,

    /// <summary>There is no session bus: no icon can ever be shown in this session.</summary>
    NoSessionBus,
}

/// <summary>Asks whether tray icons can be shown now (T-260).</summary>
internal interface ITrayHostProbe : IDisposable
{
    /// <summary>The current state; never throws (errors count as <see cref="TrayHostState.Missing"/>).</summary>
    Task<TrayHostState> ProbeAsync(CancellationToken cancellationToken);
}

/// <summary>
/// The StatusNotifierItem host on the session bus (T-260): Avalonia exports the tray icon to
/// <c>org.kde.StatusNotifierWatcher</c> (KDE Plasma; GNOME with the AppIndicator extension), and an icon is visible only
/// while that watcher has a host (property <c>IsStatusNotifierHostRegistered</c>). Without one Avalonia shows nothing on
/// Wayland and an XEmbed icon on X11, which current panels do not show either.
/// Specification: https://www.freedesktop.org/wiki/Specifications/StatusNotifierItem/StatusNotifierWatcher/.
/// </summary>
internal sealed partial class StatusNotifierHostProbe(ILogger<StatusNotifierHostProbe> log) : ITrayHostProbe
{
    internal const string WatcherService = "org.kde.StatusNotifierWatcher";
    internal const string WatcherPath = "/StatusNotifierWatcher";
    internal const string HostRegisteredProperty = "IsStatusNotifierHostRegistered";

    private DBusConnection? _connection;
    private bool _noBus;

    // The error of the last missing watcher: logged once, not on every question of the wait.
    private string? _lastErrorName;

    public async Task<TrayHostState> ProbeAsync(CancellationToken cancellationToken)
    {
        if (_noBus)
        {
            return TrayHostState.NoSessionBus;
        }

        try
        {
            DBusConnection connection = await ConnectAsync().ConfigureAwait(false);
            bool registered = await connection.CallMethodAsync(
                CreateGetMessage(connection),
                static (Message message, object? _) => message.GetBodyReader().ReadVariantValue().GetBool()).WaitAsync(cancellationToken).ConfigureAwait(false);
            return registered ? TrayHostState.Available : TrayHostState.Missing;
        }
        catch (DBusConnectionException ex) when (_connection is null)
        {
            LogNoSessionBus(log, ex);
            _noBus = true;
            return TrayHostState.NoSessionBus;
        }
        catch (DBusErrorReplyException ex)
        {
            // Usually org.freedesktop.DBus.Error.NameHasNoOwner / ServiceUnknown: no watcher (yet).
            if (ex.ErrorName != _lastErrorName)
            {
                _lastErrorName = ex.ErrorName;
                LogNoWatcher(log, ex.ErrorName);
            }

            return TrayHostState.Missing;
        }
        catch (Exception ex) when (ex is not OperationCanceledException)
        {
            // An unexpected answer or a lost connection: asked again on a new connection next time.
            LogProbeFailed(log, ex);
            _connection?.Dispose();
            _connection = null;
            return TrayHostState.Missing;
        }
    }

    public void Dispose() => _connection?.Dispose();

    private async Task<DBusConnection> ConnectAsync()
    {
        if (_connection is { } connected)
        {
            return connected;
        }

        string address = DBusAddress.Session ?? throw new DBusConnectFailedException("No session bus address.");
        DBusConnection connection = new(new DBusConnectionOptions(address) { AutoConnect = false });
        try
        {
            await connection.ConnectAsync().ConfigureAwait(false);
        }
        catch
        {
            connection.Dispose();
            throw;
        }

        _connection = connection;
        return connection;
    }

    /// <summary><c>org.freedesktop.DBus.Properties.Get(watcher, IsStatusNotifierHostRegistered)</c>, never starting a watcher.</summary>
    private static MessageBuffer CreateGetMessage(DBusConnection connection)
    {
        using MessageWriter writer = connection.GetMessageWriter();
        writer.WriteMethodCallHeader(
            destination: WatcherService,
            path: WatcherPath,
            @interface: "org.freedesktop.DBus.Properties",
            member: "Get",
            signature: "ss",
            flags: MessageFlags.NoAutoStart);
        writer.WriteString(WatcherService);
        writer.WriteString(HostRegisteredProperty);
        return writer.CreateMessage();
    }

    [LoggerMessage(Level = LogLevel.Warning, Message = "No D-Bus session bus; tray icons cannot be shown.")]
    private static partial void LogNoSessionBus(ILogger logger, Exception exception);

    [LoggerMessage(Level = LogLevel.Debug, Message = "No StatusNotifierItem watcher on the session bus ({ErrorName}).")]
    private static partial void LogNoWatcher(ILogger logger, string errorName);

    [LoggerMessage(Level = LogLevel.Warning, Message = "Asking the session bus for a tray icon host failed.")]
    private static partial void LogProbeFailed(ILogger logger, Exception exception);
}
