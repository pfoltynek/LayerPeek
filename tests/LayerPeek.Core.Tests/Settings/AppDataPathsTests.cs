using LayerPeek.Core.Settings;

namespace LayerPeek.Core.Tests.Settings;

public class AppDataPathsTests
{
    [Fact]
    public void DefaultDirectoryIsPlatformSpecificAppDataFolder()
    {
        string directory = AppDataPaths.GetDefaultDirectory();

        Assert.True(Path.IsPathFullyQualified(directory));
        Assert.Equal(AppDataPaths.AppFolderName, Path.GetFileName(directory));

        if (OperatingSystem.IsWindows())
        {
            Assert.Equal(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), Path.GetDirectoryName(directory));
        }
        else if (OperatingSystem.IsMacOS())
        {
            string expected = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Library", "Application Support");
            Assert.Equal(expected, Path.GetDirectoryName(directory));
        }
        else if (OperatingSystem.IsLinux())
        {
            Assert.Equal(Linux(XdgDirectories.DataHome), directory);
        }
    }

    [Fact]
    public void SettingsLiveInTheDataFolderExceptOnLinux()
    {
        string directory = AppDataPaths.GetDefaultSettingsDirectory();

        Assert.True(Path.IsPathFullyQualified(directory));
        // T-255: on Linux settings.json goes to $XDG_CONFIG_HOME/LayerPeek, the other data to $XDG_DATA_HOME/LayerPeek.
        Assert.Equal(OperatingSystem.IsLinux() ? Linux(XdgDirectories.ConfigHome) : AppDataPaths.GetDefaultDirectory(), directory);
    }

    [Fact]
    public void DefaultLogDirectoryIsTheStandardLogFolderOfTheOs()
    {
        string directory = AppDataPaths.GetDefaultLogDirectory();

        Assert.True(Path.IsPathFullyQualified(directory));
        if (OperatingSystem.IsWindows())
        {
            // Local, not roaming.
            string expected = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), AppDataPaths.AppFolderName, "logs");
            Assert.Equal(expected, directory);
        }
        else if (OperatingSystem.IsMacOS())
        {
            string expected = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Library", "Logs", AppDataPaths.AppFolderName);
            Assert.Equal(expected, directory);
        }
        else if (OperatingSystem.IsLinux())
        {
            Assert.Equal(Path.Combine(Linux(XdgDirectories.StateHome), "logs"), directory);
        }

        // Never next to settings.json.
        Assert.False(directory.StartsWith(AppDataPaths.GetDefaultDirectory(), StringComparison.OrdinalIgnoreCase));
    }

    [Fact]
    public void DefaultCacheDirectoryIsTheStandardCacheFolderOfTheOs()
    {
        string directory = AppDataPaths.GetDefaultCacheDirectory();

        Assert.True(Path.IsPathFullyQualified(directory));
        if (OperatingSystem.IsWindows())
        {
            // Local, not roaming (T-154: images, never synchronized with the profile).
            Assert.Equal(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), AppDataPaths.AppFolderName, "cache"), directory);
        }
        else if (OperatingSystem.IsMacOS())
        {
            Assert.Equal(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Library", "Caches", AppDataPaths.AppFolderName), directory);
        }
        else if (OperatingSystem.IsLinux())
        {
            Assert.Equal(Linux(XdgDirectories.CacheHome), directory);
        }

        Assert.False(directory.StartsWith(AppDataPaths.GetDefaultDirectory(), StringComparison.OrdinalIgnoreCase));
    }

    [Theory]
    [InlineData(XdgDirectories.ConfigHome, ".config")]
    [InlineData(XdgDirectories.DataHome, ".local/share")]
    [InlineData(XdgDirectories.CacheHome, ".cache")]
    [InlineData(XdgDirectories.StateHome, ".local/state")]
    public void LinuxFoldersDefaultToTheHomeWithoutTheVariable(string variable, string relative)
    {
        string home = Path.Combine(Path.GetTempPath(), "home", "maker");

        // Built with the separator of the running OS, so the test runs on every OS.
        string expected = Path.Combine([home, .. relative.Split('/'), "LayerPeek"]);

        Assert.Equal(expected, AppDataPaths.LinuxDirectory(variable, static _ => null, home));
        Assert.Equal(expected, AppDataPaths.LinuxDirectory(variable, static _ => "", home));
    }

    [Fact]
    public void LinuxFoldersFollowAnAbsoluteVariableAndIgnoreARelativeOne()
    {
        string home = Path.Combine(Path.GetTempPath(), "home", "maker");
        string custom = Path.Combine(Path.GetTempPath(), "xdg", "config");

        Assert.Equal(Path.Combine(custom, "LayerPeek"), AppDataPaths.LinuxDirectory(XdgDirectories.ConfigHome, v => v == XdgDirectories.ConfigHome ? custom : null, home));
        // The specification: a relative path is invalid and is ignored.
        Assert.Equal(Path.Combine(home, ".config", "LayerPeek"), AppDataPaths.LinuxDirectory(XdgDirectories.ConfigHome, static _ => "relative/config", home));
    }

    [Fact]
    public void LinuxFoldersNeedAnAbsoluteHome() =>
        Assert.Throws<InvalidOperationException>(() => AppDataPaths.LinuxDirectory(XdgDirectories.DataHome, static _ => null, ""));

    private static string Linux(string variable) =>
        AppDataPaths.LinuxDirectory(variable, Environment.GetEnvironmentVariable, Environment.GetFolderPath(Environment.SpecialFolder.UserProfile));
}
