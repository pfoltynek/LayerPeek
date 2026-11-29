using System.ComponentModel;

using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Primitives;
using Avalonia.Input;
using Avalonia.Interactivity;
using Avalonia.Media.Imaging;
using Avalonia.Platform;
using Avalonia.Threading;

using LayerPeek.App.Cameras;
using LayerPeek.App.Platform;
using LayerPeek.App.Platform.Windows;
using LayerPeek.Core.Cameras;

namespace LayerPeek.App.Windows;

/// <summary>
/// Live camera image of one printer (T-014). Closing it never quits the app (<c>ShutdownMode.OnExplicitShutdown</c>); its
/// view model is disposed by <see cref="AuxiliaryWindowSlot"/> when it closes, which stops the stream.
/// </summary>
/// <remarks>
/// Frames are written into one <see cref="WriteableBitmap"/> on the streaming thread (T-184, <see cref="FrameSink"/>; a new
/// one only when the frame size changes) and decoded at the size of the image area, which the window reports to the view
/// model; the <see cref="Image"/> scales the frame with the aspect ratio kept. The window applies the view model's mode: normal window,
/// full screen, or the mini preview (no frame, always on top, moved by dragging the image, resized by its edges). It
/// reports where the normal window and the mini preview were, so that they come back there next time. Without a
/// remembered placement (or with "remember" off in the settings) it opens with the printer's defaults (T-035: mode,
/// monitor, size and corner, <see cref="CameraWindowPlanner"/>). Minimizing pauses the stream, and so do a locked session,
/// a display that is off and (Windows) another virtual desktop (T-186, <see cref="CameraViewModel.SetCloaked"/>).
/// </remarks>
public sealed partial class CameraWindow : Window
{
    /// <summary>Pointer travel (DIP) that turns a press on the mini preview into moving the window.</summary>
    private const double MoveThreshold = 4;

    private readonly FrameSink _sink;
    private IScreenCatalog? _screens;
    private CameraViewModel? _viewModel;

    // The normal window was placed from the defaults before its real chrome could be measured: the layout and the chrome
    // it was placed with, checked once against the measured chrome after opening (T-035 Q9, T-071 Q3).
    private (CameraWindowLayout Layout, WindowChrome Chrome)? _placedBeforeMeasuring;
    private CameraWindowMode _appliedMode = CameraWindowMode.Normal;

    // The last mode with a window of its own (normal or mini), to know whether the normal window must be placed again
    // when it comes back from the mini preview. Where full screen returns to is decided by the view model.
    private CameraWindowMode _lastWindowedMode = CameraWindowMode.Normal;
    private bool _applyingMode;
    private bool _opened;
    private bool _closed;

    // Mini preview: the press that may become a move once the pointer travels MoveThreshold.
    private (PointerPressedEventArgs Pressed, Point Origin)? _pendingMove;

    // A key event is being routed through the window: a button clicked now was pressed from the keyboard (T-122).
    private bool _routingKey;

    public CameraWindow()
    {
        InitializeComponent();
        _sink = new FrameSink(this);
        // T-184: the frames are decoded at the size of the image area.
        Surface.PropertyChanged += OnSurfacePropertyChanged;
        ScalingChanged += OnScalingChanged;
        // T-251: the frame rate badge of the mini preview gives way to the window buttons.
        WatchFrameRateBadgeRoom();
        // DataContext (CameraViewModel) is set by the creator.
        // macOS (T-100): ⌘W closes the window like its close button, ⌘. is Esc, ⌃⌘F is F11 (the KeyBindings).
        MacShortcuts.HandleCloseKeys(this, UsesMacShortcuts, Close, CancelFromKeyboard);
        // macOS (T-138): ⌃-click opens the context menu like the right button.
        MacShortcuts.HandleControlClick(this, UsesMacShortcuts);
        AddHandler(KeyDownEvent, OnMacFullScreenKeyDown, RoutingStrategies.Tunnel);
        AddHandler(KeyDownEvent, OnKeyRoutingStarted, RoutingStrategies.Tunnel, handledEventsToo: true);
        AddHandler(KeyUpEvent, OnKeyRoutingStarted, RoutingStrategies.Tunnel, handledEventsToo: true);
        AddHandler(KeyDownEvent, OnKeyRoutingFinished, RoutingStrategies.Bubble, handledEventsToo: true);
        AddHandler(KeyUpEvent, OnKeyRoutingFinished, RoutingStrategies.Bubble, handledEventsToo: true);
    }

    /// <summary>
    /// The monitors the window is placed on (T-035); default: Avalonia's screens of this window. Set before the
    /// <c>DataContext</c> (tests use fake monitors).
    /// </summary>
    internal IScreenCatalog ScreenCatalog
    {
        get => _screens ??= new AvaloniaScreenCatalog(this);
        init => _screens = value ?? throw new ArgumentNullException(nameof(value));
    }

