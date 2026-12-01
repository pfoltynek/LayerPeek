using System.Reflection;
using System.Text.RegularExpressions;

using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;

using LayerPeek.App.Cameras;
using LayerPeek.App.Composition;
using LayerPeek.App.Logging;
using LayerPeek.App.Platform;
using LayerPeek.App.Settings;
using LayerPeek.App.Tests.Logging;
using LayerPeek.Core.Cameras;
using LayerPeek.Core.Images;
using LayerPeek.Core.Notifications;
using LayerPeek.Core.Printers;
using LayerPeek.Core.Secrets;
using LayerPeek.Core.Settings;
using LayerPeek.Tests.Shared;

namespace LayerPeek.App.Tests.Composition;

/// <summary>
/// The data folder of the app and the isolated test mode of the end-to-end tests (T-044): every file goes to the folder
/// of the environment, and the test mode never touches the Credential Manager, toasts or the Start menu shortcut.
/// </summary>
public sealed class AppEnvironmentTests
{
    /// <summary>
    /// T-020 (user decision 2026-10-29): the AOT smoke test starts the app with a switch that skips the notification center of
    /// macOS for that start only; without it production keeps its bundle. Only the exact switch counts, nothing else changes.
    /// </summary>
    [Theory]
    [InlineData(new string[0], AppEnvironment.ProductionBundleIdentifier)]
    [InlineData(new[] { AppEnvironment.SkipNotificationCenterArgument }, null)]
    [InlineData(new[] { "--other", AppEnvironment.SkipNotificationCenterArgument }, null)]
    [InlineData(new[] { "--LAYERPEEK-SMOKE-SKIP-NOTIFICATION-CENTER" }, AppEnvironment.ProductionBundleIdentifier)]
    [InlineData(new[] { "--layerpeek-smoke-skip-notification-center=1" }, AppEnvironment.ProductionBundleIdentifier)]
    public void TheSmokeSwitchOnlySkipsTheNotificationCenter(string[] arguments, string? expected)
    {
        Assert.Equal(expected, AppEnvironment.Production.NotificationBundleIdentifierFor(arguments));
        Assert.Equal(expected is null, AppEnvironment.SkipsNotificationCenter(arguments));
        // The environment itself is the same production environment either way.
        Assert.Equal(AppEnvironment.ProductionBundleIdentifier, AppEnvironment.Production.NotificationBundleIdentifier);
        Assert.False(AppEnvironment.Production.IsIsolated);
    }

    [Fact]
    public void TheSmokeSwitchIsNoTestStart()
    {
        // A Release start with it is a normal production start (a test start without the test mode would be refused).
        Assert.DoesNotContain("--layerpeek-e2e-", AppEnvironment.SkipNotificationCenterArgument, StringComparison.OrdinalIgnoreCase);
#if DEBUG
        Assert.False(AppEnvironment.IsTestStart([AppEnvironment.SkipNotificationCenterArgument], static _ => null));
        // The test bundle skips its notification center with the switch too.
        Assert.Null(AppEnvironment.ForTests(Path.Combine(Path.GetTempPath(), "layerpeek-skip-not-created"), toasts: true).NotificationBundleIdentifierFor([AppEnvironment.SkipNotificationCenterArgument]));
#endif
    }

    [Fact]
    public void ProductionUsesTheUserDataFolderAndIsNotIsolated()
    {
        Assert.False(AppEnvironment.Production.IsIsolated);
        Assert.Equal(AppDataPaths.GetDefaultDirectory(), AppEnvironment.Production.DataDirectory());
        // T-255: settings.json apart from the data on Linux (~/.config), in the data folder elsewhere.
        Assert.Equal(AppDataPaths.GetDefaultSettingsDirectory(), AppEnvironment.Production.SettingsDirectory());
    }

