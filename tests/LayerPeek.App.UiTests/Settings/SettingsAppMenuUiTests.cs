using Avalonia;
using Avalonia.Controls;
using Avalonia.VisualTree;

using LayerPeek.App.Localization;
using LayerPeek.App.Platform;
using LayerPeek.App.Resources;
using LayerPeek.App.Settings;
using LayerPeek.App.UiTests.Infrastructure;
using LayerPeek.Core.Settings;

namespace LayerPeek.App.UiTests.Settings;

/// <summary>
/// T-264 (Linux AppImage): the application menu section of the Startup and updates tab: its state, the button that adds or
/// removes the entry at once, "Uninstall…" and the hint to move an AppImage that cannot update itself; in every language
/// nothing is cut. Elsewhere (no AppImage) the section is not there.
/// </summary>
public sealed class SettingsAppMenuUiTests(HeadlessSession session)
{
    public static TheoryData<string> Languages => [.. AppLanguages.Supported];

    [Theory]
    [MemberData(nameof(Languages))]
    public Task TheSectionFitsInEveryLanguage(string language) =>
        session.RunAsync(async scope =>
        {
            Assert.True(new UiLanguage().Apply(language));
            FakeAppMenu menu = new() { Fails = true };
            SettingsWindowHarness ui = await SettingsWindowHarness.OpenAsync(scope, SettingsWindowHarness.StoreWith(), appMenu: menu, showUninstall: static () => { }, showsMoveAppImage: true);
            ui.ViewModel.SelectedTabIndex = SettingsViewModel.StartupUpdatesTab;
            ui.Window.Settle();
            // The longest state: the failure under the buttons.
            ui.Click("SettingsAppMenuToggle");
            ui.Window.Settle();

            Assert.True(ui.Find<TextBlock>("SettingsAppMenuFailed").IsEffectivelyVisible);
            Assert.True(ui.Find<TextBlock>("SettingsUpdateMoveAppImage").IsEffectivelyVisible);
            List<string> problems = [];
            foreach (Size size in new[] { new Size(780, 532), new Size(1366, 705) })
            {
                ui.Window.Width = size.Width;
                ui.Window.Height = size.Height;
                ui.Window.Settle();
                problems.AddRange(CutButtons(ui.Window, $"{language} / {size}"));
            }

            ui.Window.Close();
            Assert.True(problems.Count == 0, string.Join(Environment.NewLine, problems));
        });

    /// <summary>T-259: the Linux texts of the autostart option, available (AppImage) and disabled with the reason, fit.</summary>
    [Theory]
    [MemberData(nameof(Languages))]
    public Task TheLinuxAutostartTextsFitInEveryLanguage(string language) =>
        session.RunAsync(async scope =>
        {
            Assert.True(new UiLanguage().Apply(language));
            List<string> problems = [];
            foreach (bool needsAppImage in (bool[])[false, true])
            {
                SettingsWindowHarness ui = await SettingsWindowHarness.OpenAsync(scope, SettingsWindowHarness.StoreWith(), autostartNeedsInstallation: needsAppImage, linuxTerms: true, appMenu: needsAppImage ? null : new FakeAppMenu(), showUninstall: needsAppImage ? null : static () => { });
                ui.ViewModel.SelectedTabIndex = SettingsViewModel.StartupUpdatesTab;
                ui.Window.Settle();
                CheckBox option = ui.Find<CheckBox>("SettingsStartWithWindows");
                Assert.Equal(Strings.SettingsStartAfterLogin, option.Content);
                Assert.Equal(!needsAppImage, option.IsEnabled);
                if (needsAppImage)
                {
                    Assert.Equal(Strings.SettingsNeedsAppImage, ui.ViewModel.AutostartNeedsInstallationText);
                }

                foreach (Size size in new[] { new Size(780, 532), new Size(1366, 705) })
                {
                    ui.Window.Width = size.Width;
                    ui.Window.Height = size.Height;
                    ui.Window.Settle();
                    problems.AddRange(CutButtons(ui.Window, $"{language} / AppImage {!needsAppImage} / {size}"));
                }

                ui.Window.Close();
            }

            Assert.True(problems.Count == 0, string.Join(Environment.NewLine, problems));
        });

