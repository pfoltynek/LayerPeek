using System.Diagnostics;
using System.Security.Principal;
using System.Text;

using LayerPeek.App.Composition;

namespace LayerPeek.App.SingleInstance;

/// <summary>
/// Names of the instance lock and channel per user and session (T-043), and the transport of the current OS.
/// </summary>
internal static class InstanceTransports
{
    public const string BaseName = "LayerPeek";

#if DEBUG
    /// <summary>
    /// Debug builds only: appended to every name, so that tests (and a developer's second build) never meet the user's
    /// running instance. Release builds always use the production names.
    /// </summary>
    public const string SuffixVariable = "LAYERPEEK_INSTANCE_SUFFIX";

    /// <summary>
    /// Debug builds only: a start that would become the primary instance exits with <see cref="ForwardOnlyExitCode"/>
    /// instead of starting the app (the two-process test, so that a failure never starts a real app).
    /// </summary>
    public const string ForwardOnlyVariable = "LAYERPEEK_INSTANCE_FORWARD_ONLY";

    public const int ForwardOnlyExitCode = 3;
#endif

    /// <summary>Longest socket path macOS accepts (<c>sun_path</c> is 104 bytes including the terminator).</summary>
    private const int MaxUnixSocketPathBytes = 103;

    /// <summary>Longest socket path Linux accepts (<c>sun_path</c> is 108 bytes including the terminator).</summary>
    private const int MaxLinuxSocketPathBytes = 107;

    /// <summary>The per-user runtime folder of the XDG Base Directory specification (Linux, T-261).</summary>
    internal const string RuntimeDirectoryVariable = "XDG_RUNTIME_DIR";

    /// <summary>The suffix of the names for this process: always empty in Release builds.</summary>
    public static string NameSuffix
    {
        get
        {
#if DEBUG
            string? suffix = Environment.GetEnvironmentVariable(SuffixVariable);
            return string.IsNullOrWhiteSpace(suffix) ? string.Empty : "-" + suffix.Trim();
#else
            return string.Empty;
#endif
        }
    }

    /// <summary>
    /// <see cref="ForCurrentPlatform"/>, or <see langword="null"/> when the user's SID or data folder is unavailable (the
    /// app then runs unguarded rather than not at all).
    /// </summary>
    /// <param name="environment">
    /// Where the lock file lives on macOS, and on Linux in the test mode (the test data folder); <see langword="null"/>: the
    /// user data folder (macOS) or <c>$XDG_RUNTIME_DIR/LayerPeek</c> (Linux).
    /// </param>
    public static IInstanceTransport? TryCreateForCurrentPlatform(string suffix, AppEnvironment? environment = null)
    {
        try
        {
            return ForCurrentPlatform(suffix, environment);
        }
        catch (Exception ex) when (ex is InvalidOperationException or System.Security.SecurityException or UnauthorizedAccessException)
        {
            return null;
        }
    }

    /// <summary>The transport of the current OS for the current user and session.</summary>
    /// <param name="environment">Where the lock file lives (see <see cref="TryCreateForCurrentPlatform"/>).</param>
    /// <param name="tempDirectory">
    /// Where a socket whose path in the data folder would be too long goes; <see langword="null"/>: the user's temp folder
    /// (tests pass a folder of their own).
    /// </param>
    public static IInstanceTransport ForCurrentPlatform(string suffix, AppEnvironment? environment = null, string? tempDirectory = null)
    {
        if (OperatingSystem.IsWindows())
        {
            string sid = WindowsIdentity.GetCurrent().User?.Value
                ?? throw new InvalidOperationException("The current user has no SID.");
            using Process current = Process.GetCurrentProcess();
            (string mutexName, string pipeName) = WindowsNames(sid, current.SessionId, suffix);
            return new NamedPipeInstanceTransport(mutexName, pipeName);
        }

        // macOS (T-053) and Linux (T-261) check the peer and the socket's folder.
        IUnixCredentials? credentials = UnixCredentials.ForCurrentPlatform();
        AppEnvironment app = environment ?? AppEnvironment.Production;
        string temp = tempDirectory ?? Path.GetTempPath();
        UnixInstancePaths paths = OperatingSystem.IsLinux() && !app.IsIsolated
            ? LinuxPaths(Environment.GetEnvironmentVariable(RuntimeDirectoryVariable), app.DataDirectory(), temp, credentials!.EffectiveUserId, suffix)
            : UnixPaths(app.DataDirectory(), temp, credentials?.EffectiveUserId, suffix);
        return new UnixSocketInstanceTransport(paths.LockPath, paths.SocketPath, credentials, paths.PrivateSocketDirectory);
    }