    /// <summary>
    /// Measures the real chrome of the shown window (frame and invisible borders); default: <c>FrameSize</c> and, on Windows,
    /// the window manager. Tests supply a fake (headless windows have no frame).
    /// </summary>
    internal Func<CameraWindow, WindowChrome?>? ChromeMeasurement { get; init; }

    /// <summary>
    /// The chrome the normal window will have on a monitor with the given scaling, known before it is shown there; default:
    /// on Windows the frame Windows gives the window's style at that DPI, elsewhere (or when Windows cannot tell)
    /// <see cref="CameraWindowPlanner.AssumedNormalChrome"/>. Tests supply a fake (headless windows have no handle).
    /// </summary>
    internal Func<CameraWindow, double, WindowChrome?>? ChromePrediction { get; init; }

    /// <summary>
    /// What the windowing backend allows (T-260); default: <see cref="WindowingCapabilities.Current"/>. Without
    /// <see cref="WindowingCapabilities.PlacesWindows"/> (Wayland) the window sets only its size: the compositor places it,
    /// the position read back is meaningless, and a remembered position (of an X11 session) is kept as it is.
    /// </summary>
    internal WindowingCapabilities Windowing { get; init; } = WindowingCapabilities.Current;

    protected override void OnDataContextChanged(EventArgs e)
    {
        Detach();
        _viewModel = DataContext as CameraViewModel;
        if (_viewModel is not null)
        {
            _viewModel.PropertyChanged += OnViewModelPropertyChanged;
            _viewModel.CloseRequested += OnCloseRequested;
            _viewModel.PlacementResetRequested += OnPlacementResetRequested;
            _viewModel.AttachFrameSink(_sink);
            ReportVideoArea();
            AttachLayoutMode(_viewModel);
            AttachMini(_viewModel);
            if (!_opened)
            {
                PlaceBeforeShowing(_viewModel);
            }
            else if (!_closed)
            {
                // T-186: the new view model learns the current cloaking.
                StartCloakingWatch();
            }
        }

        base.OnDataContextChanged(e);
    }

    protected override void OnOpened(EventArgs e)
    {
        base.OnOpened(e);
        _opened = true;
        CorrectFrame();
        EnsureOnScreen();
        // T-186: whether the window is cloaked (another virtual desktop) before its stream starts.
        StartCloakingWatch();
        if (_viewModel is { } viewModel)
        {
            ApplyMode(viewModel.Mode);
            // The stream starts with the size of the laid out image area (T-184).
            ReportVideoArea();
            viewModel.SetActive(WindowState != WindowState.Minimized);
        }

        // macOS: the mini preview opened on top joins every Space (T-038).
        UpdateSpaces();
    }

    protected override void OnPropertyChanged(AvaloniaPropertyChangedEventArgs change)
    {
        base.OnPropertyChanged(change);
        if (change.Property == ClientSizeProperty)
        {
            OnMiniClientSizeChanged();
        }
        else if (change.Property == TopmostProperty)
        {
            // T-102: on top = no taskbar button (Windows) and no Dock icon (macOS, counted by AppPresence).
            ShowInTaskbar = ShowsInTaskbar(change.GetNewValue<bool>());
            // macOS (T-038): also before a mode switch goes on, e.g. full screen needs the flags of a normal window back.
            UpdateSpaces();
        }
        else if (change.Property == WindowDecorationsProperty)
        {
            // macOS (T-237): also where Avalonia ignores them after AppKit left full screen.
            OnDecorationsChanged();
        }

        if (change.Property != WindowStateProperty || !_opened || _viewModel is not { } viewModel)
        {
            return;
        }

        // macOS (T-237): before the mode follows (and sets its decorations).
        OnFullScreenStateChanged(change.GetOldValue<WindowState>(), change.GetNewValue<WindowState>());
        // A minimized window pauses the stream; restoring it reconnects.
        viewModel.SetActive(WindowState != WindowState.Minimized);
        if (!_applyingMode && WindowState != WindowState.Minimized)
        {
            viewModel.OnWindowFullScreenChanged(WindowState == WindowState.FullScreen);
        }
    }

    protected override void OnClosing(WindowClosingEventArgs e)
    {
        RememberPlacement();
        base.OnClosing(e);
    }

    protected override void OnClosed(EventArgs e)
    {
        // The native window is gone: nothing is written to it any more (T-038).
        _closed = true;
        StopCloakingWatch();
        if (_viewModel is { } viewModel)
        {
            // Stops the stream right away; the slot disposes the view model next (which persists the window state).
            viewModel.SetActive(false);
        }

        Detach();
        ClearImage();
        base.OnClosed(e);
    }

