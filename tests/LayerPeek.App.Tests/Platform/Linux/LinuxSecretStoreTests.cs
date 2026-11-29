using System.Text;

using LayerPeek.App.Platform.Linux;
using LayerPeek.App.Settings;
using LayerPeek.App.Tests.Tray;
using LayerPeek.Core.Secrets;

namespace LayerPeek.App.Tests.Platform.Linux;

/// <summary>
/// The Linux secret store (T-258) over a fake Secret Service: the contract of the other stores (case-insensitive keys,
/// strict UTF-8, the size limit, errors without the secret), the items' label and attributes, and the memory-only mode of
/// a session without a Secret Service (user decision 2026-11-28: never on disk, explained in the settings window).
/// </summary>
public sealed class LinuxSecretStoreTests
{
    private static CancellationToken Ct => TestContext.Current.CancellationToken;

    [Fact]
    public async Task SecretsGoToTheServiceWithTheLabelAndAttributesOfTheKey()
    {
        FakeSecretService service = new();
        using LinuxSecretStore store = Create(service);

        await store.SetAsync("printer/Abc", "pässwörd", Ct);

        FakeSecretService.Item item = Assert.Single(service.Items);
        Assert.Equal("LayerPeek/printer/Abc", item.Label);
        Assert.Equal(new Dictionary<string, string> { ["xdg:schema"] = "org.freedesktop.Secret.Generic", ["service"] = "LayerPeek", ["account"] = "PRINTER/ABC" }, item.Attributes);
        Assert.Equal("pässwörd", Encoding.UTF8.GetString(item.Secret));
        Assert.False(store.IsMemoryOnly);
    }

    [Fact]
    public async Task KeysAreCaseInsensitiveAndASecondSetReplaces()
    {
        FakeSecretService service = new();
        using LinuxSecretStore store = Create(service);

        await store.SetAsync("printer/abc", "one", Ct);
        await store.SetAsync("PRINTER/ABC", "two", Ct);

        Assert.Single(service.Items);
        Assert.Equal("two", await store.GetAsync("Printer/Abc", Ct));
        Assert.True(await store.DeleteAsync("printer/ABC", Ct));
        Assert.False(await store.DeleteAsync("printer/abc", Ct));
        Assert.Null(await store.GetAsync("printer/abc", Ct));
    }

    [Fact]
    public async Task TooLongOrInvalidSecretsAreRefusedAtOnceWithoutTheSecret()
    {
        FakeSecretService service = new();
        using LinuxSecretStore store = Create(service);

        ArgumentException tooLong = Assert.Throws<ArgumentException>(() => { _ = store.SetAsync("printer/a", new string('é', LinuxSecretStore.MaxSecretBytes / 2 + 1), Ct); });
        ArgumentException invalid = Assert.Throws<ArgumentException>(() => { _ = store.SetAsync("printer/a", "ab\ud800", Ct); });
        await store.SetAsync("printer/a", new string('x', LinuxSecretStore.MaxSecretBytes), Ct);

        Assert.DoesNotContain("é", tooLong.Message, StringComparison.Ordinal);
        Assert.Null(invalid.InnerException);
        Assert.Single(service.Items);
        Assert.Throws<ArgumentException>(() => { _ = store.GetAsync(" ", Ct); });
    }

    [Fact]
    public async Task AStoredSecretThatIsNotUtf8IsAnErrorWithoutItsBytes()
    {
        FakeSecretService service = new();
        using LinuxSecretStore store = Create(service);
        await store.SetAsync("printer/a", "x", Ct);
        service.Items[0] = service.Items[0] with { Secret = [0xC3, 0x28] };

        SecretStoreException failure = await Assert.ThrowsAsync<SecretStoreException>(() => store.GetAsync("printer/a", Ct));

        Assert.Null(failure.InnerException);
    }

    [Fact]
    public async Task AFailingServiceOrADismissedPromptIsAnErrorAndNeverSwitchesToMemory()
    {
        FakeSecretService service = new() { Failure = new SecretStoreException("The keyring prompt was dismissed.") };
        using LinuxSecretStore store = Create(service);

        await Assert.ThrowsAsync<SecretStoreException>(() => store.GetAsync("printer/a", Ct));
        await Assert.ThrowsAsync<SecretStoreException>(() => store.SetAsync("printer/a", "secret value", Ct));

        Assert.False(store.IsMemoryOnly);
        service.Failure = null;
        await store.SetAsync("printer/a", "secret value", Ct);
        Assert.Single(service.Items);
    }

