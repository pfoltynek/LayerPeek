using System.Security.Cryptography;

using Microsoft.Extensions.Logging;

using LayerPeek.Core.Secrets;

using Tmds.DBus.Protocol;

namespace LayerPeek.App.Platform.Linux;

/// <summary>The Secret Service as <see cref="LinuxSecretStore"/> needs it; a seam for tests.</summary>
internal interface ISecretService : IDisposable
{
    /// <summary>
    /// Whether a Secret Service exists in this session: the name <c>org.freedesktop.secrets</c> is owned or can be started
    /// by the bus. <see langword="false"/> without a session bus. Never throws.
    /// </summary>
    Task<bool> IsAvailableAsync(CancellationToken cancellationToken);

    /// <returns>The secret of the first item with <paramref name="attributes"/>, or <see langword="null"/>.</returns>
    /// <exception cref="SecretStoreException">The service failed, or the user dismissed the unlock prompt.</exception>
    Task<byte[]?> GetAsync(IReadOnlyDictionary<string, string> attributes, CancellationToken cancellationToken);

    /// <summary>Creates or replaces the item with <paramref name="attributes"/> in the collection.</summary>
    /// <exception cref="SecretStoreException">The service failed, or the user dismissed a prompt.</exception>
    Task SetAsync(string label, IReadOnlyDictionary<string, string> attributes, byte[] secret, CancellationToken cancellationToken);

    /// <returns>Whether an item was deleted.</returns>
    /// <exception cref="SecretStoreException">The service failed, or the user dismissed a prompt.</exception>
    Task<bool> DeleteAsync(IReadOnlyDictionary<string, string> attributes, CancellationToken cancellationToken);
}

/// <summary>
/// The Secret Service API over the D-Bus session bus (T-257, https://specifications.freedesktop.org/secret-service-spec/latest/):
/// GNOME Keyring, KWallet (ksecretd, KDE Frameworks 5.97+ / 6) or KeePassXC. One connection and one session for the life
/// of the store; the session uses <see cref="SecretServiceCrypto"/> and falls back to <c>plain</c> only when the service
/// does not support it (logged, never the secret). Items live in the collection of the alias given (<c>default</c>: the
/// login keyring; tests use the in-memory <c>session</c> collection of GNOME Keyring). A locked item or collection is
/// unlocked with the service's prompt (a system dialog), which may wait for the user; a dismissed prompt is a
/// <see cref="SecretStoreException"/>. Calls are serialized; never call it on the UI thread.
/// </summary>
internal sealed partial class SecretServiceClient(string collectionAlias, ILogger<SecretServiceClient> log) : ISecretService
{
    internal const string ServiceName = "org.freedesktop.secrets";
    private const string ServicePath = "/org/freedesktop/secrets";
    private const string ServiceInterface = "org.freedesktop.Secret.Service";
    private const string CollectionInterface = "org.freedesktop.Secret.Collection";
    private const string ItemInterface = "org.freedesktop.Secret.Item";
    private const string PromptInterface = "org.freedesktop.Secret.Prompt";
    private const string SessionInterface = "org.freedesktop.Secret.Session";
    private const string NoObject = "/";
    private const string ContentType = "text/plain; charset=utf8";

    private readonly SemaphoreSlim _gate = new(1, 1);
    private DBusConnection? _connection;
    private ObjectPath? _session;
    private SecretServiceCrypto? _crypto;
    private bool _disposed;

    /// <summary>The name the store talks to; tests may point it at another implementation of the API.</summary>
    internal string Destination { get; init; } = ServiceName;

    public async Task<bool> IsAvailableAsync(CancellationToken cancellationToken)
    {
        try
        {
            DBusConnection connection = await ConnectAsync().ConfigureAwait(false);
            string[] owned = await connection.ListServicesAsync().WaitAsync(cancellationToken).ConfigureAwait(false);
            if (owned.Contains(Destination, StringComparer.Ordinal))
            {
                return true;
            }

            string[] activatable = await connection.ListActivatableServicesAsync().WaitAsync(cancellationToken).ConfigureAwait(false);
            return activatable.Contains(Destination, StringComparer.Ordinal);
        }
        catch (Exception ex) when (ex is DBusExceptionBase or IOException or System.Net.Sockets.SocketException)
        {
            LogNoBus(log, ex);
            return false;
        }
    }

