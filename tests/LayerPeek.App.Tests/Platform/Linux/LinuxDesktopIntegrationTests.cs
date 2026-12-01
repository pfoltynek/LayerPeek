using LayerPeek.App.Installer;
using LayerPeek.App.Platform.Linux;

using Microsoft.Extensions.Logging.Abstractions;

namespace LayerPeek.App.Tests.Platform.Linux;

/// <summary>
/// T-264: the application menu entry of the AppImage (written into a stand-in XDG data home, never the user's): the two
/// .desktop files of the AppImage with Exec / TryExec at the .AppImage and the marker, the icons, removal of only the app's
/// own entries, following a moved AppImage and the offer marker; the quoting of Exec; the installation check of Velopack's
/// Linux locator.
/// </summary>
public sealed class LinuxDesktopIntegrationTests : IDisposable
{
    private const string LinuxPathsOnly = "System.IO.Path parses Linux paths only on Unix.";

    private readonly string _root = TestDirectories.NewDirectoryPath();

    public void Dispose() => TestDirectories.Delete(_root);

    [Fact]
    public void ExecStartsTheAppImageQuotedForTheDesktopEntrySpecification()
    {
        Assert.Equal("\"/home/u/Applications/LayerPeek.AppImage\"", LinuxDesktopIntegration.QuoteExecArgument("/home/u/Applications/LayerPeek.AppImage"));
        Assert.Equal("\"/home/u/My Apps/LayerPeek.AppImage\"", LinuxDesktopIntegration.QuoteExecArgument("/home/u/My Apps/LayerPeek.AppImage"));
        // Inside quotes " ` $ \ get a backslash, which the string value of the file doubles; % is a field code.
        Assert.Equal("\"/a\\\\\"b\\\\`c\\\\$d\\\\\\\\e%%f\"", LinuxDesktopIntegration.QuoteExecArgument("/a\"b`c$d\\e%f"));
    }

    [Fact]
    public void TheEntryOfTheAppImageReplacesExecAndKeepsEverythingElse()
    {
        string entry = "[Desktop Entry]\nType=Application\nName=LayerPeek\nExec=LayerPeek\nIcon=LayerPeek\nTryExec=old\nCategories=Utility;\n";

        string written = LinuxDesktopIntegration.ForAppImage(entry, "/home/u/Apps/LayerPeek.AppImage");

        Assert.Equal(
            "[Desktop Entry]\nType=Application\nName=LayerPeek\nIcon=LayerPeek\nCategories=Utility;\n"
            + "Exec=\"/home/u/Apps/LayerPeek.AppImage\"\nTryExec=/home/u/Apps/LayerPeek.AppImage\nX-LayerPeek-AppImage=/home/u/Apps/LayerPeek.AppImage\n",
            written);
        Assert.Equal("/home/u/Apps/LayerPeek.AppImage", LinuxDesktopIntegration.MarkerOf(written));
        Assert.Null(LinuxDesktopIntegration.MarkerOf(entry));
        // Rewritten for another path: one Exec, one marker.
        string moved = LinuxDesktopIntegration.ForAppImage(written, "/opt/x/LayerPeek.AppImage");
        Assert.Single(moved.Split('\n'), static line => line.StartsWith("Exec=", StringComparison.Ordinal));
        Assert.Equal("/opt/x/LayerPeek.AppImage", LinuxDesktopIntegration.MarkerOf(moved));
    }

    [Fact]
    public void TheKeysGoIntoTheMainGroupBeforeAnotherGroup()
    {
        string entry = "[Desktop Entry]\nName=LayerPeek\nExec=LayerPeek\n\n[Desktop Action New]\nName=New\nExec=LayerPeek --new\n";

        string written = LinuxDesktopIntegration.ForAppImage(entry, "/a/L.AppImage");

        Assert.Equal(
            "[Desktop Entry]\nName=LayerPeek\nExec=\"/a/L.AppImage\"\nTryExec=/a/L.AppImage\nX-LayerPeek-AppImage=/a/L.AppImage\n\n[Desktop Action New]\nName=New\nExec=LayerPeek --new\n",
            written);
    }

