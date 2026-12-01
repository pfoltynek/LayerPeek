using System.Security.Cryptography;
using System.Text;

using Microsoft.Extensions.Logging;

using LayerPeek.Core.Secrets;

namespace LayerPeek.App.Platform.Linux;

/// <summary>
/// <see cref="ISecretStore"/> on Linux (T-257): the Secret Service of the session (GNOME Keyring, KWallet, KeePassXC) over
/// D-Bus (<see cref="SecretServiceClient"/>), the same contract as the Windows Credential Manager (T-002) and the macOS
/// Keychain (T-021): strict UTF-8, at most <see cref="MaxSecretBytes"/>, case-insensitive keys (stored in invariant upper
/// case like the Keychain accounts), argument errors at once, service failures as <see cref="SecretStoreException"/>
/// without the secret, a missing item is <see langword="null"/> / <see langword="false"/>.
/// <para>
/// Items: label <c>LayerPeek/&lt;key&gt;</c> (like the target name on Windows, user decision 2026-11-29), attributes
/// <c>xdg:schema</c> = <c>org.freedesktop.Secret.Generic</c>, <c>service</c> = the prefix and <c>account</c> = the
/// normalized key, in the login keyring (alias <c>default</c>).
/// </para>
/// <para>
/// Without a Secret Service in the session (no session bus, nothing owns or can start <c>org.freedesktop.secrets</c>) the
/// store keeps the secrets in memory only, until the app quits (user decision 2026-11-28; never on disk), and
/// <see cref="IsMemoryOnly"/> tells the settings window. It is decided once, right when the store is created. A service
/// that exists but fails or whose unlock prompt the user dismisses is an error of that call, never a switch to memory.
/// Every call runs on the thread pool: an unlock prompt waits for the user.
/// </para>
/// </summary>
/// <remarks>Pure managed code over D-Bus (no OS calls), so its tests run on every OS.</remarks>
internal sealed partial class LinuxSecretStore : ISecretStore, IDisposable
{
    public const string DefaultServicePrefix = "LayerPeek";

    /// <summary>Maximum secret size in UTF-8 bytes: the limit of the Windows Credential Manager, like the Keychain store.</summary>
    public const int MaxSecretBytes = 5 * 512;

    /// <summary>The schema of generic secrets (the one of <c>secret-tool</c>), so that keyring managers show the items plainly.</summary>
    internal const string Schema = "org.freedesktop.Secret.Generic";

    // Strict: an invalid UTF-16 secret (lone surrogate) must be rejected, not silently altered to U+FFFD.
    private static readonly UTF8Encoding StrictUtf8 = new(encoderShouldEmitUTF8Identifier: false, throwOnInvalidBytes: true);

    private readonly ISecretService _service;
    private readonly MemorySecretStore _memory = new();
    private readonly ILogger _log;
    private readonly Task<bool> _memoryOnly;

    public LinuxSecretStore(ISecretService service, ILogger<LinuxSecretStore> log, string servicePrefix = DefaultServicePrefix)
    {
        ArgumentNullException.ThrowIfNull(service);
        ArgumentNullException.ThrowIfNull(log);
        ArgumentException.ThrowIfNullOrWhiteSpace(servicePrefix);
        _service = service;
        _log = log;
        Prefix = servicePrefix;
        _memoryOnly = Task.Run(DecideAsync);
    }

    /// <summary>The <c>service</c> attribute of every item of this store.</summary>
    internal string Prefix { get; }

    /// <summary>
    /// Passwords are kept in memory only because the session has no Secret Service; <see langword="false"/> also while
    /// that is not known yet (a fraction of a second after the start).
    /// </summary>
    public bool IsMemoryOnly => _memoryOnly.IsCompletedSuccessfully && _memoryOnly.Result;

    /// <summary>Whether the session has no Secret Service, once that is known.</summary>
    internal Task<bool> MemoryOnlyAsync() => _memoryOnly;

