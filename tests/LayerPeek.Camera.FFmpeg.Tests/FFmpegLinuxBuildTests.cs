using System.Runtime.InteropServices;
using System.Text.RegularExpressions;

using FFmpeg.AutoGen.Abstractions;

namespace LayerPeek.Camera.FFmpeg.Tests;

/// <summary>
/// T-256: the Linux libraries built from the official source by build/linux/build-ffmpeg.sh (user decision 2026-11-28:
/// always this own build, never the FFmpeg of the distribution): the four libraries LayerPeek loads, LGPL 3 without any
/// external library or hardware decoder (T-263 comes later), loaded only from the application folder, and built in the
/// Ubuntu 24.04 container for glibc 2.39 or older.
/// </summary>
public sealed partial class FFmpegLinuxBuildTests
{
    private const string LinuxOnly = "The Linux build of FFmpeg (build/linux/build-ffmpeg.sh).";

    /// <summary>The libraries build/FFmpeg.targets provides on Linux (its _LayerPeekFFmpegLibrary items).</summary>
    private static readonly string[] Libraries = ["libavcodec.so.63", "libavformat.so.63", "libavutil.so.61", "libswscale.so.10"];

    [FFmpegFact]
    public void TheBuildProvidesTheFourLibrariesWithoutHardwareDecoders()
    {
        Assert.SkipUnless(OperatingSystem.IsLinux(), LinuxOnly);

        Assert.All(Libraries, static name => Assert.True(File.Exists(Path.Combine(AppContext.BaseDirectory, name)), name));
        Assert.False(FFmpegRuntime.HasHardwareDecoder(AVHWDeviceType.AV_HWDEVICE_TYPE_VAAPI));
        Assert.False(FFmpegRuntime.HasHardwareDecoder(AVHWDeviceType.AV_HWDEVICE_TYPE_VDPAU));
        Assert.False(FFmpegRuntime.HasHardwareDecoder(AVHWDeviceType.AV_HWDEVICE_TYPE_CUDA));
        Assert.EndsWith("(LGPL version 3 or later)", FFmpegCameraFeedFactory.LibraryVersion, StringComparison.Ordinal);
    }

    [FFmpegFact]
    public unsafe void TheConfigurationIsLgplWithoutExternalLibraries()
    {
        Assert.SkipUnless(OperatingSystem.IsLinux(), LinuxOnly);
        FFmpegRuntime.EnsureLoaded();

        string configuration = ffmpeg.avcodec_configuration();

        Assert.Contains("--disable-autodetect", configuration, StringComparison.Ordinal);
        Assert.Contains("--disable-everything", configuration, StringComparison.Ordinal);
        Assert.Contains("--enable-version3", configuration, StringComparison.Ordinal);
        Assert.DoesNotContain("--enable-lib", configuration, StringComparison.Ordinal);
        Assert.DoesNotContain("--enable-gpl", configuration, StringComparison.Ordinal);
        Assert.DoesNotContain("--enable-nonfree", configuration, StringComparison.Ordinal);
        Assert.DoesNotContain("--enable-vaapi", configuration, StringComparison.Ordinal);
        Assert.Equal(["h264"], Decoders());
    }

    [FFmpegFact]
    public void OnlyTheLibrariesOfTheApplicationFolderAreLoaded()
    {
        // Never an FFmpeg of the distribution (another ABI): every mapped libav*/libsw* comes from the folder of the app,
        // also the ones libavformat pulls in itself (DT_RPATH $ORIGIN).
        Assert.SkipUnless(OperatingSystem.IsLinux(), LinuxOnly);
        FFmpegRuntime.EnsureLoaded();
        string folder = Path.TrimEndingDirectorySeparator(AppContext.BaseDirectory);

        List<string> mapped = [.. File.ReadLines("/proc/self/maps")
            .Select(static line => MappedPath().Match(line))
            .Where(static match => match.Success)
            .Select(static match => match.Groups[1].Value)
            .Distinct(StringComparer.Ordinal)];

        Assert.Equal(Libraries.Order(StringComparer.Ordinal), mapped.Select(Path.GetFileName).Order(StringComparer.Ordinal));
        Assert.All(mapped, path => Assert.Equal(folder, Path.GetDirectoryName(path)));
    }

    [FFmpegFact]
    public void TheBuildRecordsItsGlibcRequirementAndTheContainerKeepsIt()
    {
        // The libraries of releases and CI come from the Ubuntu 24.04 build container (glibc 2.39, T-255); a build on a
        // newer host may need a newer glibc and is for development only (its own cache folder, build/FFmpeg.targets).
        Assert.SkipUnless(OperatingSystem.IsLinux(), LinuxOnly);
        string build = File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "FFmpeg-BUILD.txt"));
        Assert.Contains("build/linux/build-ffmpeg.sh", build, StringComparison.Ordinal);
        Assert.Contains("License: LGPL version 3 or later", build, StringComparison.Ordinal);
        Match needs = NeedsGlibc().Match(build);
        Assert.True(needs.Success, build);

        Version needed = Version.Parse(needs.Groups[1].Value);
        if (build.Contains("Ubuntu 24.04", StringComparison.Ordinal))
        {
            Assert.True(needed <= new Version(2, 39), $"The container build needs glibc {needed}, newer than 2.39.");
        }
    }

    private static unsafe List<string> Decoders()
    {
        List<string> names = [];
        void* opaque = null;
        for (AVCodec* codec = ffmpeg.av_codec_iterate(&opaque); codec is not null; codec = ffmpeg.av_codec_iterate(&opaque))
        {
            if (ffmpeg.av_codec_is_decoder(codec) != 0)
            {
                names.Add(Marshal.PtrToStringUTF8((IntPtr)codec->name) ?? string.Empty);
            }
        }

        return names;
    }

    [GeneratedRegex(@"\s(/\S*/lib(?:av[a-z]+|sw[a-z]+)\.so[.0-9]*)$")]
    private static partial Regex MappedPath();

    [GeneratedRegex(@"^Needs glibc: ([0-9]+\.[0-9]+)$", RegexOptions.Multiline)]
    private static partial Regex NeedsGlibc();
}
