using System.ComponentModel;

using Avalonia;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Threading;

using LayerPeek.App.Cameras;
using LayerPeek.App.Cameras.Mini;
using LayerPeek.App.Platform;
using LayerPeek.App.Platform.Windows;
using LayerPeek.Core.Cameras;

namespace LayerPeek.App.Windows;

/// <summary>
/// The mini preview with its info strip below the image (T-089): the window is the image (its height from the width and the
/// aspect ratio of the stream) plus the strip. Placing, remembering and correcting the height go through the pure functions
/// of <see cref="CameraMiniGeometry"/> (grow away from the nearest work area edge, stay on the work area).
/// </summary>
/// <remarks>
/// <para>
/// The height is computed again from the width after the user resized the window with its grips, when the first frame
/// tells the aspect ratio of the stream (or it changes) and when the strip changes its height (T-090). Placing the mini
/// preview (opening, switching to it, "Apply") uses its remembered or default <em>image</em> size and adds the strip.
/// </para>
/// <para>
/// Resizing: on Windows <c>BeginResizeDrag</c> runs the system's modal size loop and returns when the user releases the
/// grip, so the height is corrected right after it (nothing changes while dragging, so there is no flicker). On macOS
/// Avalonia.Native 12.1.4 has no resize drag (<c>BeginResizeDrag</c> does nothing) and the borderless window has no
/// resizable edges, so the window resizes itself (<see cref="ResizesItself"/>, T-038): the grip captures the pointer, the
/// dragged edges follow it (<see cref="CameraMiniGeometry.Resized"/>) and the height is corrected when the grip is
/// released. Elsewhere the correction follows once the size has not changed for <see cref="ResizeSettleTime"/> after a
/// grip was pressed. A correction never causes another one (it only sets the size it computed; the computation is
/// idempotent, and a size that is already right is not set again).
/// </para>
/// </remarks>
public sealed partial class CameraWindow
{
    /// <summary>Without a modal size loop (not Windows): the resize counts as finished after this long without a size change.</summary>
    internal static readonly TimeSpan ResizeSettleTime = TimeSpan.FromMilliseconds(300);

    private CameraMiniStripViewModel? _miniStrip;
    private bool _correctingMini;
    private DispatcherTimer? _resizeSettle;
    private OwnResize? _ownResize;

    /// <summary>
    /// The mini preview follows a dragged grip itself instead of asking the system (T-038): on macOS, where Avalonia.Native
    /// has no resize drag. Tests switch it on on other platforms.
    /// </summary>
    internal bool ResizesItself { get; set; } = OperatingSystem.IsMacOS();

    /// <summary>A grip drag the window follows itself: the window (position in pixels, client size in DIP) and the pointer in screen pixels when it was pressed.</summary>
    private sealed record OwnResize(Control Grip, IPointer Pointer, WindowEdge Edge, PixelPoint Start, CameraWindowPlacement Window);

    /// <summary>The window in the mini preview is at least this wide; the other modes at least <see cref="CameraWindowSize.MinWidth"/>.</summary>
    private static double MinWidthOf(CameraWindowMode mode) =>
        mode == CameraWindowMode.Mini ? CameraMiniGeometry.MinWidth : CameraWindowSize.MinWidth;

    /// <summary>The minimum size of <paramref name="mode"/> (before the window is placed in it).</summary>
    private void ApplyMinimumSize(CameraWindowMode mode) => MinWidth = MinWidthOf(mode);

    private void AttachMini(CameraViewModel viewModel)
    {
        _miniStrip = viewModel.MiniStrip;
        _miniStrip.PropertyChanged += OnMiniStripPropertyChanged;
    }

    private void DetachMini()
    {
        _resizeSettle?.Stop();
        EndOwnResize(correct: false);
        if (_miniStrip is not null)
        {
            _miniStrip.PropertyChanged -= OnMiniStripPropertyChanged;
            _miniStrip = null;
        }
    }

