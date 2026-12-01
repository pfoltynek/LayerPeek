using System.Text;

using Microsoft.Extensions.Logging;

namespace LayerPeek.App.Platform.Linux;

/// <summary>
/// Start after login on Linux (T-259) as the Desktop Application Autostart Specification describes it
/// (https://specifications.freedesktop.org/autostart-spec/latest/): <c>LayerPeek.desktop</c> in
/// <c>$XDG_CONFIG_HOME/autostart</c> (GNOME, KDE Plasma and the other desktops of the matrix read it), whose <c>Exec</c> starts
/// the <c>.AppImage</c> file (never the temporary mount of the running AppImage), with <c>X-GNOME-Autostart-enabled=true</c>
/// and without <c>Hidden</c>, and the marker <c>X-LayerPeek-AppImage</c> of the application menu entry (T-264): only a file
/// with the marker counts as on and is ever removed. The test mode uses a stand-in folder in its data folder
/// (<c>AppEnvironment.AutostartDirectory</c>), never the user's. File errors of <see cref="SetEnabled"/> are thrown (the
/// settings show them, like on Windows); <see cref="IsEnabled"/> and <see cref="UpdateIfMoved"/> never throw.
/// </summary>
internal sealed partial class XdgAutostart : IAutostart, IAutostartState
{
    public const string FileName = "LayerPeek.desktop";

    private readonly ILogger _log;

    /// <param name="folder">The autostart folder (<c>$XDG_CONFIG_HOME/autostart</c>, in the test mode a stand-in).</param>
    /// <param name="executable">The file the entry starts: the <c>.AppImage</c> (<c>APPIMAGE</c>), in the test mode the running app.</param>
    public XdgAutostart(string folder, string executable, ILogger<XdgAutostart> log)
    {
        ArgumentException.ThrowIfNullOrEmpty(folder);
        ArgumentException.ThrowIfNullOrEmpty(executable);
        ArgumentNullException.ThrowIfNull(log);
        FilePath = Path.Combine(folder, FileName);
        Executable = executable;
        _log = log;
    }

    /// <summary>The <c>.desktop</c> file of the autostart.</summary>
    public string FilePath { get; }

    /// <summary>The file the entry starts.</summary>
    public string Executable { get; }

    public bool IsEnabled() => QueryState() == AutostartState.On;

    /// <summary>On: the app's entry exists and is not switched off (<c>Hidden=true</c> or <c>X-GNOME-Autostart-enabled=false</c>).</summary>
    public AutostartState QueryState()
    {
        try
        {
            if (!File.Exists(FilePath))
            {
                return AutostartState.Off;
            }

            string entry = File.ReadAllText(FilePath, Encoding.UTF8);
            if (LinuxDesktopIntegration.MarkerOf(entry) is null)
            {
                // Another program's entry of the same name: not this app's switch.
                return AutostartState.Unknown;
            }

            return IsSwitchedOff(entry) ? AutostartState.Off : AutostartState.On;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            LogFailed(_log, FilePath, ex.Message);
            return AutostartState.Unknown;
        }
    }

    /// <summary>Writes or removes the entry.</summary>
    /// <exception cref="IOException">The file could not be written or removed.</exception>
    /// <exception cref="UnauthorizedAccessException">The folder is not writable.</exception>
    public void SetEnabled(bool enabled)
    {
        if (enabled)
        {
            Directory.CreateDirectory(Path.GetDirectoryName(FilePath)!);
            string temporary = FilePath + ".layerpeek-tmp";
            File.WriteAllText(temporary, Entry(Executable), new UTF8Encoding(false));
            File.Move(temporary, FilePath, overwrite: true);
            LogChanged(_log, enabled, Executable);
            return;
        }

        // Only the app's own entry: a file of the same name without the marker belongs to someone else.
        if (File.Exists(FilePath) && LinuxDesktopIntegration.MarkerOf(File.ReadAllText(FilePath, Encoding.UTF8)) is not null)
        {
            File.Delete(FilePath);
        }

        LogChanged(_log, enabled, Executable);
    }

    /// <summary>
    /// After the AppImage was moved: points an existing entry of the app at the running file (T-259 scope: a stale path at
    /// the start is corrected). Whether anything was rewritten; never throws.
    /// </summary>
    public bool UpdateIfMoved()
    {
        try
        {
            if (!File.Exists(FilePath))
            {
                return false;
            }

            string entry = File.ReadAllText(FilePath, Encoding.UTF8);
            if (LinuxDesktopIntegration.MarkerOf(entry) is not { } marked || string.Equals(marked, Executable, StringComparison.Ordinal) || IsSwitchedOff(entry))
            {
                return false;
            }

            SetEnabled(true);
            LogMoved(_log, marked, Executable);
            return true;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            LogFailed(_log, FilePath, ex.Message);
            return false;
        }
    }

    /// <summary>Pure: the autostart entry that starts <paramref name="executable"/>.</summary>
    internal static string Entry(string executable)
    {
        ArgumentException.ThrowIfNullOrEmpty(executable);
        string entry = """
            [Desktop Entry]
            Type=Application
            Name=LayerPeek
            Comment=Monitors Prusa 3D printers from the system tray
            Icon=LayerPeek
            Terminal=false
            X-GNOME-Autostart-enabled=true

            """;
        return LinuxDesktopIntegration.ForAppImage(entry.ReplaceLineEndings("\n"), executable);
    }

    /// <summary>Pure: the entry is switched off by the user or the desktop (<c>Hidden=true</c>, <c>X-GNOME-Autostart-enabled=false</c>).</summary>
    internal static bool IsSwitchedOff(string entry)
    {
        foreach (string line in entry.Split('\n'))
        {
            string trimmed = line.Trim().Replace(" ", string.Empty, StringComparison.Ordinal);
            if (trimmed.Equals("Hidden=true", StringComparison.OrdinalIgnoreCase)
                || trimmed.Equals("X-GNOME-Autostart-enabled=false", StringComparison.OrdinalIgnoreCase))
            {
                return true;
            }
        }

        return false;
    }

    [LoggerMessage(Level = LogLevel.Information, Message = "Start after login switched {Enabled} ({Executable}).")]
    private static partial void LogChanged(ILogger logger, bool enabled, string executable);

    [LoggerMessage(Level = LogLevel.Information, Message = "The AppImage moved from {Previous} to {Current}; the start after login follows it.")]
    private static partial void LogMoved(ILogger logger, string previous, string current);

    [LoggerMessage(Level = LogLevel.Warning, Message = "Start after login: {Path} could not be read or written: {Reason}")]
    private static partial void LogFailed(ILogger logger, string path, string reason);
}
