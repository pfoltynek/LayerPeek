using System.Globalization;

using Avalonia.Controls;
using Avalonia.Interactivity;

using LayerPeek.App.Resources;

namespace LayerPeek.App.Windows;

/// <summary>
/// Linux (T-265, T-266): the offer of the first start from the AppImage: the entry in the application menu and the start after
/// login, both checked. "Apply" calls <see cref="AddToMenu"/> and <see cref="EnableAutostart"/> for the checked options and
/// closes; "Not now" and closing only close. Without <see cref="EnableAutostart"/> (no autostart in this run) its check box is
/// hidden. The caller records the offer either way.
/// </summary>
public sealed partial class AppMenuOfferWindow : Window
{
    public AppMenuOfferWindow()
    {
        InitializeComponent();
    }

    /// <summary>The <c>.AppImage</c> file named in the text.</summary>
    internal string AppImage
    {
        get;
        init
        {
            field = value;
            MessageText.Text = Format(Strings.AppMenuOfferMessage, value);
        }
    } = string.Empty;

    /// <summary>Adds the entry (set by the caller).</summary>
    internal Action? AddToMenu { get; init; }

    /// <summary>Switches the start after login on (set by the caller); <see langword="null"/>: the option is not offered.</summary>
    internal Action? EnableAutostart
    {
        get;
        init
        {
            field = value;
            AutostartCheckBox.IsVisible = value is not null;
        }
    }

    private void OnApply(object? sender, RoutedEventArgs e)
    {
        if (MenuCheckBox.IsChecked == true)
        {
            AddToMenu?.Invoke();
        }

        if (AutostartCheckBox.IsVisible && AutostartCheckBox.IsChecked == true)
        {
            EnableAutostart?.Invoke();
        }

        Close();
    }

    private void OnNotNow(object? sender, RoutedEventArgs e) => Close();

    private static string Format(string format, object? arg0) => string.Format(CultureInfo.CurrentCulture, format, arg0);
}
