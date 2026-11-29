using System.Text;

using LayerPeek.App.Resources;

namespace LayerPeek.App.Licenses;

/// <summary>A NuGet package covered by a <see cref="ThirdPartyComponent"/>.</summary>
/// <param name="Version">Exact version; <see langword="null"/> = whatever the SDK brings (the .NET runtime and shared frameworks).</param>
internal sealed record PackageRef(string Id, string? Version);

/// <summary>
/// A third-party component shipped with the app: its packages, licence (SPDX expression from the package metadata) and
/// licence texts (embedded resources, see <see cref="ThirdPartyLicenses.ReadText"/>).
/// </summary>
/// <param name="Version">Shown version; <see langword="null"/> for the .NET runtime and shared frameworks (read at run time).</param>
/// <param name="TextResources">Embedded resource names of the licence and notice texts, in display order.</param>
/// <param name="DisplayNameKey">
/// Key of the shown name in <c>Strings</c> when <paramref name="Name"/> needs a description (user decision 2026-10-19:
/// descriptions are translated, product names and licence texts are not); every translation contains
/// <paramref name="Name"/>. <see langword="null"/>: <paramref name="Name"/> is shown as it is.
/// </param>
internal sealed record ThirdPartyComponent(
    string Name,
    string? Version,
    string License,
    Uri ProjectUri,
    IReadOnlyList<PackageRef> Packages,
    IReadOnlyList<string> TextResources,
    string? DisplayNameKey = null);

/// <summary>
/// The single source of truth for licences of everything the app ships (T-014, user decision 2026-10-18). Every package
/// of the App's dependency graph (<c>project.assets.json</c>) must be listed here with its exact version; a test fails
/// otherwise, so a new or updated package cannot ship without its licence. Shared frameworks compiled into the app
/// (runtime packs, not packages) are listed by their runtime pack ids and checked against the framework references of
/// the projects; an entry for a package the app no longer uses fails a test as well. Licences were taken from the
/// package metadata (nuspec <c>license</c> expression or licence file), not guessed. FFmpeg itself (native, LGPL) is
/// described by <see cref="FFmpeg"/>.
/// </summary>
internal static class ThirdPartyLicenses
{
    private const string ResourcePrefix = "LayerPeek.Licenses.";

    /// <summary>Packages that are only used while building (compiler, trimmer, build telemetry); nothing of them ships.</summary>
    public static IReadOnlyList<string> BuildOnlyPackages { get; } =
    [
        "Microsoft.NET.ILLink.Tasks",
        "Avalonia.BuildServices",
    ];