    private void Detach()
    {
        if (_viewModel is null)
        {
            return;
        }

        _viewModel.PropertyChanged -= OnViewModelPropertyChanged;
        _viewModel.CloseRequested -= OnCloseRequested;
        _viewModel.PlacementResetRequested -= OnPlacementResetRequested;
        _viewModel.AttachFrameSink(null);
        DetachLayoutMode(_viewModel);
        DetachMini();
        _viewModel = null;
    }

    private void OnViewModelPropertyChanged(object? sender, PropertyChangedEventArgs e)
    {
        OnFrameRateBadgeViewModelPropertyChanged(e.PropertyName);
        if (_viewModel is { IsResettingPlacement: true })
        {
            // "Apply" (T-040): the whole placement follows in OnPlacementResetRequested.
            return;
        }

        if (e.PropertyName == nameof(CameraViewModel.Mode) && _opened && _viewModel is { } viewModel)
        {
            ApplyMode(viewModel.Mode);
        }
        else if (e.PropertyName == nameof(CameraViewModel.IsTopmost) && _opened && _viewModel is { } current && !_applyingMode)
        {
            // T-037: a saved option changes only the z-order of the open window, never its position or size.
            Topmost = current.Defaults.IsTopmost(_appliedMode);
        }
        else
        {
            OnMiniViewModelPropertyChanged(e.PropertyName);
        }
    }

    private void OnCloseRequested(object? sender, EventArgs e) => Close();

    /// <summary>The macOS shortcuts apply (T-100): decided by the view model (<see cref="CameraViewModel.UsesMacShortcuts"/>).</summary>
    private bool UsesMacShortcuts() => _viewModel is { UsesMacShortcuts: true };

    /// <summary>⌃⌘F (macOS, T-100): the same as F11.</summary>
    private void OnMacFullScreenKeyDown(object? sender, KeyEventArgs e)
    {
        if (!e.Handled && _viewModel is { UsesMacShortcuts: true } viewModel && MacShortcuts.IsToggleFullScreen(e))
        {
            e.Handled = true;
            viewModel.ToggleFullScreenCommand.Execute(null);
        }
    }

    /// <summary>
    /// ⌘. (macOS, T-100): what Esc does. In the layout mode it goes to the mode (the popover, a drag, a lifted card, or
    /// discarding the changes); otherwise it leaves full screen or the mini preview (<see cref="CameraViewModel.EscapeCommand"/>).
    /// </summary>
    private void CancelFromKeyboard()
    {
        if (_viewModel is not { } viewModel)
        {
            return;
        }

        if (viewModel.IsLayoutModeActive)
        {
            _ = LayoutOverlay.HandleEscape();
        }
        else if (viewModel.EscapeCommand.CanExecute(null))
        {
            viewModel.EscapeCommand.Execute(null);
        }
    }

    /// <summary>
    /// "Apply" in the settings (T-040): the view model's mode at the printer's defaults on their monitor (size, corner,
    /// always on top), wherever the window is now; full screen places the normal window on that monitor first. A
    /// minimized window is restored. Before the window is shown it is placed by <see cref="PlaceBeforeShowing"/> anyway.
    /// </summary>
    private void OnPlacementResetRequested(object? sender, EventArgs e)
    {
        if (!_opened || _viewModel is not { } viewModel)
        {
            return;
        }

        CameraWindowMode mode = viewModel.Mode;
        CameraWindowMode layoutMode = mode == CameraWindowMode.Mini ? CameraWindowMode.Mini : CameraWindowMode.Normal;
        // The real chrome before anything changes, where none can be predicted (macOS): only while the frame is shown.
        WindowChrome? measured = layoutMode == CameraWindowMode.Normal ? FramedChrome() : null;
        _placedBeforeMeasuring = null;
        _applyingMode = true;
        try
        {
            WindowState = WindowState.Normal;
            // The frame first: the chrome is asked for with the window's style of the new mode.
            WindowDecorations = layoutMode == CameraWindowMode.Mini ? WindowDecorations.None : WindowDecorations.Full;
            Topmost = viewModel.Defaults.IsTopmost(mode);
            ApplyMinimumSize(layoutMode);
            WindowChrome chrome = WindowChrome.None;
            if (CameraWindowPlanner.ForOpening(viewModel.Defaults, layoutMode, remembered: null, ScreenCatalog.GetScreens(), screen => chrome = ChromeOn(layoutMode, screen, measured)) is { } placement)
            {
                Place(placement, layoutMode);
                if (mode == CameraWindowMode.Normal)
                {
                    // Checked once against the measured frame when the window has it (like after opening).
                    _placedBeforeMeasuring = (viewModel.Defaults.Normal, chrome);
                }
            }

            if (mode == CameraWindowMode.FullScreen)
            {
                // Full screen on the monitor the normal window was just placed on.
                WindowState = WindowState.FullScreen;
            }

            _appliedMode = mode;
            _lastWindowedMode = layoutMode;
            UpdateAppId();
        }
        finally
        {
            _applyingMode = false;
        }

        UpdateSpaces();
        viewModel.SetActive(WindowState != WindowState.Minimized);
        if (_placedBeforeMeasuring is not null)
        {
            // After the window manager applied the new frame.
            Dispatcher.UIThread.Post(CorrectFrame, DispatcherPriority.Background);
        }
    }