    public Task<string?> GetAsync(string key, CancellationToken cancellationToken)
    {
        string account = ToAccount(key);
        if (cancellationToken.IsCancellationRequested)
        {
            return Task.FromCanceled<string?>(cancellationToken);
        }

        return Task.Run(
            async () =>
            {
                if (await _memoryOnly.ConfigureAwait(false))
                {
                    return await _memory.GetAsync(account, cancellationToken).ConfigureAwait(false);
                }

                byte[]? stored = await _service.GetAsync(Attributes(account), cancellationToken).ConfigureAwait(false);
                return stored is null ? null : Decode(stored);
            },
            cancellationToken);
    }

    public Task SetAsync(string key, string secret, CancellationToken cancellationToken)
    {
        string account = ToAccount(key);
        ArgumentNullException.ThrowIfNull(secret);
        byte[] bytes = Encode(secret);
        if (cancellationToken.IsCancellationRequested)
        {
            CryptographicOperations.ZeroMemory(bytes);
            return Task.FromCanceled(cancellationToken);
        }

        string label = $"{Prefix}/{key}";
        return Task.Run(
            async () =>
            {
                try
                {
                    if (await _memoryOnly.ConfigureAwait(false))
                    {
                        await _memory.SetAsync(account, secret, cancellationToken).ConfigureAwait(false);
                        return;
                    }

                    await _service.SetAsync(label, Attributes(account), bytes, cancellationToken).ConfigureAwait(false);
                }
                finally
                {
                    CryptographicOperations.ZeroMemory(bytes);
                }
            },
            cancellationToken);
    }

    public Task<bool> DeleteAsync(string key, CancellationToken cancellationToken)
    {
        string account = ToAccount(key);
        if (cancellationToken.IsCancellationRequested)
        {
            return Task.FromCanceled<bool>(cancellationToken);
        }

        return Task.Run(
            async () => await _memoryOnly.ConfigureAwait(false)
                ? await _memory.DeleteAsync(account, cancellationToken).ConfigureAwait(false)
                : await _service.DeleteAsync(Attributes(account), cancellationToken).ConfigureAwait(false),
            cancellationToken);
    }

    public void Dispose() => _service.Dispose();

    /// <summary>The <c>account</c> attribute of <paramref name="key"/>: invariant upper case, the equivalence of <see cref="StringComparer.OrdinalIgnoreCase"/>.</summary>
    internal static string ToAccount(string key)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(key);
        return key.ToUpperInvariant();
    }

    /// <summary>The attributes of the item of <paramref name="account"/>.</summary>
    internal Dictionary<string, string> Attributes(string account) => new(StringComparer.Ordinal)
    {
        ["xdg:schema"] = Schema,
        ["service"] = Prefix,
        ["account"] = account,
    };

    private async Task<bool> DecideAsync()
    {
        bool available = await _service.IsAvailableAsync(CancellationToken.None).ConfigureAwait(false);
        if (available)
        {
            LogSecretService(_log);
            return false;
        }

        LogMemoryOnly(_log);
        return true;
    }

    private static byte[] Encode(string secret)
    {
        byte[] bytes;
        try
        {
            bytes = StrictUtf8.GetBytes(secret);
        }
        catch (EncoderFallbackException)
        {
            // The exception message would contain the offending characters, so it is not chained.
            throw new ArgumentException("The secret is not a valid Unicode string.", nameof(secret));
        }

        if (bytes.Length > MaxSecretBytes)
        {
            CryptographicOperations.ZeroMemory(bytes);
            throw new ArgumentException($"The secret exceeds {MaxSecretBytes} bytes in UTF-8.", nameof(secret));
        }

        return bytes;
    }

    private static string Decode(byte[] stored)
    {
        try
        {
            return StrictUtf8.GetString(stored);
        }
        catch (DecoderFallbackException)
        {
            // Not chained: the exception would carry the bytes.
            throw new SecretStoreException("The stored secret is not valid UTF-8.");
        }
        finally
        {
            CryptographicOperations.ZeroMemory(stored);
        }
    }

    [LoggerMessage(Level = LogLevel.Information, Message = "Passwords are stored with the Secret Service of the session.")]
    private static partial void LogSecretService(ILogger logger);

    [LoggerMessage(Level = LogLevel.Warning, Message = "No Secret Service (keyring) in this session; passwords are kept in memory only until the app quits.")]
    private static partial void LogMemoryOnly(ILogger logger);
}