    public static IReadOnlyList<ThirdPartyComponent> All { get; } =
    [
        new(
            "Avalonia",
            "12.1.6",
            "MIT",
            new Uri("https://github.com/AvaloniaUI/Avalonia"),
            [
                new("Avalonia", "12.1.6"),
                new("Avalonia.Desktop", "12.1.6"),
                new("Avalonia.Themes.Fluent", "12.1.6"),
                // The package's code (MIT); the fonts in it are the Inter entry below.
                new("Avalonia.Fonts.Inter", "12.1.6"),
                new("Avalonia.Skia", "12.1.6"),
                new("Avalonia.HarfBuzz", "12.1.6"),
                new("Avalonia.Win32", "12.1.6"),
                new("Avalonia.Native", "12.1.6"),
                new("Avalonia.X11", "12.1.6"),
                // The Wayland backend, the default on Linux (T-256).
                new("Avalonia.Wayland", "12.1.6"),
                new("Avalonia.FreeDesktop", "12.1.6"),
                new("Avalonia.FreeDesktop.AtSpi", "12.1.6"),
                new("Avalonia.Remote.Protocol", "12.1.6"),
            ],
            [ResourcePrefix + "mit-avalonia.txt"]),
        new(
            "ANGLE (Avalonia.Angle.Windows.Natives, av_libglesv2.dll)",
            "2.1.27548.20260419",
            "BSD-3-Clause",
            new Uri("https://chromium.googlesource.com/angle/angle"),
            [new("Avalonia.Angle.Windows.Natives", "2.1.27548.20260419")],
            [ResourcePrefix + "angle.txt"]),
        new(
            "SkiaSharp + Skia (libSkiaSharp)",
            "3.119.4",
            "MIT",
            new Uri("https://github.com/mono/SkiaSharp"),
            [
                new("SkiaSharp", "3.119.4"),
                new("SkiaSharp.NativeAssets.Win32", "3.119.4"),
                new("SkiaSharp.NativeAssets.macOS", "3.119.4"),
                new("SkiaSharp.NativeAssets.Linux", "3.119.4"),
                new("SkiaSharp.NativeAssets.WebAssembly", "3.119.4"),
            ],
            [ResourcePrefix + "skiasharp.txt", ResourcePrefix + "skia-harfbuzz-native-notices.txt"]),
        new(
            "HarfBuzzSharp + HarfBuzz (libHarfBuzzSharp)",
            "8.3.1.3",
            "MIT",
            new Uri("https://github.com/mono/SkiaSharp"),
            [
                new("HarfBuzzSharp", "8.3.1.3"),
                new("HarfBuzzSharp.NativeAssets.Win32", "8.3.1.3"),
                new("HarfBuzzSharp.NativeAssets.macOS", "8.3.1.3"),
                new("HarfBuzzSharp.NativeAssets.Linux", "8.3.1.3"),
                new("HarfBuzzSharp.NativeAssets.WebAssembly", "8.3.1.3"),
            ],
            // The native notices are the same file as SkiaSharp's (Skia, HarfBuzz and their dependencies).
            [ResourcePrefix + "harfbuzzsharp.txt", ResourcePrefix + "skia-harfbuzz-native-notices.txt"]),
        new(
            "CommunityToolkit.Mvvm",
            "8.4.2",
            "MIT",
            new Uri("https://github.com/CommunityToolkit/dotnet"),
            [new("CommunityToolkit.Mvvm", "8.4.2")],
            [ResourcePrefix + "mit-communitytoolkit.txt"]),
        // The ASP.NET Core shared framework (FrameworkReference of LayerPeek.PrusaLink, T-028: the Kestrel web
        // proxy) also brings the Microsoft.Extensions libraries the app uses (DI, logging, HTTP). It is not a NuGet package
        // of the dependency graph but a runtime pack compiled into the executable; its version is that of the .NET runtime.
        new(
            "ASP.NET Core",
            null,
            "MIT",
            new Uri("https://github.com/dotnet/aspnetcore"),
            [
                new("Microsoft.AspNetCore.App.Runtime.win-x64", null),
                new("Microsoft.AspNetCore.App.Runtime.win-arm64", null),
                new("Microsoft.AspNetCore.App.Runtime.osx-arm64", null),
                new("Microsoft.AspNetCore.App.Runtime.linux-x64", null),
            ],
            [ResourcePrefix + "aspnetcore-license.txt", ResourcePrefix + "aspnetcore-third-party-notices.txt"],
            nameof(Strings.LicensesComponentAspNetCore)),
        new(
            ".NET",
            null,
            "MIT",
            new Uri("https://github.com/dotnet/dotnet"),
            [
                new("Microsoft.DotNet.ILCompiler", null),
                new("runtime.win-x64.Microsoft.DotNet.ILCompiler", null),
                // The compiler of the win-arm64 target; the host compiler of a cross-compile on x64 stays win-x64 (T-224).
                new("runtime.win-arm64.Microsoft.DotNet.ILCompiler", null),
                new("runtime.osx-arm64.Microsoft.DotNet.ILCompiler", null),
                // linux-x64 (T-253): the RID of the Linux release (T-264), also the host compiler of every build on Linux.
                new("runtime.linux-x64.Microsoft.DotNet.ILCompiler", null),
            ],
            [ResourcePrefix + "mit-microsoft.txt", ResourcePrefix + "dotnet-third-party-notices.txt"],
            nameof(Strings.LicensesComponentDotNet)),
        new(
            "FFmpeg.AutoGen",
            "9.0.1.1",
            "MIT",
            new Uri("https://github.com/Ruslan-B/FFmpeg.AutoGen"),
            [new("FFmpeg.AutoGen.Abstractions", "9.0.1.1"), new("FFmpeg.AutoGen.Bindings.DynamicallyLinked", "9.0.1.1")],
            [ResourcePrefix + "ffmpeg-autogen.txt"]),
        new(
            "MicroCom.Runtime",
            "0.11.6",
            "MIT",
            new Uri("https://github.com/kekekeks/MicroCom"),
            [new("MicroCom.Runtime", "0.11.6")],
            [ResourcePrefix + "mit-microcom.txt"]),
        // Wayland client bindings of Avalonia.Wayland (T-256), generated from the MIT-licensed Wayland protocol files.
        new(
            "NWayland",
            "0.11.0",
            "MIT",
            new Uri("https://github.com/kekekeks/NWayland"),
            [new("NWayland", "0.11.0")],
            [ResourcePrefix + "mit-nwayland.txt"],
            nameof(Strings.LicensesComponentNWayland)),
        new(
            "Tmds.DBus.Protocol",
            "0.94.1",
            "MIT",
            new Uri("https://github.com/tmds/Tmds.DBus"),
            [new("Tmds.DBus.Protocol", "0.94.1")],
            [ResourcePrefix + "mit-tmds.txt"],
            nameof(Strings.LicensesComponentTmdsDBus)),
        // Installer hooks and updates (T-017); the same licence covers Setup.exe and Update.exe of the installer.
        new(
            "Velopack",
            "1.2.161",
            "MIT",
            new Uri("https://github.com/velopack/velopack"),
            [new("Velopack", "1.2.161")],
            [ResourcePrefix + "mit-velopack.txt"]),
        // Linux only (T-265, user decision 2026-11-29): the AppImage runtime that vpk puts in front of the LayerPeek AppImage
        // (AppImage/type2-runtime, commit 3d17002, MIT) with statically linked libfuse 3.15.0 (LGPL-2.1), squashfuse 0.5.2
        // (BSD-2-Clause), zstd 1.5.6 (BSD-3-Clause), zlib 1.3.1 and musl libc (MIT). The texts are the licence files the
        // runtime names (its LICENSE at the commit, musl COPYRIGHT, libfuse LGPL2.txt, squashfuse LICENSE, zstd LICENSE,
        // zlib LICENSE); the source of the runtime and of libfuse is attached to every Linux release
        // (appimage-runtime-source-<version>-linux.tar.xz, scripts/release-build.ps1). The version is the short commit
        // that the runtime itself reports (--appimage-version), checked against the AppImage by the release build.
        new(
            "AppImage runtime",
            AppImageRuntimeVersion,
            "MIT AND LGPL-2.1-only AND BSD-2-Clause AND BSD-3-Clause AND Zlib",
            new Uri("https://github.com/AppImage/type2-runtime"),
            [],
            [ResourcePrefix + "appimage-runtime.txt"],
            nameof(Strings.LicensesComponentAppImageRuntime)),
        // Icons of the camera overlay (T-081, user decision 2026-10-24): SVG path data copied into
        // Cameras/Overlay/OverlayIcons.axaml, no package and no font; the version is that of the @fluentui/svg-icons package
        // of the repository commit the paths were taken from (82ecf7c, 2026-10-23).
        new(
            "Fluent UI System Icons",
            "1.1.344",
            "MIT",
            new Uri("https://github.com/microsoft/fluentui-system-icons"),
            [],
            [ResourcePrefix + "mit-fluentui-system-icons.txt"]),
        // The default font on macOS (T-223): the six Inter files embedded in Avalonia.Fonts.Inter 12.1.4 (listed above
        // with Avalonia) are Inter 3.019 (name table: "Version 3.019;git-0a5106e0b"); the licence text is LICENSE.txt of
        // the Inter repository at tag v3.19.
        new(
            "Inter",
            "3.019",
            "OFL-1.1",
            new Uri("https://github.com/rsms/inter"),
            [],
            [ResourcePrefix + "ofl-inter.txt"],
            nameof(Strings.LicensesComponentInter)),
        // Windows only (T-202): build/windows/build-ffmpeg.sh links the MinGW-w64 runtime (crt) and winpthreads
        // statically into the FFmpeg DLLs (no libgcc / libwinpthread DLLs). Their notices must be reproduced in binary
        // distributions; the texts are COPYING.MinGW-w64-runtime.txt of mingw-w64-x86_64-crt and COPYING of
        // mingw-w64-x86_64-winpthreads (MSYS2, version 14.0.0.r598.ge3d18511f-1, /mingw64/share/licenses). The GCC runtime
        // (libgcc) is under the GCC Runtime Library Exception, which needs no notice.
        // win-arm64 (T-225): the DLLs are cross-built with llvm-mingw and link its MinGW-w64 runtime (crt with the UCRT
        // glue, winpthreads) the same way; its notices (COPYING.MinGW-w64-runtime.txt and COPYING.winpthreads.txt of the
        // aarch64-w64-mingw32 sysroot) are the same texts. The version per architecture: MinGWRuntimeVersion. Of LLVM
        // only a few compiler-rt builtins are linked (__chkstk, 128-bit division), under
        // Apache-2.0 with LLVM Exceptions, whose exception needs no notice for code embedded by compiling (like libgcc);
        // no libunwind or libc++ (checked with a link map of all four DLLs, 2026-11-15).
        new(
            "MinGW-w64 runtime",
            // A Windows-only entry: the architecture of the process on Windows, elsewhere the x64 value.
            MinGWRuntimeVersion(OperatingSystem.IsWindows()
                ? System.Runtime.InteropServices.RuntimeInformation.ProcessArchitecture
                : System.Runtime.InteropServices.Architecture.X64),
            "ZPL-2.1 AND MIT AND BSD-3-Clause",
            new Uri("https://www.mingw-w64.org/"),
            [],
            [ResourcePrefix + "mingw-w64-runtime.txt", ResourcePrefix + "mingw-w64-winpthreads.txt"],
            nameof(Strings.LicensesComponentMinGW)),
    ];