    /// <summary>
    /// A window that stays above other windows has no taskbar button, every other one has (T-102, user decision
    /// 2026-10-29; before: only the mini preview had none, T-040). The mini preview is on top by default, full screen never
    /// (T-037). <see cref="OnPropertyChanged"/> keeps <see cref="Window.ShowInTaskbar"/> in line with <see cref="Window.Topmost"/>
    /// whenever that changes (opening, a mode switch, a saved option). On Windows Avalonia hides a window from the taskbar
    /// by giving it a hidden owner and shows it again by removing that owner (hiding and showing the window once, keeping
    /// its activation); on macOS the same rule decides the Dock icon (<see cref="AppPresence"/>).
    /// </summary>
    internal static bool ShowsInTaskbar(bool topmost) => !topmost;

    private void ApplyMode(CameraWindowMode mode)
    {
        if (_viewModel is not { } viewModel || mode == _appliedMode)
        {
            return;
        }

        RememberPlacement();
        // The monitor the window is on before anything changes (T-035 Q5: a mode switch stays on it).
        PixelBounds current = CurrentBounds();
        _placedBeforeMeasuring = null;
        _applyingMode = true;
        try
        {
            CameraWindowMode previousWindowed = _lastWindowedMode;
            ApplyMinimumSize(mode);
            if (mode != CameraWindowMode.Mini)
            {
                // T-037: the option of the normal window; full screen is never on top.
                Topmost = viewModel.Defaults.IsTopmost(mode);
                WindowDecorations = WindowDecorations.Full;
            }

            switch (mode)
            {
                case CameraWindowMode.FullScreen:
                    // Full screen on the monitor the window is on.
                    WindowState = WindowState.FullScreen;
                    break;
                case CameraWindowMode.Mini:
                    WindowState = WindowState.Normal;
                    WindowDecorations = WindowDecorations.None;
                    Topmost = viewModel.Defaults.IsTopmost(CameraWindowMode.Mini);
                    // First time: the default size and corner of the mini preview on the monitor the window is on.
                    PlaceMini(viewModel.MiniPlacement ?? FromDefaults(viewModel.Defaults.Mini, CameraWindowMode.Mini, current));
                    _lastWindowedMode = CameraWindowMode.Mini;
                    break;
                default:
                    WindowState = WindowState.Normal;
                    if (previousWindowed == CameraWindowMode.Mini)
                    {
                        Place(viewModel.NormalPlacement ?? FromDefaults(viewModel.Defaults.Normal, CameraWindowMode.Normal, current));
                    }

                    _lastWindowedMode = CameraWindowMode.Normal;
                    break;
            }

            _appliedMode = mode;
            UpdateAppId();
        }
        finally
        {
            _applyingMode = false;
        }

        UpdateSpaces();
        EnsureOnScreen();
    }

    /// <summary>Tells the view model where the window is in its current windowed mode (not in full screen or minimized).</summary>
    private void RememberPlacement()
    {
        if (_viewModel is { } viewModel && _opened && WindowState == WindowState.Normal && _appliedMode != CameraWindowMode.FullScreen)
        {
            // The mini preview remembers its image (T-089), the strip is added again when it is placed. While the layout
            // mode has the normal window enlarged, the size it had before (T-091 Q5: never remembered).
            CameraWindowPlacement now = _appliedMode == CameraWindowMode.Mini ? MiniPlacementNow(viewModel) : PlacementToRemember();
            viewModel.RememberPlacement(_appliedMode, Windowing.PlacesWindows ? now : WithKeptPosition(viewModel, _appliedMode, now));
        }
    }

    /// <summary>
    /// Wayland (T-260): the size of <paramref name="now"/> at the remembered position of <paramref name="mode"/> (an X11
    /// session may use it again), else at the position the printer's defaults give (what X11 would open with).
    /// </summary>
    private CameraWindowPlacement WithKeptPosition(CameraViewModel viewModel, CameraWindowMode mode, CameraWindowPlacement now)
    {
        CameraWindowPlacement? remembered = mode == CameraWindowMode.Mini ? viewModel.MiniPlacement : viewModel.NormalPlacement;
        CameraWindowPlacement? position = remembered ?? CameraWindowPlanner.ForOpening(
            viewModel.Defaults, mode, remembered: null, ScreenCatalog.GetScreens(), screen => ChromeOn(mode, screen, measured: null));
        return CameraWindowPlanner.WithPositionOf(now, position);
    }

