namespace LayerPeek.App.Platform;

/// <summary>
/// The entry of the app in the application menu of the desktop (T-265: the Linux AppImage, <c>LinuxDesktopIntegration</c>);
/// the settings add and remove it and "Uninstall" removes it. Calls are short file operations on the UI thread; they never
/// throw (failures are logged and reported by the result).
/// </summary>
internal interface IAppMenuEntry
{
    /// <summary>The file the entry starts (the <c>.AppImage</c>), shown by "Uninstall".</summary>
    string AppImage { get; }

    /// <summary>The entry exists.</summary>
    bool IsAdded { get; }

    /// <summary>Adds the entry; whether everything was written.</summary>
    bool Add();

    /// <summary>Removes the entry; whether everything was removed.</summary>
    bool Remove();
}
