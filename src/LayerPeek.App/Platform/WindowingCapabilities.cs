namespace LayerPeek.App.Platform;

/// <summary>
/// What the windowing backend lets the app do with its windows (T-260): the one place for the differences of the Linux
/// Wayland backend, instead of OS checks spread over the windows. Windows, macOS and X11 (also XWayland) can do all of it.
/// Wayland (Avalonia.Wayland 12.1.6) cannot: a client never learns or sets where its window is (<c>Position</c> is always
/// 0,0 and <c>Move</c> does nothing), <c>Topmost</c> and <c>Activate</c> do nothing (no <c>xdg-activation</c>), the
/// compositor decides placement, stacking and focus.
/// </summary>
/// <param name="PlacesWindows">The app sets and reads window positions (monitor, corner, remembered position).</param>
/// <param name="KeepsWindowsOnTop">"Always on top" (<c>Window.Topmost</c>) takes effect.</param>
/// <param name="RaisesWindows">An open window can be brought to the front by the app (<c>Window.Activate</c>).</param>
internal sealed record WindowingCapabilities(bool PlacesWindows, bool KeepsWindowsOnTop, bool RaisesWindows)
{
    /// <summary>Windows, macOS, X11 and XWayland.</summary>
    public static WindowingCapabilities Full { get; } = new(PlacesWindows: true, KeepsWindowsOnTop: true, RaisesWindows: true);

    /// <summary>The native Wayland backend (T-260).</summary>
    public static WindowingCapabilities Wayland { get; } = new(PlacesWindows: false, KeepsWindowsOnTop: false, RaisesWindows: false);

    private static WindowingCapabilities _current = Full;

    /// <summary>
    /// The capabilities of the backend in use: <see cref="Full"/> until the Wayland backend has started
    /// (<see cref="Linux.LinuxWindowing.UseLinuxWindowing"/>), which happens before the first window exists.
    /// </summary>
    public static WindowingCapabilities Current => Volatile.Read(ref _current);

    /// <summary>Whether this is the Wayland backend (anything less than <see cref="Full"/>).</summary>
    public bool IsLimited => this != Full;

    /// <summary>Records the backend that started (once, during the Avalonia setup).</summary>
    internal static void SetCurrent(WindowingCapabilities capabilities) =>
        Volatile.Write(ref _current, capabilities ?? throw new ArgumentNullException(nameof(capabilities)));
}
