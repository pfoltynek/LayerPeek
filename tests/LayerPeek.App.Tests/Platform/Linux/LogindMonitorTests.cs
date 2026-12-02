using System.Diagnostics;

using LayerPeek.App.Platform.Linux;
using LayerPeek.App.Tests.Tray;

using Microsoft.Extensions.Logging;

using Tmds.DBus.Protocol;

namespace LayerPeek.App.Tests.Platform.Linux;

/// <summary>
/// T-262: screen lock and resume from sleep through systemd-logind. The state and the signals are tested directly; the
/// whole path (connection, <c>GetSession</c>, <c>GetAll</c>, <c>PropertiesChanged</c>, <c>PrepareForSleep</c>) against a
/// fake logind on a private <c>dbus-daemon</c> (skipped where there is none, e.g. Windows and macOS).
/// </summary>
public sealed class LogindMonitorTests
{
    private static readonly TimeSpan Timeout = TimeSpan.FromSeconds(10);

    [Fact]
    public void TheScreenIsVisibleWhileTheSessionIsUnlockedAndActive()
    {
        LogindSessionState state = new();
        Assert.True(state.IsVisible);

        Assert.True(state.Apply(locked: true, active: null));
        Assert.False(state.IsVisible);
        Assert.False(state.Apply(locked: null, active: false)); // still hidden
        Assert.False(state.Apply(locked: false, active: null)); // unlocked, but switched away
        Assert.False(state.IsVisible);
        Assert.True(state.Apply(locked: null, active: true));
        Assert.True(state.IsVisible);
        Assert.False(state.Apply(locked: false, active: true));
    }

    [Fact]
    public void OnlyTheEndOfASleepIsAResume()
    {
        using LogindMonitor monitor = new(new ListLogger<LogindMonitor>(), busAddress: string.Empty);
        int resumed = 0;
        monitor.Resumed += (_, _) => resumed++;

        monitor.OnPrepareForSleep(true);
        Assert.Equal(0, resumed);
        monitor.OnPrepareForSleep(false);
        Assert.Equal(1, resumed);
    }

    [Fact]
    public void VisibilityChangesAreRaisedOnce()
    {
        using LogindMonitor monitor = new(new ListLogger<LogindMonitor>(), busAddress: string.Empty);
        List<bool> raised = [];
        monitor.ScreenVisibilityChanged += (_, _) => raised.Add(monitor.IsScreenVisible);

        monitor.OnSessionChanged(locked: false, active: true);
        monitor.OnSessionChanged(locked: true, active: null);
        monitor.OnSessionChanged(locked: true, active: true);
        monitor.OnSessionChanged(locked: false, active: null);

        Assert.Equal([false, true], raised);
    }

    [Theory]
    [InlineData("")]
    [InlineData("unix:path=/nonexistent/layerpeek-t261/bus")]
    public async Task WithoutLogindTheScreenStaysVisibleWithOneLineInTheLog(string address)
    {
        ListLogger<LogindMonitor> log = new();
        using LogindMonitor monitor = new(log, busAddress: address, sessionId: "1");
        int events = 0;
        monitor.ScreenVisibilityChanged += (_, _) => events++;

        monitor.Start();
        monitor.Start();
        await monitor.Started.WaitAsync(Timeout, TestContext.Current.CancellationToken);

        Assert.True(monitor.IsScreenVisible);
        Assert.Equal(0, events);
        (LogLevel level, string message, _) = Assert.Single(log.Entries);
        Assert.Equal(LogLevel.Information, level);
        Assert.Contains("systemd-logind is not available", message, StringComparison.Ordinal);
    }

    [Fact]
    public async Task ABusWithoutLogindTurnsTheFeatureOff()
    {
        Assert.SkipUnless(PrivateBus.IsAvailable, "No dbus-daemon on this system.");
        await using PrivateBus bus = await PrivateBus.StartAsync();
        ListLogger<LogindMonitor> log = new();
        using LogindMonitor monitor = new(log, busAddress: bus.Address, sessionId: "c7");

        monitor.Start();
        await monitor.Started.WaitAsync(Timeout, TestContext.Current.CancellationToken);

        Assert.True(monitor.IsScreenVisible);
        Assert.Contains(log.Entries, static e => e.Message.Contains("systemd-logind is not available", StringComparison.Ordinal));
    }

