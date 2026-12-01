using Avalonia.Controls;
using Avalonia.Interactivity;

namespace LayerPeek.App.Windows;

/// <summary>
/// Linux (T-264): "Uninstall…" of the settings. Shows the <c>.AppImage</c> to delete; "Uninstall and quit" calls
/// <see cref="Uninstall"/> (removes the menu entry and quits the app); "Open folder" shows the file in the file manager;
/// Cancel (the default, nothing is removed by Enter) closes.
/// </summary>
public sealed partial class UninstallWindow : Window
{
    public UninstallWindow()
    {
        InitializeComponent();
    }

    /// <summary>The <c>.AppImage</c> file the user deletes.</summary>
    internal string AppImage
    {
        get;
        init
        {
            field = value;
            PathBox.Text = value;
        }
    } = string.Empty;

    /// <summary>Removes the entry and quits (set by the caller).</summary>
    internal Action? Uninstall { get; init; }

    /// <summary>Opens the folder of the AppImage (set by the caller).</summary>
    internal Action? OpenFolder { get; init; }

    private void OnUninstall(object? sender, RoutedEventArgs e)
    {
        Close();
        Uninstall?.Invoke();
    }

    private void OnOpenFolder(object? sender, RoutedEventArgs e) => OpenFolder?.Invoke();

    private void OnCancel(object? sender, RoutedEventArgs e) => Close();
}
