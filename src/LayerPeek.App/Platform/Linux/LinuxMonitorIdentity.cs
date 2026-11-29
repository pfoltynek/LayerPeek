using System.Globalization;
using System.Text;

namespace LayerPeek.App.Platform.Linux;

/// <summary>What the base EDID block of a monitor tells about it (VESA E-EDID 1.3/1.4).</summary>
/// <param name="Manufacturer">The three-letter PNP id, e.g. <c>DEL</c>.</param>
/// <param name="ProductCode">The manufacturer's product code.</param>
/// <param name="SerialNumber">The binary serial number; 0 when the monitor has none.</param>
/// <param name="SerialText">The serial number descriptor (<c>0xFF</c>), if any.</param>
/// <param name="Name">The monitor name descriptor (<c>0xFC</c>), e.g. <c>DELL U2719D</c>, if any.</param>
internal sealed record MonitorEdid(string Manufacturer, ushort ProductCode, uint SerialNumber, string? SerialText, string? Name)
{
    private const int BaseBlockBytes = 128;
    private const int FirstDescriptor = 54;
    private const int DescriptorBytes = 18;
    private const byte NameTag = 0xFC;
    private const byte SerialTag = 0xFF;

    private static ReadOnlySpan<byte> Header => [0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00];

    /// <summary>
    /// Whether the monitor has a serial number (text or binary): only then does the EDID tell two monitors of the same
    /// model apart. Laptop panels often have none.
    /// </summary>
    public bool HasSerial => SerialText is not null || SerialNumber != 0;

    /// <summary>
    /// The device path of the monitor for <see cref="Core.Cameras.CameraMonitorId"/> (T-260, user decision 2026-11-28):
    /// <c>edid:</c> manufacturer, product code and serial number, e.g. <c>edid:DEL-A0F1-7MT0193A1BCL</c>; stable across
    /// connectors, reboots and backends. <see langword="null"/> without a serial number (the monitor is then identified by
    /// its name, which carries the connector).
    /// </summary>
    public string? DevicePath => HasSerial
        ? string.Create(
            CultureInfo.InvariantCulture,
            $"edid:{Manufacturer}-{ProductCode:X4}-{SerialText ?? SerialNumber.ToString("X8", CultureInfo.InvariantCulture)}")
        : null;

    /// <summary>The base block of <paramref name="edid"/>; <see langword="null"/> when it is no EDID (header, length).</summary>
    public static MonitorEdid? TryParse(ReadOnlySpan<byte> edid)
    {
        if (edid.Length < BaseBlockBytes || !edid[..Header.Length].SequenceEqual(Header))
        {
            return null;
        }

        // Bytes 8–9: three 5-bit letters (1 = 'A'), big-endian; 10–11 the product code and 12–15 the serial, little-endian.
        int packed = (edid[8] << 8) | edid[9];
        Span<char> letters = [Letter(packed >> 10), Letter(packed >> 5), Letter(packed)];
        if (letters.ContainsAnyExceptInRange('A', 'Z'))
        {
            return null;
        }

        ushort product = (ushort)(edid[10] | (edid[11] << 8));
        uint serial = (uint)(edid[12] | (edid[13] << 8) | (edid[14] << 16) | (edid[15] << 24));
        string? name = null;
        string? serialText = null;
        for (int offset = FirstDescriptor; offset + DescriptorBytes <= BaseBlockBytes; offset += DescriptorBytes)
        {
            ReadOnlySpan<byte> descriptor = edid.Slice(offset, DescriptorBytes);
            if (descriptor[0] != 0 || descriptor[1] != 0 || descriptor[2] != 0)
            {
                continue; // a detailed timing, not a display descriptor
            }

            switch (descriptor[3])
            {
                case NameTag:
                    name ??= DescriptorText(descriptor[5..]);
                    break;
                case SerialTag:
                    serialText ??= DescriptorText(descriptor[5..]);
                    break;
            }
        }

        return new MonitorEdid(new string(letters), product, serial, serialText, name);
    }

    private static char Letter(int bits) => (char)('A' - 1 + (bits & 0x1F));