    [Fact]
    public async Task LockUnlockAndResumeFollowTheFakeLogind()
    {
        Assert.SkipUnless(PrivateBus.IsAvailable, "No dbus-daemon on this system.");
        await using PrivateBus bus = await PrivateBus.StartAsync();
        await using FakeLogind logind = await FakeLogind.StartAsync(bus.Address, locked: true);
        ListLogger<LogindMonitor> log = new();
        using LogindMonitor monitor = new(log, busAddress: bus.Address, sessionId: "c7");
        SemaphoreSlim visibility = new(0);
        SemaphoreSlim resumed = new(0);
        monitor.ScreenVisibilityChanged += (_, _) => visibility.Release();
        monitor.Resumed += (_, _) => resumed.Release();

        monitor.Start();
        await monitor.Started.WaitAsync(Timeout, TestContext.Current.CancellationToken);

        // Locked at the start: read with GetAll of the session GetSession("c7") gave.
        Assert.Equal(["c7"], logind.AskedSessions);
        Assert.False(monitor.IsScreenVisible);
        Assert.Contains(log.Entries, static e => e.Message.Contains("/org/freedesktop/login1/session/c7", StringComparison.Ordinal));
        Assert.True(await visibility.WaitAsync(Timeout, TestContext.Current.CancellationToken));

        logind.SetLocked(false);
        Assert.True(await visibility.WaitAsync(Timeout, TestContext.Current.CancellationToken));
        Assert.True(monitor.IsScreenVisible);

        logind.SetActive(false);
        Assert.True(await visibility.WaitAsync(Timeout, TestContext.Current.CancellationToken));
        Assert.False(monitor.IsScreenVisible);
        logind.SetActive(true);
        Assert.True(await visibility.WaitAsync(Timeout, TestContext.Current.CancellationToken));

        logind.PrepareForSleep(true);
        logind.PrepareForSleep(false);
        Assert.True(await resumed.WaitAsync(Timeout, TestContext.Current.CancellationToken));
        Assert.False(await resumed.WaitAsync(TimeSpan.FromMilliseconds(300), TestContext.Current.CancellationToken));
        Assert.True(monitor.IsScreenVisible);
    }

    [Fact]
    public async Task SignalsOfAnotherSenderAreIgnored()
    {
        Assert.SkipUnless(PrivateBus.IsAvailable, "No dbus-daemon on this system.");
        await using PrivateBus bus = await PrivateBus.StartAsync();
        await using FakeLogind logind = await FakeLogind.StartAsync(bus.Address, locked: false);
        await using FakeLogind impostor = await FakeLogind.StartAsync(bus.Address, locked: false, ownName: false);
        using LogindMonitor monitor = new(new ListLogger<LogindMonitor>(), busAddress: bus.Address, sessionId: "c7");
        int resumed = 0;
        int changed = 0;
        monitor.Resumed += (_, _) => Interlocked.Increment(ref resumed);
        monitor.ScreenVisibilityChanged += (_, _) => Interlocked.Increment(ref changed);
        monitor.Start();
        await monitor.Started.WaitAsync(Timeout, TestContext.Current.CancellationToken);

        impostor.SetLocked(true);
        impostor.PrepareForSleep(false);
        await Task.Delay(300, TestContext.Current.CancellationToken);

        Assert.Equal(0, resumed);
        Assert.Equal(0, changed);
        Assert.True(monitor.IsScreenVisible);
    }

    /// <summary>A <c>dbus-daemon</c> of its own (no service activation), stopped at the end.</summary>
    private sealed class PrivateBus : IAsyncDisposable
    {
        private const string Daemon = "/usr/bin/dbus-daemon";
        private readonly Process _process;
        private readonly string _folder;

        private PrivateBus(Process process, string folder, string address)
        {
            _process = process;
            _folder = folder;
            Address = address;
        }

        public static bool IsAvailable => OperatingSystem.IsLinux() && File.Exists(Daemon);

        public string Address { get; }

        public static async Task<PrivateBus> StartAsync()
        {
            string folder = TestDirectories.NewDirectoryPath();
            Directory.CreateDirectory(folder);
            string config = Path.Combine(folder, "bus.conf");
            await File.WriteAllTextAsync(config, $"""
                <!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
                <busconfig>
                  <type>session</type>
                  <listen>unix:dir={folder}</listen>
                  <auth>EXTERNAL</auth>
                  <policy context="default">
                    <allow send_destination="*" eavesdrop="true"/>
                    <allow eavesdrop="true"/>
                    <allow own="*"/>
                  </policy>
                </busconfig>
                """);
            ProcessStartInfo info = new(Daemon) { RedirectStandardOutput = true, UseShellExecute = false };
            foreach (string argument in new[] { "--config-file=" + config, "--nofork", "--print-address=1" })
            {
                info.ArgumentList.Add(argument);
            }

            Process process = Process.Start(info) ?? throw new InvalidOperationException("dbus-daemon did not start.");
            string? address = await process.StandardOutput.ReadLineAsync().WaitAsync(Timeout);
            return new PrivateBus(process, folder, address ?? throw new InvalidOperationException("dbus-daemon printed no address."));
        }

