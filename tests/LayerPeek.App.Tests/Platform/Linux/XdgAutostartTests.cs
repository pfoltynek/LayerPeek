using LayerPeek.App.Composition;
using LayerPeek.App.Platform;
using LayerPeek.App.Platform.Linux;

using Microsoft.Extensions.Logging.Abstractions;

namespace LayerPeek.App.Tests.Platform.Linux;

/// <summary>
/// T-266: the start after login on Linux (Desktop Application Autostart Specification): the entry starts the .AppImage file
/// (quoted Exec), is enabled for GNOME and never hidden, carries the marker of the app; switching off removes only the app's
/// own entry; a switched-off or foreign entry is no "on"; a moved AppImage is followed. Who gets which autostart: the test
/// mode its stand-in folder, production only the AppImage, a development build the disabled option, a test host nothing.
/// </summary>
public sealed class XdgAutostartTests : IDisposable
{
    private const string LinuxPathsOnly = "System.IO.Path parses Linux paths only on Unix.";
    private const string AppImage = "/home/u/Applications/LayerPeek 1.2.AppImage";

    private static readonly NullLogger<XdgAutostart> Logger = new();

    private readonly string _root = TestDirectories.NewDirectoryPath();

    public void Dispose() => TestDirectories.Delete(_root);

    [Fact]
    public void TheEntryStartsTheAppImageAndIsEnabledForEveryDesktop()
    {
        string entry = XdgAutostart.Entry(AppImage);

        Assert.StartsWith("[Desktop Entry]\nType=Application\nName=LayerPeek\n", entry, StringComparison.Ordinal);
        Assert.Contains("\nExec=\"/home/u/Applications/LayerPeek 1.2.AppImage\"\n", entry, StringComparison.Ordinal);
        Assert.Contains("\nTryExec=/home/u/Applications/LayerPeek 1.2.AppImage\n", entry, StringComparison.Ordinal);
        Assert.Contains("\nX-GNOME-Autostart-enabled=true\n", entry, StringComparison.Ordinal);
        Assert.Contains("\nIcon=LayerPeek\n", entry, StringComparison.Ordinal);
        Assert.DoesNotContain("Hidden", entry, StringComparison.Ordinal);
        Assert.Equal(AppImage, LinuxDesktopIntegration.MarkerOf(entry));
        Assert.False(XdgAutostart.IsSwitchedOff(entry));
        Assert.True(XdgAutostart.IsSwitchedOff(entry + "Hidden=true\n"));
        Assert.True(XdgAutostart.IsSwitchedOff(entry.Replace("X-GNOME-Autostart-enabled=true", "X-GNOME-Autostart-enabled=false", StringComparison.Ordinal)));
    }

    [Fact]
    public void SwitchingOnWritesTheEntryAndOffRemovesIt()
    {
        Assert.SkipWhen(OperatingSystem.IsWindows(), LinuxPathsOnly);
        XdgAutostart autostart = new(Path.Combine(_root, "autostart"), AppImage, Logger);
        Assert.False(autostart.IsEnabled());
        Assert.Equal(AutostartState.Off, autostart.QueryState());

        autostart.SetEnabled(true);

        Assert.True(autostart.IsEnabled());
        Assert.Equal(XdgAutostart.Entry(AppImage), File.ReadAllText(autostart.FilePath));
        Assert.Equal(["LayerPeek.desktop"], Directory.EnumerateFiles(Path.Combine(_root, "autostart")).Select(Path.GetFileName));

        autostart.SetEnabled(false);
        Assert.False(File.Exists(autostart.FilePath));
        Assert.False(autostart.IsEnabled());
        // Off again: nothing to remove.
        autostart.SetEnabled(false);
    }

