using Avalonia;
using Avalonia.Headless;
using Avalonia.Controls;
using Avalonia.VisualTree;

using Microsoft.Extensions.Logging.Abstractions;
using Microsoft.Extensions.Time.Testing;

using LayerPeek.App.Cameras;
using LayerPeek.App.Cameras.Overlay;
using LayerPeek.App.Previews;
using LayerPeek.App.Tests.Cameras;
using LayerPeek.App.Tests.Cameras.Layout;
using LayerPeek.App.Tests.Cameras.Overlay;
using LayerPeek.App.Tests.Tray;
using LayerPeek.App.Tray;
using LayerPeek.App.UiTests.Infrastructure;
using LayerPeek.App.Windows;
using LayerPeek.Core.Cameras;
using LayerPeek.Core.Cameras.Overlay;
using LayerPeek.Core.Cooldown;
using LayerPeek.Core.History;
using LayerPeek.Core.Printers;
using LayerPeek.Core.Settings;

namespace LayerPeek.App.UiTests.Cameras;

/// <summary>
/// The real camera windows (<see cref="CameraWindows"/>, the path behind <c>ITrayAppCommands.ToggleCamera</c>) on fakes:
/// two printers with cameras, a fake decoder and a fake clock. The window state goes to a store the test chooses
/// (memory by default, a temporary folder for persistence tests). The headless session sets the languages (English).
/// </summary>
internal sealed class CameraHarness : IAsyncDisposable
{
    public static readonly Uri StreamUri = new("rtsp://192.168.0.227/live");

    private readonly List<CameraViewModel> _created = [];
    private readonly ICameraMonitorPathUpdater? _monitorPaths;
    private readonly OverlayWidgetRegistry _widgets;
    private readonly PrintThumbnails? _thumbnails;
    private readonly LayerPeek.App.Platform.ILocalNetworkPrivacy? _localNetwork;
    private readonly bool? _macShortcuts;
    private readonly ICameraFeedFactory _feeds;
    private readonly LayerPeek.App.Cameras.Recording.ICameraRecordings? _recordings;
    private readonly LayerPeek.Core.Display.IDisplayActivityService? _display;

