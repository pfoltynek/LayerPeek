namespace LayerPeek.Core.Settings;

/// <summary>
/// The per-user folders of the XDG Base Directory specification on Linux (T-255,
/// https://specifications.freedesktop.org/basedir-spec/latest/) and the user folders of <c>xdg-user-dirs</c>
/// (<c>user-dirs.dirs</c>, e.g. the localized videos folder). Pure functions over the environment and the file contents
/// they are given, so tests never touch the real environment of the process.
/// </summary>
public static class XdgDirectories
{
    /// <summary><c>$XDG_CONFIG_HOME</c>, default <c>~/.config</c>: settings.</summary>
    public const string ConfigHome = "XDG_CONFIG_HOME";

    /// <summary><c>$XDG_DATA_HOME</c>, default <c>~/.local/share</c>: application data.</summary>
    public const string DataHome = "XDG_DATA_HOME";

    /// <summary><c>$XDG_CACHE_HOME</c>, default <c>~/.cache</c>: data that may be deleted.</summary>
    public const string CacheHome = "XDG_CACHE_HOME";

    /// <summary><c>$XDG_STATE_HOME</c>, default <c>~/.local/state</c>: state that should persist, e.g. logs.</summary>
    public const string StateHome = "XDG_STATE_HOME";

    /// <summary>The key of the videos folder in <c>user-dirs.dirs</c>.</summary>
    public const string VideosDir = "XDG_VIDEOS_DIR";

    /// <summary>The file of <c>xdg-user-dirs</c> in the config home.</summary>
    public const string UserDirsFileName = "user-dirs.dirs";

    /// <summary>
    /// A base directory: the value of <paramref name="variable"/> when it is an absolute path; unset, empty or relative
    /// values are ignored, as the specification demands, and the default under <paramref name="home"/> is used.
    /// </summary>
    /// <exception cref="InvalidOperationException"><paramref name="home"/> is not an absolute path.</exception>
    public static string BaseDirectory(string variable, Func<string, string?> environment, string home)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(variable);
        ArgumentNullException.ThrowIfNull(environment);
        string? value = environment(variable);
        if (!string.IsNullOrEmpty(value) && Path.IsPathRooted(value))
        {
            return value;
        }

        return Path.Combine(Home(home), DefaultRelative(variable));
    }

    /// <summary>
    /// A folder of <c>user-dirs.dirs</c> (<paramref name="userDirs"/> = its contents, <see langword="null"/> when the file
    /// does not exist): lines <c>KEY="$HOME/Folder"</c> or <c>KEY="/absolute/path"</c>; other forms, comments and a value
    /// equal to the home folder itself (which xdg-user-dirs writes for a disabled folder) give <see langword="null"/>.
    /// </summary>
    public static string? UserDirectory(string key, string? userDirs, string home)
    {
        ArgumentException.ThrowIfNullOrWhiteSpace(key);
        if (string.IsNullOrEmpty(userDirs))
        {
            return null;
        }

        string homeFolder = Home(home);
        string? found = null;
        foreach (string rawLine in userDirs.Split('\n'))
        {
            string line = rawLine.Trim();
            if (line.Length == 0 || line[0] == '#' || !line.StartsWith(key + "=", StringComparison.Ordinal))
            {
                continue;
            }

            string value = line[(key.Length + 1)..];
            if (value.Length < 2 || value[0] != '"' || value[^1] != '"')
            {
                continue;
            }

            value = value[1..^1];
            string? path = value.StartsWith("$HOME/", StringComparison.Ordinal) ? Path.Combine(homeFolder, value["$HOME/".Length..])
                : value.StartsWith('/') ? value
                : null;
            // The last assignment wins, like when the shell sources the file.
            found = path is null ? found : path;
        }

        return found is not null && Path.TrimEndingDirectorySeparator(found) != Path.TrimEndingDirectorySeparator(homeFolder) ? found : null;
    }

    private static string Home(string home) =>
        Path.IsPathRooted(home) ? home : throw new InvalidOperationException("The home folder of the user is not available.");

    private static string DefaultRelative(string variable) => variable switch
    {
        ConfigHome => ".config",
        DataHome => Path.Combine(".local", "share"),
        CacheHome => ".cache",
        StateHome => Path.Combine(".local", "state"),
        _ => throw new ArgumentOutOfRangeException(nameof(variable), variable, "Not an XDG base directory variable."),
    };
}