        public async ValueTask DisposeAsync()
        {
            if (!_process.HasExited)
            {
                _process.Kill();
                await _process.WaitForExitAsync();
            }

            _process.Dispose();
            TestDirectories.Delete(_folder);
        }
    }

    /// <summary>
    /// <c>org.freedesktop.login1</c> with one session <c>c7</c> (<c>GetSession</c>, <c>Properties.GetAll</c>) that emits
    /// <c>PropertiesChanged</c> and <c>PrepareForSleep</c>. Without <c>ownName</c> it only sends the same signals (an
    /// impostor that is not logind).
    /// </summary>
    private sealed class FakeLogind : IPathMethodHandler, IAsyncDisposable
    {
        private const string SessionPath = "/org/freedesktop/login1/session/c7";
        private readonly DBusConnection _connection;
        private readonly Lock _gate = new();
        private readonly List<string> _askedSessions = [];
        private bool _locked;
        private bool _active = true;

        private FakeLogind(DBusConnection connection, bool locked)
        {
            _connection = connection;
            _locked = locked;
        }

        public string Path => "/org/freedesktop/login1";

        public bool HandlesChildPaths => true;

        public IReadOnlyList<string> AskedSessions
        {
            get
            {
                lock (_gate)
                {
                    return [.. _askedSessions];
                }
            }
        }

        public static async Task<FakeLogind> StartAsync(string address, bool locked, bool ownName = true)
        {
            DBusConnection connection = new(address);
            await connection.ConnectAsync();
            FakeLogind logind = new(connection, locked);
            connection.AddMethodHandler(logind);
            if (ownName)
            {
                await connection.RequestNameAsync(LogindMonitor.ServiceName);
            }

            return logind;
        }

        public void SetLocked(bool locked)
        {
            lock (_gate)
            {
                _locked = locked;
            }

            SendPropertiesChanged("LockedHint", locked);
        }

        public void SetActive(bool active)
        {
            lock (_gate)
            {
                _active = active;
            }

            SendPropertiesChanged("Active", active);
        }

        public void PrepareForSleep(bool start)
        {
            using MessageWriter writer = _connection.GetMessageWriter();
            writer.WriteSignalHeader(null, LogindMonitor.ManagerPath, LogindMonitor.ManagerInterface, "PrepareForSleep", "b");
            writer.WriteBool(start);
            _connection.TrySendMessage(writer.CreateMessage());
        }

        public ValueTask HandleMethodAsync(MethodContext context)
        {
            Message request = context.Request;
            if (request.MemberAsString == "GetSession")
            {
                string session = request.GetBodyReader().ReadString();
                lock (_gate)
                {
                    _askedSessions.Add(session);
                }

                using MessageWriter writer = context.CreateReplyWriter("o");
                writer.WriteObjectPath(SessionPath);
                context.Reply(writer.CreateMessage());
            }
            else if (request.MemberAsString == "GetAll" && request.PathAsString == SessionPath)
            {
                bool locked;
                bool active;
                lock (_gate)
                {
                    (locked, active) = (_locked, _active);
                }

                using MessageWriter writer = context.CreateReplyWriter("a{sv}");
                ArrayStart dictionary = writer.WriteDictionaryStart();
                writer.WriteDictionaryEntryStart();
                writer.WriteString("Id");
                writer.WriteVariantString("c7");
                writer.WriteDictionaryEntryStart();
                writer.WriteString("LockedHint");
                writer.WriteVariantBool(locked);
                writer.WriteDictionaryEntryStart();
                writer.WriteString("Active");
                writer.WriteVariantBool(active);
                writer.WriteDictionaryEnd(dictionary);
                context.Reply(writer.CreateMessage());
            }
            else
            {
                context.ReplyUnknownMethodError();
            }

            return ValueTask.CompletedTask;
        }

        public ValueTask DisposeAsync()
        {
            _connection.Dispose();
            return ValueTask.CompletedTask;
        }

        private void SendPropertiesChanged(string name, bool value)
        {
            using MessageWriter writer = _connection.GetMessageWriter();
            writer.WriteSignalHeader(null, SessionPath, "org.freedesktop.DBus.Properties", "PropertiesChanged", "sa{sv}as");
            writer.WriteString(LogindMonitor.SessionInterface);
            ArrayStart dictionary = writer.WriteDictionaryStart();
            writer.WriteDictionaryEntryStart();
            writer.WriteString(name);
            writer.WriteVariantBool(value);
            writer.WriteDictionaryEnd(dictionary);
            ArrayStart invalidated = writer.WriteArrayStart(DBusType.String);
            writer.WriteArrayEnd(invalidated);
            _connection.TrySendMessage(writer.CreateMessage());
        }
    }
}