    public Task<byte[]?> GetAsync(IReadOnlyDictionary<string, string> attributes, CancellationToken cancellationToken) =>
        RunAsync(async (connection, token) =>
        {
            ObjectPath? collection = await FindCollectionAsync(connection, create: false, token).ConfigureAwait(false);
            if (collection is not { } found)
            {
                return null;
            }

            foreach (ObjectPath item in await SearchAsync(connection, found, attributes, token).ConfigureAwait(false))
            {
                await UnlockAsync(connection, item, token).ConfigureAwait(false);
                return await GetSecretAsync(connection, item, token).ConfigureAwait(false);
            }

            return null;
        }, cancellationToken);

    public Task SetAsync(string label, IReadOnlyDictionary<string, string> attributes, byte[] secret, CancellationToken cancellationToken) =>
        RunAsync<bool>(async (connection, token) =>
        {
            ObjectPath collection = (await FindCollectionAsync(connection, create: true, token).ConfigureAwait(false))!.Value;
            await UnlockAsync(connection, collection, token).ConfigureAwait(false);
            (byte[] parameters, byte[] value) = EncryptForService(secret);
            try
            {
                (ObjectPath _, ObjectPath prompt) = await connection.CallMethodAsync(
                    CreateItemMessage(connection, collection, label, attributes, _session!.Value, parameters, value),
                    static (Message m, object? _) =>
                    {
                        Reader reader = m.GetBodyReader();
                        return (reader.ReadObjectPath(), reader.ReadObjectPath());
                    }).WaitAsync(token).ConfigureAwait(false);
                if (!IsNone(prompt))
                {
                    await PromptAsync(connection, prompt, token).ConfigureAwait(false);
                }
            }
            finally
            {
                CryptographicOperations.ZeroMemory(value);
            }

            return true;
        }, cancellationToken);

    public Task<bool> DeleteAsync(IReadOnlyDictionary<string, string> attributes, CancellationToken cancellationToken) =>
        RunAsync(async (connection, token) =>
        {
            ObjectPath? collection = await FindCollectionAsync(connection, create: false, token).ConfigureAwait(false);
            if (collection is not { } found)
            {
                return false;
            }

            bool deleted = false;
            foreach (ObjectPath item in await SearchAsync(connection, found, attributes, token).ConfigureAwait(false))
            {
                await UnlockAsync(connection, item, token).ConfigureAwait(false);
                ObjectPath prompt = await connection.CallMethodAsync(
                    CreateMessage(connection, item, ItemInterface, "Delete"),
                    static (Message m, object? _) => m.GetBodyReader().ReadObjectPath()).WaitAsync(token).ConfigureAwait(false);
                if (!IsNone(prompt))
                {
                    await PromptAsync(connection, prompt, token).ConfigureAwait(false);
                }

                deleted = true;
            }

            return deleted;
        }, cancellationToken);

    public void Dispose()
    {
        if (_disposed)
        {
            return;
        }

        _disposed = true;
        _crypto?.Dispose();
        _connection?.Dispose();
        _gate.Dispose();
    }

    /// <summary>One call at a time; D-Bus errors become <see cref="SecretStoreException"/> (the service's error name, never a secret).</summary>
    private async Task<T> RunAsync<T>(Func<DBusConnection, CancellationToken, Task<T>> operation, CancellationToken cancellationToken)
    {
        ObjectDisposedException.ThrowIf(_disposed, this);
        await _gate.WaitAsync(cancellationToken).ConfigureAwait(false);
        try
        {
            DBusConnection connection = await ConnectAsync().ConfigureAwait(false);
            await EnsureSessionAsync(connection, cancellationToken).ConfigureAwait(false);
            return await operation(connection, cancellationToken).ConfigureAwait(false);
        }
        catch (DBusErrorReplyException ex)
        {
            throw new SecretStoreException($"The Secret Service failed ({ex.ErrorName}).", ex);
        }
        catch (Exception ex) when (ex is DBusExceptionBase or IOException or System.Net.Sockets.SocketException or CryptographicException)
        {
            // A lost connection (or a broken session): the next call connects and opens a session again.
            ResetConnection();
            throw new SecretStoreException($"The Secret Service is not reachable ({ex.GetType().Name}).", ex);
        }
        finally
        {
            _gate.Release();
        }
    }

