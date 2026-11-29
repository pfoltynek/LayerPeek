using System.Numerics;
using System.Security.Cryptography;
using System.Text;

using LayerPeek.App.Platform.Linux;

namespace LayerPeek.App.Tests.Platform.Linux;

/// <summary>
/// The transfer encryption of the Secret Service (T-258): the key matches an independent implementation of the steps of
/// libsecret (a Python reference with the RFC 2409 group, the shared secret padded to 128 bytes, HKDF-SHA256 without salt
/// and info), both sides derive the same key, and a secret encrypted by one is read by the other.
/// </summary>
public sealed class SecretServiceCryptoTests
{
    private static readonly BigInteger ClientKey = BigInteger.Parse("1234567890ABCDEF1234567890ABCDEF", System.Globalization.NumberStyles.HexNumber, System.Globalization.CultureInfo.InvariantCulture);
    private static readonly BigInteger ServiceKey = BigInteger.Parse("0FEDCBA0987654321FEDCBA0987654321", System.Globalization.NumberStyles.HexNumber, System.Globalization.CultureInfo.InvariantCulture);

    [Fact]
    public void TheKeyMatchesTheReferenceImplementation()
    {
        using SecretServiceCrypto client = new(ClientKey);
        using SecretServiceCrypto service = new(ServiceKey);

        client.DeriveKey(service.PublicKey);

        Assert.Equal("a49e9861bc70128ad73c00744f1a5716", Convert.ToHexStringLower(service.PublicKey.AsSpan(0, 16)));
        Assert.Equal(128, client.PublicKey.Length);
        Assert.Equal("553f0fd1cbaa75b81f9e2458702a347c", Convert.ToHexStringLower(client.KeyForTests));
    }

    [Fact]
    public void BothSidesReadEachOthersSecrets()
    {
        using SecretServiceCrypto client = new();
        using SecretServiceCrypto service = new();
        client.DeriveKey(service.PublicKey);
        service.DeriveKey(client.PublicKey);
        byte[] secret = Encoding.UTF8.GetBytes("pässwörd 🔑");

        (byte[] iv, byte[] cipher) = client.Encrypt(secret);

        Assert.Equal(16, iv.Length);
        Assert.Equal(0, cipher.Length % 16);
        Assert.NotEqual(secret, cipher[..secret.Length]);
        Assert.Equal(secret, service.Decrypt(iv, cipher));
        // A new IV for every secret.
        Assert.NotEqual(iv, client.Encrypt(secret).Iv);
    }

    [Theory]
    [InlineData("00")]
    [InlineData("01")]
    public void AnInvalidServiceKeyIsRefused(string hex)
    {
        using SecretServiceCrypto client = new();

        Assert.Throws<CryptographicException>(() => client.DeriveKey(Convert.FromHexString(hex)));
        Assert.Throws<CryptographicException>(() => client.DeriveKey((SecretServiceCrypto.Prime - 1).ToByteArray(isUnsigned: true, isBigEndian: true)));
    }

    [Fact]
    public void NothingIsEncryptedBeforeTheKeyIsDerived()
    {
        using SecretServiceCrypto client = new();

        Assert.False(client.HasKey);
        Assert.Throws<InvalidOperationException>(() => client.Encrypt([1, 2, 3]));
    }

    [Fact]
    public void AWrongIvLengthIsRefused()
    {
        using SecretServiceCrypto client = new();
        using SecretServiceCrypto service = new();
        client.DeriveKey(service.PublicKey);

        Assert.Throws<CryptographicException>(() => client.Decrypt(new byte[8], new byte[16]));
    }
}
