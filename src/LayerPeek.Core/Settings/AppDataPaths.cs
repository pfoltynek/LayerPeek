namespace LayerPeek.Core.Settings;

/// <summary>
/// Per-user application data location:
/// <c>%APPDATA%\LayerPeek</c> on Windows, <c>~/Library/Application Support/LayerPeek</c> on macOS,
/// <c>$XDG_DATA_HOME/LayerPeek</c> (<c>~/.local/share/LayerPeek</c>) on Linux (T-254); settings
/// (<see cref="GetDefaultSettingsDirectory"/>, on Linux <c>$XDG_CONFIG_HOME/LayerPeek</c>), logs
/// (<see cref="GetDefaultLogDirectory"/>) and caches (<see cref="GetDefaultCacheDirectory"/>) may live elsewhere.
/// </summary>
public static class AppDataPaths
{
    public const string AppFolderName = "LayerPeek";

    /// <exception cref="InvalidOperationException">The OS does not provide a per-user data folder.</exception>
    public static string GetDefaultDirectory()
    {
        if (OperatingSystem.IsLinux())
        {
            return Linux(XdgDirectories.DataHome);
        }

        // Built explicitly on macOS: SpecialFolder.ApplicationData maps to ~/.config there.
        string root = OperatingSystem.IsMacOS()
            ? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), "Library", "Application Support")
            : Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData);

        if (!Path.IsPathFullyQualified(root))
        {
            throw new InvalidOperationException("The per-user application data folder is not available.");
        }

        return Path.Combine(root, AppFolderName);
    }

    /// <summary>
    /// The folder of <c>settings.json</c>: on Linux <c>$XDG_CONFIG_HOME/LayerPeek</c> (<c>~/.config/LayerPeek</c>, T-254),
    /// apart from the other data; on Windows and macOS the data folder (<see cref="GetDefaultDirectory"/>).
    /// </summary>
    /// <exception cref="InvalidOperationException">The OS does not provide a per-user folder for settings.</exception>
    public static string GetDefaultSettingsDirectory() =>
        OperatingSystem.IsLinux() ? Linux(XdgDirectories.ConfigHome) : GetDefaultDirectory();

    /// <summary>
    /// The standard per-user log folder of the OS (T-024): <c>%LOCALAPPDATA%\LayerPeek\logs</c> on Windows (logs
    /// stay on the machine, never roam), <c>~/Library/Logs/LayerPeek</c> on macOS (where Console.app looks),
    /// <c>$XDG_STATE_HOME/LayerPeek/logs</c> (<c>~/.local/state/LayerPeek/logs</c>) on Linux (T-254).
    /// </summary>
    /// <exception cref="InvalidOperationException">The OS does not provide a per-user folder for logs.</exception>
    public static string GetDefaultLogDirectory()
    {
        if (OperatingSystem.IsLinux())
        {
            return Path.Combine(Linux(XdgDirectories.StateHome), "logs");
        }

        if (OperatingSystem.IsMacOS())
        {
            return Path.Combine(FullyQualified(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile)), "Library", "Logs", AppFolderName);
        }

        return Path.Combine(FullyQualified(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData)), AppFolderName, "logs");
    }

    /// <summary>
    /// The standard per-user cache folder of the OS (T-154: images of notifications, last camera frames; anything there may
    /// be deleted): <c>%LOCALAPPDATA%\LayerPeek\cache</c> on Windows (never roams), <c>~/Library/Caches/LayerPeek</c> on macOS,
    /// <c>$XDG_CACHE_HOME/LayerPeek</c> (<c>~/.cache/LayerPeek</c>) on Linux (T-254).
    /// </summary>
    /// <exception cref="InvalidOperationException">The OS does not provide a per-user folder for it.</exception>
    public static string GetDefaultCacheDirectory()
    {
        if (OperatingSystem.IsLinux())
        {
            return Linux(XdgDirectories.CacheHome);
        }

        if (OperatingSystem.IsMacOS())
        {
            return Path.Combine(FullyQualified(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile)), "Library", "Caches", AppFolderName);
        }

        return Path.Combine(FullyQualified(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData)), AppFolderName, "cache");
    }

    /// <summary>
    /// Linux (T-265): the XDG data home itself (<c>$XDG_DATA_HOME</c>, <c>~/.local/share</c>), where the application menu
    /// entry of the AppImage (<c>applications/</c>) and its icons (<c>icons/hicolor/</c>) go.
    /// </summary>
    /// <exception cref="InvalidOperationException">The home folder is not available.</exception>
    public static string GetDefaultDesktopDataHome() =>
        XdgDirectories.BaseDirectory(XdgDirectories.DataHome, Environment.GetEnvironmentVariable, Environment.GetFolderPath(Environment.SpecialFolder.UserProfile));

    /// <summary>
    /// Linux (T-266): the autostart folder of the Desktop Application Autostart Specification, <c>$XDG_CONFIG_HOME/autostart</c>
    /// (<c>~/.config/autostart</c>).
    /// </summary>
    /// <exception cref="InvalidOperationException">The home folder is not available.</exception>
    public static string GetDefaultAutostartDirectory() =>
        Path.Combine(XdgDirectories.BaseDirectory(XdgDirectories.ConfigHome, Environment.GetEnvironmentVariable, Environment.GetFolderPath(Environment.SpecialFolder.UserProfile)), "autostart");

    /// <summary>The folder of the app under an XDG base directory of this process (<see cref="LinuxDirectory"/>).</summary>
    private static string Linux(string variable) =>
        LinuxDirectory(variable, Environment.GetEnvironmentVariable, Environment.GetFolderPath(Environment.SpecialFolder.UserProfile));

    /// <summary>
    /// The folder of the app under the XDG base directory <paramref name="variable"/> (T-254): its value when absolute,
    /// otherwise the default under <paramref name="home"/>; the environment is passed in for tests.
    /// </summary>
    /// <exception cref="InvalidOperationException"><paramref name="home"/> is not an absolute path.</exception>
    public static string LinuxDirectory(string variable, Func<string, string?> environment, string home) =>
        Path.Combine(XdgDirectories.BaseDirectory(variable, environment, home), AppFolderName);

    private static string FullyQualified(string root) =>
        Path.IsPathFullyQualified(root) ? root : throw new InvalidOperationException("The per-user folder for logs is not available.");
}