    /// <summary><paramref name="placement"/> of the normal window, or the image placement of the mini preview (<see cref="PlaceMini"/>).</summary>
    private void Place(CameraWindowPlacement placement, CameraWindowMode layoutMode)
    {
        if (layoutMode == CameraWindowMode.Mini)
        {
            PlaceMini(placement);
        }
        else
        {
            Place(placement);
        }
    }

    private void Place(CameraWindowPlacement placement)
    {
        if (!placement.IsValid)
        {
            return;
        }

        Width = Math.Max(placement.Width, MinWidth);
        Height = Math.Max(placement.Height, MinHeight);
        ApplySizeBeforeMoving();
        MoveTo(placement.X, placement.Y);
    }

    /// <summary>Moves the window where the backend lets the app place windows (T-260: not on Wayland).</summary>
    private void MoveTo(int x, int y)
    {
        if (Windowing.PlacesWindows)
        {
            Position = new PixelPoint(x, y);
        }
    }

    /// <summary>
    /// Resizes the shown window to its new <see cref="Layoutable.Width"/> and <see cref="Layoutable.Height"/> now, before it is
    /// moved: the size takes effect only in the next layout pass, while a new position takes effect at once. Moved first, the
    /// window with its old size could reach mostly onto a neighbouring monitor with another scale for a moment; Windows then
    /// rescales it to that monitor (WM_DPICHANGED) and the new size is lost (T-093: the normal window switched to the mini
    /// preview in the bottom right corner of a 125 % monitor next to a 100 % one stayed as large as the normal window).
    /// Only for a Win32 window: there the layout pass resizes it at once (and only Windows rescales a moved window this
    /// way); elsewhere the resize may still come later and would then undo a size set after it.
    /// </summary>
    private void ApplySizeBeforeMoving()
    {
        if (IsVisible && TryGetPlatformHandle() is { HandleDescriptor: "HWND" })
        {
            UpdateLayout();
        }
    }

    /// <summary>
    /// Before the window is shown (no visible jump), T-035: the mode chosen by the view model, the remembered placement
    /// of that mode when it is reachable, else the printer's defaults on the chosen monitor. Full screen places the normal
    /// window on its monitor first; <see cref="OnOpened"/> then switches. Without screens the window keeps the default size
    /// and centres itself.
    /// </summary>
    private void PlaceBeforeShowing(CameraViewModel viewModel)
    {
        bool mini = viewModel.Mode == CameraWindowMode.Mini;
        // T-037: the option of the mode it opens in (full screen, switched to after opening, is never on top).
        Topmost = viewModel.IsTopmost;
        if (mini)
        {
            // Opened as the mini preview right away, without a normal window first.
            WindowDecorations = WindowDecorations.None;
            _appliedMode = CameraWindowMode.Mini;
            _lastWindowedMode = CameraWindowMode.Mini;
            UpdateAppId();
        }

        CameraWindowMode layoutMode = mini ? CameraWindowMode.Mini : CameraWindowMode.Normal;
        ApplyMinimumSize(layoutMode);
        CameraWindowLayout layout = mini ? viewModel.Defaults.Mini : viewModel.Defaults.Normal;
        CameraWindowPlacement? remembered = mini ? viewModel.MiniPlacement : viewModel.NormalPlacement;
        // T-071 Q3: the chrome the window will have on the chosen monitor, so that nothing moves after it is shown.
        WindowChrome chrome = WindowChrome.None;
        IReadOnlyList<CameraScreen> screens = ScreenCatalog.GetScreens();
        // A saved monitor found on another connector keeps its new path (user decision 2026-10-23; saved in the background).
        viewModel.OnScreensRead(screens);
        CameraWindowPlacement? placement = CameraWindowPlanner.ForOpening(
            viewModel.Defaults,
            layoutMode,
            remembered,
            screens,
            screen => chrome = ChromeOn(layoutMode, screen, measured: null));
        if (placement is not { } chosen)
        {
            Width = Math.Max(layout.Size.Width, MinWidth);
            // The mini preview's size is its image; the strip is added below it (T-089 Q3).
            Height = layout.Size.Height + (mini ? viewModel.MiniStrip.StripHeight : 0);
            return;
        }

        if (Windowing.PlacesWindows)
        {
            WindowStartupLocation = WindowStartupLocation.Manual;
        }

        Place(chosen, layoutMode);
        if (!mini && remembered != chosen && Windowing.PlacesWindows)
        {
            _placedBeforeMeasuring = (layout, chrome);
        }
    }