    [Fact]
    public void ProductionKeepsTheAppUserModelIdOfTheStartMenuShortcut()
    {
        Assert.Equal("LayerPeek", AppEnvironment.Production.AppUserModelId);
        if (OperatingSystem.IsWindows())
        {
            Assert.Equal(LayerPeek.App.Platform.Windows.WindowsAppIdentity.AppUserModelId, AppEnvironment.Production.AppUserModelId);
        }
    }

#if DEBUG
    [Fact]
    public void WithoutTheVariableTheProcessRunsInProduction()
    {
        Assert.SkipWhen(
            Environment.GetEnvironmentVariable(AppEnvironment.DataDirectoryVariable) is not null,
            "The test process itself runs in the test mode.");

        Assert.Same(AppEnvironment.Production, AppEnvironment.FromProcess());
    }

    [Fact]
    public void TestModeIsIsolatedAndUsesItsOwnFolder()
    {
        string folder = TestDirectories.NewDirectoryPath();

        AppEnvironment environment = AppEnvironment.ForTests(folder);

        Assert.True(environment.IsIsolated);
        Assert.Equal(Path.GetFullPath(folder), environment.DataDirectory());
        // T-255: the settings too, never the user's ~/.config on Linux.
        Assert.Equal(Path.GetFullPath(folder), environment.SettingsDirectory());
        // Test windows never group with the user's instance on the taskbar.
        Assert.Equal(AppEnvironment.TestAppUserModelId, environment.AppUserModelId);
        // Nothing is created up front.
        Assert.False(Directory.Exists(folder));
    }

    [Theory]
    [InlineData("relative")]
    [InlineData(@"..\up")]
    [InlineData(" ")]
    public void TestModeNeedsAnAbsoluteFolder(string folder)
    {
        Assert.ThrowsAny<ArgumentException>(() => AppEnvironment.ForTests(folder));
    }

    [Fact]
    public async Task TestModeKeepsEveryFileInItsFolderAndNothingInTheUserState()
    {
        string folder = TestDirectories.NewDirectoryPath();
        try
        {
            await using ServiceProvider services = AppServices.Create(environment: AppEnvironment.ForTests(folder));

            Assert.True(services.GetRequiredService<AppEnvironment>().IsIsolated);
            JsonSettingsStore settings = Assert.IsType<JsonSettingsStore>(services.GetRequiredService<ISettingsStore>());
            Assert.Equal(Path.Combine(folder, JsonSettingsStore.FileName), settings.FilePath);
            FilePrinterImageStore images = Assert.IsType<FilePrinterImageStore>(services.GetRequiredService<IPrinterImageStore>());
            Assert.Equal(Path.Combine(folder, FilePrinterImageStore.DirectoryName), images.DirectoryPath);
            JsonCameraWindowStateStore cameraWindows = Assert.IsType<JsonCameraWindowStateStore>(services.GetRequiredService<ICameraWindowStateStore>());
            Assert.Equal(Path.Combine(folder, JsonCameraWindowStateStore.FileName), cameraWindows.FilePath);

            // No Credential Manager, no toasts (and so no Start menu shortcut with the AppUserModelID).
            Assert.IsType<TestModeSecretStore>(services.GetRequiredService<ISecretStore>());
            // The settings window validates passwords like with the Credential Manager.
            Assert.Equal(new PasswordPolicy(IsSupported: true, MaxBytes: 2560), services.GetRequiredService<PasswordPolicy>());
            using (SettingsViewModel window = AppServices.CreateSettingsViewModel(services))
            {
                Assert.True(window.IsPasswordSupported);
            }

            Assert.Same(NullNotificationService.Instance, services.GetRequiredService<INotificationService>());

            // Really written there: settings, a custom printer image and a camera window state.
            await settings.SaveAsync(new AppSettings { Printers = [new PrinterDefinition { Id = "p1", Name = "P1", ConnectionType = ConnectionType.PrusaLink, Address = "127.0.0.1" }] }, TestContext.Current.CancellationToken);
            await images.SaveAsync("p1", TinyPng, TestContext.Current.CancellationToken);
            await cameraWindows.LoadAsync(TestContext.Current.CancellationToken);
            cameraWindows.Set("p1", CameraWindowState.Default with { Mode = CameraWindowMode.Mini });
            Assert.True(await cameraWindows.WaitForPendingSaveAsync(TimeSpan.FromSeconds(10)));

            Assert.True(File.Exists(settings.FilePath));
            Assert.True(File.Exists(images.GetFilePath("p1")));
            Assert.True(File.Exists(cameraWindows.FilePath));
        }
        finally
        {
            TestDirectories.Delete(folder);
        }
    }