    /// <summary>
    /// The AppImage runtime of the Linux package (T-265): the short commit of AppImage/type2-runtime it reports, the same as
    /// <c>$script:AppImageRuntime.Commit</c> of scripts/ReleaseTools/ReleaseTools.psm1 (ThirdPartyLicensesTests).
    /// </summary>
    internal const string AppImageRuntimeVersion = "3d17002";

    /// <summary>
    /// The MinGW-w64 runtime in the x64 FFmpeg DLLs (MSYS2 MINGW64, T-202): the version of the toolchain headers
    /// (<c>_mingw_mac.h</c>) with its state when it is not a release (user decision 2026-11-15). It must equal the
    /// <c>MinGW-w64 runtime:</c> line of <c>BUILD.txt</c> of the win-x64 build (ThirdPartyLicensesTests).
    /// </summary>
    internal const string MinGWRuntimeVersionX64 = "15.0.0 (alpha)";

    /// <summary>
    /// The same for the ARM64 FFmpeg DLLs (the pinned llvm-mingw, T-225); checked against <c>BUILD.txt</c> of the
    /// win-arm64 build (build/FFmpeg.Tests.ps1, ThirdPartyLicensesTests).
    /// </summary>
    internal const string MinGWRuntimeVersionArm64 = "15.0.0 (alpha)";

