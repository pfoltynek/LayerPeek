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
/// Linux (T-260, user decision 2026-11-28): the window that explains a desktop without tray icons. In every language it is
/// within the smallest supported screen (T-033: 780 × 508) with no button text cut; "Open the manual" keeps it open, Quit
/// closes it (the app quits when it is closed).
/// </summary>
public sealed class TrayUnavailableWindowUiTests(HeadlessSession session)
{
    public static TheoryData<string> Languages => [.. AppLanguages.Supported];

    [Theory]
    [MemberData(nameof(Languages))]
    public Task FitsTheSmallestScreenInEveryLanguage(string language) =>
        session.RunAsync(async scope =>
        {
            Assert.True(new UiLanguage().Apply(language));
            TrayUnavailableWindow window = Open(scope, null);

            Assert.Equal(Strings.TrayUnavailableTitle, window.Title);
            Assert.Equal(Strings.TrayUnavailableMessage, window.Find<TextBlock>("TrayUnavailableMessage").Text);
            Size size = window.ClientSize;
            Assert.True(size.Width <= 780 && size.Height <= 508, $"{language}: {size} does not fit 780 × 508.");
            foreach (Button button in window.GetVisualDescendants().OfType<Button>())
            {
                foreach (TextBlock block in button.GetVisualDescendants().OfType<TextBlock>().Where(static t => !string.IsNullOrEmpty(t.Text)))
                {
                    TextBlock probe = new() { Text = block.Text, FontFamily = block.FontFamily, FontSize = block.FontSize, FontWeight = block.FontWeight };
                    probe.Measure(Size.Infinity);
                    Assert.True(probe.DesiredSize.Width <= block.Bounds.Width + 0.5, $"{language}: '{block.Text}' is cut.");
                }
            }

            await Task.CompletedTask;
        });

    [Fact]
    public Task OpenTheManualKeepsTheWindowAndQuitClosesIt() =>
        session.RunAsync(async scope =>
        {
            int opened = 0;
            bool closed = false;
            TrayUnavailableWindow window = Open(scope, () => opened++);
            window.Closed += (_, _) => closed = true;

            window.Click(window.Find<Button>("TrayUnavailableOpenManual"));
            window.Settle();
            Assert.Equal(1, opened);
            Assert.False(closed);

            window.Click(window.Find<Button>("TrayUnavailableQuit"));
            window.Settle();
            Assert.True(closed);
            Assert.Equal(1, opened);
            await Task.CompletedTask;
        });

    private static TrayUnavailableWindow Open(UiTestScope scope, Action? openManual)
    {
        TrayUnavailableWindow window = scope.Track(new TrayUnavailableWindow { OpenManual = openManual });
        window.Show();
        window.Settle();
        return window;
    }
}