    /// <summary>
    /// After opening (and after "Apply" placed the normal window, T-040), with the real chrome (frame and, on Windows, the
    /// invisible borders): a normal window placed from the defaults with a chrome that differs by half a pixel or more is
    /// placed again on its monitor, once (a corner keeps its visible margin). With the chrome asked for before showing
    /// (<see cref="ChromeOn"/>) this does not happen on Windows; it remains for platforms where the chrome is only assumed.
    /// </summary>
    private void CorrectFrame()
    {
        if (_placedBeforeMeasuring is not { } placed || WindowState != WindowState.Normal)
        {
            return;
        }

        _placedBeforeMeasuring = null;
        if (MeasuredChrome() is not { } chrome || chrome.IsCloseTo(placed.Chrome, DesktopScaling))
        {
            return;
        }

        if (CameraWindowPlanner.OnCurrentScreen(placed.Layout, CurrentBounds(), ScreenCatalog.GetScreens(), chrome) is { } placement)
        {
            Place(placement);
        }
    }

    /// <summary>
    /// <paramref name="layout"/> on the monitor of <paramref name="window"/>; without screens the default size where the
    /// window is.
    /// </summary>
    private CameraWindowPlacement FromDefaults(CameraWindowLayout layout, CameraWindowMode mode, PixelBounds window) =>
        CameraWindowPlanner.OnCurrentScreen(layout, window, ScreenCatalog.GetScreens(), screen => ChromeOn(mode, screen, FramedChrome()))
            ?? new CameraWindowPlacement(Position.X, Position.Y, layout.Size.Width, layout.Size.Height);

    /// <summary>
    /// The chrome of the window in <paramref name="mode"/> on <paramref name="screen"/>: none for the mini preview; for the
    /// normal window the one predicted for the scaling of that monitor (<see cref="ChromePrediction"/>; on Windows the frame
    /// of the window's current style at that DPI, so the frame must be set before); where it cannot be predicted (macOS,
    /// Windows refusing) the chrome <paramref name="measured"/> on the shown window (<see cref="FramedChrome"/>), else
    /// <see cref="CameraWindowPlanner.AssumedNormalChrome"/>.
    /// </summary>
    private WindowChrome ChromeOn(CameraWindowMode mode, CameraScreen screen, WindowChrome? measured)
    {
        if (mode == CameraWindowMode.Mini)
        {
            return WindowChrome.None;
        }

        if (ChromePrediction is { } predict)
        {
            return predict(this, screen.Scaling) ?? measured ?? CameraWindowPlanner.AssumedNormalChrome;
        }

        return OperatingSystem.IsWindows()
            && TryGetPlatformHandle() is { HandleDescriptor: "HWND", Handle: var hwnd }
            && WindowFrameNative.TryPredictFrame(hwnd, DpiOf(screen.Scaling)) is { } frame
                ? WindowChrome.FromPixels(frame, screen.Scaling)
                : measured ?? CameraWindowPlanner.AssumedNormalChrome;
    }

    /// <summary>The measured chrome while the shown window has its frame in the normal state, else <see langword="null"/>.</summary>
    private WindowChrome? FramedChrome() =>
        _opened && WindowState == WindowState.Normal && WindowDecorations == WindowDecorations.Full ? MeasuredChrome() : null;

    /// <summary>The DPI of a monitor with <paramref name="scaling"/> (Avalonia: DPI / 96).</summary>
    private static uint DpiOf(double scaling) =>
        double.IsFinite(scaling) && scaling > 0 ? (uint)Math.Round(scaling * 96, MidpointRounding.AwayFromZero) : 96;

    /// <summary>
    /// The real chrome of the shown window: the frame from <c>FrameSize</c>, the invisible borders from the window manager
    /// (Windows only; elsewhere none). <see langword="null"/> while the frame is not known.
    /// </summary>
    private WindowChrome? MeasuredChrome()
    {
        if (ChromeMeasurement is { } measure)
        {
            return measure(this);
        }

        if (CameraWindowPlanner.FrameOf(FrameSize, ClientSize) is not { } frame)
        {
            return null;
        }

        Thickness invisible = default;
        if (OperatingSystem.IsWindows()
            && TryGetPlatformHandle() is { HandleDescriptor: "HWND", Handle: var hwnd }
            && WindowFrameNative.TryGetBounds(hwnd) is { } bounds)
        {
            invisible = CameraWindowPlanner.InvisibleBordersOf(bounds.Window, bounds.Visible, DesktopScaling);
        }

        return new WindowChrome(frame, invisible);
    }

