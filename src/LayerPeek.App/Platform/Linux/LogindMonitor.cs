using LayerPeek.Core.Display;

using Microsoft.Extensions.Logging;

using Tmds.DBus.Protocol;

namespace LayerPeek.App.Platform.Linux;

/// <summary>
/// The lock state of this session as systemd-logind reports it (T-261): the screen can be seen while the session is
/// unlocked (<c>LockedHint</c>, set by the screen locker of KDE and GNOME) and active (<c>Active</c>: not switched away to
/// another user's session). Pure state, testable without a bus.
/// </summary>
internal sealed class LogindSessionState
{
    private readonly Lock _gate = new();
    private bool _locked;
    private bool _active = true;

    /// <summary>The session is unlocked and active.</summary>
    public bool IsVisible
    {
        get
        {
            lock (_gate)
            {
                return !_locked && _active;
            }
        }
    }

    /// <summary>Takes the values logind reported (<see langword="null"/>: not in this report); whether <see cref="IsVisible"/> changed.</summary>
    public bool Apply(bool? locked, bool? active)
    {
        lock (_gate)
        {
            bool before = !_locked && _active;
            _locked = locked ?? _locked;
            _active = active ?? _active;
            return before != (!_locked && _active);
        }
    }
}

/// <summary>
/// Screen lock and resume from sleep on Linux through systemd-logind on the system bus (T-261, user decisions
/// 2026-11-28): <see cref="ISystemResumeEvents.Resumed"/> on <c>PrepareForSleep(false)</c> of
/// <c>org.freedesktop.login1.Manager</c>, and <see cref="IDisplayActivityService.IsScreenVisible"/> from
/// <c>LockedHint</c> and <c>Active</c> of this process's session (<c>org.freedesktop.login1.Session</c>, followed through
/// <c>PropertiesChanged</c>). A switched off display and covered windows are not followed (no DPMS, no
/// <c>org.freedesktop.ScreenSaver</c>). The session is <c>XDG_SESSION_ID</c>, else logind's <c>auto</c> (the caller's
/// session or the user's display session; an app started by the desktop runs in a user service, not in the session
/// scope, so <c>GetSessionByPID</c> would fail). Without logind or without a system bus everything stays off: the screen
/// is always visible and no resume is reported, with one line in the log. Signals are accepted only from
/// <c>org.freedesktop.login1</c>. Never throws; events on the bus thread.
/// </summary>
internal sealed partial class LogindMonitor : ISystemResumeEvents, IDisplayActivityService, IDisposable
{
    internal const string ServiceName = "org.freedesktop.login1";
    internal const string ManagerPath = "/org/freedesktop/login1";
    internal const string ManagerInterface = "org.freedesktop.login1.Manager";
    internal const string SessionInterface = "org.freedesktop.login1.Session";
    private const string PropertiesInterface = "org.freedesktop.DBus.Properties";

    private readonly ILogger _log;
    private readonly string? _busAddress;
    private readonly string? _sessionId;
    private readonly LogindSessionState _state = new();
    private readonly Lock _gate = new();
    private DBusConnection? _connection;
    private Task? _started;
    private bool _disposed;

    /// <param name="busAddress">The system bus (default <see cref="DBusAddress.System"/>); tests use a private bus.</param>
    /// <param name="sessionId">This session (default <c>XDG_SESSION_ID</c>); <see langword="null"/> or empty: <c>auto</c>.</param>
    public LogindMonitor(ILogger<LogindMonitor> log, string? busAddress = null, string? sessionId = null)
    {
        ArgumentNullException.ThrowIfNull(log);
        _log = log;
        _busAddress = busAddress ?? DBusAddress.System;
        _sessionId = sessionId ?? Environment.GetEnvironmentVariable("XDG_SESSION_ID");
    }

    public event EventHandler? Resumed;

    public event EventHandler? ScreenVisibilityChanged;

    public bool IsScreenVisible => _state.IsVisible;

    /// <summary>Whether <see cref="Start"/> was called (tests).</summary>
    internal bool IsStarted
    {
        get
        {
            lock (_gate)
            {
                return _started is not null;
            }
        }
    }

    /// <summary>The start that <see cref="Start"/> began (tests wait for it); completed, never faulted.</summary>
    internal Task Started
    {
        get
        {
            lock (_gate)
            {
                return _started ?? Task.CompletedTask;
            }
        }
    }

    /// <summary>
    /// Connects and starts following logind, once: from the resume events when the UI runs and from the first camera
    /// window, whichever comes first. Returns at once; never throws.
    /// </summary>
    public void Start()
    {
        lock (_gate)
        {
            if (_started is not null || _disposed)
            {
                return;
            }

            _started = Task.Run(StartAsync);
        }
    }

    public void Dispose()
    {
        DBusConnection? connection;
        lock (_gate)
        {
            _disposed = true;
            connection = _connection;
            _connection = null;
        }

        // The subscriptions end with the connection.
        connection?.Dispose();
    }

