using Avalonia;

using Microsoft.Extensions.Logging;

namespace LayerPeek.App.Platform.Linux;

/// <summary>The windowing backend of Avalonia on Linux (T-260).</summary>
internal enum LinuxWindowingBackend
{
    /// <summary>The native Wayland backend (<c>Avalonia.Wayland</c>), the default (user decision 2026-11-28).</summary>
    Wayland,

    /// <summary>X11 (<c>Avalonia.X11</c>): XWayland in a Wayland session, the X server otherwise.</summary>
    X11,
}

/// <summary>Why <see cref="LinuxWindowingChoice.Backend"/> was chosen; written to the log.</summary>
internal enum LinuxWindowingReason
{
    /// <summary>Nothing asked for X11: Wayland.</summary>
    Default,

    /// <summary>The switch <see cref="LinuxWindowing.X11Argument"/> on the command line.</summary>
    CommandLine,

    /// <summary>The environment variable <see cref="LinuxWindowing.X11Variable"/> = <c>1</c>.</summary>
    EnvironmentVariable,

    /// <summary>"Use X11" on the General tab of the settings (<see cref="Core.Settings.AppSettings.UseX11"/>).</summary>
    Setting,

    /// <summary>The session is not a Wayland session (<c>WAYLAND_DISPLAY</c> is not set).</summary>
    NoWaylandSession,
}

/// <summary>The backend of this start and the reason.</summary>
internal readonly record struct LinuxWindowingChoice(LinuxWindowingBackend Backend, LinuxWindowingReason Reason);

/// <summary>
/// The choice between the native Wayland backend (the default) and X11 / XWayland on Linux (T-260, user decision
/// 2026-11-28). In this order: the switch <see cref="X11Argument"/>, the variable <see cref="X11Variable"/> (both an
/// emergency way when the app does not start on Wayland; they win over the setting), no Wayland session, the setting
/// "Use X11" (read before the UI starts, so a change applies after a restart), else Wayland. A Wayland backend that fails to
/// start falls back to X11 (logged).
/// </summary>
internal static partial class LinuxWindowing
{
    /// <summary>Command line switch: X11 for this start, whatever the setting says.</summary>
    public const string X11Argument = "--x11";

    /// <summary>Environment variable: <c>1</c> = X11, like <see cref="X11Argument"/> (e.g. in a desktop file or a shell profile).</summary>
    public const string X11Variable = "LAYERPEEK_X11";

    /// <summary>The variable of a Wayland session (the socket name of the compositor).</summary>
    internal const string WaylandDisplayVariable = "WAYLAND_DISPLAY";

    /// <summary>The backend of this start.</summary>
    /// <param name="args">The command line of the app.</param>
    /// <param name="environment">The environment of the process (<see cref="Environment.GetEnvironmentVariable(string)"/>).</param>
    /// <param name="useX11Setting">The saved setting; read only when neither the switch nor the variable decide.</param>
    public static LinuxWindowingChoice Select(IReadOnlyList<string> args, Func<string, string?> environment, Func<bool> useX11Setting)
    {
        ArgumentNullException.ThrowIfNull(args);
        ArgumentNullException.ThrowIfNull(environment);
        ArgumentNullException.ThrowIfNull(useX11Setting);
        if (args.Contains(X11Argument, StringComparer.Ordinal))
        {
            return new(LinuxWindowingBackend.X11, LinuxWindowingReason.CommandLine);
        }

        if (environment(X11Variable) == "1")
        {
            return new(LinuxWindowingBackend.X11, LinuxWindowingReason.EnvironmentVariable);
        }

        if (string.IsNullOrEmpty(environment(WaylandDisplayVariable)))
        {
            return new(LinuxWindowingBackend.X11, LinuxWindowingReason.NoWaylandSession);
        }

        return useX11Setting()
            ? new(LinuxWindowingBackend.X11, LinuxWindowingReason.Setting)
            : new(LinuxWindowingBackend.Wayland, LinuxWindowingReason.Default);
    }

    /// <summary>
    /// The windowing subsystem of <paramref name="choice"/> on a builder after <c>UsePlatformDetect</c> (which sets X11 on
    /// Linux). Wayland: Avalonia.Wayland, and X11 when it fails to start (no compositor, missing protocols); the backend in
    /// use is logged once the UI starts. X11: the builder is left as it is.
    /// </summary>
    public static AppBuilder UseLinuxWindowing(this AppBuilder builder, LinuxWindowingChoice choice, ILogger log)
    {
        ArgumentNullException.ThrowIfNull(builder);
        ArgumentNullException.ThrowIfNull(log);
        if (choice.Backend == LinuxWindowingBackend.X11)
        {
            return builder.AfterSetup(_ => LogBackend(log, LinuxWindowingBackend.X11, choice.Reason));
        }

        Action x11 = builder.WindowingSubsystemInitializer
            ?? throw new InvalidOperationException("UsePlatformDetect must set the X11 backend before UseLinuxWindowing.");
        builder.UseWayland();
        Action wayland = builder.WindowingSubsystemInitializer!;
        return builder.UseWindowingSubsystem(
            () =>
            {
                try
                {
                    wayland();
                    // T-260: no window positions, "always on top" or activation on Wayland.
                    WindowingCapabilities.SetCurrent(WindowingCapabilities.Wayland);
                    LogBackend(log, LinuxWindowingBackend.Wayland, choice.Reason);
                }
                catch (Exception ex)
                {
                    // Like Avalonia's UseWaylandWithFallback: the X11 backend starts on the same thread after the failure.
                    LogWaylandFailed(log, ex);
                    x11();
                    LogBackend(log, LinuxWindowingBackend.X11, choice.Reason);
                }
            },
            nameof(LinuxWindowingBackend.Wayland));
    }

    [LoggerMessage(Level = LogLevel.Information, Message = "Windowing backend: {Backend} (chosen by: {Reason}).")]
    private static partial void LogBackend(ILogger logger, LinuxWindowingBackend backend, LinuxWindowingReason reason);

    [LoggerMessage(Level = LogLevel.Warning, Message = "The Wayland backend failed to start; the windows use X11 (XWayland) in this start.")]
    private static partial void LogWaylandFailed(ILogger logger, Exception exception);
}