    /// <summary>The window in screen pixels (client size scaled; enough to find its monitor).</summary>
    private PixelBounds CurrentBounds()
    {
        double scaling = _opened ? DesktopScaling : 1.0;
        return new PixelBounds(
            Position.X,
            Position.Y,
            Math.Max((int)Math.Round(ClientSize.Width * scaling), 1),
            Math.Max((int)Math.Round(ClientSize.Height * scaling), 1));
    }

    /// <summary>
    /// A position that cannot be reached (another screen layout, the title bar above a screen): the window moves to where
    /// the printer's defaults put it (T-035), keeping its mode.
    /// </summary>
    private void EnsureOnScreen()
    {
        if (!_opened || !Windowing.PlacesWindows || WindowState != WindowState.Normal || _viewModel is not { } viewModel)
        {
            return;
        }

        IReadOnlyList<CameraScreen> screens = ScreenCatalog.GetScreens();
        if (screens.Count == 0 || CameraWindowPlanner.IsReachable(new CameraWindowPlacement(Position.X, Position.Y, ClientSize.Width, ClientSize.Height), screens))
        {
            return;
        }

        CameraWindowMode layoutMode = _appliedMode == CameraWindowMode.Mini ? CameraWindowMode.Mini : CameraWindowMode.Normal;
        if (CameraWindowPlanner.ForOpening(viewModel.Defaults, layoutMode, remembered: null, screens, screen => ChromeOn(layoutMode, screen, FramedChrome())) is { } placement)
        {
            Place(placement, layoutMode);
        }
    }

    private void OnSurfacePointerPressed(object? sender, PointerPressedEventArgs e)
    {
        if (_viewModel is not { } viewModel || !e.GetCurrentPoint(this).Properties.IsLeftButtonPressed)
        {
            return;
        }

        _pendingMove = null;
        if (e.ClickCount == 2)
        {
            // Exactly a double-click: a triple-click must not switch twice.
            e.Handled = true;
            viewModel.OnImageDoubleClicked();
        }
        else if (e.ClickCount == 1 && viewModel.IsMini)
        {
            // The move starts only once the pointer really moves, so that a click (and a double-click) stays a click.
            e.Handled = true;
            _pendingMove = (e, e.GetPosition(this));
        }
    }

    private void OnSurfacePointerMoved(object? sender, PointerEventArgs e)
    {
        if (_pendingMove is not { } pending)
        {
            return;
        }

        if (!e.GetCurrentPoint(this).Properties.IsLeftButtonPressed || _viewModel is not { IsMini: true })
        {
            _pendingMove = null;
            return;
        }

        Vector moved = e.GetPosition(this) - pending.Origin;
        if (Math.Abs(moved.X) >= MoveThreshold || Math.Abs(moved.Y) >= MoveThreshold)
        {
            _pendingMove = null;
            BeginMoveDrag(pending.Pressed);
        }
    }

    private void OnSurfacePointerReleased(object? sender, PointerReleasedEventArgs e) => _pendingMove = null;

    /// <summary>
    /// A window button pressed from the keyboard hides itself (its mode is now shown): the keyboard focus moves to the
    /// first remaining button, after the command switched the mode (Click comes before the command). A mouse click leaves
    /// the focus alone, so that the buttons still fade out when the pointer leaves the window (the clicked button hides
    /// itself, which also makes the window forget it). The pin (T-117) stays where it is: from the keyboard the focus stays
    /// on it; a mouse click, which focused it, moves the focus to the image, as the row would otherwise stay shown
    /// (<c>:focus-within</c>) after the pointer left instead of leaving only the dimmed pin. Not just dropped: the window
    /// would remember the pin and focus it again on its next activation (T-122: Alt+Tab back, or Windows hiding and showing
    /// the window to give it its taskbar button back after unpinning). From the keyboard means the click came while a key
    /// event was routed (Enter on key down, Space on key up), not how the button got its focus: a focus given back by an
    /// activation has no focus ring (<c>:focus-visible</c>), and Enter on the pin then was taken for a mouse click (T-122 B:
    /// the first key after unpinning, which hides and shows the window).
    /// </summary>
    private void OnWindowButtonClick(object? sender, RoutedEventArgs e)
    {
        if (e.Source is not Button { IsFocused: true } button)
        {
            return;
        }

        bool fromKeyboard = _routingKey;
        // The pin, the record button (T-146) and the timelapse button (T-161) stay where they are after a click: the focus
        // stays on them from the keyboard.
        if (button is ToggleButton || button.Classes.Contains("record") || button.Classes.Contains("timelapse"))
        {
            if (!fromKeyboard)
            {
                _ = Surface.Focus(NavigationMethod.Pointer);
            }
        }
        else if (fromKeyboard)
        {
            Dispatcher.UIThread.Post(FocusFirstWindowButton);
        }
    }

