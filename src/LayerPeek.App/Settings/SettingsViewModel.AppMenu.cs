using CommunityToolkit.Mvvm.Input;

using LayerPeek.App.Platform;
using LayerPeek.App.Resources;

namespace LayerPeek.App.Settings;

/// <summary>
/// The application menu on the Startup and updates tab (T-264, Linux AppImage only, user decision 2026-11-28): whether
/// LayerPeek is in the menu, a button that adds or removes the entry at once (not with Save: it changes files of the desktop,
/// not settings) and "Uninstall…", which opens the uninstall window (<see cref="ShowUninstall"/>).
/// </summary>
public sealed partial class SettingsViewModel
{
    private IAppMenuEntry? _appMenu;
    private bool _isAppMenuAdded;
    private bool _appMenuFailed;
    private RelayCommand? _toggleAppMenuCommand;
    private RelayCommand? _uninstallCommand;

    /// <summary>The entry of the running AppImage (set by the composition root); <see langword="null"/>: no section.</summary>
    internal IAppMenuEntry? AppMenu
    {
        get => _appMenu;
        set
        {
            _appMenu = value;
            IsAppMenuAdded = value?.IsAdded ?? false;
            OnPropertyChanged(nameof(ShowsAppMenu));
            ToggleAppMenuCommand.NotifyCanExecuteChanged();
        }
    }

    /// <summary>Opens the uninstall window (set by the app with <see cref="AppMenu"/>).</summary>
    internal Action? ShowUninstall
    {
        get;
        set
        {
            field = value;
            UninstallCommand.NotifyCanExecuteChanged();
        }
    }

    /// <summary>The section is shown: the app runs from an AppImage.</summary>
    public bool ShowsAppMenu => _appMenu is not null;

    /// <summary>The entry exists.</summary>
    public bool IsAppMenuAdded
    {
        get => _isAppMenuAdded;
        private set
        {
            if (SetProperty(ref _isAppMenuAdded, value))
            {
                OnPropertyChanged(nameof(AppMenuStateText));
                OnPropertyChanged(nameof(AppMenuButtonText));
            }
        }
    }

    /// <summary>The last add or remove did not complete (the log says why).</summary>
    public bool ShowsAppMenuFailed
    {
        get => _appMenuFailed;
        private set => SetProperty(ref _appMenuFailed, value);
    }

    public string AppMenuStateText => _isAppMenuAdded ? Strings.SettingsAppMenuAdded : Strings.SettingsAppMenuNotAdded;

    public string AppMenuButtonText => _isAppMenuAdded ? Strings.SettingsAppMenuRemove : Strings.AppMenuOfferAdd;

    /// <summary>Adds the entry when it is missing, removes it when it exists.</summary>
    public IRelayCommand ToggleAppMenuCommand => _toggleAppMenuCommand ??= new RelayCommand(ToggleAppMenu, () => _appMenu is not null);

    /// <summary>Opens the uninstall window.</summary>
    public IRelayCommand UninstallCommand => _uninstallCommand ??= new RelayCommand(() => ShowUninstall?.Invoke(), () => ShowUninstall is not null);

    private void ToggleAppMenu()
    {
        if (_appMenu is not { } menu)
        {
            return;
        }

        bool complete = _isAppMenuAdded ? menu.Remove() : menu.Add();
        IsAppMenuAdded = menu.IsAdded;
        ShowsAppMenuFailed = !complete;
    }

    /// <summary>The texts of the section in the new language (<see cref="RefreshTexts"/>).</summary>
    private void RefreshAppMenuTexts()
    {
        OnPropertyChanged(nameof(AppMenuStateText));
        OnPropertyChanged(nameof(AppMenuButtonText));
    }
}
