using System.Runtime.InteropServices;

using LayerPeek.App.Platform.Linux;
using LayerPeek.App.Tests.Tray;

namespace LayerPeek.App.Tests.Platform.Linux;

/// <summary>
/// Linux (T-257): the first termination signal quits like the Quit item (the default termination is cancelled); a second
/// one while quitting ends the process at once.
/// </summary>
public sealed class TerminationSignalsTests
{
    [Theory]
    [InlineData(PosixSignal.SIGTERM)]
    [InlineData(PosixSignal.SIGINT)]
    [InlineData(PosixSignal.SIGHUP)]
    public void TheFirstSignalQuitsAndCancelsTheDefaultTermination(PosixSignal signal)
    {
        int quits = 0;
        ListLogger<TerminationSignals> log = new();
        using TerminationSignals signals = new(() => quits++, log);

        Assert.True(signals.Handle(signal));
        Assert.Equal(1, quits);
        Assert.Contains(log.Entries, entry => entry.Message.Contains($"Received {signal}; quitting", StringComparison.Ordinal));
    }

    [Fact]
    public void ASecondSignalLetsTheProcessEndAtOnce()
    {
        int quits = 0;
        ListLogger<TerminationSignals> log = new();
        using TerminationSignals signals = new(() => quits++, log);

        Assert.True(signals.Handle(PosixSignal.SIGTERM));
        Assert.False(signals.Handle(PosixSignal.SIGINT));
        Assert.False(signals.Handle(PosixSignal.SIGTERM));

        Assert.Equal(1, quits);
        Assert.Equal(2, log.Entries.Count(entry => entry.Level == Microsoft.Extensions.Logging.LogLevel.Warning));
    }

    [Fact]
    public void RegisteringAndDisposingLeavesTheDefaultsBehind()
    {
        Assert.SkipUnless(OperatingSystem.IsLinux() || OperatingSystem.IsMacOS(), "POSIX signals.");
        TerminationSignals signals = TerminationSignals.Register(static () => { }, new ListLogger<TerminationSignals>());

        signals.Dispose();
        signals.Dispose();
    }
}