    private void OnKeyRoutingStarted(object? sender, KeyEventArgs e) => _routingKey = true;

    private void OnKeyRoutingFinished(object? sender, KeyEventArgs e) => _routingKey = false;

    private void FocusFirstWindowButton()
    {
        if (WindowButtons.IsKeyboardFocusWithin)
        {
            return;
        }

        foreach (Control child in WindowButtons.Children)
        {
            if (child.IsEffectivelyVisible && child.Focus(NavigationMethod.Tab))
            {
                return;
            }
        }
    }

    private void OnGripPointerPressed(object? sender, PointerPressedEventArgs e)
    {
        if (_viewModel is { IsMini: true } && sender is Control { Tag: WindowEdge edge } grip && e.GetCurrentPoint(this).Properties.IsLeftButtonPressed)
        {
            e.Handled = true;
            BeginMiniResize(grip, edge, e);
        }
    }

    private void OnSurfacePropertyChanged(object? sender, AvaloniaPropertyChangedEventArgs e)
    {
        if (e.Property == BoundsProperty)
        {
            ReportVideoArea();
        }
    }

    private void OnScalingChanged(object? sender, EventArgs e) => ReportVideoArea();

    /// <summary>
    /// The area the image is drawn in (the image fills it with the aspect ratio kept) with the scaling of the monitor: the
    /// view model asks for frames of that size (T-184). Resizing, a mode switch and the layout mode change the bounds;
    /// moving to a monitor with another scaling changes the scaling.
    /// </summary>
    private void ReportVideoArea()
    {
        if (!_closed && _viewModel is { } viewModel)
        {
            Size area = Surface.Bounds.Size;
            viewModel.SetVideoArea(area.Width, area.Height, RenderScaling);
        }
    }

    private void ClearImage() => _sink.Clear();

    /// <summary>
    /// The window's bitmaps (T-184). The streaming thread copies each frame straight into the bitmap on screen (one copy
    /// per frame, nothing on the UI thread); the UI thread only redraws it. Safe because Avalonia's Skia bitmap
    /// (<c>WriteableBitmapImpl</c>, 12.1.4) guards <c>Lock</c>, drawing on the render thread and disposal with one monitor,
    /// and the render thread is never the UI thread anyway: the UI thread had the same race with the renderer before. A
    /// frame of another size goes into a new bitmap, created on the streaming thread (Avalonia's bitmaps have no thread
    /// affinity) and put on screen by <see cref="Show"/>, which disposes the old one only after the swap (the renderer
    /// keeps its own reference while it draws). <see cref="_gate"/> keeps the bitmaps alive while a frame is written; the
    /// view model never writes after it stopped the run or detached the sink.
    /// </summary>
    private sealed class FrameSink(CameraWindow owner) : ICameraFrameSink
    {
        private readonly Lock _gate = new();

        // Guarded by _gate. _shown is the image's Source; _next is a bitmap of a new size not shown yet.
        private WriteableBitmap? _shown;
        private WriteableBitmap? _next;

        public void Write(in CameraFrame frame)
        {
            lock (_gate)
            {
                WriteableBitmap? target = _next ?? _shown;
                if (target is null || target.PixelSize.Width != frame.Width || target.PixelSize.Height != frame.Height)
                {
                    // A bitmap of a size never shown can go at once.
                    _next?.Dispose();
                    _next = null;
                    target = new WriteableBitmap(new PixelSize(frame.Width, frame.Height), new Vector(96, 96), PixelFormat.Bgra8888, AlphaFormat.Opaque);
                    _next = target;
                }

                using ILockedFramebuffer locked = target.Lock();
                BgraPixels.CopyTo(frame.Pixels.Span, frame.Stride, frame.Width * CameraFrame.BytesPerPixel, frame.Height, locked);
            }
        }

        public bool Show()
        {
            WriteableBitmap? next;
            WriteableBitmap? old = null;
            lock (_gate)
            {
                next = _next;
                if (next is not null)
                {
                    old = _shown;
                    _shown = next;
                    _next = null;
                }
                else if (_shown is null)
                {
                    return false;
                }
            }

            if (next is not null)
            {
                owner.Video.Source = next;
                // Not written any more (the streaming thread writes _shown now).
                old?.Dispose();
            }

            owner.Video.InvalidateVisual();
            return true;
        }

        public void Clear()
        {
            WriteableBitmap? shown;
            WriteableBitmap? next;
            lock (_gate)
            {
                shown = _shown;
                next = _next;
                _shown = null;
                _next = null;
            }

            owner.Video.Source = null;
            shown?.Dispose();
            next?.Dispose();
        }
    }
}
