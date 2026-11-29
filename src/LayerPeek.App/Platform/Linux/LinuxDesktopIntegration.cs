using System.Text;

using LayerPeek.App.Installer;

using Microsoft.Extensions.Logging;

namespace LayerPeek.App.Platform.Linux;

/// <summary>
/// The entry of the AppImage in the application menu of the desktop (T-265, user decisions 2026-11-28 and 2026-11-29:
/// offered at the first start from the AppImage, added and removed in the settings, removed by "Uninstall"). Velopack does
/// not integrate an AppImage, so the app does it as the freedesktop specifications describe it for one user:
/// <list type="bullet">
/// <item><c>$XDG_DATA_HOME/applications/LayerPeek.desktop</c> and the hidden <c>LayerPeek.MiniPreview.desktop</c> (the
/// app-id of the mini preview, T-260: the window icon on Wayland comes from the entry of the app-id), copied from
/// <c>usr/share/applications</c> of the mounted AppImage with <c>Exec</c> and <c>TryExec</c> pointing at the
/// <c>.AppImage</c> file and the marker <c>X-LayerPeek-AppImage</c> (the file the entry was written for);</item>
/// <item>the icons of <c>usr/share/icons/hicolor</c> (PNG 16-512 px and the SVG) as <c>LayerPeek.png</c> /
/// <c>LayerPeek.svg</c> under <c>$XDG_DATA_HOME/icons/hicolor</c>: windows, the panel and notifications (T-259) take the
/// icon of the entry.</item>
/// </list>
/// Only entries with the marker are ever changed or removed (a <c>LayerPeek.desktop</c> written by hand or by another
/// tool is left alone). After the AppImage was moved, <see cref="UpdateIfMoved"/> points the entries at the new path.
/// The marker file <c>app-menu-offered</c> in the data folder records that the first start offered the entry. File
/// errors are logged and reported, never thrown.
/// </summary>
internal sealed partial class LinuxDesktopIntegration : IAppMenuEntry
{
    public const string DesktopFileName = "LayerPeek.desktop";
    public const string MiniPreviewDesktopFileName = "LayerPeek.MiniPreview.desktop";
    public const string IconName = "LayerPeek";

    /// <summary>The key that marks an entry written by the app and names the AppImage it starts.</summary>
    public const string MarkerKey = "X-LayerPeek-AppImage";

    /// <summary>The file in the data folder that records the offer at the first start.</summary>
    public const string OfferedFileName = "app-menu-offered";

    private static readonly string[] DesktopFiles = [DesktopFileName, MiniPreviewDesktopFileName];

    private readonly ILogger _log;

    /// <param name="appImage">The <c>.AppImage</c> file (<c>APPIMAGE</c>).</param>
    /// <param name="appDir">The mounted AppImage (<c>APPDIR</c>) with <c>usr/share/applications</c> and the icons.</param>
    /// <param name="dataHome">The XDG data home (<c>~/.local/share</c>).</param>
    /// <param name="appDataFolder">The data folder of the app (the offer marker).</param>
    public LinuxDesktopIntegration(string appImage, string appDir, string dataHome, string appDataFolder, ILogger<LinuxDesktopIntegration> log)
    {
        ArgumentException.ThrowIfNullOrEmpty(appImage);
        ArgumentException.ThrowIfNullOrEmpty(appDir);
        ArgumentException.ThrowIfNullOrEmpty(dataHome);
        ArgumentException.ThrowIfNullOrEmpty(appDataFolder);
        ArgumentNullException.ThrowIfNull(log);
        AppImage = appImage;
        AppDir = appDir;
        ApplicationsFolder = Path.Combine(dataHome, "applications");
        IconsFolder = Path.Combine(dataHome, "icons", "hicolor");
        OfferedFile = Path.Combine(appDataFolder, OfferedFileName);
        _log = log;
    }

    /// <summary>The <c>.AppImage</c> file the entries start.</summary>
    public string AppImage { get; }

    public string AppDir { get; }

    public string ApplicationsFolder { get; }

    public string IconsFolder { get; }

    public string OfferedFile { get; }

    /// <summary>
    /// The integration of the running AppImage (<see cref="VelopackInstallation.IsInstalledLinux"/> with
    /// <c>APPIMAGE</c> and <c>APPDIR</c>); <see langword="null"/> anywhere else (development, tests, an extracted copy).
    /// </summary>
    public static LinuxDesktopIntegration? ForRunningAppImage(Composition.AppEnvironment environment, ILogger<LinuxDesktopIntegration> log)
    {
        ArgumentNullException.ThrowIfNull(environment);
        string? appImage = Environment.GetEnvironmentVariable(VelopackInstallation.AppImageVariable);
        string? appDir = Environment.GetEnvironmentVariable(VelopackInstallation.AppDirVariable);
        if (!OperatingSystem.IsLinux() || string.IsNullOrEmpty(appDir) || !Path.IsPathFullyQualified(appDir)
            || !VelopackInstallation.IsInstalledLinux(Environment.ProcessPath, appImage, File.Exists))
        {
            return null;
        }

        return new LinuxDesktopIntegration(appImage!, appDir, environment.DesktopDataHome(), environment.DataDirectory(), log);
    }

