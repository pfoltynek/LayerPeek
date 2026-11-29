using Microsoft.Extensions.Logging;

using LayerPeek.Core.Cameras;

using static LayerPeek.Camera.FFmpeg.Tests.HardwareDecodingFallbackTests;

namespace LayerPeek.Camera.FFmpeg.Tests;

/// <summary>
/// T-263, Linux only: "Automatic" and "Off" decode in software (user decision 2026-11-28: VA-API is decided only after the
/// measurement; the Linux build of T-262 has no hardware decoder at all, FFmpegLinuxBuildTests).
/// </summary>
public sealed class HardwareDecodingLinuxTests
{
    [FFmpegFact]
    public async Task OnLinuxAutomaticAndOffDecodeInSoftware()
    {
        Assert.SkipUnless(OperatingSystem.IsLinux(), "The rule of Linux (T-263).");

        Assert.False(FFmpegCameraFeedFactory.AutomaticUsesHardware);
        foreach (CameraHardwareDecoding mode in new[] { CameraHardwareDecoding.Automatic, CameraHardwareDecoding.Off })
        {
            // The factory of the application: the rule of the OS, no test seam.
            ListLogger log = new();
            FFmpegCameraFeedFactory factory = new(FFmpegCameraFeedFactory.DefaultIOTimeout, log) { HardwareDecoding = mode };
            await using FFmpegCameraFeed feed = (FFmpegCameraFeed)factory.Create(TestFixtures.Buddy3D);

            Assert.Equal(TestFixtures.Buddy3DFrameCount, await ReadDisplayFramesAsync(feed, Window()));

            Assert.Equal(0, factory.Hardware.DevicesCreated);
            Assert.Equal(0, HardwareDecodingDeviceTests.ConvertedInHardware(feed));
            string reason = mode == CameraHardwareDecoding.Off ? "turned off in the settings" : "not used on this OS yet";
            Assert.Equal([$"Camera video decoding: software ({reason})."], log.At(LogLevel.Information));
        }
    }
}