    /// <summary>The MinGW-w64 runtime version in the FFmpeg DLLs of a Windows architecture.</summary>
    internal static string MinGWRuntimeVersion(System.Runtime.InteropServices.Architecture architecture) =>
        architecture == System.Runtime.InteropServices.Architecture.Arm64 ? MinGWRuntimeVersionArm64 : MinGWRuntimeVersionX64;

    /// <summary>
    /// The licence texts of <paramref name="component"/>, separated by a line. Embedded resources are read by their exact
    /// names (no scanning), which is safe under Native AOT.
    /// </summary>
    /// <exception cref="InvalidOperationException">A resource is missing (a build problem, caught by the tests).</exception>
    public static string ReadText(ThirdPartyComponent component)
    {
        ArgumentNullException.ThrowIfNull(component);
        StringBuilder text = new();
        foreach (string resource in component.TextResources)
        {
            if (text.Length > 0)
            {
                text.Append("\n\n").Append('-', 40).Append("\n\n");
            }

            text.Append(ReadResource(resource));
        }

        return text.ToString();
    }

    internal static string ReadResource(string name)
    {
        using Stream stream = typeof(ThirdPartyLicenses).Assembly.GetManifestResourceStream(name)
            ?? throw new InvalidOperationException($"The licence text '{name}' is not embedded.");
        using StreamReader reader = new(stream, Encoding.UTF8);
        return reader.ReadToEnd();
    }

    /// <summary>The platforms with an FFmpeg build of their own (its script, note and source archive).</summary>
    internal enum FFmpegBuildPlatform
    {
        Windows,
        MacOS,
        Linux,
    }

    /// <summary>FFmpeg (LGPL, dynamically linked native libraries next to the application).</summary>
    internal static class FFmpeg
    {
        /// <summary>The FFmpeg build of the running platform.</summary>
        public static FFmpegBuildPlatform CurrentPlatform =>
            OperatingSystem.IsMacOS() ? FFmpegBuildPlatform.MacOS
            : OperatingSystem.IsLinux() ? FFmpegBuildPlatform.Linux
            : FFmpegBuildPlatform.Windows;

        public const string License = "LGPL-3.0-or-later";

        /// <summary>Licence text shipped next to the FFmpeg DLLs by <c>build/FFmpeg.targets</c>.</summary>
        public const string LicenseFileName = "FFmpeg-LICENSE.txt";

        public static Uri SourceUri { get; } = new("https://ffmpeg.org/download.html");

        /// <summary>
        /// The official source tarball the libraries of all platforms are built from (macOS since T-026, Windows since
        /// T-202, Linux since T-262); must equal <c>LayerPeekFFmpegSourceUrl</c> in <c>build/FFmpeg.targets</c> (checked by a test).
        /// </summary>
        public static Uri SourceTarballUri { get; } = new("https://ffmpeg.org/releases/ffmpeg-9.0.2.tar.xz");