    private async Task<DBusConnection> ConnectAsync()
    {
        if (_connection is { } connected)
        {
            return connected;
        }

        string address = DBusAddress.Session ?? throw new DBusConnectFailedException("No session bus address.");
        DBusConnection connection = new(new DBusConnectionOptions(address) { AutoConnect = false });
        try
        {
            await connection.ConnectAsync().ConfigureAwait(false);
        }
        catch
        {
            connection.Dispose();
            throw;
        }

        _connection = connection;
        return connection;
    }

    private void ResetConnection()
    {
        _crypto?.Dispose();
        _crypto = null;
        _session = null;
        _connection?.Dispose();
        _connection = null;
    }

    /// <summary>Opens the encrypted session once; <c>plain</c> only when the service does not support the algorithm.</summary>
    private async Task EnsureSessionAsync(DBusConnection connection, CancellationToken cancellationToken)
    {
        if (_session is not null)
        {
            return;
        }

        SecretServiceCrypto crypto = new();
        try
        {
            (byte[] output, ObjectPath session) = await connection.CallMethodAsync(
                OpenSessionMessage(connection, SecretServiceCrypto.Algorithm, crypto.PublicKey),
                static (Message m, object? _) =>
                {
                    Reader reader = m.GetBodyReader();
                    reader.ReadSignature("ay");
                    return (reader.ReadArrayOfByte(), reader.ReadObjectPath());
                }).WaitAsync(cancellationToken).ConfigureAwait(false);
            crypto.DeriveKey(output);
            _crypto = crypto;
            _session = session;
            return;
        }
        catch (DBusErrorReplyException ex) when (ex.ErrorName == "org.freedesktop.DBus.Error.NotSupported")
        {
            crypto.Dispose();
            LogPlainSession(log);
        }
        catch
        {
            crypto.Dispose();
            throw;
        }

        _session = await connection.CallMethodAsync(
            OpenSessionMessage(connection, "plain", null),
            static (Message m, object? _) =>
            {
                Reader reader = m.GetBodyReader();
                reader.ReadVariantValue();
                return reader.ReadObjectPath();
            }).WaitAsync(cancellationToken).ConfigureAwait(false);
    }

    /// <summary>
    /// The collection of the alias, or <see langword="null"/> when there is none; with <paramref name="create"/> the
    /// <c>default</c> collection is created (a prompt) when the service has none yet.
    /// </summary>
    private async Task<ObjectPath?> FindCollectionAsync(DBusConnection connection, bool create, CancellationToken cancellationToken)
    {
        ObjectPath path = await connection.CallMethodAsync(
            ReadAliasMessage(connection, collectionAlias),
            static (Message m, object? _) => m.GetBodyReader().ReadObjectPath()).WaitAsync(cancellationToken).ConfigureAwait(false);
        if (!IsNone(path))
        {
            return path;
        }

        if (!create)
        {
            return null;
        }

        (ObjectPath created, ObjectPath prompt) = await connection.CallMethodAsync(
            CreateCollectionMessage(connection, "Login", collectionAlias),
            static (Message m, object? _) =>
            {
                Reader reader = m.GetBodyReader();
                return (reader.ReadObjectPath(), reader.ReadObjectPath());
            }).WaitAsync(cancellationToken).ConfigureAwait(false);
        if (!IsNone(prompt))
        {
            await PromptAsync(connection, prompt, cancellationToken).ConfigureAwait(false);
            return await FindCollectionAsync(connection, create: false, cancellationToken).ConfigureAwait(false)
                ?? throw new SecretStoreException("The Secret Service created no collection.");
        }

        return created;
    }

    private async Task<ObjectPath[]> SearchAsync(DBusConnection connection, ObjectPath collection, IReadOnlyDictionary<string, string> attributes, CancellationToken cancellationToken) =>
        await connection.CallMethodAsync(
            SearchItemsMessage(connection, collection, attributes),
            static (Message m, object? _) => m.GetBodyReader().ReadArrayOfObjectPath()).WaitAsync(cancellationToken).ConfigureAwait(false);

