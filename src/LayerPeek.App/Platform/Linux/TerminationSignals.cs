using System.Runtime.InteropServices;

using Microsoft.Extensions.Logging;

namespace LayerPeek.App.Platform.Linux;

/// <summary>
/// Linux (T-261): <c>SIGTERM</c> (logout, shutdown, <c>kill</c>, systemd), <c>SIGINT</c> (Ctrl+C in a terminal) and
/// <c>SIGHUP</c> (the terminal closed) quit the app like the Quit item of the menu instead of ending the process at once:
/// monitoring and camera recordings stop, the window states are saved, the single-instance socket is removed and the log
/// is written. The first signal is handled (the default termination is cancelled) and the quit runs on the UI thread; a
/// second signal while quitting ends the process at once (the default action), so a stuck quit can always be ended.
/// </summary>
internal sealed partial class TerminationSignals : IDisposable
{
    private static readonly PosixSignal[] Handled = [PosixSignal.SIGTERM, PosixSignal.SIGINT, PosixSignal.SIGHUP];

    private readonly Action _quit;
    private readonly ILogger _log;
    private readonly List<PosixSignalRegistration> _registrations = [];
    private int _received;

    /// <param name="quit">Starts the quit; called once, from the thread of the signal (it must only post to the UI thread).</param>
    internal TerminationSignals(Action quit, ILogger log)
    {
        ArgumentNullException.ThrowIfNull(quit);
        ArgumentNullException.ThrowIfNull(log);
        _quit = quit;
        _log = log;
    }

    /// <summary>Handles the signals from now on until disposed.</summary>
    public static TerminationSignals Register(Action quit, ILogger log)
    {
        TerminationSignals signals = new(quit, log);
        try
        {
            foreach (PosixSignal signal in Handled)
            {
                signals._registrations.Add(PosixSignalRegistration.Create(signal, signals.OnSignal));
            }
        }
        catch
        {
            signals.Dispose();
            throw;
        }

        return signals;
    }

    /// <summary>
    /// What one signal does: <see langword="true"/> (cancel the default termination) for the first one, which starts the
    /// quit; <see langword="false"/> for every later one, so the OS ends the process.
    /// </summary>
    internal bool Handle(PosixSignal signal)
    {
        if (Interlocked.Exchange(ref _received, 1) != 0)
        {
            LogSecondSignal(_log, signal);
            return false;
        }

        LogQuitting(_log, signal);
        _quit();
        return true;
    }

    public void Dispose()
    {
        foreach (PosixSignalRegistration registration in _registrations)
        {
            registration.Dispose();
        }

        _registrations.Clear();
    }

    private void OnSignal(PosixSignalContext context) => context.Cancel = Handle(context.Signal);

    [LoggerMessage(Level = LogLevel.Information, Message = "Received {Signal}; quitting like the Quit item of the menu.")]
    private static partial void LogQuitting(ILogger logger, PosixSignal signal);

    [LoggerMessage(Level = LogLevel.Warning, Message = "Received {Signal} again while quitting; the process ends at once.")]
    private static partial void LogSecondSignal(ILogger logger, PosixSignal signal);
}