    [Fact]
    public async Task WithoutASecretServiceSecretsLiveInMemoryOnly()
    {
        FakeSecretService service = new() { Available = false };
        ListLogger<LinuxSecretStore> log = new();
        using LinuxSecretStore store = new(service, log);

        await store.SetAsync("printer/a", "secret value", Ct);

        Assert.True(await store.MemoryOnlyAsync());
        Assert.True(store.IsMemoryOnly);
        Assert.Equal("secret value", await store.GetAsync("PRINTER/A", Ct));
        Assert.True(await store.DeleteAsync("printer/a", Ct));
        Assert.Null(await store.GetAsync("printer/a", Ct));
        // The service is never asked for a secret, and no secret is logged.
        Assert.Equal(0, service.SecretCalls);
        Assert.Contains(log.Entries, entry => entry.Message.Contains("in memory only", StringComparison.Ordinal));
        Assert.DoesNotContain(log.Entries, entry => entry.Message.Contains("secret value", StringComparison.Ordinal));
    }

    [Fact]
    public async Task AMemoryOnlyStoreForgetsEverythingWithTheProcess()
    {
        // A new store (the next start) has nothing: there is no file to read from.
        using (LinuxSecretStore first = Create(new FakeSecretService { Available = false }))
        {
            await first.SetAsync("printer/a", "secret value", Ct);
        }

        using LinuxSecretStore next = Create(new FakeSecretService { Available = false });
        Assert.Null(await next.GetAsync("printer/a", Ct));
    }

    [Fact]
    public async Task ThePolicyTellsTheSettingsWindowAboutMemoryOnly()
    {
        Assert.SkipUnless(OperatingSystem.IsLinux(), "The Linux store has a policy on Linux only.");
        using LinuxSecretStore memory = Create(new FakeSecretService { Available = false });
        using LinuxSecretStore keyring = Create(new FakeSecretService());
        await memory.MemoryOnlyAsync();
        await keyring.MemoryOnlyAsync();

        PasswordPolicy memoryPolicy = PasswordPolicy.For(memory);
        PasswordPolicy keyringPolicy = PasswordPolicy.For(keyring);

        Assert.True(memoryPolicy.IsSupported);
        Assert.True(memoryPolicy.IsMemoryOnly);
        Assert.Equal(LinuxSecretStore.MaxSecretBytes, memoryPolicy.MaxBytes);
        Assert.False(keyringPolicy.IsMemoryOnly);
    }

    [Fact]
    public async Task CancellationIsReportedAsCancellation()
    {
        using LinuxSecretStore store = Create(new FakeSecretService());
        using CancellationTokenSource cancelled = new();
        await cancelled.CancelAsync();

        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => store.GetAsync("printer/a", cancelled.Token));
        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => store.SetAsync("printer/a", "x", cancelled.Token));
        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => store.DeleteAsync("printer/a", cancelled.Token));
    }

    private static LinuxSecretStore Create(FakeSecretService service) => new(service, new ListLogger<LinuxSecretStore>());

    /// <summary>A Secret Service in memory: items by their attributes, like the real one.</summary>
    private sealed class FakeSecretService : ISecretService
    {
        public sealed record Item(string Label, Dictionary<string, string> Attributes, byte[] Secret);

        public List<Item> Items { get; } = [];

        public bool Available { get; init; } = true;

        public Exception? Failure { get; set; }

        public int SecretCalls { get; private set; }

        public Task<bool> IsAvailableAsync(CancellationToken cancellationToken) => Task.FromResult(Available);

        public Task<byte[]?> GetAsync(IReadOnlyDictionary<string, string> attributes, CancellationToken cancellationToken)
        {
            Call();
            return Task.FromResult(Find(attributes) is { } item ? (byte[]?)item.Secret.Clone() : null);
        }

        public Task SetAsync(string label, IReadOnlyDictionary<string, string> attributes, byte[] secret, CancellationToken cancellationToken)
        {
            Call();
            if (Find(attributes) is { } existing)
            {
                Items.Remove(existing);
            }

            Items.Add(new Item(label, new Dictionary<string, string>(attributes), (byte[])secret.Clone()));
            return Task.CompletedTask;
        }

        public Task<bool> DeleteAsync(IReadOnlyDictionary<string, string> attributes, CancellationToken cancellationToken)
        {
            Call();
            return Task.FromResult(Find(attributes) is { } item && Items.Remove(item));
        }

        public void Dispose()
        {
        }

        private void Call()
        {
            SecretCalls++;
            if (Failure is { } failure)
            {
                throw failure;
            }
        }

        private Item? Find(IReadOnlyDictionary<string, string> attributes) =>
            Items.FirstOrDefault(item => attributes.All(pair => item.Attributes.TryGetValue(pair.Key, out string? value) && value == pair.Value));
    }
}
