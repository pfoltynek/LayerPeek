namespace LayerPeek.App.Updates;

/// <summary>
/// The operating systems a release has files for (T-113). They are released under one version, but not necessarily at
/// the same time, so a release counts for an OS only once it has that OS's checksum file. Linux since T-264 (its first
/// release comes after the whole Linux breakdown; until then no release has <c>SHA256SUMS-linux.txt</c>).
/// </summary>
internal enum ReleaseOs
{
    Windows,
    MacOS,
    Linux,
}

internal static class ReleaseOsExtensions
{
    /// <summary>The OS the app runs on; <see langword="null"/> on any other OS (no release has files for it).</summary>
    public static ReleaseOs? Current =>
        OperatingSystem.IsWindows() ? ReleaseOs.Windows
        : OperatingSystem.IsMacOS() ? ReleaseOs.MacOS
        : OperatingSystem.IsLinux() ? ReleaseOs.Linux
        : null;

    /// <summary>
    /// The checksum file the release scripts upload last for the OS (<c>scripts/release-upload.ps1</c>,
    /// <c>Get-ChecksumFileName</c>): its presence means the files of the OS are in the release.
    /// </summary>
    public static string ChecksumFileName(this ReleaseOs os) => os switch
    {
        ReleaseOs.Windows => "SHA256SUMS-windows.txt",
        ReleaseOs.MacOS => "SHA256SUMS-macos.txt",
        ReleaseOs.Linux => "SHA256SUMS-linux.txt",
        _ => throw new ArgumentOutOfRangeException(nameof(os), os, "Unknown operating system."),
    };
}