    [Fact]
    public void AnEntryOfSomeoneElseOrSwitchedOffByTheDesktopIsNotOnAndIsKept()
    {
        Assert.SkipWhen(OperatingSystem.IsWindows(), LinuxPathsOnly);
        XdgAutostart autostart = new(Path.Combine(_root, "autostart"), AppImage, Logger);
        Directory.CreateDirectory(Path.Combine(_root, "autostart"));
        File.WriteAllText(autostart.FilePath, "[Desktop Entry]\nName=LayerPeek\nExec=/opt/layerpeek/LayerPeek\n");

        Assert.Equal(AutostartState.Unknown, autostart.QueryState());
        Assert.False(autostart.IsEnabled());
        autostart.SetEnabled(false);
        Assert.True(File.Exists(autostart.FilePath));

        // GNOME Tweaks / KDE switch an entry off with these keys: off, and not turned on again by a moved AppImage.
        File.WriteAllText(autostart.FilePath, XdgAutostart.Entry("/old/LayerPeek.AppImage").Replace("X-GNOME-Autostart-enabled=true", "X-GNOME-Autostart-enabled=false", StringComparison.Ordinal));
        Assert.Equal(AutostartState.Off, autostart.QueryState());
        Assert.False(autostart.UpdateIfMoved());
    }

    [Fact]
    public void TheEntryFollowsAMovedAppImage()
    {
        Assert.SkipWhen(OperatingSystem.IsWindows(), LinuxPathsOnly);
        string folder = Path.Combine(_root, "autostart");
        new XdgAutostart(folder, "/home/u/Downloads/LayerPeek.AppImage", Logger).SetEnabled(true);
        XdgAutostart moved = new(folder, AppImage, Logger);

        Assert.True(moved.UpdateIfMoved());
        Assert.False(moved.UpdateIfMoved());
        Assert.Equal(XdgAutostart.Entry(AppImage), File.ReadAllText(moved.FilePath));
        Assert.False(new XdgAutostart(Path.Combine(_root, "none"), AppImage, Logger).UpdateIfMoved());
    }

    [Fact]
    public void OnlyTheAppImageGetsTheAutostartAndTheTestModeItsStandIn()
    {
        Assert.SkipWhen(OperatingSystem.IsWindows(), LinuxPathsOnly);
        const string Mounted = "/tmp/.mount_LayerPx/usr/bin/LayerPeek";
        HashSet<string> files = ["/tmp/.mount_LayerPx/usr/bin/UpdateNix", "/tmp/.mount_LayerPx/usr/bin/sq.version", AppImage];

        // Production: the AppImage gets the entry starting the .AppImage file in ~/.config/autostart.
        AutostartOption installed = AppServices.CreateLinuxAutostart(AppEnvironment.Production, Logger, Mounted, AppImage, files.Contains);
        XdgAutostart production = Assert.IsType<XdgAutostart>(installed.Autostart);
        Assert.Equal(AppImage, production.Executable);
        Assert.Equal(Path.Combine(AppEnvironment.Production.AutostartDirectory(), "LayerPeek.desktop"), production.FilePath);
        Assert.EndsWith("/autostart/LayerPeek.desktop", production.FilePath, StringComparison.Ordinal);

        // A development build: the option is shown disabled with the reason.
        Assert.Equal(new AutostartOption(null, NeedsInstallation: true), AppServices.CreateLinuxAutostart(AppEnvironment.Production, Logger, "/home/u/src/LayerPeek/bin/LayerPeek", null, files.Contains));
        // A test host: nothing.
        Assert.Equal(new AutostartOption(null), AppServices.CreateLinuxAutostart(AppEnvironment.Production, Logger, "/usr/share/dotnet/dotnet", AppImage, files.Contains));

    }

#if DEBUG
    [Fact]
    public void TheTestModeUsesItsStandInFolder()
    {
        Assert.SkipWhen(OperatingSystem.IsWindows(), LinuxPathsOnly);

        // The test mode (Debug only): its stand-in folder, never the user's, also outside an AppImage.
        AutostartOption test = AppServices.CreateLinuxAutostart(AppEnvironment.ForTests(_root), Logger, "/home/u/src/LayerPeek/bin/LayerPeek", null, static _ => false);
        XdgAutostart standIn = Assert.IsType<XdgAutostart>(test.Autostart);
        Assert.Equal(Path.Combine(_root, AppEnvironment.TestAutostartFolderName, "LayerPeek.desktop"), standIn.FilePath);
    }
#endif
}