    [Fact]
    public Task TheButtonAddsAndRemovesTheEntryAtOnceAndUninstallOpensItsWindow() =>
        session.RunAsync(async scope =>
        {
            Assert.True(new UiLanguage().Apply("en"));
            FakeAppMenu menu = new();
            int uninstalls = 0;
            SettingsWindowHarness ui = await SettingsWindowHarness.OpenAsync(scope, SettingsWindowHarness.StoreWith(), appMenu: menu, showUninstall: () => uninstalls++);
            ui.ViewModel.SelectedTabIndex = SettingsViewModel.StartupUpdatesTab;
            ui.Window.Settle();

            Assert.True(ui.Find<StackPanel>("SettingsAppMenu").IsEffectivelyVisible);
            Assert.Equal(Strings.SettingsAppMenuNotAdded, ui.Find<TextBlock>("SettingsAppMenuState").Text);
            Assert.Equal(Strings.AppMenuOfferAdd, ui.Find<Button>("SettingsAppMenuToggle").Content);

            ui.Click("SettingsAppMenuToggle");
            ui.Window.Settle();
            Assert.True(menu.IsAdded);
            Assert.Equal(Strings.SettingsAppMenuAdded, ui.Find<TextBlock>("SettingsAppMenuState").Text);
            Assert.Equal(Strings.SettingsAppMenuRemove, ui.Find<Button>("SettingsAppMenuToggle").Content);
            Assert.False(ui.Find<TextBlock>("SettingsAppMenuFailed").IsEffectivelyVisible);
            // Not a setting: nothing to save.
            Assert.False(ui.ViewModel.IsDirty);

            ui.Click("SettingsAppMenuToggle");
            ui.Window.Settle();
            Assert.False(menu.IsAdded);
            Assert.Equal(2, menu.Calls);

            ui.Click("SettingsUninstall");
            Assert.Equal(1, uninstalls);
            ui.Window.Close();
        });

    [Fact]
    public Task WithoutAnAppImageTheSectionIsNotThere() =>
        session.RunAsync(async scope =>
        {
            SettingsWindowHarness ui = await SettingsWindowHarness.OpenAsync(scope, SettingsWindowHarness.StoreWith());
            ui.ViewModel.SelectedTabIndex = SettingsViewModel.StartupUpdatesTab;
            ui.Window.Settle();

            Assert.False(ui.Find<StackPanel>("SettingsAppMenu").IsEffectivelyVisible);
            Assert.False(ui.Find<TextBlock>("SettingsUpdateMoveAppImage").IsEffectivelyVisible);
            ui.Window.Close();
        });

    /// <summary>Button texts wider than their button.</summary>
    private static IEnumerable<string> CutButtons(Window window, string context)
    {
        foreach (Button button in window.GetVisualDescendants().OfType<Button>().Where(static b => b.IsEffectivelyVisible && b.TemplatedParent is null))
        {
            foreach (TextBlock block in button.GetVisualDescendants().OfType<TextBlock>().Where(static t => !string.IsNullOrEmpty(t.Text)))
            {
                TextBlock probe = new() { Text = block.Text, FontFamily = block.FontFamily, FontSize = block.FontSize, FontWeight = block.FontWeight };
                probe.Measure(Size.Infinity);
                if (probe.DesiredSize.Width > block.Bounds.Width + 0.5)
                {
                    yield return $"{context}: '{block.Text}' is cut ({block.Bounds.Width:0.#} of {probe.DesiredSize.Width:0.#} DIP).";
                }
            }
        }
    }

    private sealed class FakeAppMenu : IAppMenuEntry
    {
        public string AppImage => "/home/user/Applications/LayerPeek-1.2.0-linux-x64.AppImage";

        public bool IsAdded { get; private set; }

        public bool Fails { get; init; }

        public int Calls { get; private set; }

        public bool Add()
        {
            Calls++;
            IsAdded = !Fails;
            return !Fails;
        }

        public bool Remove()
        {
            Calls++;
            IsAdded = false;
            return !Fails;
        }
    }
}
