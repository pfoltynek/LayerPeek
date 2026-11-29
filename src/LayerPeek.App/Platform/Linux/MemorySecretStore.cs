using System.Collections.Concurrent;

using LayerPeek.Core.Secrets;

namespace LayerPeek.App.Platform.Linux;

/// <summary>
/// Linux without a Secret Service (T-258, user decision 2026-11-28): the secrets live in the memory of this process only,
/// until the app quits; nothing is ever written to disk. Keys are case-insensitive like in every store.
/// </summary>
internal sealed class MemorySecretStore : ISecretStore
{
    private readonly ConcurrentDictionary<string, string> _secrets = new(StringComparer.OrdinalIgnoreCase);

    public Task<string?> GetAsync(string key, CancellationToken cancellationToken)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(key);
        return cancellationToken.IsCancellationRequested
            ? Task.FromCanceled<string?>(cancellationToken)
            : Task.FromResult(_secrets.TryGetValue(key, out string? secret) ? secret : null);
    }

    public Task SetAsync(string key, string secret, CancellationToken cancellationToken)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(key);
        ArgumentNullException.ThrowIfNull(secret);
        if (cancellationToken.IsCancellationRequested)
        {
            return Task.FromCanceled(cancellationToken);
        }

        _secrets[key] = secret;
        return Task.CompletedTask;
    }

    public Task<bool> DeleteAsync(string key, CancellationToken cancellationToken)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(key);
        return cancellationToken.IsCancellationRequested
            ? Task.FromCanceled<bool>(cancellationToken)
            : Task.FromResult(_secrets.TryRemove(key, out _));
    }
}