    /// <param name="screens">Monitors of the camera windows (T-035); <see langword="null"/>: the headless screen.</param>
    /// <param name="window">Window defaults of the printers with a camera; <see langword="null"/>: the defaults.</param>
    /// <param name="overlay">Widget layout of the printers with a camera (T-081); <see langword="null"/>: the default layout.</param>
    /// <param name="measureChrome">Fake frame measurement of the windows (T-040); <see langword="null"/>: the headless one.</param>
    /// <param name="track">Tracks each new window (T-043); <see langword="null"/>: none.</param>
    /// <param name="predictChrome">Fake frame prediction per monitor scaling (T-071 Q3); <see langword="null"/>: the headless one (assumed chrome).</param>
    /// <param name="monitorPaths">Receives saved camera monitors found on another connector (user decision 2026-10-23); <see langword="null"/>: none.</param>
    /// <param name="widgets">The overlay widgets of the windows (T-081); <see langword="null"/>: the test widgets <see cref="TestOverlayWidgets.Ids"/>.</param>
    /// <param name="opacity">The global card opacity (T-077).</param>
    /// <param name="thumbnails">The G-code thumbnails of the Print name widget (T-087); <see langword="null"/>: none.</param>
    /// <param name="bringAppToFront">Activates the app before a window is activated (macOS, T-019); <see langword="null"/>: nothing.</param>
    /// <param name="localNetwork">The Local Network permission of macOS 15+ (T-097, a fake); <see langword="null"/>: none (Windows).</param>
    /// <param name="macShortcuts">The shortcuts and texts of macOS (T-100) or of Windows; <see langword="null"/>: those of the OS the tests run on.</param>
    /// <param name="miniStrip">What the mini preview strip of the printers with a camera shows (T-110); <see langword="null"/>: everything.</param>
    /// <param name="feeds">The camera connections of the windows; <see langword="null"/>: <see cref="Factory"/> (fakes the test drives).</param>
    /// <param name="first">Changes the definition of the first printer ("a"), e.g. its name (README screenshots); <see langword="null"/>: none.</param>
    /// <param name="activator">Activates the windows (T-119, a fake); <see langword="null"/>: <c>Window.Activate</c>.</param>
    /// <param name="recordings">The camera recordings (T-146, a fake); <see langword="null"/>: none (no record button).</param>
    /// <param name="cloaking">Whether the windows are cloaked (T-186, a fake); <see langword="null"/>: the real one (headless: never).</param>
    /// <param name="windowing">What the backend allows (T-260, e.g. <see cref="LayerPeek.App.Platform.WindowingCapabilities.Wayland"/>); <see langword="null"/>: the current one.</param>
    /// <param name="display">Whether the screen can be seen (T-186, a fake); <see langword="null"/>: always.</param>
    public CameraHarness(ICameraWindowStateStore? states = null, IScreenCatalog? screens = null, CameraWindowDefaults? window = null, CameraOverlayLayout? overlay = null, Func<CameraWindow, WindowChrome?>? measureChrome = null, Func<Avalonia.Controls.Window, IDisposable>? track = null, Func<CameraWindow, double, WindowChrome?>? predictChrome = null, ICameraMonitorPathUpdater? monitorPaths = null, OverlayWidgetRegistry? widgets = null, int opacity = CameraOverlayOpacity.DefaultPercent, PrintThumbnails? thumbnails = null, Action? bringAppToFront = null, LayerPeek.App.Platform.ILocalNetworkPrivacy? localNetwork = null, bool? macShortcuts = null, CameraMiniStripSettings? miniStrip = null, ICameraFeedFactory? feeds = null, Func<PrinterDefinition, PrinterDefinition>? first = null, IWindowActivator? activator = null, LayerPeek.App.Cameras.Recording.ICameraRecordings? recordings = null, LayerPeek.App.Platform.IWindowCloaking? cloaking = null, LayerPeek.Core.Display.IDisplayActivityService? display = null, LayerPeek.App.Platform.WindowingCapabilities? windowing = null)
    {
        _display = display;
        _feeds = feeds ?? Factory;
        _recordings = recordings;
        _macShortcuts = macShortcuts;
        LayoutWriter = new FakeLayoutWriter();
        States = states ?? new MemoryCameraWindowStateStore();
        _monitorPaths = monitorPaths;
        _thumbnails = thumbnails;
        _localNetwork = localNetwork;
        _widgets = widgets ?? TestOverlayWidgets.Registry([.. TestOverlayWidgets.Ids]);
        AppSettings settings = new()
        {
            Printers = [(first ?? (static p => p))(CameraPrinter("a", "Alpha", window, overlay, miniStrip)), CameraPrinter("b", "Beta", window, overlay, miniStrip), TestPrinters.Definition("c", "NoCamera")],
            CameraOverlayOpacityPercent = opacity,
        };
        ((IMonitoringObserver)Printers).ApplySettings(settings);
        // The cool-down states of the Cool-down widget and the mini preview strip (T-088, T-089) from the snapshots the test
        // raises, on the fake clock of the windows (the estimate counts down with it).
        // The tests follow the nozzle with a bed below 45 °C: the former nozzle threshold of 50 °C and a bed threshold the bed
        // does not exceed, so that the nozzle alone decides (T-109; the bed's own rules are tested in Core and App.Tests).
        Cooldown = new CooldownMonitor(Monitor, Time, NullLogger<CooldownMonitor>.Instance);
        Cooldown.Configure([.. settings.Printers.Select(static p => p with { CooldownThresholds = new(50, 45) })], settings.PollingInterval);
        Windows = new AuxiliaryWindowFactory(track, bringAppToFront: bringAppToFront, activator: activator).CameraWindows(Create, screens, measureChrome, predictChrome, cloaking, windowing);
    }

    public CooldownMonitor Cooldown { get; }

    public FakeCameraFeedFactory Factory { get; } = new();

    /// <summary>Records the "always on top" options saved by the pin of the windows (T-117); nothing on disk.</summary>
    public FakeTopmostWriter TopmostWriter { get; } = new();

    /// <summary>Records the layouts saved by the layout mode of the windows (T-091); nothing on disk.</summary>
    public FakeLayoutWriter LayoutWriter { get; }

    public FakeTimeProvider Time { get; } = new();

    /// <summary>The telemetry history the windows chart (T-084); empty and not configured until a test records samples.</summary>
    public TelemetryHistory History { get; } = new();

    public FakePrinterMonitor Monitor { get; } = new();

    public MonitoredPrinters Printers { get; } = new();

    public ICameraWindowStateStore States { get; }

    public CameraWindows Windows { get; }

    public IReadOnlyList<CameraViewModel> Created => _created;

    public static PrinterDefinition CameraPrinter(string id, string name, CameraWindowDefaults? window = null, CameraOverlayLayout? overlay = null, CameraMiniStripSettings? miniStrip = null) =>
        TestPrinters.Definition(id, name) with
        {
            Camera = new CameraSettings(enabled: true, StreamUri)
            {
                Window = window ?? CameraWindowDefaults.Default,
                Overlay = overlay ?? CameraOverlayLayout.Default,
                MiniStrip = miniStrip ?? CameraMiniStripSettings.Default,
            },
        };

