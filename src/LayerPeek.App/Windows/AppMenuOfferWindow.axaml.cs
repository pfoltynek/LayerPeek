using System.Globalization;

using Avalonia.Controls;
using Avalonia.Interactivity;

using LayerPeek.App.Resources;

namespace LayerPeek.App.Windows;

/// <summary>
/// Linux (T-265): the offer of the first start from the AppImage to add LayerPeek to the application menu. "Add to menu"
/// calls <see cref="AddToMenu"/> and closes; "Not now" and closing only close. The caller records the offer either way.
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

    private void OnAdd(object? sender, RoutedEventArgs e)
    {
        AddToMenu?.Invoke();
        Close();
    }

    private void OnNotNow(object? sender, RoutedEventArgs e) => Close();

    private static string Format(string format, object? arg0) => string.Format(CultureInfo.CurrentCulture, format, arg0);
}