    private void OnMiniStripPropertyChanged(object? sender, PropertyChangedEventArgs e)
    {
        if (e.PropertyName == nameof(CameraMiniStripViewModel.StripHeight))
        {
            CorrectMiniSize();
        }
    }

    /// <summary>The view model changed something the mini preview follows (the aspect ratio of the stream).</summary>
    private void OnMiniViewModelPropertyChanged(string? propertyName)
    {
        if (propertyName == nameof(CameraViewModel.VideoAspectRatio))
        {
            CorrectMiniSize();
        }
    }

    /// <summary>
    /// Places the mini preview for its remembered or default image placement <paramref name="image"/> (position in pixels,
    /// size in DIP): the strip is added by the growth rule, on the work area of the monitor the image is on.
    /// </summary>
    private void PlaceMini(CameraWindowPlacement image)
    {
        if (!image.IsValid || _viewModel is not { } viewModel)
        {
            return;
        }

        (double scaling, PixelBounds? area) = MonitorOf(new PixelBounds(image.X, image.Y, 1, 1));
        SetBounds(CameraMiniGeometry.FromImage(image, scaling, area, viewModel.VideoAspectRatio, viewModel.MiniStrip.StripHeight));
    }

    /// <summary>
    /// The Wayland <c>app_id</c> of the mini preview (T-260): stable and not localized, so that a KWin window rule
    /// ("Keep above", matched by the window class) keeps the mini preview on top in every UI language; Wayland lets no
    /// client keep itself on top (<see cref="WindowingCapabilities.KeepsWindowsOnTop"/>). The other modes keep the app's
    /// <c>app_id</c> (<c>LayerPeek</c>, Avalonia's default: the name of the entry assembly, matching the <c>.desktop</c>
    /// file). Ignored on X11 (Avalonia sets <c>WM_CLASS</c> once per window), Windows and macOS.
    /// </summary>
    internal const string MiniPreviewAppId = "LayerPeek.MiniPreview";

    /// <summary>The Wayland <c>app_id</c> of the mode now (<see cref="MiniPreviewAppId"/> for the mini preview).</summary>
    private void UpdateAppId() =>
        WaylandProperties.SetAppId(this, _appliedMode == CameraWindowMode.Mini ? MiniPreviewAppId : null);

    /// <summary>Where the mini preview is, as the image placement to remember (the inverse of <see cref="PlaceMini"/>).</summary>
    private CameraWindowPlacement MiniPlacementNow(CameraViewModel viewModel)
    {
        double strip = viewModel.MiniStrip.StripHeight;
        PixelBounds window = CurrentBounds();
        (_, PixelBounds? area) = MonitorOf(window);
        CameraWindowPlacement image = CameraMiniGeometry.ToImage(window, DesktopScaling, area, strip);
        // The size exactly as the window has it (DIP), not converted back from pixels.
        return image with { Width = ClientSize.Width, Height = Math.Max(ClientSize.Height - strip, 1) };
    }

    /// <summary>
    /// The height of the shown mini preview from its width again (aspect ratio of the stream + strip), growing away from the
    /// nearest work area edge and staying on the work area. Does nothing in the other modes, while a mode is applied, while
    /// it corrects already, while the user drags a grip the window follows itself (corrected on release), or when the
    /// window is already right.
    /// </summary>
    private void CorrectMiniSize()
    {
        if (!_opened
            || _correctingMini
            || _ownResize is not null
            || _applyingMode
            || WindowState != WindowState.Normal
            || _appliedMode != CameraWindowMode.Mini
            || _viewModel is not { IsMini: true, IsResettingPlacement: false } viewModel)
        {
            return;
        }

        double scaling = DesktopScaling;
        PixelBounds current = CurrentBounds();
        (_, PixelBounds? area) = MonitorOf(current);
        CameraWindowPlacement target = CameraMiniGeometry.Correct(current, ClientSize.Width, scaling, area, viewModel.VideoAspectRatio, viewModel.MiniStrip.StripHeight);
        // Compared in pixels: the window has whole pixels (190.5 DIP at 100 % is 191 px), so a right window is not set again.
        if (target.X == current.X && target.Y == current.Y && Pixels(target.Width) == current.Width && Pixels(target.Height) == current.Height)
        {
            return;
        }

        _correctingMini = true;
        try
        {
            SetBoundsAtOnce(target, scaling);
        }
        finally
        {
            _correctingMini = false;
        }

        int Pixels(double dip) => Math.Max((int)Math.Round(dip * scaling, MidpointRounding.AwayFromZero), 1);
    }