    private async Task StartAsync()
    {
        if (string.IsNullOrEmpty(_busAddress))
        {
            LogUnavailable(_log, "no system bus");
            return;
        }

        DBusConnection connection = new(new DBusConnectionOptions(_busAddress) { AutoConnect = false });
        try
        {
            await connection.ConnectAsync().ConfigureAwait(false);
            // Subscribed before the first read, so that no change between the two is lost.
            await connection.AddMatchAsync(
                new MatchRule { Type = MessageType.Signal, Sender = ServiceName, Path = ManagerPath, Interface = ManagerInterface, Member = "PrepareForSleep" },
                static (Message m, object? _) => m.GetBodyReader().ReadBool(),
                (Notification<bool> sleep) =>
                {
                    if (sleep.HasValue)
                    {
                        OnPrepareForSleep(sleep.Value);
                    }
                },
                emitOnCapturedContext: false).ConfigureAwait(false);

            string session = string.IsNullOrWhiteSpace(_sessionId) ? "auto" : _sessionId;
            ObjectPath sessionPath = await connection.CallMethodAsync(
                GetSessionMessage(connection, session),
                static (Message m, object? _) => m.GetBodyReader().ReadObjectPath()).ConfigureAwait(false);
            await connection.AddMatchAsync(
                new MatchRule { Type = MessageType.Signal, Sender = ServiceName, Path = sessionPath.ToString(), Interface = PropertiesInterface, Member = "PropertiesChanged" },
                static (Message m, object? _) => ReadPropertiesChanged(m.GetBodyReader()),
                (Notification<(bool? Locked, bool? Active)> changed) =>
                {
                    if (changed.HasValue)
                    {
                        OnSessionChanged(changed.Value.Locked, changed.Value.Active);
                    }
                },
                emitOnCapturedContext: false).ConfigureAwait(false);
            (bool? locked, bool? active) = await connection.CallMethodAsync(
                GetAllMessage(connection, sessionPath),
                static (Message m, object? _) => ReadProperties(m.GetBodyReader())).ConfigureAwait(false);
            OnSessionChanged(locked, active);

            lock (_gate)
            {
                if (_disposed)
                {
                    connection.Dispose();
                    return;
                }

                _connection = connection;
            }

            string sessionName = sessionPath.ToString();
            LogFollowing(_log, sessionName, _state.IsVisible);
        }
        catch (Exception ex) when (ex is DBusExceptionBase or IOException or System.Net.Sockets.SocketException or InvalidOperationException or ObjectDisposedException or ArgumentException)
        {
            // Without logind nothing changes: always visible, no resume (the subscriptions end with the connection).
            connection.Dispose();
            LogUnavailable(_log, ex.Message);
        }
    }

    /// <summary><c>PrepareForSleep</c>: <see langword="false"/> = the system has resumed.</summary>
    internal void OnPrepareForSleep(bool start)
    {
        if (start)
        {
            LogSleeping(_log);
            return;
        }

        LogResumed(_log);
        Resumed?.Invoke(this, EventArgs.Empty);
    }

    /// <summary>New values of <c>LockedHint</c> / <c>Active</c> (<see langword="null"/>: unchanged).</summary>
    internal void OnSessionChanged(bool? locked, bool? active)
    {
        if (_state.Apply(locked, active))
        {
            LogVisibility(_log, _state.IsVisible);
            ScreenVisibilityChanged?.Invoke(this, EventArgs.Empty);
        }
    }

    /// <summary>The body of <c>PropertiesChanged</c> (<c>sa{sv}as</c>): <c>LockedHint</c> and <c>Active</c> when they changed.</summary>
    internal static (bool? Locked, bool? Active) ReadPropertiesChanged(Reader reader)
    {
        string @interface = reader.ReadString();
        return @interface == SessionInterface ? ReadProperties(reader) : (null, null);
    }

    /// <summary>An <c>a{sv}</c> of session properties: <c>LockedHint</c> and <c>Active</c>, others skipped.</summary>
    internal static (bool? Locked, bool? Active) ReadProperties(Reader reader)
    {
        bool? locked = null;
        bool? active = null;
        ArrayEnd end = reader.ReadDictionaryStart();
        while (reader.HasNext(end))
        {
            string name = reader.ReadString();
            VariantValue value = reader.ReadVariantValue();
            if (value.Type != VariantValueType.Bool)
            {
                continue;
            }

            switch (name)
            {
                case "LockedHint":
                    locked = value.GetBool();
                    break;
                case "Active":
                    active = value.GetBool();
                    break;
            }
        }

        return (locked, active);
    }

    private static MessageBuffer GetSessionMessage(DBusConnection connection, string session)
    {
        using MessageWriter writer = connection.GetMessageWriter();
        writer.WriteMethodCallHeader(ServiceName, ManagerPath, ManagerInterface, "GetSession", "s");
        writer.WriteString(session);
        return writer.CreateMessage();
    }

    private static MessageBuffer GetAllMessage(DBusConnection connection, ObjectPath session)
    {
        using MessageWriter writer = connection.GetMessageWriter();
        writer.WriteMethodCallHeader(ServiceName, session, PropertiesInterface, "GetAll", "s");
        writer.WriteString(SessionInterface);
        return writer.CreateMessage();
    }

    [LoggerMessage(Level = LogLevel.Information, Message = "Following screen lock and resume through systemd-logind (session {Session}, screen visible: {Visible}).")]
    private static partial void LogFollowing(ILogger logger, string session, bool visible);

    [LoggerMessage(Level = LogLevel.Information, Message = "systemd-logind is not available ({Reason}); screen lock and resume from sleep are not followed.")]
    private static partial void LogUnavailable(ILogger logger, string reason);

    [LoggerMessage(Level = LogLevel.Debug, Message = "The system is going to sleep (logind).")]
    private static partial void LogSleeping(ILogger logger);

    [LoggerMessage(Level = LogLevel.Information, Message = "The system resumed from sleep (logind).")]
    private static partial void LogResumed(ILogger logger);

    [LoggerMessage(Level = LogLevel.Information, Message = "Screen visible: {Visible} (logind: session lock or user switch).")]
    private static partial void LogVisibility(ILogger logger, bool visible);
}
