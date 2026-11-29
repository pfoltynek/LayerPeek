using Avalonia;
using Avalonia.Controls;
using Avalonia.VisualTree;

using LayerPeek.App.Localization;
using LayerPeek.App.Resources;
using LayerPeek.App.UiTests.Infrastructure;
using LayerPeek.App.Windows;
using LayerPeek.Core.Settings;

namespace LayerPeek.App.UiTests.Windows;

/// <summary>
/// Linux AppImage (T-265, T-266): the offer of the application menu and the start after login at the first start and the uninstall window. In every language
/// with a long path they fit the smallest supported screen (T-033: 780 × 508) with no button text cut; their buttons do
/// what they say and Enter never uninstalls.
/// </summary>
public sealed class AppMenuWindowsUiTests(HeadlessSession session)
{
    private const string LongPath = "/home/a-rather-long-user-name/Applications/3D printing/LayerPeek-1.2.0-linux-x64.AppImage";

    public static TheoryData<string> Languages => [.. AppLanguages.Supported];

    [Theory]
    [MemberData(nameof(Languages))]
    public Task TheOfferFitsTheSmallestScreenInEveryLanguage(string language) =>
        session.RunAsync(async scope =>
        {
            Assert.True(new UiLanguage().Apply(language));
            AppMenuOfferWindow window = Show(scope, new AppMenuOfferWindow { AppImage = LongPath, EnableAutostart = static () => { } });

            Assert.Equal(Strings.AppMenuOfferMenuOption, ((TextBlock)window.Find<CheckBox>("AppMenuOfferMenuOption").Content!).Text);
            Assert.Equal(Strings.SettingsStartAfterLogin, ((TextBlock)window.Find<CheckBox>("AppMenuOfferAutostartOption").Content!).Text);
            Assert.Contains(LongPath, window.Find<TextBlock>("AppMenuOfferMessage").Text, StringComparison.Ordinal);
            AssertFits(window, language);
            await Task.CompletedTask;
        });

    [Theory]
    [MemberData(nameof(Languages))]
    public Task TheUninstallWindowFitsTheSmallestScreenInEveryLanguage(string language) =>
        session.RunAsync(async scope =>
        {
            Assert.True(new UiLanguage().Apply(language));
            UninstallWindow window = Show(scope, new UninstallWindow { AppImage = LongPath });

            Assert.Equal(Strings.UninstallTitle, window.Title);
            Assert.Equal(LongPath, window.Find<TextBox>("UninstallAppImagePath").Text);
            AssertFits(window, language);
            await Task.CompletedTask;
        });

    [Fact]
    public Task ApplyDoesTheCheckedOptionsAndNotNowOnlyCloses() =>
        session.RunAsync(async scope =>
        {
            int added = 0;
            int autostarts = 0;
            // T-266: both options are checked; Apply does both and closes.
            AppMenuOfferWindow both = Show(scope, new AppMenuOfferWindow { AppImage = LongPath, AddToMenu = () => added++, EnableAutostart = () => autostarts++ });
            Assert.True(both.Find<CheckBox>("AppMenuOfferMenuOption").IsChecked);
            Assert.True(both.Find<CheckBox>("AppMenuOfferAutostartOption").IsChecked);
            bool closed = false;
            both.Closed += (_, _) => closed = true;
            both.Click(both.Find<Button>("AppMenuOfferApply"));
            both.Settle();
            Assert.Equal((1, 1), (added, autostarts));
            Assert.True(closed);

            // Only the menu entry: the unchecked autostart is left alone.
            AppMenuOfferWindow menuOnly = Show(scope, new AppMenuOfferWindow { AppImage = LongPath, AddToMenu = () => added++, EnableAutostart = () => autostarts++ });
            menuOnly.Click(menuOnly.Find<CheckBox>("AppMenuOfferAutostartOption"));
            menuOnly.Click(menuOnly.Find<Button>("AppMenuOfferApply"));
            menuOnly.Settle();
            Assert.Equal((2, 1), (added, autostarts));

            // No autostart in this run: its option is not there.
            AppMenuOfferWindow noAutostart = Show(scope, new AppMenuOfferWindow { AppImage = LongPath, AddToMenu = () => added++ });
            Assert.False(noAutostart.Find<CheckBox>("AppMenuOfferAutostartOption").IsVisible);
            noAutostart.Close();

            AppMenuOfferWindow notNow = Show(scope, new AppMenuOfferWindow { AppImage = LongPath, AddToMenu = () => added++, EnableAutostart = () => autostarts++ });
            closed = false;
            notNow.Closed += (_, _) => closed = true;
            notNow.Click(notNow.Find<Button>("AppMenuOfferNotNow"));
            notNow.Settle();
            Assert.Equal((2, 1), (added, autostarts));
            Assert.True(closed);
            await Task.CompletedTask;
        });

