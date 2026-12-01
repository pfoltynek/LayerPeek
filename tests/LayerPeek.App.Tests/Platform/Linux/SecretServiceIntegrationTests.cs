using System.Runtime.Versioning;

using Microsoft.Extensions.Logging.Abstractions;

using LayerPeek.App.Platform.Linux;
using LayerPeek.App.Tests.Tray;

namespace LayerPeek.App.Tests.Platform.Linux;

/// <summary>
/// The real Secret Service of the session (T-257), only with <see cref="SwitchVariable"/> = <c>1</c> (CI and the build
/// container have no session bus): by default every item goes into the <c>session</c> collection of GNOME Keyring, which
/// lives in memory and is gone at logout, never into the user's login keyring. Items use a prefix of their own run and
/// are deleted again. A manual check of another implementation sets <see cref="DestinationVariable"/> (e.g.
/// <c>org.kde.secretservicecompat</c>, KWallet's ksecretd next to GNOME Keyring) and <see cref="AliasVariable"/> (e.g.
/// <c>default</c>; only with the consent of the keyring's owner: the items are written there for a moment).
/// </summary>
[SupportedOSPlatform("linux")]
public sealed class SecretServiceIntegrationTests : IDisposable
{
    public const string SwitchVariable = "LAYERPEEK_SECRET_SERVICE_TESTS";

    public const string DestinationVariable = "LAYERPEEK_SECRET_SERVICE_TEST_DESTINATION";

    public const string AliasVariable = "LAYERPEEK_SECRET_SERVICE_TEST_ALIAS";

    private readonly string _prefix = "LayerPeek.Tests." + Guid.NewGuid().ToString("N")[..8];
    private readonly ListLogger<SecretServiceClient> _log = new();
    private readonly SecretServiceClient? _client;
    private readonly LinuxSecretStore? _store;

    public SecretServiceIntegrationTests()
    {
        Assert.SkipUnless(OperatingSystem.IsLinux() && Environment.GetEnvironmentVariable(SwitchVariable) == "1", $"Set {SwitchVariable}=1 to test the real Secret Service (session collection only).");
        _client = new(Environment.GetEnvironmentVariable(AliasVariable) is { Length: > 0 } alias ? alias : "session", _log)
        {
            Destination = Environment.GetEnvironmentVariable(DestinationVariable) is { Length: > 0 } destination ? destination : SecretServiceClient.ServiceName,
        };
        _store = new LinuxSecretStore(_client, NullLogger<LinuxSecretStore>.Instance, _prefix);
    }

    private LinuxSecretStore Store => _store!;

    private static CancellationToken Ct => TestContext.Current.CancellationToken;

    public void Dispose() => _store?.Dispose();

    [Fact]
    public async Task SecretsAreStoredReadReplacedAndDeleted()
    {
        Assert.False(await Store.MemoryOnlyAsync());

        Assert.Null(await Store.GetAsync("printer/a", Ct));
        await Store.SetAsync("printer/a", "pässwörd 🔑", Ct);
        Assert.Equal("pässwörd 🔑", await Store.GetAsync("PRINTER/A", Ct));

        await Store.SetAsync("printer/A", "second", Ct);
        Assert.Equal("second", await Store.GetAsync("printer/a", Ct));

        Assert.True(await Store.DeleteAsync("printer/a", Ct));
        Assert.False(await Store.DeleteAsync("printer/a", Ct));
        Assert.Null(await Store.GetAsync("printer/a", Ct));

        // The encrypted session (dh-ietf1024-sha256-aes128-cbc-pkcs7), never the plain one.
        Assert.DoesNotContain(_log.Entries, entry => entry.Message.Contains("unencrypted", StringComparison.Ordinal));
    }

    [Fact]
    public async Task TheLongestSecretRoundTrips()
    {
        string longest = new('x', LinuxSecretStore.MaxSecretBytes);
        await Store.SetAsync("printer/long", longest, Ct);
        try
        {
            Assert.Equal(longest, await Store.GetAsync("printer/long", Ct));
        }
        finally
        {
            await Store.DeleteAsync("printer/long", Ct);
        }
    }
}