    [Fact]
    public void AddWritesBothEntriesAndTheIconsAndRemoveTakesThemAway()
    {
        Assert.SkipWhen(OperatingSystem.IsWindows(), LinuxPathsOnly);
        LinuxDesktopIntegration integration = Create("/home/u/Applications/LayerPeek.AppImage");

        Assert.False(integration.IsAdded);
        Assert.True(integration.Add());

        Assert.True(integration.IsAdded);
        string desktop = File.ReadAllText(Path.Combine(integration.ApplicationsFolder, LinuxDesktopIntegration.DesktopFileName));
        Assert.Contains("Exec=\"/home/u/Applications/LayerPeek.AppImage\"\n", desktop, StringComparison.Ordinal);
        Assert.Contains("StartupWMClass=LayerPeek\n", desktop, StringComparison.Ordinal);
        string mini = File.ReadAllText(Path.Combine(integration.ApplicationsFolder, LinuxDesktopIntegration.MiniPreviewDesktopFileName));
        Assert.Contains("NoDisplay=true\n", mini, StringComparison.Ordinal);
        Assert.Contains("X-LayerPeek-AppImage=/home/u/Applications/LayerPeek.AppImage\n", mini, StringComparison.Ordinal);
        Assert.Equal("png48", File.ReadAllText(Path.Combine(integration.IconsFolder, "48x48", "apps", "LayerPeek.png")));
        Assert.Equal("svg", File.ReadAllText(Path.Combine(integration.IconsFolder, "scalable", "apps", "LayerPeek.svg")));
        // Only the icons of the app, not other files of its theme folders.
        Assert.False(File.Exists(Path.Combine(integration.IconsFolder, "48x48", "apps", "other.png")));
        Assert.Empty(Directory.GetFiles(integration.ApplicationsFolder, "*.layerpeek-tmp"));

        Assert.True(integration.Remove());

        Assert.False(integration.IsAdded);
        Assert.Empty(Directory.GetFiles(integration.ApplicationsFolder));
        Assert.Empty(Directory.GetFiles(integration.IconsFolder, "*", SearchOption.AllDirectories));
    }

    [Fact]
    public void AnEntryTheAppDidNotWriteIsNeverChangedOrRemoved()
    {
        Assert.SkipWhen(OperatingSystem.IsWindows(), LinuxPathsOnly);
        LinuxDesktopIntegration integration = Create("/home/u/LayerPeek.AppImage");
        Directory.CreateDirectory(integration.ApplicationsFolder);
        string foreign = Path.Combine(integration.ApplicationsFolder, LinuxDesktopIntegration.DesktopFileName);
        File.WriteAllText(foreign, "[Desktop Entry]\nName=LayerPeek\nExec=/opt/layerpeek/LayerPeek\n");
        string icon = Path.Combine(integration.IconsFolder, "48x48", "apps", "LayerPeek.png");
        Directory.CreateDirectory(Path.GetDirectoryName(icon)!);
        File.WriteAllText(icon, "their icon");

        Assert.False(integration.IsAdded);
        Assert.False(integration.UpdateIfMoved());
        Assert.True(integration.Remove());

        Assert.Equal("[Desktop Entry]\nName=LayerPeek\nExec=/opt/layerpeek/LayerPeek\n", File.ReadAllText(foreign));
        Assert.Equal("their icon", File.ReadAllText(icon));
    }

    [Fact]
    public void TheEntryFollowsAMovedAppImage()
    {
        Assert.SkipWhen(OperatingSystem.IsWindows(), LinuxPathsOnly);
        Assert.True(Create("/home/u/Downloads/LayerPeek.AppImage").Add());
        LinuxDesktopIntegration moved = Create("/home/u/Applications/LayerPeek.AppImage");

        Assert.True(moved.UpdateIfMoved());
        Assert.False(moved.UpdateIfMoved());

        foreach (string name in new[] { LinuxDesktopIntegration.DesktopFileName, LinuxDesktopIntegration.MiniPreviewDesktopFileName })
        {
            string entry = File.ReadAllText(Path.Combine(moved.ApplicationsFolder, name));
            Assert.Contains("Exec=\"/home/u/Applications/LayerPeek.AppImage\"\n", entry, StringComparison.Ordinal);
            Assert.DoesNotContain("Downloads", entry, StringComparison.Ordinal);
        }
    }

    [Fact]
    public void TheOfferIsRecordedOnce()
    {
        Assert.SkipWhen(OperatingSystem.IsWindows(), LinuxPathsOnly);
        LinuxDesktopIntegration integration = Create("/home/u/LayerPeek.AppImage");

        Assert.False(integration.WasOffered);
        integration.MarkOffered();

        Assert.True(integration.WasOffered);
        Assert.True(Create("/home/u/other/LayerPeek.AppImage").WasOffered);
    }