    [Fact]
    public async Task TestModeSecretsLiveInMemoryAndCanBeSeeded()
    {
        string folder = TestDirectories.NewDirectoryPath();
        try
        {
            Directory.CreateDirectory(folder);
            await File.WriteAllTextAsync(
                Path.Combine(folder, TestModeSecretStore.SeedFileName),
                $"{SecretKeys.ForPrinter("p1")}\tRk7mPq2x\nmalformed line\n",
                TestContext.Current.CancellationToken);
            await using ServiceProvider services = AppServices.Create(environment: AppEnvironment.ForTests(folder));
            ISecretStore secrets = services.GetRequiredService<ISecretStore>();
            CancellationToken ct = TestContext.Current.CancellationToken;

            Assert.Equal("Rk7mPq2x", await secrets.GetAsync(SecretKeys.ForPrinter("p1"), ct));
            await secrets.SetAsync("other", "s3cret", ct);
            Assert.Equal("s3cret", await secrets.GetAsync("OTHER", ct));
            Assert.True(await secrets.DeleteAsync("other", ct));
            Assert.Null(await secrets.GetAsync("other", ct));

            // Never written back: the folder holds only the seed file.
            Assert.Equal([TestModeSecretStore.SeedFileName], Directory.GetFiles(folder).Select(Path.GetFileName));
        }
        finally
        {
            TestDirectories.Delete(folder);
        }
    }

    [Fact]
    public void TestModeLogsIntoItsFolderAndProductionIntoTheLogFolderOfTheOs()
    {
        string folder = TestDirectories.NewDirectoryPath();
        try
        {
            AppEnvironment environment = AppEnvironment.ForTests(folder);
            Assert.Equal(Path.Combine(environment.DataDirectory(), "logs"), environment.LogDirectory());
            using (AppLogging logging = AppLogging.Create(environment))
            {
                Assert.Equal(LogLevel.Debug, logging.Level.MinimumLevel);
                logging.Factory.CreateLogger("E2E").Write(LogLevel.Debug, "Window opened.");
            }

            string log = File.ReadAllText(LogFile.PathOf(environment.LogDirectory(), 0));
            Assert.Contains(" DBG [pid ", log, StringComparison.Ordinal);
            Assert.Contains("] E2E: Window opened.", log, StringComparison.Ordinal);

            Assert.Equal(AppDataPaths.GetDefaultLogDirectory(), AppEnvironment.Production.LogDirectory());
            // T-154: the caches likewise.
            Assert.Equal(AppDataPaths.GetDefaultCacheDirectory(), AppEnvironment.Production.CacheDirectory());
            Assert.Equal(Path.Combine(environment.DataDirectory(), "cache"), environment.CacheDirectory());
        }
        finally
        {
            TestDirectories.Delete(folder);
        }
    }