    /// <summary>
    /// <c>Local\LayerPeek-&lt;SID&gt;</c> (the <c>Local\</c> namespace is per session) and
    /// <c>LayerPeek-&lt;SID&gt;-&lt;session&gt;</c> (pipe names are machine-wide).
    /// </summary>
    public static (string MutexName, string PipeName) WindowsNames(string sid, int sessionId, string suffix)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(sid);
        ArgumentNullException.ThrowIfNull(suffix);
        return ($@"Local\{BaseName}-{sid}{suffix}", $"{BaseName}-{sid}-{sessionId.ToString(System.Globalization.CultureInfo.InvariantCulture)}{suffix}");
    }

    /// <summary>
    /// Linux outside the test mode (T-261, user decision 2026-11-28: one instance per login session, like on Windows):
    /// <c>instance.lock</c> and <c>instance.sock</c> in the private folder <c>LayerPeek</c> of
    /// <paramref name="runtimeDirectory"/> (<c>$XDG_RUNTIME_DIR</c>: per user, removed at logout), created and accepted
    /// only as <c>0700</c>. Without the variable, with a relative value (ignored by the specification) or with a path too
    /// long for a Unix socket: <see cref="UnixPaths"/> (the data folder, else the private temp folder of the user).
    /// </summary>
    public static UnixInstancePaths LinuxPaths(string? runtimeDirectory, string dataDirectory, string tempDirectory, uint userId, string suffix)
    {
        ArgumentNullException.ThrowIfNull(suffix);
        if (!string.IsNullOrEmpty(runtimeDirectory) && Path.IsPathRooted(runtimeDirectory))
        {
            string folder = Path.Combine(runtimeDirectory, BaseName);
            string socketPath = Path.Combine(folder, $"instance{suffix}.sock");
            if (Encoding.UTF8.GetByteCount(socketPath) <= MaxLinuxSocketPathBytes)
            {
                return new UnixInstancePaths(Path.Combine(folder, $"instance{suffix}.lock"), socketPath, PrivateSocketDirectory: true);
            }
        }

        return UnixPaths(dataDirectory, tempDirectory, userId, suffix);
    }

    /// <summary>
    /// <c>instance.lock</c> and <c>instance.sock</c> in the app's data folder. When the socket's path would be too long for
    /// a Unix socket, it goes to the temp folder: into the private folder <c>LayerPeek-&lt;uid&gt;</c> there (T-053; even a
    /// temp folder shared by all users, like <c>/tmp</c>, then gives nobody else a way in), or, without
    /// <paramref name="userId"/> (an OS without credentials), directly into the temp folder as before.
    /// </summary>
    public static UnixInstancePaths UnixPaths(string dataDirectory, string tempDirectory, uint? userId, string suffix)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(dataDirectory);
        ArgumentException.ThrowIfNullOrWhiteSpace(tempDirectory);
        ArgumentNullException.ThrowIfNull(suffix);
        string lockPath = Path.Combine(dataDirectory, $"instance{suffix}.lock");
        string socketPath = Path.Combine(dataDirectory, $"instance{suffix}.sock");
        if (Encoding.UTF8.GetByteCount(socketPath) <= MaxUnixSocketPathBytes)
        {
            return new UnixInstancePaths(lockPath, socketPath, PrivateSocketDirectory: false);
        }

        if (userId is not { } uid)
        {
            return new UnixInstancePaths(lockPath, Path.Combine(tempDirectory, $"{BaseName}-instance{suffix}.sock"), PrivateSocketDirectory: false);
        }

        string folder = Path.Combine(tempDirectory, $"{BaseName}-{uid.ToString(System.Globalization.CultureInfo.InvariantCulture)}");
        return new UnixInstancePaths(lockPath, Path.Combine(folder, $"instance{suffix}.sock"), PrivateSocketDirectory: true);
    }
}

/// <summary>Where the lock file and socket live on macOS and Linux (<see cref="InstanceTransports.UnixPaths"/>, <see cref="InstanceTransports.LinuxPaths"/>).</summary>
/// <param name="PrivateSocketDirectory">The socket's folder is the private <c>0700</c> folder of the user in the temp folder.</param>
internal readonly record struct UnixInstancePaths(string LockPath, string SocketPath, bool PrivateSocketDirectory);