        /// <summary>Path of the build script of a platform in the repository.</summary>
        internal static string BuildScriptPath(FFmpegBuildPlatform platform) => $"build/{OsFolder(platform)}/build-ffmpeg.sh";

        /// <summary>The folder of a platform under <c>build/</c>, also the OS part of the source archive name.</summary>
        internal static string OsFolder(FFmpegBuildPlatform platform) => platform switch
        {
            FFmpegBuildPlatform.MacOS => "macos",
            FFmpegBuildPlatform.Linux => "linux",
            _ => "windows",
        };

        /// <summary>
        /// macOS: the build script with the exact configure line (part of the corresponding source), at the release tag of
        /// this application version (user decision 2026-10-29: the tag, not a branch, so the link shows the script the
        /// shipped libraries were really built with).
        /// </summary>
        public static Uri MacOSBuildScriptsUri { get; } =
            BuildScriptUri(Windows.AboutViewModel.ProductVersion(typeof(ThirdPartyLicenses).Assembly), FFmpegBuildPlatform.MacOS);

        /// <summary>Windows (T-202): the build script, like <see cref="MacOSBuildScriptsUri"/>.</summary>
        public static Uri WindowsBuildScriptsUri { get; } =
            BuildScriptUri(Windows.AboutViewModel.ProductVersion(typeof(ThirdPartyLicenses).Assembly), FFmpegBuildPlatform.Windows);

        /// <summary>Linux (T-262): the build script, like <see cref="MacOSBuildScriptsUri"/>.</summary>
        public static Uri LinuxBuildScriptsUri { get; } =
            BuildScriptUri(Windows.AboutViewModel.ProductVersion(typeof(ThirdPartyLicenses).Assembly), FFmpegBuildPlatform.Linux);

        /// <summary>The build script link of <paramref name="platform"/>.</summary>
        public static Uri BuildScriptsUri(FFmpegBuildPlatform platform) => platform switch
        {
            FFmpegBuildPlatform.MacOS => MacOSBuildScriptsUri,
            FFmpegBuildPlatform.Linux => LinuxBuildScriptsUri,
            _ => WindowsBuildScriptsUri,
        };

        /// <summary>
        /// The build script of a platform at the release tag <c>v&lt;version&gt;</c> (the tag format of
        /// <c>scripts/release.ps1</c>, <c>ConvertTo-ReleaseTag</c>); <paramref name="productVersion"/> as returned by
        /// <see cref="Windows.AboutViewModel.ProductVersion"/> ("1.2.0", without the source revision).
        /// </summary>
        internal static Uri BuildScriptUri(string productVersion, FFmpegBuildPlatform platform)
        {
            ArgumentException.ThrowIfNullOrWhiteSpace(productVersion);
            string repository = Windows.AboutViewModel.RepositoryUri.AbsoluteUri.TrimEnd('/');
            return new Uri($"{repository}/blob/v{Uri.EscapeDataString(productVersion)}/{BuildScriptPath(platform)}");
        }

        /// <summary>
        /// The FFmpeg source attached to the release of <paramref name="productVersion"/> (T-199, LGPL: the exact source of the
        /// libraries of the platform with how they were built); the name is that of <c>Get-FFmpegSourceFileName</c> in
        /// <c>scripts/ReleaseTools/ReleaseTools.psm1</c> (checked by a test).
        /// </summary>
        internal static string SourceArchiveFileName(string productVersion, FFmpegBuildPlatform platform)
        {
            ArgumentException.ThrowIfNullOrWhiteSpace(productVersion);
            return $"ffmpeg-source-{productVersion}-{OsFolder(platform)}.tar.xz";
        }

        /// <summary>
        /// Download address of <see cref="SourceArchiveFileName"/> in the GitHub release <c>v&lt;version&gt;</c> (the tag
        /// format of <c>scripts/release.ps1</c>, like <see cref="BuildScriptUri"/>).
        /// </summary>
        internal static Uri SourceArchiveUri(string productVersion, FFmpegBuildPlatform platform)
        {
            string name = SourceArchiveFileName(productVersion, platform);
            string repository = Windows.AboutViewModel.RepositoryUri.AbsoluteUri.TrimEnd('/');
            return new Uri($"{repository}/releases/download/v{Uri.EscapeDataString(productVersion)}/{Uri.EscapeDataString(name)}");
        }
    }
}