    /// <summary>Unlocks an item or a collection (nothing to do when it is unlocked); may show the service's dialog.</summary>
    private async Task UnlockAsync(DBusConnection connection, ObjectPath target, CancellationToken cancellationToken)
    {
        ObjectPath prompt = await connection.CallMethodAsync(
            UnlockMessage(connection, target),
            static (Message m, object? _) =>
            {
                Reader reader = m.GetBodyReader();
                reader.ReadArrayOfObjectPath();
                return reader.ReadObjectPath();
            }).WaitAsync(cancellationToken).ConfigureAwait(false);
        if (!IsNone(prompt))
        {
            await PromptAsync(connection, prompt, cancellationToken).ConfigureAwait(false);
        }
    }

    private async Task<byte[]> GetSecretAsync(DBusConnection connection, ObjectPath item, CancellationToken cancellationToken)
    {
        (byte[] parameters, byte[] value) = await connection.CallMethodAsync(
            GetSecretMessage(connection, item, _session!.Value),
            static (Message m, object? _) =>
            {
                Reader reader = m.GetBodyReader();
                reader.AlignStruct();
                reader.ReadObjectPath();
                byte[] parameters = reader.ReadArrayOfByte();
                byte[] value = reader.ReadArrayOfByte();
                reader.ReadString();
                return (parameters, value);
            }).WaitAsync(cancellationToken).ConfigureAwait(false);
        if (_crypto is not { } crypto)
        {
            return value;
        }

        try
        {
            return crypto.Decrypt(parameters, value);
        }
        finally
        {
            CryptographicOperations.ZeroMemory(value);
        }
    }

    private (byte[] Parameters, byte[] Value) EncryptForService(byte[] secret)
    {
        if (_crypto is not { } crypto)
        {
            return ([], (byte[])secret.Clone());
        }

        (byte[] iv, byte[] cipher) = crypto.Encrypt(secret);
        return (iv, cipher);
    }

    /// <summary>
    /// Shows the service's prompt and waits for its <c>Completed</c> signal (the user answers the dialog; no timeout of its
    /// own, the caller's token ends the wait). Dismissed: <see cref="SecretStoreException"/>.
    /// </summary>
    private async Task PromptAsync(DBusConnection connection, ObjectPath prompt, CancellationToken cancellationToken)
    {
        TaskCompletionSource<bool> completed = new(TaskCreationOptions.RunContinuationsAsynchronously);
        MatchRule rule = new()
        {
            Type = MessageType.Signal,
            Interface = PromptInterface,
            Member = "Completed",
            Path = prompt.ToString(),
        };
        using IDisposable subscription = await connection.AddMatchAsync(
            rule,
            static (Message m, object? _) => m.GetBodyReader().ReadBool(),
            (Notification<bool> notification) =>
            {
                if (notification.HasValue)
                {
                    completed.TrySetResult(notification.Value);
                }
                else if (notification.IsCompletion)
                {
                    completed.TrySetException(notification.Exception);
                }
            },
            emitOnCapturedContext: false).ConfigureAwait(false);
        await connection.CallMethodAsync(PromptMessage(connection, prompt)).WaitAsync(cancellationToken).ConfigureAwait(false);
        if (await completed.Task.WaitAsync(cancellationToken).ConfigureAwait(false))
        {
            throw new SecretStoreException("The keyring prompt was dismissed.");
        }
    }

    private static bool IsNone(ObjectPath path) => path.ToString() == NoObject;

    private MessageBuffer OpenSessionMessage(DBusConnection connection, string algorithm, byte[]? publicKey)
    {
        using MessageWriter writer = connection.GetMessageWriter();
        writer.WriteMethodCallHeader(Destination, ServicePath, ServiceInterface, "OpenSession", "sv");
        writer.WriteString(algorithm);
        if (publicKey is null)
        {
            writer.WriteVariantString(string.Empty);
        }
        else
        {
            writer.WriteSignature("ay");
            writer.WriteArray(publicKey);
        }

        return writer.CreateMessage();
    }

    private MessageBuffer ReadAliasMessage(DBusConnection connection, string alias)
    {
        using MessageWriter writer = connection.GetMessageWriter();
        writer.WriteMethodCallHeader(Destination, ServicePath, ServiceInterface, "ReadAlias", "s");
        writer.WriteString(alias);
        return writer.CreateMessage();
    }