    /// <summary>The test mode exists only in Debug builds (the Release build of these tests checks the opposite).</summary>
    [Fact]
    public void TestModeIsPartOfDebugBuildsOnly()
    {
        Assert.Equal("Debug", typeof(AppEnvironment).Assembly.GetCustomAttribute<AssemblyConfigurationAttribute>()?.Configuration);
        Assert.NotNull(typeof(AppEnvironment).GetMethod(nameof(AppEnvironment.ForTests), BindingFlags.Public | BindingFlags.Static));
    }
#else
    [Fact]
    public void ReleaseBuildsHaveNoTestMode()
    {
        Assert.Null(typeof(AppEnvironment).GetMethod("ForTests", BindingFlags.Public | BindingFlags.Static | BindingFlags.NonPublic));
        Assert.Null(typeof(AppEnvironment).Assembly.GetType("LayerPeek.App.Platform.TestModeSecretStore"));
        // T-067: no browser replacement, no toast cleanup of the test app, no switch properties.
        Assert.Null(typeof(AppEnvironment).Assembly.GetType("LayerPeek.App.Platform.RecordingUrlLauncher"));
        Assert.Null(typeof(AppEnvironment).Assembly.GetType("LayerPeek.App.Platform.Windows.TestToastCleanup"));
        // T-133: no stand-in for Windows' notification setting.
        Assert.Null(typeof(AppEnvironment).Assembly.GetType("LayerPeek.App.Notifications.PretendedToastSetting"));
        Assert.Null(typeof(AppEnvironment).GetProperty("TestToasts", BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance));
        // T-238: no switch to the real browser in the test mode.
        Assert.Null(typeof(AppEnvironment).GetProperty("TestRealUrlLauncher", BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance));
        // T-020: no test bundle, no status mode, no cleanup of the test bundle's notifications; production keeps its bundle.
        Assert.Null(typeof(AppEnvironment).Assembly.GetType("LayerPeek.App.Platform.MacOS.TestNotificationCleanup"));
        Assert.Null(typeof(AppEnvironment).GetField("TestBundleIdentifier", BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Static));
        Assert.Null(typeof(AppEnvironment).GetField("NotificationStatusArgument", BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Static));
        // T-212: no list mode of the test bundle's notifications.
        Assert.Null(typeof(AppEnvironment).Assembly.GetType("LayerPeek.App.Platform.MacOS.TestNotificationList"));
        Assert.Null(typeof(AppEnvironment).Assembly.GetType("LayerPeek.App.Platform.MacOS.TestNotificationListJsonContext"));
        Assert.Null(typeof(AppEnvironment).GetField("NotificationListArgument", BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Static));
        Assert.Null(typeof(AppEnvironment).Assembly.GetType("LayerPeek.App.Platform.MacOS.MacUserNotificationCenter")?.GetMethod("ListDeliveredAsync", BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance));
        // T-213: no slowed-down feeds of the file jobs.
        Assert.Null(typeof(AppEnvironment).Assembly.GetType("LayerPeek.App.Cameras.Recording.TestPacedCameraFeedFactory"));
        Assert.Null(typeof(AppEnvironment).GetProperty("TestFileJobDelay", BindingFlags.Public | BindingFlags.NonPublic | BindingFlags.Instance));
        Assert.Equal(AppEnvironment.ProductionBundleIdentifier, AppEnvironment.Production.NotificationBundleIdentifier);
        Assert.Same(AppEnvironment.Production, AppEnvironment.FromProcess());
    }
#endif