    /// <summary>
    /// The shown window at <paramref name="window"/> (position in pixels, client size in DIP) on its own monitor, size and
    /// position at once (T-169): on Windows with one <c>SetWindowPos</c>, so that the height correction shows no state in
    /// between (the new height at the old top edge, then a jump when the window grows upwards or from its middle). Avalonia
    /// takes the new client size over from <c>WM_SIZE</c> (<c>Window.HandleResized</c> sets <c>Width</c> and
    /// <c>Height</c>) and the position from <c>WM_MOVE</c>. Only for a correction on the monitor the window is on
    /// (<paramref name="scaling"/> is its scaling): a move onto a monitor with another scale keeps the order of
    /// <see cref="SetBounds"/> (T-093). Elsewhere (macOS, no window handle) <see cref="SetBounds"/>.
    /// </summary>
    private void SetBoundsAtOnce(CameraWindowPlacement window, double scaling)
    {
        if (OperatingSystem.IsWindows()
            && IsVisible
            && TryGetPlatformHandle() is { HandleDescriptor: "HWND" } handle
            && WindowFrameNative.TryGetClientFrame(handle.Handle) is { } frame)
        {
            PixelBounds rect = CameraMiniGeometry.WindowRect(window, scaling, frame.Width, frame.Height);
            int error = WindowFrameNative.TrySetBounds(handle.Handle, rect.X, rect.Y, rect.Width, rect.Height);
            if (error == 0)
            {
                return;
            }

            // Set in two steps below instead (size, then position).
            _viewModel?.LogWindowBoundsFailed(error);
        }

        SetBounds(window);
    }

    /// <summary>The window at <paramref name="window"/> (position in pixels, client size in DIP).</summary>
    private void SetBounds(CameraWindowPlacement window)
    {
        Width = window.Width;
        Height = window.Height;
        ApplySizeBeforeMoving();
        MoveTo(window.X, window.Y);
    }

    /// <summary>
    /// The scaling and the work area of the monitor <paramref name="window"/> is on; without monitors the window's own
    /// scaling and no work area (the window is then not moved).
    /// </summary>
    private (double Scaling, PixelBounds? WorkArea) MonitorOf(PixelBounds window)
    {
        // T-260: on Wayland the position read back is no position; the window is then only resized.
        if (Windowing.PlacesWindows && CameraWindowPlanner.ScreenOf(window, ScreenCatalog.GetScreens()) is { } screen)
        {
            return (screen.Scaling, screen.UsableArea);
        }

        return (_opened ? DesktopScaling : 1.0, null);
    }

    /// <summary>
    /// A grip of the mini preview was pressed: the system resizes the window; afterwards its height follows its width
    /// (T-089 Q1, variant a).
    /// </summary>
    private void BeginMiniResize(Control grip, WindowEdge edge, PointerPressedEventArgs e)
    {
        if (ResizesItself)
        {
            BeginOwnResize(grip, edge, e);
            return;
        }

        BeginResizeDrag(edge, e);
        if (OperatingSystem.IsWindows())
        {
            // The modal size loop has ended: the user released the grip.
            Dispatcher.UIThread.Post(CorrectMiniSize, DispatcherPriority.Background);
            return;
        }

        _resizeSettle ??= new DispatcherTimer(ResizeSettleTime, DispatcherPriority.Background, OnResizeSettled);
        _resizeSettle.Stop();
        _resizeSettle.Start();
    }

