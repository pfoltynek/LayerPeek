using System.Globalization;
using System.Numerics;
using System.Security.Cryptography;

namespace LayerPeek.App.Platform.Linux;

/// <summary>
/// The transfer encryption of the Secret Service session <c>dh-ietf1024-sha256-aes128-cbc-pkcs7</c> (T-258,
/// https://specifications.freedesktop.org/secret-service-spec/latest/transfer-secrets.html): a Diffie-Hellman exchange in
/// the 1024-bit MODP group of RFC 2409 (Second Oakley Group, generator 2), the shared secret padded to 128 bytes and turned
/// into a 128-bit AES key by HKDF-SHA256 without salt and info, and AES-128-CBC with PKCS#7 padding and a random IV per
/// secret. The same steps as libsecret (<c>egg-dh</c>, <c>egg-hkdf</c>), gnome-keyring, KWallet's ksecretd and KeePassXC.
/// It protects the secret on the session bus from other processes that watch the bus; the peers are local.
/// </summary>
internal sealed class SecretServiceCrypto : IDisposable
{
    /// <summary>The name of the algorithm in <c>OpenSession</c>.</summary>
    public const string Algorithm = "dh-ietf1024-sha256-aes128-cbc-pkcs7";

    private const int PrimeBytes = 128;
    private const int KeyBytes = 16;
    private const int IvBytes = 16;

    /// <summary>RFC 2409, 6.2 Second Oakley Group (1024-bit MODP).</summary>
    internal static readonly BigInteger Prime = BigInteger.Parse(
        "00FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD129024E088A67CC74020BBEA63B139B22514A08798E3404DD" +
        "EF9519B3CD3A431B302B0A6DF25F14374FE1356D6D51C245E485B576625E7EC6F44C42E9A637ED6B0BFF5CB6F406B7ED" +
        "EE386BFB5A899FA5AE9F24117C4B1FE649286651ECE65381FFFFFFFFFFFFFFFF",
        NumberStyles.HexNumber,
        CultureInfo.InvariantCulture);

    private static readonly BigInteger Generator = 2;

    private readonly BigInteger _privateKey;
    private byte[]? _aesKey;

    /// <summary>A new key pair; <paramref name="privateKey"/> only for tests (a fixed exchange).</summary>
    internal SecretServiceCrypto(BigInteger? privateKey = null)
    {
        _privateKey = privateKey ?? RandomPrivateKey();
        PublicKey = ToUnsignedBigEndian(BigInteger.ModPow(Generator, _privateKey, Prime));
    }

    /// <summary>This side's public key for <c>OpenSession</c> (unsigned, big-endian).</summary>
    public byte[] PublicKey { get; }

    /// <summary>The derived AES key, for the tests of the key derivation only.</summary>
    internal ReadOnlySpan<byte> KeyForTests => _aesKey;

    /// <summary>Whether <see cref="DeriveKey"/> ran (the session is ready).</summary>
    public bool HasKey => _aesKey is not null;

    /// <summary>Derives the AES key from the service's public key (the output of <c>OpenSession</c>).</summary>
    /// <exception cref="CryptographicException">The service's key is not a valid public key of the group.</exception>
    public void DeriveKey(ReadOnlySpan<byte> servicePublicKey)
    {
        BigInteger peer = new(servicePublicKey, isUnsigned: true, isBigEndian: true);
        if (peer <= BigInteger.One || peer >= Prime - BigInteger.One)
        {
            throw new CryptographicException("The public key of the Secret Service is not valid.");
        }

        byte[] shared = ToUnsignedBigEndian(BigInteger.ModPow(peer, _privateKey, Prime));
        byte[] padded = new byte[PrimeBytes];
        shared.CopyTo(padded, PrimeBytes - shared.Length);
        try
        {
            _aesKey = HKDF.DeriveKey(HashAlgorithmName.SHA256, padded, KeyBytes, salt: [], info: []);
        }
        finally
        {
            CryptographicOperations.ZeroMemory(padded);
            CryptographicOperations.ZeroMemory(shared);
        }
    }

    /// <summary>Encrypts <paramref name="plain"/> with a new random IV.</summary>
    public (byte[] Iv, byte[] Cipher) Encrypt(ReadOnlySpan<byte> plain)
    {
        using Aes aes = CreateAes();
        byte[] iv = RandomNumberGenerator.GetBytes(IvBytes);
        return (iv, aes.EncryptCbc(plain, iv, PaddingMode.PKCS7));
    }

    /// <summary>Decrypts a secret of the service.</summary>
    /// <exception cref="CryptographicException">Wrong IV, key or padding.</exception>
    public byte[] Decrypt(ReadOnlySpan<byte> iv, ReadOnlySpan<byte> cipher)
    {
        if (iv.Length != IvBytes)
        {
            throw new CryptographicException("The IV of the secret is not 16 bytes.");
        }

        using Aes aes = CreateAes();
        return aes.DecryptCbc(cipher, iv, PaddingMode.PKCS7);
    }

    public void Dispose()
    {
        if (_aesKey is not null)
        {
            CryptographicOperations.ZeroMemory(_aesKey);
            _aesKey = null;
        }
    }

    private Aes CreateAes()
    {
        byte[] key = _aesKey ?? throw new InvalidOperationException("The session key is not derived yet.");
        Aes aes = Aes.Create();
        aes.Key = key;
        return aes;
    }

    /// <summary>A random exponent of 1024 bits (like libsecret), never 0 or 1.</summary>
    private static BigInteger RandomPrivateKey()
    {
        while (true)
        {
            BigInteger key = new(RandomNumberGenerator.GetBytes(PrimeBytes), isUnsigned: true, isBigEndian: true);
            if (key > BigInteger.One)
            {
                return key;
            }
        }
    }

    private static byte[] ToUnsignedBigEndian(BigInteger value) => value.ToByteArray(isUnsigned: true, isBigEndian: true);
}