    /// <summary>
    /// The settings were saved with <paramref name="miniStrip"/> for every printer with a camera (T-110): the monitored
    /// printers change like after Save in the settings window, and the open windows apply it on the UI thread.
    /// </summary>
    public void SaveMiniStrip(CameraMiniStripSettings miniStrip)
    {
        MonitoredPrintersState current = Printers.Current;
        AppSettings updated = new()
        {
            Printers = [.. (current.Printers ?? []).Select(p => p.Camera.Enabled ? p with { Camera = p.Camera with { MiniStrip = miniStrip } } : p)],
            CameraOverlayOpacityPercent = current.CameraOverlayOpacityPercent,
            MiniPreviewFrameRate = current.MiniPreviewFrameRate,
            ShowMiniPreviewFrameRate = current.ShowMiniPreviewFrameRate,
        };
        ((IMonitoringObserver)Printers).ApplySettings(updated);
        Avalonia.Threading.Dispatcher.UIThread.RunJobs();
    }

    /// <summary>
    /// The settings were saved with the frame rate <paramref name="rate"/> of the mini preview (T-185) and its badge on or
    /// off (T-251): the monitored printers change like after Save, and the open windows apply it on the UI thread.
    /// </summary>
    public void SaveMiniFrameRate(int? rate, bool badge = true)
    {
        MonitoredPrintersState current = Printers.Current;
        AppSettings updated = new()
        {
            Printers = [.. current.Printers ?? []],
            CameraOverlayOpacityPercent = current.CameraOverlayOpacityPercent,
            MiniPreviewFrameRate = rate,
            ShowMiniPreviewFrameRate = badge,
        };
        ((IMonitoringObserver)Printers).ApplySettings(updated);
        Avalonia.Threading.Dispatcher.UIThread.RunJobs();
    }

    public CameraWindow Open(string printerId = "a")
    {
        Assert.True(Windows.Show(printerId));
        return Windows.OpenWindows[printerId];
    }

    /// <summary>Opens the window and waits until the generated frame is drawn and the status overlay is gone.</summary>
    public async Task<(CameraWindow Window, FakeCameraFeed Feed)> OpenStreamingAsync(int width, int height, uint bgra, string printerId = "a")
    {
        // Counted before opening: the stream may create its feed on the thread pool before Open returns.
        int feeds = Factory.Feeds.Count;
        CameraWindow window = Open(printerId);
        FakeCameraFeed feed = await Factory.WaitForFeedAsync(feeds + 1);
        feed.SendColor(width, height, bgra);
        CameraViewModel viewModel = (CameraViewModel)window.DataContext!;
        await Ui.UntilAsync(() => viewModel.HasFrame && !viewModel.IsStatusVisible, "frame shown");
        return (window, feed);
    }

    /// <summary>
    /// The user resizes the mini preview with its bottom right grip to <paramref name="width"/> × <paramref name="height"/>
    /// and releases it; the window corrects its height afterwards (T-089). Headless has no size loop and runs the posted
    /// work right after the press: the size is set first, as the system's modal size loop does before
    /// <c>BeginResizeDrag</c> returns, then the grip is pressed and released.
    /// </summary>
    public static void ResizeMiniWithGrip(CameraWindow window, double width, double height)
    {
        ArgumentNullException.ThrowIfNull(window);
        window.Width = width;
        window.Height = height;
        window.Settle();
        Avalonia.Point grip = new(window.ClientSize.Width - 2, window.ClientSize.Height - 2);
        window.MouseDown(grip, Avalonia.Input.MouseButton.Left);
        window.MouseUp(grip, Avalonia.Input.MouseButton.Left);
        Avalonia.Threading.Dispatcher.UIThread.RunJobs();
        window.Settle();
        FinishMiniResize(window);
    }

    /// <summary>
    /// Waits for the end of a grip resize where there is no modal size loop (not Windows, T-095): the window corrects its
    /// height once its size has not changed for <see cref="CameraWindow.ResizeSettleTime"/>, a real-time timer of the
    /// dispatcher. On Windows the correction already ran when the grip was released, so this returns at once.
    /// </summary>
    public static void FinishMiniResize(CameraWindow window)
    {
        ArgumentNullException.ThrowIfNull(window);
        if (!window.IsMiniResizeSettling)
        {
            return;
        }

        // RunJobs never fires dispatcher timers in headless; a nested main loop does. It ends once the correction ran.
        DateTime deadline = DateTime.UtcNow + TestTimeouts.Wait;
        using CancellationTokenSource settled = new();
        Avalonia.Threading.DispatcherTimer poll = new(
            TimeSpan.FromMilliseconds(10),
            Avalonia.Threading.DispatcherPriority.Background,
            (_, _) =>
            {
                if (!window.IsMiniResizeSettling || DateTime.UtcNow > deadline)
                {
                    settled.Cancel();
                }
            });
        poll.Start();
        try
        {
            Avalonia.Threading.Dispatcher.UIThread.MainLoop(settled.Token);
        }
        finally
        {
            poll.Stop();
        }

        Assert.False(window.IsMiniResizeSettling, "The resize of the mini preview did not settle.");
        window.Settle();
    }

