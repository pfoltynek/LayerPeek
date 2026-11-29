using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Time.Testing;

using LayerPeek.App.Platform.Linux;

namespace LayerPeek.App.Tests.Platform.Linux;

/// <summary>
/// The wait for a host of tray icons at the start (T-256, user decision 2026-11-28): a host that is there or comes within
/// 30 s keeps the app running; none, or no session bus at all, makes the app explain it and quit.
/// </summary>
public sealed class TrayHostWaitTests
{
    private readonly FakeTimeProvider _time = new();

    private static CancellationToken Ct => TestContext.Current.CancellationToken;

    [Fact]
    public async Task AHostThatIsThereNeedsNoWait()
    {
        ScriptedProbe probe = new(TrayHostState.Available);

        Assert.True(await CreateWait(probe).WaitAsync(Ct));
        Assert.Equal(1, probe.Calls);
    }

    [Fact]
    public async Task AHostThatComesLaterIsWaitedFor()
    {
        ScriptedProbe probe = new(TrayHostState.Missing, TrayHostState.Missing, TrayHostState.Missing, TrayHostState.Available);

        Assert.True(await RunAsync(CreateWait(probe)));
        Assert.Equal(4, probe.Calls);
    }

    [Fact]
    public async Task NoHostWithin30SecondsGivesUp()
    {
        ScriptedProbe probe = new(TrayHostState.Missing);

        Assert.False(await RunAsync(CreateWait(probe)));
        // Asked at 0, 1, …, 30 s.
        Assert.Equal((int)(TrayHostWait.MaxWait / TrayHostWait.PollInterval) + 1, probe.Calls);
        Assert.Equal(TimeSpan.FromSeconds(30), TrayHostWait.MaxWait);
    }

    [Fact]
    public async Task NoSessionBusGivesUpAtOnce()
    {
        ScriptedProbe probe = new(TrayHostState.NoSessionBus);

        Assert.False(await CreateWait(probe).WaitAsync(Ct));
        Assert.Equal(1, probe.Calls);
    }

    private TrayHostWait CreateWait(ITrayHostProbe probe) => new(probe, _time, NullLogger<TrayHostWait>.Instance);

    /// <summary>Runs the wait while the fake clock moves on a poll interval at a time.</summary>
    private async Task<bool> RunAsync(TrayHostWait wait)
    {
        Task<bool> result = wait.WaitAsync(Ct);
        for (int i = 0; i < 100 && !result.IsCompleted; i++)
        {
            await Task.Yield();
            _time.Advance(TrayHostWait.PollInterval);
        }

        return await result.WaitAsync(TimeSpan.FromSeconds(10), Ct);
    }

    /// <summary>Answers in the given order; the last answer repeats.</summary>
    private sealed class ScriptedProbe(params TrayHostState[] answers) : ITrayHostProbe
    {
        public int Calls { get; private set; }

        public Task<TrayHostState> ProbeAsync(CancellationToken cancellationToken)
        {
            TrayHostState answer = answers[Math.Min(Calls, answers.Length - 1)];
            Calls++;
            return Task.FromResult(answer);
        }

        public void Dispose()
        {
        }
    }
}