    [Fact]
    public Task UninstallRunsOnlyOnItsButtonAndOpenFolderKeepsTheWindow() =>
        session.RunAsync(async scope =>
        {
            int uninstalled = 0;
            int opened = 0;
            UninstallWindow window = Show(scope, new UninstallWindow { AppImage = LongPath, Uninstall = () => uninstalled++, OpenFolder = () => opened++ });
            bool closed = false;
            window.Closed += (_, _) => closed = true;

            // Enter is Cancel: nothing is removed by accident.
            Assert.True(window.Find<Button>("UninstallCancel").IsDefault);
            Assert.False(window.Find<Button>("UninstallConfirm").IsDefault);
            window.Click(window.Find<Button>("UninstallOpenFolder"));
            window.Settle();
            Assert.Equal(1, opened);
            Assert.False(closed);

            window.Click(window.Find<Button>("UninstallConfirm"));
            window.Settle();
            Assert.Equal(1, uninstalled);
            Assert.True(closed);

            UninstallWindow cancel = Show(scope, new UninstallWindow { AppImage = LongPath, Uninstall = () => uninstalled++ });
            cancel.Click(cancel.Find<Button>("UninstallCancel"));
            cancel.Settle();
            Assert.Equal(1, uninstalled);
            await Task.CompletedTask;
        });

    private static T Show<T>(UiTestScope scope, T window)
        where T : Window
    {
        scope.Track(window);
        window.Show();
        window.Settle();
        return window;
    }

    private static void AssertFits(Window window, string language)
    {
        Size size = window.ClientSize;
        Assert.True(size.Width <= 780 && size.Height <= 508, $"{language}: {size} does not fit 780 × 508.");
        // Check boxes wrap their text: nothing of it may be cut off at the bottom.
        foreach (CheckBox box in window.GetVisualDescendants().OfType<CheckBox>().Where(static b => b.IsEffectivelyVisible))
        {
            TextBlock text = (TextBlock)box.Content!;
            Assert.True(text.TextLayout.Height <= text.Bounds.Height + 0.5, $"{language}: '{text.Text}' is cut off at the bottom.");
            Assert.True(text.Bounds.Width <= window.ClientSize.Width, $"{language}: '{text.Text}' is wider than the window.");
        }

        foreach (Button button in window.GetVisualDescendants().OfType<Button>().Where(static b => b is not Avalonia.Controls.Primitives.ToggleButton))
        {
            foreach (TextBlock block in button.GetVisualDescendants().OfType<TextBlock>().Where(static t => !string.IsNullOrEmpty(t.Text)))
            {
                TextBlock probe = new() { Text = block.Text, FontFamily = block.FontFamily, FontSize = block.FontSize, FontWeight = block.FontWeight };
                probe.Measure(Size.Infinity);
                Assert.True(probe.DesiredSize.Width <= block.Bounds.Width + 0.5, $"{language}: '{block.Text}' is cut.");
            }
        }
    }
}
