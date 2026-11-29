using Avalonia;
using Avalonia.Controls;
using Avalonia.Headless;

using LayerPeek.App.Cameras;
using LayerPeek.App.Platform;
using LayerPeek.App.Tests.Cameras;
using LayerPeek.App.UiTests.Infrastructure;
using LayerPeek.App.Windows;
using LayerPeek.Core.Cameras;

namespace LayerPeek.App.UiTests.Cameras;

/// <summary>
/// T-260: on the Wayland backend (<see cref="WindowingCapabilities.Wayland"/>) the camera window sets only its size; the
/// compositor places it. A position remembered in an X11 session stays for the next X11 session; without one the size is
/// remembered at the position the defaults give.
/// </summary>
public sealed class CameraWindowWaylandUiTests(HeadlessSession session)
{
    private static readonly CameraMonitorId Lg = new("LG HDR 4K", 1920, 1080);

    private static CameraViewModel ViewModel(CameraWindow window) => (CameraViewModel)window.DataContext!;

    [Fact]
    public Task TheNormalWindowGetsItsSizeButNoPosition() =>
        session.RunAsync(async scope =>
        {
            CameraWindowDefaults defaults = CameraWindowDefaults.Default with
            {
                StartMode = CameraWindowStartMode.Normal,
                Monitor = Lg,
                Normal = new CameraWindowLayout(new CameraWindowSize(640, 360), CameraWindowCorner.TopLeft),
            };
            await using CameraHarness harness = new(screens: FakeScreenCatalog.ThreeMonitors(), window: defaults, windowing: WindowingCapabilities.Wayland);

            CameraWindow window = harness.Open();
            window.Settle();

            Assert.Same(WindowingCapabilities.Wayland, window.Windowing);
            Assert.Equal(new Size(640, 360), window.ClientSize);
            // Not moved to the LG monitor on the left (negative X): the compositor decides.
            Assert.True(window.Position.X >= 0);
            Assert.NotEqual(WindowStartupLocation.Manual, window.WindowStartupLocation);
        });

    [Fact]
    public Task APositionRememberedOnX11IsKeptAndTheNewSizeRemembered() =>
        session.RunAsync(async scope =>
        {
            MemoryCameraWindowStateStore states = new();
            CameraWindowPlacement x11 = new(-1500, 300, 640, 360);
            states.Set("a", new CameraWindowState(CameraWindowMode.Normal, x11, Mini: null));
            await using CameraHarness harness = new(states: states, screens: FakeScreenCatalog.ThreeMonitors(), windowing: WindowingCapabilities.Wayland);

            CameraWindow window = harness.Open();
            window.Settle();
            Assert.Equal(new Size(640, 360), window.ClientSize);
            Assert.NotEqual(new PixelPoint(-1500, 300), window.Position);

            window.Width = 800;
            window.Height = 450;
            window.Settle();
            window.Close();

            Assert.Equal(new CameraWindowPlacement(-1500, 300, 800, 450), states.Get("a").Normal);
        });

    [Fact]
    public Task WithoutARememberedPositionTheSizeIsRememberedWhereTheDefaultsPutTheWindow() =>
        session.RunAsync(async scope =>
        {
            MemoryCameraWindowStateStore states = new();
            FakeScreenCatalog screens = FakeScreenCatalog.ThreeMonitors();
            CameraWindowDefaults defaults = CameraWindowDefaults.Default with { StartMode = CameraWindowStartMode.Mini };
            await using CameraHarness harness = new(states: states, screens: screens, window: defaults, windowing: WindowingCapabilities.Wayland);

            CameraWindow window = harness.Open();
            window.Settle();
            Assert.True(ViewModel(window).IsMini);
            window.Close();

            CameraWindowPlacement expected = CameraWindowPlanner.Place(defaults.Mini, screens.GetScreens().Single(s => s.Bounds.X == 0), WindowChrome.None);
            CameraWindowPlacement mini = states.Get("a").Mini!.Value;
            Assert.Equal((expected.X, expected.Y), (mini.X, mini.Y));
            Assert.Equal(320, mini.Width);
        });

    [Fact]
    public Task TheMiniPreviewHasItsOwnStableAppId() =>
        session.RunAsync(async scope =>
        {
            await using CameraHarness harness = new(screens: FakeScreenCatalog.ThreeMonitors(), windowing: WindowingCapabilities.Wayland);

            CameraWindow window = harness.Open();
            window.Settle();
            Assert.Null(WaylandProperties.GetAppId(window));

            ViewModel(window).ShowMiniCommand.Execute(null);
            window.Settle();
            Assert.Equal("LayerPeek.MiniPreview", WaylandProperties.GetAppId(window));

            ViewModel(window).ShowNormalCommand.Execute(null);
            window.Settle();
            Assert.Null(WaylandProperties.GetAppId(window));
        });
}
