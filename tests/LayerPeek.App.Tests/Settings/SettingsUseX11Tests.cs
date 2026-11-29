using LayerPeek.App.Settings;
using LayerPeek.Core.Settings;

using static LayerPeek.App.Tests.Settings.SettingsTestData;

namespace LayerPeek.App.Tests.Settings;

/// <summary>
/// The Linux option "Use X11 (XWayland) instead of Wayland" of the General tab (T-256): saved like any setting, applied by
/// the next start.
/// </summary>
public sealed class SettingsUseX11Tests : IDisposable
{
    private static readonly PasswordPolicy Supported = new(IsSupported: true, MaxBytes: 2560);

    private readonly FakeEditorStore _store = new();
    private SettingsViewModel? _viewModel;

    public void Dispose() => _viewModel?.Dispose();

    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public async Task LoadShowsTheSavedSetting(bool enabled)
    {
        SettingsViewModel vm = await LoadAsync(new AppSettings { UseX11 = enabled });

        Assert.Equal(enabled, vm.UseX11);
        Assert.False(vm.IsDirty);
    }

    [Fact]
    public async Task TurningItOnIsSaved()
    {
        SettingsViewModel vm = await LoadAsync(new AppSettings { Printers = [LinkPrinter("a", "Alpha")] });

        vm.UseX11 = true;
        Assert.True(vm.IsDirty);
        await vm.SaveCommand.ExecuteAsync(null);

        SettingsChange change = Assert.Single(_store.Saves);
        Assert.False(change.Original.UseX11);
        Assert.True(change.Updated.UseX11);
    }

    [Fact]
    public async Task TurningItBackIsNotAChange()
    {
        SettingsViewModel vm = await LoadAsync(new AppSettings { UseX11 = true });

        vm.UseX11 = false;
        vm.UseX11 = true;

        Assert.False(vm.IsDirty);
    }

    [Fact]
    public void TheOptionIsHiddenUnlessTheCompositionRootShowsIt()
    {
        // Shown on Linux only (AppServices sets ShowsUseX11 = OperatingSystem.IsLinux()).
        using SettingsViewModel vm = new(_store, new FakeConnectionTester(), Supported, static () => "x");

        Assert.False(vm.ShowsUseX11);
    }

    private async Task<SettingsViewModel> LoadAsync(AppSettings settings)
    {
        _store.Data = new SettingsEditorData(settings, SettingsLoadStatus.Loaded, [], Ids([.. settings.Printers.Select(static p => p.Id)]));
        _viewModel?.Dispose();
        _viewModel = new SettingsViewModel(_store, new FakeConnectionTester(), Supported, static () => Guid.NewGuid().ToString("N"));
        await _viewModel.LoadAsync();
        return _viewModel;
    }
}