    [Fact]
    public void AnAppImageOfVelopackIsAnInstallationOnlyWhileItsFileExists()
    {
        Assert.SkipWhen(OperatingSystem.IsWindows(), LinuxPathsOnly);
        const string Executable = "/tmp/.mount_LayerPabc/usr/bin/LayerPeek";
        const string AppImage = "/home/u/Applications/LayerPeek.AppImage";
        HashSet<string> files = ["/tmp/.mount_LayerPabc/usr/bin/UpdateNix", "/tmp/.mount_LayerPabc/usr/bin/sq.version", AppImage];

        Assert.True(VelopackInstallation.IsInstalledLinux(Executable, AppImage, files.Contains));
        // No APPIMAGE (an extracted copy, a development build), a deleted file, no updater or manifest, not in usr/bin.
        Assert.False(VelopackInstallation.IsInstalledLinux(Executable, null, files.Contains));
        Assert.False(VelopackInstallation.IsInstalledLinux(Executable, "relative.AppImage", files.Contains));
        Assert.False(VelopackInstallation.IsInstalledLinux(Executable, "/home/u/gone.AppImage", files.Contains));
        Assert.False(VelopackInstallation.IsInstalledLinux(Executable, AppImage, path => files.Contains(path) && !path.EndsWith("UpdateNix", StringComparison.Ordinal)));
        Assert.False(VelopackInstallation.IsInstalledLinux(Executable, AppImage, path => files.Contains(path) && !path.EndsWith("sq.version", StringComparison.Ordinal)));
        Assert.False(VelopackInstallation.IsInstalledLinux("/home/u/src/LayerPeek/bin/LayerPeek", AppImage, static _ => true));
        Assert.False(VelopackInstallation.IsInstalledLinux(null, AppImage, files.Contains));
    }

    [Fact]
    public void OnLinuxVelopackRunsOnlyInAnAppImage()
    {
        Assert.SkipWhen(OperatingSystem.IsWindows(), LinuxPathsOnly);
        HashSet<string> files = ["/m/usr/bin/UpdateNix", "/m/usr/bin/sq.version", "/home/u/LayerPeek.AppImage"];
        int runs = 0;

        Assert.Null(VelopackStartup.Run([], "/m/usr/bin/LayerPeek", files.Contains, _ => runs++, out Exception? failure,
            (executable, exists) => VelopackInstallation.IsInstalledLinux(executable, "/home/u/LayerPeek.AppImage", exists)));
        Assert.Equal(1, runs);
        Assert.Null(failure);
        Assert.Null(VelopackStartup.Run([], "/m/usr/bin/LayerPeek", files.Contains, _ => runs++, out _,
            static (executable, exists) => VelopackInstallation.IsInstalledLinux(executable, null, exists)));
        Assert.Equal(1, runs);
    }

    /// <summary>An integration over a stand-in AppDir (two .desktop files and three icons) and data home under the test root.</summary>
    private LinuxDesktopIntegration Create(string appImage)
    {
        string appDir = Path.Combine(_root, "AppDir");
        string applications = Path.Combine(appDir, "usr", "share", "applications");
        if (!Directory.Exists(applications))
        {
            Directory.CreateDirectory(applications);
            File.WriteAllText(Path.Combine(applications, "LayerPeek.desktop"), "[Desktop Entry]\nType=Application\nName=LayerPeek\nExec=LayerPeek\nIcon=LayerPeek\nStartupWMClass=LayerPeek\n");
            File.WriteAllText(Path.Combine(applications, "LayerPeek.MiniPreview.desktop"), "[Desktop Entry]\nType=Application\nName=LayerPeek\nExec=LayerPeek\nIcon=LayerPeek\nStartupWMClass=LayerPeek.MiniPreview\nNoDisplay=true\n");
            string icons = Path.Combine(appDir, "usr", "share", "icons", "hicolor");
            Directory.CreateDirectory(Path.Combine(icons, "48x48", "apps"));
            Directory.CreateDirectory(Path.Combine(icons, "scalable", "apps"));
            File.WriteAllText(Path.Combine(icons, "48x48", "apps", "LayerPeek.png"), "png48");
            File.WriteAllText(Path.Combine(icons, "48x48", "apps", "other.png"), "not ours");
            File.WriteAllText(Path.Combine(icons, "scalable", "apps", "LayerPeek.svg"), "svg");
        }

        return new LinuxDesktopIntegration(appImage, appDir, Path.Combine(_root, "data-home"), Path.Combine(_root, "app-data"), NullLogger<LinuxDesktopIntegration>.Instance);
    }
}
