using Avalonia.Controls;
using Avalonia.Interactivity;

namespace LayerPeek.App.Windows;

/// <summary>
/// Linux (T-260): the message that the desktop shows no tray icons. <see cref="OpenManual"/> opens the manual; Quit closes the
/// window, and the app quits when it is closed (<c>App</c>).
/// </summary>
public sealed partial class TrayUnavailableWindow : Window
{
    public TrayUnavailableWindow()
    {
        InitializeComponent();
    }

    /// <summary>"Open the manual"; the window stays open.</summary>
    internal Action? OpenManual { get; init; }

    private void OnOpenManual(object? sender, RoutedEventArgs e) => OpenManual?.Invoke();

    private void OnQuit(object? sender, RoutedEventArgs e) => Close();
}