    /// <summary>The 13 bytes of a text descriptor: ASCII up to a line feed, padded with spaces; printable ASCII only.</summary>
    private static string? DescriptorText(ReadOnlySpan<byte> text)
    {
        int end = text.IndexOf((byte)0x0A);
        ReadOnlySpan<byte> value = end >= 0 ? text[..end] : text;
        StringBuilder result = new(value.Length);
        foreach (byte b in value)
        {
            if (b is < 0x20 or > 0x7E)
            {
                return null;
            }

            result.Append((char)b);
        }

        string trimmed = result.ToString().Trim();
        return trimmed.Length == 0 ? null : trimmed;
    }
}

/// <summary>
/// The identity of a Linux monitor for the camera window (T-260, user decision 2026-11-28): by its EDID (manufacturer,
/// model, serial number), else by the name of its output (connector, e.g. <c>DP-1</c>). Both backends name a screen by
/// its output (X11: the XRandR monitor name; Wayland: <c>wl_output.name</c>; XWayland uses the same names as the
/// compositor), and the kernel exposes the EDID of each connector as <c>/sys/class/drm/card*-&lt;output&gt;/edid</c>,
/// readable by every user: no native library is needed. An X11 driver with its own output names (e.g. the amdgpu DDX:
/// <c>DisplayPort-0</c>) finds no EDID there and falls back to the output name.
/// </summary>
internal static class LinuxMonitorIdentity
{
    private const string DrmFolder = "/sys/class/drm";

    /// <summary>The largest EDID read (base block plus extensions; the kernel caps it at 256 blocks).</summary>
    private const int MaxEdidBytes = 32 * 1024;

    /// <summary>
    /// The name and device path of the screen Avalonia names <paramref name="outputName"/>: the monitor name of the EDID
    /// with the output (<c>DELL U2719D (DP-1)</c>), else the output alone; the device path from the EDID
    /// (<see cref="MonitorEdid.DevicePath"/>) when it has a serial number. The output in the name tells two monitors of
    /// the same model without a serial number apart.
    /// </summary>
    /// <param name="readEdid">The EDID of an output, <see langword="null"/> when there is none (default: <see cref="ReadEdid"/>).</param>
    public static (string Name, string? DevicePath) Of(string? outputName, Func<string, byte[]?>? readEdid = null)
    {
        if (string.IsNullOrWhiteSpace(outputName))
        {
            return (string.Empty, null);
        }

        MonitorEdid? edid = (readEdid ?? ReadEdid)(outputName) is { } bytes ? MonitorEdid.TryParse(bytes) : null;
        string name = edid?.Name is { } model ? $"{model} ({outputName})" : outputName;
        return (name, edid?.DevicePath);
    }

    /// <summary>
    /// The EDID of the connected connector <paramref name="outputName"/> of any graphics card
    /// (<c>/sys/class/drm/card&lt;n&gt;-&lt;output&gt;/edid</c>); <see langword="null"/> when there is none or it cannot be
    /// read. Never throws.
    /// </summary>
    public static byte[]? ReadEdid(string outputName)
    {
        if (!OperatingSystem.IsLinux() || outputName.AsSpan().ContainsAny("/\0*?") || outputName is "." or "..")
        {
            return null;
        }

        try
        {
            foreach (string connector in Directory.EnumerateDirectories(DrmFolder, "card*-" + outputName))
            {
                if (ReadSmall(Path.Combine(connector, "edid")) is { Length: > 0 } edid)
                {
                    return edid;
                }
            }
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            // No DRM in this environment (a container, another kernel): the output name below.
        }

        return null;
    }

    /// <summary>A sysfs file reports size 0, so it is read up to <see cref="MaxEdidBytes"/>.</summary>
    private static byte[]? ReadSmall(string path)
    {
        try
        {
            using FileStream stream = new(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite, bufferSize: 0);
            byte[] buffer = new byte[MaxEdidBytes];
            int total = 0;
            int read;
            while (total < buffer.Length && (read = stream.Read(buffer, total, buffer.Length - total)) > 0)
            {
                total += read;
            }

            return buffer[..total];
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            return null;
        }
    }
}
