using Microsoft.Extensions.Logging;

namespace LayerPeek.App.Platform.Linux;

/// <summary>
/// Waits for a host of tray icons at the start (T-260, user decision 2026-11-28: without one the app explains why it has no
/// icon and quits). The app may start before the panel registers its host: an XDG autostart entry (T-259) starts together
/// with Plasma's or GNOME's shell, and a panel restart leaves no host for a moment. So a missing host is asked again every
/// <see cref="PollInterval"/> for up to <see cref="MaxWait"/>: the shells register within a few seconds of the login, and 30 s
/// leave room for a slow login (a cold disk, many autostart entries) while a user who started the app by hand on a desktop
/// without a host learns why after half a minute. Without a session bus it does not wait.
/// </summary>
internal sealed partial class TrayHostWait(ITrayHostProbe probe, TimeProvider time, ILogger<TrayHostWait> log)
{
    /// <summary>The longest wait for a host.</summary>
    public static readonly TimeSpan MaxWait = TimeSpan.FromSeconds(30);

    /// <summary>The time between two questions.</summary>
    public static readonly TimeSpan PollInterval = TimeSpan.FromSeconds(1);

    /// <summary><see langword="true"/> once a host is there; <see langword="false"/> when none came within <see cref="MaxWait"/>.</summary>
    public async Task<bool> WaitAsync(CancellationToken cancellationToken)
    {
        long start = time.GetTimestamp();
        bool waited = false;
        while (true)
        {
            TrayHostState state = await probe.ProbeAsync(cancellationToken).ConfigureAwait(true);
            TimeSpan elapsed = time.GetElapsedTime(start);
            if (state == TrayHostState.Available)
            {
                if (waited)
                {
                    LogHostCame(log, elapsed.TotalSeconds);
                }

                return true;
            }

            if (state == TrayHostState.NoSessionBus || elapsed >= MaxWait)
            {
                LogNoHost(log, state, elapsed.TotalSeconds);
                return false;
            }

            if (!waited)
            {
                LogWaiting(log, MaxWait.TotalSeconds);
                waited = true;
            }

            await Task.Delay(PollInterval, time, cancellationToken).ConfigureAwait(true);
        }
    }

    [LoggerMessage(Level = LogLevel.Information, Message = "No tray icon host (StatusNotifierItem) yet; waiting up to {Seconds} s for the panel.")]
    private static partial void LogWaiting(ILogger logger, double seconds);

    [LoggerMessage(Level = LogLevel.Information, Message = "A tray icon host appeared after {Seconds:0.#} s.")]
    private static partial void LogHostCame(ILogger logger, double seconds);

    [LoggerMessage(Level = LogLevel.Warning, Message = "No tray icon host (StatusNotifierItem): {State} after {Seconds:0.#} s; the app explains it and quits.")]
    private static partial void LogNoHost(ILogger logger, TrayHostState state, double seconds);
}