    /// <summary>
    /// Skips the fade of the window buttons (it runs on real time) for stable frames: each button fades on its own since
    /// T-117 (the pin stays dimmed while it is checked), so the transitions are removed from every button of the row. The
    /// outline of the mini preview brightens with the same pointer over the window (T-118), and the frame rate badge fades
    /// out where the buttons need its room (T-251), so their fades are removed too.
    /// </summary>
    public static void SkipWindowButtonFade(CameraWindow window)
    {
        ArgumentNullException.ThrowIfNull(window);
        foreach (Avalonia.Controls.Control button in window.Find<Avalonia.Controls.StackPanel>("CameraWindowButtons").Children)
        {
            button.Transitions = null;
        }

        window.GetVisualDescendants().OfType<Border>().Single(static b => b.Name == "MiniOutline").Transitions = null;
        window.GetVisualDescendants().OfType<Border>().Single(static b => b.Name == "FrameRateBadge").Transitions = null;
    }

    /// <summary>
    /// The status over the image (connecting, no signal, error) outside the image area, a text of it cut, collapsed or
    /// sticking out, or one of <paramref name="shown"/> not shown (T-097, T-188).
    /// </summary>
    public static IEnumerable<string> StatusProblems(CameraWindow window, string context, params string[] shown)
    {
        ArgumentNullException.ThrowIfNull(window);
        ArgumentNullException.ThrowIfNull(shown);
        Border status = window.GetVisualDescendants().OfType<Border>().Single(static b => b.Classes.Contains("overlay") && b.IsEffectivelyVisible);
        Control surface = window.GetVisualDescendants().OfType<Border>().Single(static b => b.Name == "Surface");
        Rect area = BoundsIn(surface, window);
        Rect bounds = BoundsIn(status, window);
        if (!area.Contains(bounds))
        {
            yield return $"{context}: the status {bounds} is outside the image area {area}.";
        }

        TextBlock[] texts = [.. status.GetVisualDescendants().OfType<TextBlock>().Where(static t => t.IsEffectivelyVisible)];
        foreach (string expected in shown)
        {
            if (!texts.Any(t => t.Text == expected))
            {
                yield return $"{context}: '{expected}' is not shown.";
            }
        }

        foreach (TextBlock text in texts)
        {
            if (text.TextLayout.TextLines.Any(static line => line.HasCollapsed))
            {
                yield return $"{context}: '{text.Text}' is cut.";
            }

            if (text.TextLayout.Height > text.Bounds.Height + 0.5 || text.TextLayout.Width > text.Bounds.Width + 0.5)
            {
                yield return $"{context}: '{text.Text}' needs {text.TextLayout.Width:0.#} × {text.TextLayout.Height:0.#} DIP but has {text.Bounds.Width:0.#} × {text.Bounds.Height:0.#}.";
            }

            Rect textBounds = BoundsIn(text, window);
            if (!bounds.Contains(textBounds))
            {
                yield return $"{context}: '{text.Text}' {textBounds} sticks out of the status {bounds}.";
            }
        }
    }

    public async ValueTask DisposeAsync()
    {
        Windows.Shutdown();
        foreach (CameraViewModel viewModel in _created)
        {
            viewModel.Dispose();
            await viewModel.StreamCompletion.WaitAsync(TestTimeouts.Wait);
        }

        Cooldown.Dispose();
    }

    private static Rect BoundsIn(Control control, Visual root) =>
        new(control.TranslatePoint(default, root) ?? throw new InvalidOperationException("Not in the window."), control.Bounds.Size);

    private CameraViewModel? Create(string printerId, PrinterDefinition? saved)
    {
        PrinterDefinition? printer = saved ?? Printers.Current.Printers?.FirstOrDefault(p => string.Equals(p.Id, printerId, StringComparison.OrdinalIgnoreCase));
        if (printer is null || CameraTarget.From(printer) is not { } target)
        {
            return null;
        }

        CameraStreamHub feed = CameraHubs.Immediate(new ReconnectingCameraFeed(_feeds, Time, NullLogger<ReconnectingCameraFeed>.Instance, CameraFeedOptions.Default));
        CameraViewModel viewModel = new(target, feed, Monitor, Printers, new AvaloniaUiDispatcher(), States, Time, CameraFeedOptions.Default, NullLogger<CameraViewModel>.Instance, _monitorPaths, _widgets, History, Cooldown, _thumbnails, LayoutWriter, _localNetwork, TopmostWriter, _recordings, _display);
        if (_macShortcuts is { } mac)
        {
            viewModel.UsesMacShortcuts = mac;
        }

        _created.Add(viewModel);
        return viewModel;
    }
}