    private MessageBuffer CreateCollectionMessage(DBusConnection connection, string label, string alias)
    {
        using MessageWriter writer = connection.GetMessageWriter();
        writer.WriteMethodCallHeader(Destination, ServicePath, ServiceInterface, "CreateCollection", "a{sv}s");
        ArrayStart properties = writer.WriteDictionaryStart();
        writer.WriteDictionaryEntryStart();
        writer.WriteString(CollectionInterface + ".Label");
        writer.WriteVariantString(label);
        writer.WriteDictionaryEnd(properties);
        writer.WriteString(alias);
        return writer.CreateMessage();
    }

    private MessageBuffer SearchItemsMessage(DBusConnection connection, ObjectPath collection, IReadOnlyDictionary<string, string> attributes)
    {
        MessageWriter writer = connection.GetMessageWriter();
        try
        {
            writer.WriteMethodCallHeader(Destination, collection.ToString(), CollectionInterface, "SearchItems", "a{ss}");
            WriteAttributes(ref writer, attributes);
            return writer.CreateMessage();
        }
        finally
        {
            writer.Dispose();
        }
    }

    private MessageBuffer UnlockMessage(DBusConnection connection, ObjectPath target)
    {
        using MessageWriter writer = connection.GetMessageWriter();
        writer.WriteMethodCallHeader(Destination, ServicePath, ServiceInterface, "Unlock", "ao");
        writer.WriteArray(new[] { target });
        return writer.CreateMessage();
    }

    private MessageBuffer GetSecretMessage(DBusConnection connection, ObjectPath item, ObjectPath session)
    {
        using MessageWriter writer = connection.GetMessageWriter();
        writer.WriteMethodCallHeader(Destination, item.ToString(), ItemInterface, "GetSecret", "o");
        writer.WriteObjectPath(session);
        return writer.CreateMessage();
    }

    private MessageBuffer CreateItemMessage(DBusConnection connection, ObjectPath collection, string label, IReadOnlyDictionary<string, string> attributes, ObjectPath session, byte[] parameters, byte[] value)
    {
        MessageWriter writer = connection.GetMessageWriter();
        try
        {
            writer.WriteMethodCallHeader(Destination, collection.ToString(), CollectionInterface, "CreateItem", "a{sv}(oayays)b");
            ArrayStart properties = writer.WriteDictionaryStart();
            writer.WriteDictionaryEntryStart();
            writer.WriteString(ItemInterface + ".Label");
            writer.WriteVariantString(label);
            writer.WriteDictionaryEntryStart();
            writer.WriteString(ItemInterface + ".Attributes");
            writer.WriteSignature("a{ss}");
            WriteAttributes(ref writer, attributes);
            writer.WriteDictionaryEnd(properties);
            writer.WriteStructureStart();
            writer.WriteObjectPath(session);
            writer.WriteArray(parameters);
            writer.WriteArray(value);
            writer.WriteString(ContentType);
            writer.WriteBool(true);
            return writer.CreateMessage();
        }
        finally
        {
            writer.Dispose();
        }
    }

    private MessageBuffer PromptMessage(DBusConnection connection, ObjectPath prompt)
    {
        using MessageWriter writer = connection.GetMessageWriter();
        writer.WriteMethodCallHeader(Destination, prompt.ToString(), PromptInterface, "Prompt", "s");
        // No parent window: the tray app has none; the service shows its dialog on its own.
        writer.WriteString(string.Empty);
        return writer.CreateMessage();
    }

    private MessageBuffer CreateMessage(DBusConnection connection, ObjectPath path, string @interface, string member)
    {
        using MessageWriter writer = connection.GetMessageWriter();
        writer.WriteMethodCallHeader(Destination, path.ToString(), @interface, member);
        return writer.CreateMessage();
    }

    private static void WriteAttributes(ref MessageWriter writer, IReadOnlyDictionary<string, string> attributes)
    {
        ArrayStart start = writer.WriteDictionaryStart();
        foreach ((string name, string value) in attributes)
        {
            writer.WriteDictionaryEntryStart();
            writer.WriteString(name);
            writer.WriteString(value);
        }

        writer.WriteDictionaryEnd(start);
    }

    [LoggerMessage(Level = LogLevel.Information, Message = "No session bus, so no Secret Service in this session.")]
    private static partial void LogNoBus(ILogger logger, Exception exception);

    [LoggerMessage(Level = LogLevel.Warning, Message = "The Secret Service does not support the encrypted session; secrets travel unencrypted on the session bus.")]
    private static partial void LogPlainSession(ILogger logger);
}