    /// <summary>The menu entry of the app exists (written by the app, for any AppImage).</summary>
    public bool IsAdded => MarkedAppImage(Path.Combine(ApplicationsFolder, DesktopFileName)) is not null;

    /// <summary>The first start already offered the entry.</summary>
    public bool WasOffered => File.Exists(OfferedFile);

    /// <summary>Records that the first start offered the entry (whatever the answer); never throws.</summary>
    public void MarkOffered()
    {
        try
        {
            Directory.CreateDirectory(Path.GetDirectoryName(OfferedFile)!);
            File.WriteAllText(OfferedFile, string.Empty);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            LogFileFailed(_log, OfferedFile, ex.Message);
        }
    }

    /// <summary>Adds (or rewrites) the entries and the icons; whether everything was written.</summary>
    public bool Add()
    {
        bool ok = true;
        foreach (string name in DesktopFiles)
        {
            string source = Path.Combine(AppDir, "usr", "share", "applications", name);
            string target = Path.Combine(ApplicationsFolder, name);
            ok &= Try(target, () =>
            {
                string entry = ForAppImage(File.ReadAllText(source, Encoding.UTF8), AppImage);
                Directory.CreateDirectory(ApplicationsFolder);
                WriteReplacing(target, entry);
            });
        }

        foreach ((string source, string target) in Icons())
        {
            ok &= Try(target, () =>
            {
                Directory.CreateDirectory(Path.GetDirectoryName(target)!);
                byte[] bytes = File.ReadAllBytes(source);
                string temporary = target + ".layerpeek-tmp";
                File.WriteAllBytes(temporary, bytes);
                File.Move(temporary, target, overwrite: true);
            });
        }

        TouchIconTheme();
        LogAdded(_log, AppImage, ok);
        return ok;
    }

    /// <summary>
    /// Removes the entries written by the app and the icons it installed (only while its entry exists, so that the icons
    /// of another installation of the same name stay); whether everything was removed.
    /// </summary>
    public bool Remove()
    {
        bool ours = IsAdded;
        bool ok = true;
        foreach (string name in DesktopFiles)
        {
            string target = Path.Combine(ApplicationsFolder, name);
            if (MarkedAppImage(target) is not null)
            {
                ok &= Try(target, () => File.Delete(target));
            }
        }

        if (ours)
        {
            foreach ((_, string target) in Icons())
            {
                ok &= Try(target, () => File.Delete(target));
            }

            TouchIconTheme();
        }

        LogRemoved(_log, ok);
        return ok;
    }

    /// <summary>
    /// After the AppImage was moved or renamed: points the entries of the app at the running file. Nothing when the entry
    /// does not exist or already starts this file; whether anything was rewritten.
    /// </summary>
    public bool UpdateIfMoved()
    {
        string? marked = MarkedAppImage(Path.Combine(ApplicationsFolder, DesktopFileName));
        if (marked is null || string.Equals(marked, AppImage, StringComparison.Ordinal))
        {
            return false;
        }

        LogMoved(_log, marked, AppImage);
        return Add();
    }

    /// <summary>
    /// Pure: the entry of the AppImage from the entry in the AppImage: <c>Exec</c> starts the file (quoted as the Desktop
    /// Entry Specification demands), <c>TryExec</c> hides the entry once the file is gone, and the marker names the file.
    /// Other keys and other groups stay as they are.
    /// </summary>
    internal static string ForAppImage(string entry, string appImage)
    {
        ArgumentNullException.ThrowIfNull(entry);
        ArgumentException.ThrowIfNullOrEmpty(appImage);
        StringBuilder result = new();
        bool mainGroup = false;
        bool written = false;
        foreach (string line in entry.Replace("\r\n", "\n", StringComparison.Ordinal).Split('\n'))
        {
            string trimmed = line.Trim();
            if (trimmed.StartsWith('['))
            {
                if (mainGroup && !written)
                {
                    AppendKeys(result, appImage);
                    written = true;
                }

                mainGroup = trimmed == "[Desktop Entry]";
            }
            else if (mainGroup && (IsKey(trimmed, "Exec") || IsKey(trimmed, "TryExec") || IsKey(trimmed, MarkerKey)))
            {
                continue;
            }

            if (line.Length == 0 && mainGroup && !written)
            {
                AppendKeys(result, appImage);
                written = true;
            }

            result.Append(line).Append('\n');
        }

        if (mainGroup && !written)
        {
            // The last group has no empty line at its end: the keys go after its last line.
            while (result.Length > 1 && result[^1] == '\n' && result[^2] == '\n')
            {
                result.Length--;
            }

            AppendKeys(result, appImage);
        }

        return result.ToString().TrimEnd('\n') + "\n";
    }