    /// <summary>
    /// Guard against a new file location that bypasses <see cref="AppEnvironment"/> (and so the test mode): in the app's
    /// sources, the per-user folders, the default stores, the Credential Manager, the Start menu shortcut and the registry
    /// (Explorer's tray icon settings) appear only where the environment decides about them.
    /// </summary>
    [Fact]
    public void EveryPerUserLocationOfTheAppGoesThroughTheEnvironment()
    {
        string sources = Path.Combine(TestWorktree.Root, "src", "LayerPeek.App");
        (string Pattern, string[] AllowedFiles)[] rules =
        [
            (@"AppDataPaths\.GetDefaultDirectory", ["Composition/AppEnvironment.cs"]),
            (@"AppDataPaths\.GetDefaultLogDirectory", ["Composition/AppEnvironment.cs"]),
            // T-264: the XDG data home of the application menu entry of the AppImage (the test mode has a folder of its own).
            (@"AppDataPaths\.GetDefaultDesktopDataHome", ["Composition/AppEnvironment.cs"]),
            // T-259: the autostart folder of Linux (the test mode has a folder of its own).
            (@"AppDataPaths\.GetDefaultAutostartDirectory", ["Composition/AppEnvironment.cs"]),
            (@"\.CreateDefault\(", []),
            // The Start menu folder of the toast shortcut: only reached through toasts, which the test mode switches off (or, with
            // the Debug switch of T-067, to the test shortcut of its own).
            // The Windows folder of explorer.exe (T-048): a system folder, not per-user data.
            (@"Environment\.GetFolderPath|SpecialFolder\.", ["Platform/Windows/AppShortcutRegistration.cs", "Platform/FolderLauncher.cs"]),
            // macOS socket fallback next to the instance lock (its name carries the test suffix).
            (@"Path\.GetTemp(Path|FileName)", ["SingleInstance/InstanceTransports.cs"]),
            (@"new WindowsCredentialSecretStore\(", ["Composition/AppServices.cs"]),
            (@"new AppShortcutRegistration\(", ["Composition/AppServices.cs"]),
            // Explorer's tray icon settings (T-061): created only where the test mode switches the promotion off. The toast
            // activator (T-068): registered only with toasts (the test mode has its own activator), removed by the test cleanup.
            // T-017: Windows' notification settings of the app, deleted only by the uninstall hook (production identity), which
            // also clears the taskbar choice of the installed exe (AppServices.CreateInstallerHooks).
            (@"Microsoft\.Win32\.Registry|RegistryKey|\bRegistry\.(CurrentUser|LocalMachine|ClassesRoot|Users)\b", ["Platform/Windows/NotifyIconSettingsRegistry.cs", "Platform/Windows/ToastActivatorRegistration.cs", "Platform/Windows/WindowsNotificationSettingsRegistry.cs"]),
            (@"new NotifyIconSettingsRegistry\(", ["Composition/TrayHost.cs", "Composition/AppServices.cs"]),
            (@"new WindowsNotificationSettingsRegistry\(", ["Composition/AppServices.cs"]),
            // T-017: the autostart shortcut, only through AppEnvironment.AutostartShortcutPath (the test mode has its own folder).
            (@"StartupShortcutPath\(\)", ["Platform/Windows/AppShortcutRegistration.cs", "Composition/AppEnvironment.cs"]),
            (@"new StartupShortcutAutostart\(", ["Composition/AppServices.cs"]),
            (@"new WindowsComServerRegistry\(", ["Composition/AppServices.cs", "Platform/Windows/TestToastCleanup.cs"]),
            // T-020: the notification center of macOS, only for the bundle identifier the environment allows (Program.Main) or
            // the test bundle (its cleanup); System Settings only outside the test mode.
            (@"currentNotificationCenter", ["Platform/MacOS/MacUserNotificationCenter.cs"]),
            (@"MacUserNotificationCenter\.TryOpen\(", ["Program.cs", "Platform/MacOS/TestNotificationCleanup.cs"]),
            (@"MacSystemSettings\.Open\b", ["Composition/AppServices.cs"]),
        ];

        List<string> violations = [];
        foreach (string file in Directory.EnumerateFiles(sources, "*.cs", SearchOption.AllDirectories))
        {
            string relative = Path.GetRelativePath(sources, file).Replace('\\', '/');
            if (relative.StartsWith("obj/", StringComparison.Ordinal) || relative.StartsWith("bin/", StringComparison.Ordinal))
            {
                continue;
            }

            string text = File.ReadAllText(file);
            foreach ((string pattern, string[] allowed) in rules)
            {
                if (Regex.IsMatch(text, pattern) && !allowed.Contains(relative, StringComparer.Ordinal))
                {
                    violations.Add($"{relative}: {pattern}");
                }
            }
        }

        Assert.Empty(violations);
    }

    /// <summary>A 1×1 PNG (the image store accepts PNG only).</summary>
    private static readonly byte[] TinyPng = Convert.FromBase64String(
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==");
}