    /// <summary>A resize without a modal size loop (not Windows) has not settled yet; its height correction is still to come.</summary>
    internal bool IsMiniResizeSettling => _resizeSettle?.IsEnabled == true;

    /// <summary>The client size changed: while a resize without a modal loop runs, its end is a moment later.</summary>
    private void OnMiniClientSizeChanged()
    {
        if (_resizeSettle is { IsEnabled: true } settle)
        {
            settle.Stop();
            settle.Start();
        }
    }

    private void OnResizeSettled(object? sender, EventArgs e)
    {
        _resizeSettle?.Stop();
        CorrectMiniSize();
    }

    /// <summary>Whether a grip drag that the window follows itself is running (tests).</summary>
    internal bool IsResizingItself => _ownResize is not null;

    private void BeginOwnResize(Control grip, WindowEdge edge, PointerPressedEventArgs e)
    {
        EndOwnResize(correct: false);
        _ownResize = new OwnResize(grip, e.Pointer, edge, this.PointToScreen(e.GetPosition(this)), new CameraWindowPlacement(Position.X, Position.Y, ClientSize.Width, ClientSize.Height));
        grip.PointerMoved += OnOwnResizeMoved;
        grip.PointerReleased += OnOwnResizeReleased;
        grip.PointerCaptureLost += OnOwnResizeCaptureLost;
        e.Pointer.Capture(grip);
    }

    private void OnOwnResizeMoved(object? sender, PointerEventArgs e)
    {
        if (_ownResize is not { } resize || e.Pointer != resize.Pointer)
        {
            return;
        }

        e.Handled = true;
        if (!e.GetCurrentPoint(this).Properties.IsLeftButtonPressed || _viewModel is not { IsMini: true } || WindowState != WindowState.Normal)
        {
            // The release was missed (e.g. outside the window before the capture took effect): the drag is over.
            EndOwnResize(correct: true);
            return;
        }

        PixelPoint now = this.PointToScreen(e.GetPosition(this));
        CameraWindowPlacement window = CameraMiniGeometry.Resized(resize.Window, resize.Edge, now.X - resize.Start.X, now.Y - resize.Start.Y, DesktopScaling, MinWidth, MinHeight);
        if (window != new CameraWindowPlacement(Position.X, Position.Y, Width, Height))
        {
            SetBounds(window);
        }
    }

    private void OnOwnResizeReleased(object? sender, PointerReleasedEventArgs e)
    {
        if (_ownResize is { } resize && e.Pointer == resize.Pointer)
        {
            e.Handled = true;
            EndOwnResize(correct: true);
        }
    }

    private void OnOwnResizeCaptureLost(object? sender, PointerCaptureLostEventArgs e)
    {
        if (_ownResize is { } resize && e.Pointer == resize.Pointer)
        {
            EndOwnResize(correct: true);
        }
    }

    /// <summary>Ends a grip drag the window follows itself; with <paramref name="correct"/> the height then follows the width.</summary>
    private void EndOwnResize(bool correct)
    {
        if (_ownResize is not { } resize)
        {
            return;
        }

        // First forget the drag: releasing the capture below raises PointerCaptureLost again.
        _ownResize = null;
        resize.Grip.PointerMoved -= OnOwnResizeMoved;
        resize.Grip.PointerReleased -= OnOwnResizeReleased;
        resize.Grip.PointerCaptureLost -= OnOwnResizeCaptureLost;
        if (resize.Pointer.Captured == resize.Grip)
        {
            resize.Pointer.Capture(null);
        }

        if (correct)
        {
            CorrectMiniSize();
        }
    }
}