    /// <summary>
    /// Pure: <paramref name="path"/> as one argument of <c>Exec</c>: always in double quotes, with <c>"</c>, <c>`</c>,
    /// <c>$</c> and <c>\</c> escaped by a backslash inside them, every backslash doubled again for the string value of the
    /// file, and <c>%</c> written <c>%%</c> (field codes).
    /// </summary>
    internal static string QuoteExecArgument(string path)
    {
        ArgumentNullException.ThrowIfNull(path);
        StringBuilder quoted = new("\"");
        foreach (char c in path)
        {
            switch (c)
            {
                case '"' or '`' or '$':
                    quoted.Append("\\\\").Append(c);
                    break;
                case '\\':
                    quoted.Append("\\\\\\\\");
                    break;
                case '%':
                    quoted.Append("%%");
                    break;
                default:
                    quoted.Append(c);
                    break;
            }
        }

        return quoted.Append('"').ToString();
    }

    /// <summary>Pure: the value of the marker of an entry written by the app; <see langword="null"/> for any other entry.</summary>
    internal static string? MarkerOf(string entry)
    {
        ArgumentNullException.ThrowIfNull(entry);
        foreach (string line in entry.Split('\n'))
        {
            string trimmed = line.Trim();
            if (IsKey(trimmed, MarkerKey))
            {
                string value = trimmed[(trimmed.IndexOf('=', StringComparison.Ordinal) + 1)..].Trim();
                return value.Length > 0 ? value : null;
            }
        }

        return null;
    }

    private static void AppendKeys(StringBuilder result, string appImage)
    {
        result.Append("Exec=").Append(QuoteExecArgument(appImage)).Append('\n');
        // TryExec takes a plain path (no quoting): a missing file hides the entry instead of a broken start.
        result.Append("TryExec=").Append(appImage.Replace("\\", "\\\\", StringComparison.Ordinal)).Append('\n');
        result.Append(MarkerKey).Append('=').Append(appImage).Append('\n');
    }

    private static bool IsKey(string line, string key) =>
        line.StartsWith(key, StringComparison.Ordinal)
        && line.AsSpan(key.Length).TrimStart().StartsWith("=", StringComparison.Ordinal);

    private string? MarkedAppImage(string desktopFile)
    {
        try
        {
            return File.Exists(desktopFile) ? MarkerOf(File.ReadAllText(desktopFile, Encoding.UTF8)) : null;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            LogFileFailed(_log, desktopFile, ex.Message);
            return null;
        }
    }

    /// <summary>The icon files of the AppImage and where they go (same relative path under the user's hicolor theme).</summary>
    private IEnumerable<(string Source, string Target)> Icons()
    {
        string source = Path.Combine(AppDir, "usr", "share", "icons", "hicolor");
        if (!Directory.Exists(source))
        {
            yield break;
        }

        foreach (string file in Directory.EnumerateFiles(source, IconName + ".*", SearchOption.AllDirectories))
        {
            string extension = Path.GetExtension(file);
            if (extension is ".png" or ".svg")
            {
                yield return (file, Path.Combine(IconsFolder, Path.GetRelativePath(source, file)));
            }
        }
    }

    /// <summary>A new modification time of the theme folder: desktops reload the icons of the user's theme.</summary>
    private void TouchIconTheme()
    {
        try
        {
            if (Directory.Exists(IconsFolder))
            {
                Directory.SetLastWriteTimeUtc(IconsFolder, DateTime.UtcNow);
            }
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            LogFileFailed(_log, IconsFolder, ex.Message);
        }
    }

    private static void WriteReplacing(string target, string text)
    {
        string temporary = target + ".layerpeek-tmp";
        File.WriteAllText(temporary, text, new UTF8Encoding(false));
        File.Move(temporary, target, overwrite: true);
    }

    private bool Try(string path, Action action)
    {
        try
        {
            action();
            return true;
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            LogFileFailed(_log, path, ex.Message);
            return false;
        }
    }

    [LoggerMessage(Level = LogLevel.Information, Message = "Application menu entry written for {AppImage} (complete: {Complete}).")]
    private static partial void LogAdded(ILogger logger, string appImage, bool complete);

    [LoggerMessage(Level = LogLevel.Information, Message = "Application menu entry removed (complete: {Complete}).")]
    private static partial void LogRemoved(ILogger logger, bool complete);

    [LoggerMessage(Level = LogLevel.Information, Message = "The AppImage moved from {Previous} to {Current}; the application menu entry follows it.")]
    private static partial void LogMoved(ILogger logger, string previous, string current);

    [LoggerMessage(Level = LogLevel.Warning, Message = "Application menu integration: {Path} failed: {Reason}")]
    private static partial void LogFileFailed(ILogger logger, string path, string reason);
}
