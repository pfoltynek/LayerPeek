using System.Runtime.Versioning;

using Microsoft.Extensions.DependencyInjection;
using Microsoft.Extensions.Logging;

using LayerPeek.App.Cameras;
using LayerPeek.App.Cameras.Layout;
using LayerPeek.App.Cameras.Overlay;
using LayerPeek.App.Cameras.Recording;
using LayerPeek.App.Cooldown;
using LayerPeek.App.Detection;
using LayerPeek.App.Diagnostics;
using LayerPeek.App.History;
using LayerPeek.App.Installer;
using LayerPeek.App.Localization;
using LayerPeek.App.Logging;
using LayerPeek.App.Notifications;
using LayerPeek.App.Platform;
using LayerPeek.App.Platform.Linux;
using LayerPeek.App.Platform.MacOS;
using LayerPeek.App.Platform.Windows;
using LayerPeek.App.Previews;
using LayerPeek.App.Printers;
using LayerPeek.App.Settings;
using LayerPeek.App.Support;
using LayerPeek.App.Tray;
using LayerPeek.App.Tray.Menu;
using LayerPeek.App.Updates;
using LayerPeek.App.Windows;
using LayerPeek.Camera.FFmpeg;
using LayerPeek.Core.Cameras;
using LayerPeek.Core.Cameras.Recording;
using LayerPeek.Core.Cameras.Timelapse;
using LayerPeek.Core.Cooldown;
using LayerPeek.Core.Detection;
using LayerPeek.Core.Display;
using LayerPeek.Core.History;
using LayerPeek.Core.Images;
using LayerPeek.Core.Monitoring;
using LayerPeek.Core.Notifications;
using LayerPeek.Core.Previews;
using LayerPeek.Core.Printers;
using LayerPeek.Core.Secrets;
using LayerPeek.Core.Settings;
using LayerPeek.Core.Updates;
using LayerPeek.Core.Web;
using LayerPeek.PrusaLink;

namespace LayerPeek.App.Composition;

/// <summary>
/// Composition root. Every service is registered explicitly with a factory (no scanning, no reflection-based
/// constructor selection), as required by Native AOT. Platform implementations are chosen by OS here.
/// UI-thread-only objects (tray icons) are not registered: the container may be disposed off the UI thread;
/// <see cref="TrayHost"/> owns them instead.
/// </summary>
internal static partial class AppServices
{
    /// <param name="loggerFactory">
    /// Logger factory owned by the caller. Registered as an instance, so disposing the container does not dispose it:
    /// quitting still logs after the container is gone. <see langword="null"/>: the container creates its own.
    /// </param>
    /// <param name="cameraFeedFactory">Video decoder for tests; <see langword="null"/>: the app's (see <see cref="CreateCameraFeedFactory"/>).</param>
    /// <param name="cameraWindowStateStore">
    /// Where camera windows are remembered, for tests; <see langword="null"/>: <c>camera-windows.json</c> in the data folder.
    /// </param>
    /// <param name="environment">Data folder and isolation (T-044); <see langword="null"/>: <see cref="AppEnvironment.Production"/>.</param>
    /// <param name="logLevel">
    /// Minimum level of the file log, set from the settings (T-047); <see langword="null"/>: a level of its own, connected to
    /// nothing (tests).
    /// </param>
    /// <param name="uiDispatcher">
    /// The UI thread's dispatcher of the view models and observers; <see langword="null"/>: Avalonia's. Before Avalonia exists
    /// (T-099, macOS waiting for a display): a <see cref="StartupUiDispatcher"/> that later forwards to Avalonia's.
    /// </param>
    /// <param name="displayActivity">
    /// Whether the screen can be seen (T-186); <see langword="null"/>: the one of the OS (Windows: session and display
    /// notifications, started with the first camera window). Tests that create camera windows pass a fake.
    /// </param>
    public static ServiceProvider Create(
        ILoggerFactory? loggerFactory = null,
        Func<IServiceProvider, ICameraFeedFactory>? cameraFeedFactory = null,
        Func<IServiceProvider, ICameraWindowStateStore>? cameraWindowStateStore = null,
        AppEnvironment? environment = null,
        LogLevelSwitch? logLevel = null,
        IUiDispatcher? uiDispatcher = null,
        Func<IServiceProvider, IDisplayActivityService>? displayActivity = null) =>
        Create(loggerFactory, OperatingSystem.IsWindows(), cameraFeedFactory, cameraWindowStateStore, environment, logLevel, uiDispatcher: uiDispatcher, displayActivity: displayActivity);

    /// <param name="windows">Use the Windows notification implementation (only effective on Windows); lets tests check the other branch.</param>
    /// <param name="macNotifications">
    /// The notification center of macOS (T-020; only used on macOS when <paramref name="windows"/> is off); <see langword="null"/>:
    /// the one <c>Program.Main</c> opened for this run (<see cref="MacUserNotificationCenter.Shared"/>, none in tests).
    /// </param>
    internal static ServiceProvider Create(
        ILoggerFactory? loggerFactory,
        bool windows,
        Func<IServiceProvider, ICameraFeedFactory>? cameraFeedFactory = null,
        Func<IServiceProvider, ICameraWindowStateStore>? cameraWindowStateStore = null,
        AppEnvironment? environment = null,
        LogLevelSwitch? logLevel = null,
        IUserNotificationCenter? macNotifications = null,
        IUiDispatcher? uiDispatcher = null,
        Func<IServiceProvider, IDisplayActivityService>? displayActivity = null)
    {
        AppEnvironment env = environment ?? AppEnvironment.Production;
        ServiceCollection services = new();

        // The factory of the process (T-024: file log) when given; otherwise messages are discarded (tests).
        services.AddLogging();
        if (loggerFactory is not null)
        {
            services.AddSingleton(loggerFactory);
        }

        services.AddSingleton(TimeProvider.System);
        // Every file of the app lies in the data folder of the environment (T-044: the test folder in test mode).
        services.AddSingleton(env);
        services.AddSingleton<ISecretStore>(sp => CreateSecretStore(env, sp.GetRequiredService<ILoggerFactory>()));
        // Created on first use (by the monitoring session on a background thread), so building the provider touches no files.
        services.AddSingleton<ISettingsStore>(sp => new JsonSettingsStore(env.SettingsDirectory(), sp.GetRequiredService<TimeProvider>()));

        services.AddPrusaLink();
        services.AddSingleton<IPrinterClientFactory>(static sp => new PrinterClientFactory(sp.GetRequiredService<PrusaLinkClientFactory>()));
        services.AddSingleton<IPrinterMonitor>(static sp => new PrinterMonitor(
            sp.GetRequiredService<IPrinterClientFactory>(),
            sp.GetRequiredService<TimeProvider>(),
            sp.GetRequiredService<ILogger<PrinterMonitor>>()));

        if (uiDispatcher is not null)
        {
            // Registered as an instance: it outlives the container (posts of late continuations still find it).
            services.AddSingleton(uiDispatcher);
        }
        else
        {
            services.AddSingleton<IUiDispatcher>(static _ => new AvaloniaUiDispatcher());
        }
        // Language of the texts (T-029): applied at startup before any text exists, then from every saved setting.
        services.AddSingleton(static _ => new UiLanguage());
        services.AddSingleton(static sp => new UiLanguageObserver(sp.GetRequiredService<UiLanguage>(), sp.GetRequiredService<IUiDispatcher>()));
        // Detailed logging (T-047): the saved setting switches the level of the file log; the test mode stays at Debug.
        services.AddSingleton(sp => new DebugLoggingObserver(
            logLevel ?? new LogLevelSwitch(LogLevel.Information),
            env.IsIsolated,
            sp.GetRequiredService<ILogger<DebugLoggingObserver>>()));
        // T-146: "Recording" in the tooltip of a printer whose camera is recorded.
        services.AddSingleton(static sp => new TrayStatusViewModel(sp.GetRequiredService<IPrinterMonitor>(), sp.GetRequiredService<IUiDispatcher>(), sp.GetRequiredService<ICameraRecordings>()));
#if DEBUG
        // The test mode starts no browser: the addresses go to a file of its data folder (T-067), unless the macOS check
        // mac.open-fake asks for the real launcher (T-238).
        services.AddSingleton<IUrlLauncher>(sp => env.IsIsolated && !env.TestRealUrlLauncher
            ? new RecordingUrlLauncher(env.DataDirectory(), sp.GetRequiredService<ILogger<RecordingUrlLauncher>>())
            : new ProcessUrlLauncher(sp.GetRequiredService<ILogger<ProcessUrlLauncher>>()));
#else
        services.AddSingleton<IUrlLauncher>(static sp => new ProcessUrlLauncher(sp.GetRequiredService<ILogger<ProcessUrlLauncher>>()));
#endif
        // The log folder in Explorer / Finder (T-048).
        services.AddSingleton<IFolderLauncher>(static sp => new ProcessFolderLauncher(sp.GetRequiredService<ILogger<ProcessFolderLauncher>>()));
        // T-146: "Play last recording" opens the file in the system's default app (only .mp4 recordings).
#if DEBUG
        // The test mode never starts a player: the paths go to a file of its data folder (T-210).
        services.AddSingleton<IFileLauncher>(sp => env.IsIsolated
            ? new RecordingFileLauncher(env.DataDirectory(), sp.GetRequiredService<ILogger<RecordingFileLauncher>>())
            : new ProcessFileLauncher(sp.GetRequiredService<ILogger<ProcessFileLauncher>>()));
#else
        services.AddSingleton<IFileLauncher>(static sp => new ProcessFileLauncher(sp.GetRequiredService<ILogger<ProcessFileLauncher>>()));
#endif
        // Settings (T-015) and diagnostics (T-011) windows both exist.
        services.AddSingleton(static _ => TrayMenuOptions.ForCurrentPlatform);
        // Custom printer images (T-039): files in the data folder, next to settings.json on Windows and macOS (created on first
        // use, may throw without a data folder) and
        // the images in use, in memory for the tray menu and the diagnostics window.
        services.AddSingleton<IPrinterImageStore>(sp => new FilePrinterImageStore(env.DataDirectory(), sp.GetRequiredService<TimeProvider>()));
        services.AddSingleton(static _ => new CustomPrinterImages());
        // Opens PrusaLink logged in through the local web proxy registered by AddPrusaLink (T-028); the proxy starts on the
        // first click, and disposing the container (quit) stops it.
        services.AddSingleton(static sp => new PrinterWebOpener(
            sp.GetRequiredService<IPrinterWebGateway>(),
            sp.GetRequiredService<IUrlLauncher>(),
            sp.GetRequiredService<ILogger<PrinterWebOpener>>()));
        services.AddSingleton(static sp => new TrayMenuViewModel(
            sp.GetRequiredService<IPrinterMonitor>(),
            sp.GetRequiredService<IUiDispatcher>(),
            sp.GetRequiredService<PrinterWebOpener>(),
            sp.GetRequiredService<TrayMenuOptions>(),
            sp.GetRequiredService<CustomPrinterImages>(),
            // T-058: "A new version X.Y.Z is available" while one is offered.
            sp.GetRequiredService<UpdateOffer>(),
            // T-146: start / stop, play the last recording and open the folder in the submenu of a printer with a camera.
            sp.GetRequiredService<ICameraRecordings>()));
#if DEBUG
        // T-133: the stand-in for Windows' notification setting of the test app, only read by the toasts of the test mode.
        services.AddSingleton(static sp => new PretendedToastSetting(sp.GetRequiredService<ILogger<PretendedToastSetting>>()));
#endif
        // T-154: the "False alarm" button of a print failure notification; the detection service is resolved at the first
        // click (it depends on the notifications, whose clicks come through the router).
        services.AddSingleton(static sp => new FalseAlarmReporter(
            sp.GetRequiredService<PrintFailureDetectionService>,
            sp.GetRequiredService<ILogger<FalseAlarmReporter>>()));
        services.AddSingleton(static sp => new ToastActivationRouter(
            sp.GetRequiredService<PrinterWebOpener>(),
            sp.GetRequiredService<ILogger<ToastActivationRouter>>(),
            sp.GetRequiredService<TimeProvider>(),
            sp.GetRequiredService<FalseAlarmReporter>(),
            // T-164 / T-165: the tray menu's "Open recordings folder", resolved at the click (the recordings come after the
            // notifications, whose clicks come through the router).
            printerId => sp.GetRequiredService<ICameraRecordings>().OpenPrinterFolderAsync(printerId)));
        // T-154: the image files of print failure notifications (a file is all a toast or an attachment takes), at most a few.
        services.AddSingleton(static sp => new AlarmNotificationImages(
            Path.Combine(sp.GetRequiredService<AppEnvironment>().CacheDirectory(), "notification-images"),
            sp.GetRequiredService<ILogger<AlarmNotificationImages>>()));
        // Test mode (T-044): no toasts, so the Start menu shortcut with the AppUserModelID (T-010) is never written; with the
        // Debug switch of T-067 toasts of the test app with a shortcut of its own.
        // macOS (T-020): the notification center Program.Main opened for exactly the allowed bundle, or none.
        IUserNotificationCenter? userNotifications = !windows && OperatingSystem.IsMacOS() ? macNotifications ?? (OperatingSystem.IsMacOS() ? MacUserNotificationCenter.Shared : null) : null;
        // Linux (T-258): the notification server of the desktop; a click goes to the router like a toast's (any thread). The
        // test mode shows none, unless its Debug switch of T-067 asks for real notifications.
        bool linuxNotifications = !windows && OperatingSystem.IsLinux() && ShowsLinuxNotifications(env);
        services.AddSingleton(static sp =>
        {
            LinuxNotificationCenter center = new(sp.GetRequiredService<ILogger<LinuxNotificationCenter>>());
            center.AttachClickHandler(argument => _ = sp.GetRequiredService<ToastActivationRouter>().ActivateAsync(argument));
            return center;
        });
        services.AddSingleton(sp =>
        {
            IUserNotificationCenter? center = userNotifications ?? (linuxNotifications ? sp.GetRequiredService<LinuxNotificationCenter>() : null);
            return center is not null
                ? new UserNotificationService(center, UiLanguage.CurrentTextCulture, sp.GetRequiredService<ILogger<UserNotificationService>>())
                {
                    AlarmImages = sp.GetRequiredService<AlarmNotificationImages>(),
                }
                : CreateNotificationService(sp, windows, env);
        });
        // The warning "turned off in macOS / Windows" of the settings window, its button and the test notification (T-020,
        // T-101); the test mode never opens System Settings or Settings. Windows: only with the toasts of this run (none in the
        // test mode without toasts).
        services.AddSingleton(sp => new SystemNotificationSettingsOption(CreateSystemNotificationSettings(sp, userNotifications, env)));
        services.AddSingleton(static sp => new PrintEventNotifier(
            sp.GetRequiredService<IPrinterMonitor>(),
            sp.GetRequiredService<INotificationService>(),
            sp.GetRequiredService<ILogger<PrintEventNotifier>>()));
        services.AddSingleton(static sp => new PrintNotificationObserver(sp.GetRequiredService<PrintEventNotifier>()));
        // Cooling down after a print (T-079), per printer with its threshold; read by the cool-down widget and notification.
        services.AddSingleton(static sp => new CooldownMonitor(
            sp.GetRequiredService<IPrinterMonitor>(),
            sp.GetRequiredService<TimeProvider>(),
            sp.GetRequiredService<ILogger<CooldownMonitor>>()));
        services.AddSingleton(static sp => new CooldownObserver(sp.GetRequiredService<CooldownMonitor>()));
        // Optional "printer cooled down" notification (T-080), filtered and with sound like the other notifications.
        services.AddSingleton(static sp => new CooldownNotifier(
            sp.GetRequiredService<CooldownMonitor>(),
            sp.GetRequiredService<INotificationService>(),
            sp.GetRequiredService<ILogger<CooldownNotifier>>()));
        services.AddSingleton(static sp => new CooldownNotificationObserver(sp.GetRequiredService<CooldownNotifier>()));
        // In-memory only, one day per printer (T-012); read by the temperature chart (T-011).
        services.AddSingleton(static sp => new TelemetryHistory(logger: sp.GetRequiredService<ILogger<TelemetryHistory>>()));
        services.AddSingleton(static sp => new TelemetryHistoryObserver(sp.GetRequiredService<IPrinterMonitor>(), sp.GetRequiredService<TelemetryHistory>()));
        // macOS 15+ (T-097): "no route to host" to a printer or camera in the local network may be the denied Local Network
        // permission (Apple TN3179); the UI says where to allow it, offers to open System Settings there (only outside the test
        // mode) and the log gets one line per printer. Elsewhere never.
        services.AddSingleton<ILocalNetworkPrivacy>(sp => OperatingSystem.IsMacOSVersionAtLeast(15)
            ? new MacLocalNetworkPrivacy(
                sp.GetRequiredService<ILogger<MacLocalNetworkPrivacy>>(),
                OpenSystemSettings(env, sp.GetRequiredService<ILogger<MacLocalNetworkPrivacy>>()))
            : NoLocalNetworkPrivacy.Instance);
        services.AddSingleton(static sp => new LocalNetworkPrivacyObserver(sp.GetRequiredService<IPrinterMonitor>(), sp.GetRequiredService<ILocalNetworkPrivacy>()));
        // G-code previews (T-086 / T-087): in memory only, over the PrusaLink fetcher; told about every snapshot and the printers
        // of every run; decoded once per job and size for all camera windows. Disposed with the services.
        services.AddSingleton(static sp => new PrintPreviewCache(
            sp.GetRequiredService<PrusaLinkPreviewFetcher>(),
            sp.GetRequiredService<TimeProvider>(),
            sp.GetRequiredService<ILogger<PrintPreviewCache>>()));
        services.AddSingleton(static sp => new PrintPreviewObserver(sp.GetRequiredService<IPrinterMonitor>(), sp.GetRequiredService<PrintPreviewCache>()));
        services.AddSingleton(static sp => new PrintThumbnails(
            sp.GetRequiredService<PrintPreviewCache>(),
            new AvaloniaPrintThumbnailDecoder(),
            sp.GetRequiredService<IUiDispatcher>(),
            sp.GetRequiredService<TimeProvider>(),
            sp.GetRequiredService<ILogger<PrintThumbnails>>()));
        // Diagnostics window (T-011): the printers of the current run, and printer/firmware information on demand.
        services.AddSingleton(static _ => new MonitoredPrinters());
        services.AddSingleton<IPrinterInfoSource>(static sp => new PrinterInfoSource(sp.GetRequiredService<PrusaLinkClientFactory>()));
        // Cameras (T-014): printers whose camera address lost its credentials at startup, for the settings window.
        services.AddSingleton(static _ => new RemovedCameraCredentials());
        // T-151: the camera window of a switched-off printer closes and opens again once it is back (T-150 state machine);
        // the resume after sleep starts its delays again. The app attaches the camera windows once the UI runs.
        // T-262 (Linux): one systemd-logind client for both the resume and the screen lock.
        services.AddSingleton(static sp => new LogindMonitor(sp.GetRequiredService<ILogger<LogindMonitor>>()));
        services.AddSingleton(static sp => CreateSystemResumeEvents(sp));
        // T-186: camera windows pause while the session is locked or the display is off.
        services.AddSingleton(displayActivity ?? (static sp => CreateDisplayActivity(sp)));
        services.AddSingleton(sp => new CameraWindowAutoVisibilityObserver(
            sp.GetRequiredService<IPrinterMonitor>(),
            sp.GetRequiredService<ICameraWindowStateStore>(),
            sp.GetRequiredService<IUiDispatcher>(),
            sp.GetRequiredService<TimeProvider>(),
            sp.GetRequiredService<ILogger<CameraWindowAutoVisibilityObserver>>(),
            CameraWindowAutoOptions(env),
            sp.GetRequiredService<ISystemResumeEvents>()));
        services.AddSingleton(static sp => new MonitoringSession(
            sp.GetRequiredService<ISettingsStore>,
            sp.GetRequiredService<IPrinterMonitor>(),
            [
                // First: its language switch is posted to the UI thread before the menu and tooltip updates of the same settings.
                sp.GetRequiredService<UiLanguageObserver>(),
                sp.GetRequiredService<DebugLoggingObserver>(),
                // T-145: before the hub, so that a switched-off camera stops its recording before the hub ends the lease;
                // T-146: before the tray, whose tooltip and menu read the recording state of the new printers.
                sp.GetRequiredService<CameraRecordingObserver>(),
                sp.GetRequiredService<TrayStatusViewModel>(),
                sp.GetRequiredService<TrayMenuViewModel>(),
                sp.GetRequiredService<PrintNotificationObserver>(),
                // T-146: recording failures as notifications, with the printer names and notification settings of this run.
                sp.GetRequiredService<RecordingNotificationObserver>(),
                // T-165 / T-164: the end of a JPEG export or of a timelapse from a recording, with the printer names and
                // notification settings of this run.
                sp.GetRequiredService<TimelapseExportNotificationObserver>(),
                // Before the cool-down monitor: a raised threshold may cool a printer down while it is configured.
                sp.GetRequiredService<CooldownNotificationObserver>(),
                sp.GetRequiredService<CooldownObserver>(),
                sp.GetRequiredService<TelemetryHistoryObserver>(),
                sp.GetRequiredService<LocalNetworkPrivacyObserver>(),
                sp.GetRequiredService<PrintPreviewObserver>(),
                sp.GetRequiredService<CameraWindowAutoVisibilityObserver>(),
                // T-203: before the hub, so that a connection it starts for these settings decodes as they say.
                sp.GetRequiredService<CameraHardwareDecodingObserver>(),
                // Before MonitoredPrinters: the hub knows a new camera address before the open camera windows hear of it.
                sp.GetRequiredService<CameraStreamHubObserver>(),
                sp.GetRequiredService<MonitoredPrinters>(),
                // T-153: after the hub, so that a new camera address is known before detection takes its lease.
                sp.GetRequiredService<PrintFailureDetectionObserver>(),
                sp.GetRequiredService<ToastActivationRouter>(),
                // T-058: automatic checks, pre-releases and the notification switches of the update check.
                sp.GetRequiredService<UpdateOffer>(),
            ],
            sp.GetRequiredService<ILogger<MonitoringSession>>(),
            sp.GetRequiredService<RemovedCameraCredentials>(),
            sp.GetRequiredService<TimeProvider>(),
            sp.GetRequiredService<ICameraOverlayLayoutWriter>(),
            sp.GetRequiredService<ICameraWindowTopmostWriter>()));

        // Settings window (T-015): saving restarts the session above with the new settings; passwords go to the secret store;
        // web proxies of printers whose login changed are stopped (T-028).
        services.AddSingleton<ISettingsApplier>(static sp => sp.GetRequiredService<MonitoringSession>());
        services.AddSingleton(static sp => PasswordPolicy.For(sp.GetRequiredService<ISecretStore>()));
        services.AddSingleton<ISettingsEditorStore>(static sp => new SettingsEditorStore(
            sp.GetRequiredService<ISettingsStore>,
            sp.GetRequiredService<ISecretStore>(),
            sp.GetRequiredService<PasswordPolicy>(),
            sp.GetRequiredService<ISettingsApplier>(),
            sp.GetRequiredService<IPrinterWebGateway>(),
            sp.GetRequiredService<ILogger<SettingsEditorStore>>(),
            removedCameraCredentials: sp.GetRequiredService<RemovedCameraCredentials>(),
            imageStore: sp.GetRequiredService<IPrinterImageStore>,
            customImages: sp.GetRequiredService<CustomPrinterImages>(),
            monitorPaths: sp.GetRequiredService<ICameraMonitorPathUpdater>(),
            writeGate: sp.GetRequiredService<SettingsWriteGate>()));
        // A layout saved by a camera window is never lost between the reading and the writing of a settings window's save.
        // Registered as an instance: the container does not dispose it, so a save still running at exit never meets a
        // disposed gate (it holds no OS handle).
        services.AddSingleton(new SettingsWriteGate());
        services.AddSingleton<IConnectionTester>(static sp => new PrusaLinkConnectionTester(
            sp.GetRequiredService<IHttpClientFactory>(),
            sp.GetRequiredService<ISecretStore>(),
            sp.GetRequiredService<TimeProvider>(),
            sp.GetRequiredService<ILogger<PrusaLinkClient>>(),
            sp.GetRequiredService<ILocalNetworkPrivacy>()));
        // Start after logon (T-017), switched in the settings window: Windows only; the test mode's shortcut lives in its data
        // folder. Creating it touches nothing.
        // macOS (T-019): "Open at Login", the Login Item of SMAppService; the test mode's is a stand-in file in its data folder.
        // Linux (T-259): the entry in ~/.config/autostart, only for the AppImage; the test mode's is in its data folder.
        services.AddSingleton(sp => !windows && OperatingSystem.IsMacOS()
            ? CreateMacAutostart(env, sp.GetRequiredService<ILogger<LoginItemAutostart>>())
            : !windows && OperatingSystem.IsLinux()
                ? CreateLinuxAutostart(env, sp.GetRequiredService<ILogger<XdgAutostart>>())
                : CreateAutostart(env, windows, sp.GetRequiredService<ILogger<StartupShortcutAutostart>>()));
        AddUpdates(services, env, windows);

        AddCameras(services, cameraFeedFactory ?? CreateCameraFeedFactory, cameraWindowStateStore ?? CreateCameraWindowStateStore);
        // Size and maximized state of the settings and diagnostics windows (T-094, windows.json): app state, not settings.
        // Created on first use; TrayHost reads the file in the background at startup.
        services.AddSingleton(CreateAuxiliaryWindowStateStore);

        return services.BuildServiceProvider(new ServiceProviderOptions { ValidateOnBuild = true, ValidateScopes = true });
    }

    /// <summary>The OS notification settings of the settings window (T-020 macOS, T-101 Windows), or none.</summary>
    /// <summary>Linux (T-258): real notifications outside the test mode, and in it only with the Debug switch of T-067.</summary>
    private static bool ShowsLinuxNotifications(AppEnvironment environment)
    {
        if (!environment.IsIsolated)
        {
            return true;
        }

#if DEBUG
        return environment.TestToasts;
#else
        return false;
#endif
    }

    private static ISystemNotificationSettings? CreateSystemNotificationSettings(IServiceProvider services, IUserNotificationCenter? macCenter, AppEnvironment environment)
    {
        if (macCenter is not null)
        {
            ILogger<MacNotificationSettings> logger = services.GetRequiredService<ILogger<MacNotificationSettings>>();
            return new MacNotificationSettings(macCenter, OpenSystemSettings(environment, logger), UiLanguage.CurrentTextCulture, logger);
        }

        if (services.GetRequiredService<INotificationService>() is UserNotificationService { Center: LinuxNotificationCenter linux })
        {
            // T-258: no state to read and nothing to open; the test notification goes to the server.
            return new LinuxNotificationSettings(linux, UiLanguage.CurrentTextCulture, services.GetRequiredService<ILogger<LinuxNotificationSettings>>());
        }

        if (services.GetRequiredService<INotificationService>() is ToastNotificationService toasts)
        {
            ILogger<ToastNotificationSettings> logger = services.GetRequiredService<ILogger<ToastNotificationSettings>>();
            return new ToastNotificationSettings(toasts, OpenSystemSettings(environment, logger), logger);
        }

        return null;
    }

    /// <summary>
    /// How the app opens a pane of System Settings (T-020 Notifications, T-097 Local Network) or a page of Windows Settings
    /// (T-101 Notifications): really only outside the test mode; the test mode (never in Release builds) only logs it, like
    /// the stand-in Login Item (T-019).
    /// </summary>
    internal static Action<Uri> OpenSystemSettings(AppEnvironment environment, ILogger logger)
    {
        if (!environment.IsIsolated)
        {
            if (OperatingSystem.IsMacOS())
            {
                return MacSystemSettings.Open;
            }

            if (OperatingSystem.IsWindows())
            {
                return WindowsSystemSettings.Open;
            }
        }

        return address => LogSystemSettingsNotOpened(logger, address.OriginalString);
    }

    [LoggerMessage(Level = LogLevel.Information, Message = "Test mode: System Settings is not opened ({Address}).")]
    private static partial void LogSystemSettingsNotOpened(ILogger logger, string address);

    /// <summary>
    /// Windows: toasts (T-010). macOS: the notification center (T-020, chosen in <c>Create</c>); without it and on any other OS notifications are silently not sent.
    /// Creating the toast service starts nothing; <see cref="TrayHost"/> starts it, tests never do. The test mode shows no
    /// toasts, or (Debug switch, T-067) those of the test app with its own Start menu shortcut, never the production ones.
    /// </summary>
    private static INotificationService CreateNotificationService(IServiceProvider services, bool windows, AppEnvironment environment)
    {
        if (!windows || !OperatingSystem.IsWindows())
        {
            return NullNotificationService.Instance;
        }

        string appUserModelId = WindowsAppIdentity.AppUserModelId;
        Func<string?> shortcutPath = AppShortcutRegistration.DefaultShortcutPath;
        // The COM toast activator (T-068): Windows starts the plain exe for a click while the app does not run.
        List<string> activatorArguments = [];
        if (environment.IsIsolated)
        {
#if DEBUG
            if (!environment.TestToasts)
            {
                return NullNotificationService.Instance;
            }

            appUserModelId = AppEnvironment.TestAppUserModelId;
            shortcutPath = TestToastCleanup.DefaultShortcutPath;
            // A start by Windows for a test toast comes up as this test app again, never as the production app.
            activatorArguments = ToastActivatorCommandLine.TestServerArguments(Environment.GetCommandLineArgs()[1..], name => TestSwitch(environment, name));
#else
            return NullNotificationService.Instance;
#endif
        }

        ToastActivationRouter router = services.GetRequiredService<ToastActivationRouter>();
        WindowsToastPlatform platform = CreateWindowsToastPlatform(
            appUserModelId,
            shortcutPath,
            Environment.ProcessPath,
            environment.ToastActivatorClsid,
            activatorArguments,
            services.GetRequiredService<ILoggerFactory>());
        return new ToastNotificationService(
            platform,
            argument => _ = router.ActivateAsync(argument),
            UiLanguage.CurrentTextCulture,
            services.GetRequiredService<ILogger<ToastNotificationService>>())
        {
            AlarmImages = services.GetRequiredService<AlarmNotificationImages>(),
#if DEBUG
            // T-133: the end-to-end test pretends that Windows switched the test app's notifications off (never in production).
            Pretended = environment.IsIsolated ? services.GetRequiredService<PretendedToastSetting>() : null,
#endif
        };
    }

    /// <summary>
    /// The toast registrations of Windows (T-010, T-068): the COM toast activator (when <paramref name="activatorClsid"/> is
    /// set and the exe is known) and the Start menu shortcut. The same for a start and for the install hook of Velopack (T-017).
    /// </summary>
    /// <param name="activatorArguments">Further arguments of the activator's command line (the test switches of the test app).</param>
    [SupportedOSPlatform("windows")]
    private static WindowsToastPlatform CreateWindowsToastPlatform(
        string appUserModelId,
        Func<string?> shortcutPath,
        string? executable,
        Guid? activatorClsid,
        IReadOnlyList<string> activatorArguments,
        ILoggerFactory loggers)
    {
        ToastActivatorSettings? activator = activatorClsid is { } clsid && !string.IsNullOrEmpty(executable)
            ? new ToastActivatorSettings(clsid, ToastActivatorCommandLine.For(executable, [.. activatorArguments]))
            : null;
        return new WindowsToastPlatform(
            new AppShortcutRegistration(new WindowsShortcutStore(), loggers.CreateLogger<AppShortcutRegistration>()),
            shortcutPath,
            executable,
            loggers.CreateLogger<WindowsToastPlatform>(),
            appUserModelId,
            new ToastActivatorRegistration(new WindowsComServerRegistry(), loggers.CreateLogger<ToastActivatorRegistration>()),
            activator);
    }

    /// <summary>
    /// The Velopack installer hooks (T-017) with the production registrations of Windows: the hooks run only in an installed
    /// app, which is a Release build without the test mode.
    /// </summary>
    [SupportedOSPlatform("windows")]
    internal static InstallerHooks CreateInstallerHooks(ILoggerFactory loggers)
    {
        ArgumentNullException.ThrowIfNull(loggers);
        AppEnvironment production = AppEnvironment.Production;
        string? executable = Environment.ProcessPath;
        return new InstallerHooks(
            CreateWindowsToastPlatform(production.AppUserModelId, AppShortcutRegistration.DefaultShortcutPath, executable, production.ToastActivatorClsid, [], loggers),
            new WinRtToastHistory(),
            new WindowsComServerRegistry(),
            new WindowsNotificationSettingsRegistry(),
            // Only the entries of the installed exe (T-061); Explorer's other entries are never touched.
            new TrayIconPromotion(new NotifyIconSettingsRegistry(), loggers.CreateLogger<TrayIconPromotion>()),
            CreateAutostart(production, windows: true, loggers.CreateLogger<StartupShortcutAutostart>()).Autostart,
            // T-201: the settings of %APPDATA%\LayerPeek survive a reinstall and an uninstall; read only.
            new SettingsFileAutostartChoice(production.DataDirectory),
            executable,
            loggers.CreateLogger<InstallerHooks>());
    }

    /// <summary>
    /// The one-time migration of the autostart choice (T-201, <see cref="AutostartChoiceMigration"/>): only for the app
    /// installed by Velopack on Windows with the production identity, which is exactly when <paramref name="autostart"/>
    /// exists outside the test mode (<see cref="CreateAutostart(AppEnvironment, bool, ILogger{StartupShortcutAutostart})"/>:
    /// none for a <c>.zip</c>, a development build or a test host); never on macOS (no install hook reads the choice there).
    /// </summary>
    /// <param name="store">The settings store of the app; <see langword="null"/> when it is no settings file (no migration).</param>
    internal static AutostartChoiceMigration? CreateAutostartChoiceMigration(
        AppEnvironment environment,
        bool windows,
        IAutostart? autostart,
        JsonSettingsStore? store,
        ILogger<AutostartChoiceMigration> logger)
    {
        ArgumentNullException.ThrowIfNull(environment);
        ArgumentNullException.ThrowIfNull(logger);
        // Only an autostart that can tell "unknown" from "off" (the Startup folder shortcut).
        return windows && OperatingSystem.IsWindows() && !environment.IsIsolated && autostart is IAutostartState state && store is not null
            ? new AutostartChoiceMigration(state, new SettingsStoreAutostartChoice(store), logger)
            : null;
    }

    /// <summary>
    /// Start after logon (T-017): the app's shortcut in the Startup folder of the environment, to the running exe with the
    /// identity of the Start menu shortcut, only for the app installed by Velopack (user decision 2026-10-24: a shortcut
    /// into a <c>.zip</c> or a development build would never be removed). Not installed: no autostart, the settings show
    /// the option disabled with the reason. Nothing on other OS (macOS: T-019) and nothing for a process that is not the
    /// app's exe (a test host), so that nothing but the app can ever create the shortcut.
    /// </summary>
    internal static AutostartOption CreateAutostart(AppEnvironment environment, bool windows, ILogger<StartupShortcutAutostart> logger) =>
        CreateAutostart(environment, windows, logger, Environment.ProcessPath, File.Exists);

    /// <param name="executable">The running exe.</param>
    /// <param name="fileExists">Whether a file exists (for <see cref="VelopackInstallation.IsInstalled"/>).</param>
    internal static AutostartOption CreateAutostart(AppEnvironment environment, bool windows, ILogger<StartupShortcutAutostart> logger, string? executable, Func<string, bool> fileExists)
    {
        ArgumentNullException.ThrowIfNull(environment);
        ArgumentNullException.ThrowIfNull(logger);
        ArgumentNullException.ThrowIfNull(fileExists);
        if (!windows || !OperatingSystem.IsWindows() || string.IsNullOrEmpty(executable) || !TrayIconPromotion.AppliesTo(executable))
        {
            return new AutostartOption(null, NeedsInstallation: false);
        }

        if (!VelopackInstallation.IsInstalled(executable, fileExists))
        {
            return new AutostartOption(null, NeedsInstallation: true);
        }

        return new AutostartOption(
            new StartupShortcutAutostart(
                new WindowsShortcutStore(),
                environment.AutostartShortcutPath(),
                new AppShortcut(executable, environment.AppUserModelId, environment.ToastActivatorClsid),
                logger),
            NeedsInstallation: false);
    }

    /// <summary>
    /// "Open at Login" on macOS (T-019): only the app's own executable gets it, never a test host. The test mode always
    /// offers it with the stand-in Login Item of its data folder (user decision 2026-10-29). In production only the app
    /// running from its <c>LayerPeek.app</c> in a permanent place gets the real Login Item of <c>SMAppService</c>; a
    /// development build, a translocated app and the app on the mounted <c>.dmg</c> show the option disabled with the reason
    /// (like the <c>.zip</c> on Windows).
    /// </summary>
    [SupportedOSPlatform("macos")]
    internal static AutostartOption CreateMacAutostart(AppEnvironment environment, ILogger<LoginItemAutostart> logger) =>
        CreateMacAutostart(environment, logger, Environment.ProcessPath, MacAppBundle.IsOnReadOnlyVolume, static () => new SMAppServiceLoginItem());

    /// <param name="executable">The running executable.</param>
    /// <param name="isReadOnly">Whether a folder lies on a read-only volume.</param>
    /// <param name="loginItem">The real Login Item (created only for the app in its bundle, never in the test mode).</param>
    internal static AutostartOption CreateMacAutostart(
        AppEnvironment environment,
        ILogger<LoginItemAutostart> logger,
        string? executable,
        Func<string, bool> isReadOnly,
        Func<ILoginItemService> loginItem)
    {
        ArgumentNullException.ThrowIfNull(environment);
        ArgumentNullException.ThrowIfNull(logger);
        ArgumentNullException.ThrowIfNull(isReadOnly);
        ArgumentNullException.ThrowIfNull(loginItem);
        if (string.IsNullOrEmpty(executable) || !string.Equals(Path.GetFileName(executable), MacAppBundle.ExecutableName, StringComparison.Ordinal))
        {
            return new AutostartOption(null, NeedsInstallation: false);
        }

        if (environment.TestLoginItemPath() is { } standIn)
        {
            return new AutostartOption(new LoginItemAutostart(new StandInLoginItem(standIn, executable), logger));
        }

        return MacAppBundle.BundleOf(executable) is { } bundle && MacAppBundle.IsPermanentLocation(bundle, isReadOnly)
            ? new AutostartOption(new LoginItemAutostart(loginItem(), logger))
            : new AutostartOption(null, NeedsInstallation: true);
    }

    /// <summary>
    /// Start after login on Linux (T-259, user decision 2026-11-28): only the app's own executable gets it, never a test host.
    /// The test mode always offers it with the stand-in folder of its data folder (starting the running executable). In
    /// production only the app running from its AppImage (<see cref="VelopackInstallation.IsInstalledLinux"/>) gets the
    /// entry in <c>~/.config/autostart</c>, starting the <c>.AppImage</c> file; a development build shows the option
    /// disabled with the reason.
    /// </summary>
    internal static AutostartOption CreateLinuxAutostart(AppEnvironment environment, ILogger<XdgAutostart> logger) =>
        CreateLinuxAutostart(environment, logger, Environment.ProcessPath, Environment.GetEnvironmentVariable(VelopackInstallation.AppImageVariable), File.Exists);

    /// <param name="executable">The running executable.</param>
    /// <param name="appImage">The <c>.AppImage</c> file (<c>APPIMAGE</c>).</param>
    /// <param name="fileExists">Whether a file exists.</param>
    internal static AutostartOption CreateLinuxAutostart(AppEnvironment environment, ILogger<XdgAutostart> logger, string? executable, string? appImage, Func<string, bool> fileExists)
    {
        ArgumentNullException.ThrowIfNull(environment);
        ArgumentNullException.ThrowIfNull(logger);
        ArgumentNullException.ThrowIfNull(fileExists);
        if (string.IsNullOrEmpty(executable) || !IsAppExecutable(executable))
        {
            return new AutostartOption(null, NeedsInstallation: false);
        }

        if (environment.IsIsolated)
        {
            return new AutostartOption(new XdgAutostart(environment.AutostartDirectory(), executable, logger));
        }

        return VelopackInstallation.IsInstalledLinux(executable, appImage, fileExists)
            ? new AutostartOption(new XdgAutostart(environment.AutostartDirectory(), appImage!, logger))
            : new AutostartOption(null, NeedsInstallation: true);
    }

    /// <summary>
    /// The update check (T-058): the checker of this distribution (Q5 a), the remembered state in <c>update-state.json</c>, the
    /// service with its timer (Q1 a) and the offer the UI shows. Nothing is checked before monitoring hands over the first
    /// settings; creating the services touches no files and no network.
    /// </summary>
    private static void AddUpdates(ServiceCollection services, AppEnvironment environment, bool windows)
    {
        string version = AboutViewModel.ProductVersion(typeof(AppServices).Assembly);
        // GitHub asks for a User-Agent; the system proxy is used (the request goes to the internet, unlike the printers').
        services.AddHttpClient(GitHubReleaseChecker.HttpClientName, client => GitHubReleaseChecker.ConfigureClient(client, version))
            .RemoveAllLoggers();
        // The signed feed of Velopack and its signature (T-181); the system proxy is used, like for the release list.
        services.AddHttpClient(SignedUpdateSource.HttpClientName, client => SignedUpdateSource.ConfigureClient(client, version))
            .RemoveAllLoggers();
        services.AddSingleton(sp => CreateUpdateInstallation(environment, windows, sp.GetRequiredService<IHttpClientFactory>(), sp.GetRequiredService<ILogger<AppUpdates>>()));
        services.AddSingleton(static sp => CreateUpdateStateStore(sp));
        services.AddSingleton(sp =>
        {
            UpdateInstallation installation = sp.GetRequiredService<UpdateInstallation>();
            IUpdateChecker checker = (IUpdateChecker?)installation.Installer
                ?? CreateReleaseChecker(environment, sp.GetRequiredService<IHttpClientFactory>());
            return new UpdateCheckService(
                checker,
                ReleaseVersion.TryParse(version, out ReleaseVersion? running) ? running : ReleaseVersion.Parse("0.0.0"),
                sp.GetRequiredService<IUpdateStateStore>(),
                sp.GetRequiredService<INotificationService>(),
                sp.GetRequiredService<TimeProvider>(),
                sp.GetRequiredService<ILogger<UpdateCheckService>>(),
                UpdateTimings(environment));
        });
        services.AddSingleton(static sp =>
        {
            UpdateInstallation installation = sp.GetRequiredService<UpdateInstallation>();
            return new UpdateOffer(
                sp.GetRequiredService<UpdateCheckService>(),
                installation.Installer,
                installation.NeedsMoveToApplications,
                sp.GetRequiredService<IUrlLauncher>(),
                sp.GetRequiredService<ILogger<UpdateOffer>>());
        });
    }

    /// <summary>How the running copy updates (T-017, T-058).</summary>
    /// <param name="Installer">Velopack's updates of an installation that can update itself; <see langword="null"/> otherwise.</param>
    /// <param name="NeedsMoveToApplications">
    /// A macOS <c>.app</c> of Velopack that runs translocated or from the <c>.dmg</c> (Q8 a), or a Linux AppImage in a folder
    /// the user cannot write to (T-264): it cannot update itself where it runs.
    /// </param>
    internal sealed record UpdateInstallation(AppUpdates? Installer, bool NeedsMoveToApplications);

    /// <summary>
    /// Velopack's updates only in a Velopack installation: on Windows (T-017) and, since T-058, on macOS in a permanent place
    /// (a translocated app or one on the mounted <c>.dmg</c> cannot replace itself, Q8 a). Never in the test mode, except with
    /// the update feed of the end-to-end test (Q10 a), never for the <c>.zip</c> or a development build.
    /// </summary>
    private static UpdateInstallation CreateUpdateInstallation(AppEnvironment environment, bool windows, IHttpClientFactory httpClients, ILogger<AppUpdates> logger)
    {
        string? executable = Environment.ProcessPath;
        UpdateSource? testSource = null;
#if DEBUG
        testSource = environment.TestUpdateSource;
#endif
        if (environment.IsIsolated && testSource is null)
        {
            return new UpdateInstallation(null, NeedsMoveToApplications: false);
        }

        if (windows && OperatingSystem.IsWindows() && VelopackInstallation.IsInstalled(executable, File.Exists))
        {
            return new UpdateInstallation(new AppUpdates(new VelopackUpdateEngine(httpClients, testSource), logger), NeedsMoveToApplications: false);
        }

        if (!windows && OperatingSystem.IsMacOS() && VelopackInstallation.IsInstalledMac(executable, File.Exists))
        {
            return MacAppBundle.BundleOf(executable) is { } bundle && MacAppBundle.IsPermanentLocation(bundle, MacAppBundle.IsOnReadOnlyVolume)
                ? new UpdateInstallation(new AppUpdates(new VelopackUpdateEngine(httpClients, testSource), logger), NeedsMoveToApplications: false)
                : new UpdateInstallation(null, NeedsMoveToApplications: true);
        }

        if (!windows && OperatingSystem.IsLinux()
            && Environment.GetEnvironmentVariable(VelopackInstallation.AppImageVariable) is { } appImage
            && VelopackInstallation.IsInstalledLinux(executable, appImage, File.Exists))
        {
            // T-264: Velopack replaces the .AppImage in its folder; where the user cannot write (a system folder, a read-only
            // medium) it would ask for root through pkexec or fail, so the app explains to move the file instead and only
            // finds new versions there (like the macOS app outside Applications, Q8 a).
            return Path.GetDirectoryName(appImage) is { } folder && LinuxUnixNative.CanWriteInto(folder)
                ? new UpdateInstallation(new AppUpdates(new VelopackUpdateEngine(httpClients, testSource), logger), NeedsMoveToApplications: false)
                : new UpdateInstallation(null, NeedsMoveToApplications: true);
        }

        return new UpdateInstallation(null, NeedsMoveToApplications: false);
    }

    /// <summary>
    /// The GitHub REST checker of the <c>.zip</c> and development builds; in the test mode only the address of the test
    /// feed on the loopback (Q10 a), otherwise a checker that never asks anyone.
    /// </summary>
    private static IUpdateChecker CreateReleaseChecker(AppEnvironment environment, IHttpClientFactory httpClients)
    {
        if (!environment.IsIsolated)
        {
            // Only the app's own executable asks GitHub, never a test host that composes the production services.
            return IsAppExecutable(Environment.ProcessPath) ? new GitHubReleaseChecker(httpClients) : NoUpdateChecker.Instance;
        }

#if DEBUG
        if (environment.TestUpdateSource is { Address: { } address })
        {
            return new GitHubReleaseChecker(httpClients, address);
        }
#endif

        return NoUpdateChecker.Instance;
    }

    /// <summary>Whether <paramref name="executable"/> is the app (<c>LayerPeek</c>, <c>LayerPeek.exe</c>), not a test host.</summary>
    internal static bool IsAppExecutable(string? executable) =>
        !string.IsNullOrEmpty(executable)
        && string.Equals(Path.GetFileNameWithoutExtension(executable), MacAppBundle.ExecutableName, StringComparison.OrdinalIgnoreCase)
        && (Path.GetExtension(executable).Length == 0 || string.Equals(Path.GetExtension(executable), ".exe", StringComparison.OrdinalIgnoreCase));

    /// <summary>The test mode with an update feed checks right after the start; everything else follows Q1 a.</summary>
    private static UpdateCheckTimings UpdateTimings(AppEnvironment environment)
    {
#if DEBUG
        if (environment.TestUpdateSource is not null)
        {
            return UpdateCheckTimings.Default with { StartDelay = TimeSpan.FromSeconds(2) };
        }
#endif

        return UpdateCheckTimings.Default;
    }

    private static IUpdateStateStore CreateUpdateStateStore(IServiceProvider services)
    {
        try
        {
            return new JsonUpdateStateStore(
                services.GetRequiredService<AppEnvironment>().DataDirectory(),
                services.GetRequiredService<TimeProvider>(),
                services.GetRequiredService<ILogger<JsonUpdateStateStore>>());
        }
        catch (InvalidOperationException)
        {
            // No per-user data folder: the state is remembered for this run only.
            return new MemoryUpdateStateStore();
        }
    }

    /// <summary>
    /// The video decoder of the camera windows and of the camera test (T-014): FFmpeg. This is the only place that chooses
    /// it. Creating it loads nothing; missing native libraries surface as a camera error, the rest of the app works.
    /// T-203: hardware decoding follows the setting (<see cref="CameraHardwareDecodingObserver"/>); the Debug test mode may
    /// override it for measurements (<see cref="AppEnvironment.TestHardwareDecoderVariable"/>).
    /// </summary>
    private static readonly Func<IServiceProvider, ICameraFeedFactory> CreateCameraFeedFactory = static sp =>
    {
        FFmpegCameraFeedFactory factory = new(sp.GetRequiredService<ILogger<FFmpegCameraFeedFactory>>());
#if DEBUG
        if (sp.GetRequiredService<AppEnvironment>().TestHardwareDecoder is { } decoder)
        {
            factory.UseTestHardwareDecoder(decoder);
        }
#endif
        return factory;
    };

    /// <summary>
    /// The feeds the JPEG export and the timelapse from a recording read their file with; in the Debug test mode with
    /// <see cref="AppEnvironment.TestFileJobDelayVariable"/> slowed down per item (T-213), never in Release builds.
    /// </summary>
    private static ICameraFeedFactory FileJobFeeds(IServiceProvider sp)
    {
        ICameraFeedFactory feeds = sp.GetRequiredService<ICameraFeedFactory>();
#if DEBUG
        TimeSpan delay = sp.GetRequiredService<AppEnvironment>().TestFileJobDelay;
        if (delay > TimeSpan.Zero)
        {
            return new TestPacedCameraFeedFactory(feeds, delay);
        }
#endif

        return feeds;
    }

    /// <summary>
    /// The test mode (T-044) records into its data folder by default, never into the user's video folder; the E2E tests
    /// of T-146 delete it with the rest of their data.
    /// </summary>
    internal static CameraRecordingServiceOptions CameraRecordingOptions(AppEnvironment environment) => environment.IsIsolated
        ? new CameraRecordingServiceOptions { DefaultRoot = Path.Combine(environment.DataDirectory(), "Recordings") }
        : CameraRecordingServiceOptions.Default;

    /// <summary>
    /// Print failure detection (T-153): the detectors of LayerPeek.Detection (an explicit list, T-155 adds the first), the
    /// orchestration over the camera hub and its files. Off by default; idle (no lease, no work) unless a watched printer prints.
    /// Alarm snapshots go into the recording folders and count in their size limit; false alarm records into the data folder.
    /// </summary>
    private static void AddPrintFailureDetection(ServiceCollection services)
    {
        services.AddSingleton(static sp => new PrintFailureAlarmFiles(
            CameraRecordingStorage.Instance,
            Path.Combine(sp.GetRequiredService<AppEnvironment>().DataDirectory(), "detection", "false-alarms"),
            sp.GetRequiredService<TimeProvider>(),
            sp.GetRequiredService<ILogger<PrintFailureAlarmFiles>>()));
        services.AddSingleton(static sp => new PrintFailureDetectionService(
            sp.GetRequiredService<IPrinterMonitor>(),
            sp.GetRequiredService<CameraStreamHub>(),
            Detectors(sp.GetRequiredService<AppEnvironment>()),
            sp.GetRequiredService<CameraRecordingService>(),
            sp.GetRequiredService<PrintFailureAlarmFiles>(),
            AvaloniaJpegEncoder.Instance,
            sp.GetRequiredService<INotificationService>(),
            sp.GetRequiredService<TimeProvider>(),
            sp.GetRequiredService<ILogger<PrintFailureDetectionService>>()));
        services.AddSingleton(static sp => new PrintFailureDetectionObserver(sp.GetRequiredService<PrintFailureDetectionService>()));
        // T-154: one small last camera frame per printer for the bed region editor, written and read only by the settings window.
        services.AddSingleton<ILastCameraFrames>(static sp => new LastCameraFrameStore(
            Path.Combine(sp.GetRequiredService<AppEnvironment>().CacheDirectory(), "last-frames"),
            sp.GetRequiredService<ILogger<LastCameraFrameStore>>()));
    }

    /// <summary>
    /// The detectors of LayerPeek.Detection; in the Debug test mode with <see cref="AppEnvironment.TestFakeDetectorVariable"/>
    /// also the detector of the end-to-end tests (T-154), never in Release builds.
    /// </summary>
    private static IReadOnlyList<PrintFailureDetectorRegistration> Detectors(AppEnvironment environment)
    {
#if DEBUG
        if (environment.IsIsolated && environment.TestFakeDetector)
        {
            return [.. LayerPeek.Detection.PrintFailureDetectors.All, TestAlarmDetector.Registration];
        }
#else
        _ = environment;
#endif

        return LayerPeek.Detection.PrintFailureDetectors.All;
    }

    /// <summary>Camera windows and the camera test of the settings window (T-014), on top of <paramref name="cameraFeedFactory"/>.</summary>

    private static void AddCameras(
        ServiceCollection services,
        Func<IServiceProvider, ICameraFeedFactory> cameraFeedFactory,
        Func<IServiceProvider, ICameraWindowStateStore> cameraWindowStateStore)
    {
        services.AddSingleton(cameraFeedFactory);
        // User decision (T-014): 15 s to connect, 10 s without a frame. Between attempts 5 s, doubled while they keep
        // failing up to 1 min like the printers' PrinterMonitorOptions.MaxBackoff (user decision 2026-11-10, T-188).
        services.AddSingleton(static _ => new CameraFeedOptions
        {
            ConnectTimeout = TimeSpan.FromSeconds(15),
            FrameTimeout = TimeSpan.FromSeconds(10),
            ReconnectDelay = TimeSpan.FromSeconds(5),
            MaxReconnectDelay = TimeSpan.FromMinutes(1),
        });
        // Stateless: every enumeration is its own connection; only the hub below enumerates it.
        services.AddSingleton(static sp => new ReconnectingCameraFeed(
            sp.GetRequiredService<ICameraFeedFactory>(),
            sp.GetRequiredService<TimeProvider>(),
            sp.GetRequiredService<ILogger<ReconnectingCameraFeed>>(),
            sp.GetRequiredService<CameraFeedOptions>()));
        // T-143: one shared connection per printer for the camera window (and its mini preview), the camera test of a saved
        // camera and later recording and failure detection; closes 10 s after its last lease (user decision 2026-11-03).
        // Follows the cameras of every monitoring run; stopped with a time limit when quitting (ServiceHost).
        services.AddSingleton(static sp => new CameraStreamHub(
            sp.GetRequiredService<ReconnectingCameraFeed>(),
            sp.GetRequiredService<TimeProvider>(),
            sp.GetRequiredService<ILogger<CameraStreamHub>>()));
        services.AddSingleton(static sp => new CameraStreamHubObserver(sp.GetRequiredService<CameraStreamHub>()));
        // T-203: the "Hardware decoding" setting goes to the decoder after loading and every save.
        services.AddSingleton(static sp => new CameraHardwareDecodingObserver(sp.GetRequiredService<ICameraFeedFactory>()));
        // T-144: recordings remux the hub's packets into fragmented MP4 (FFmpeg, never an encoder); when and where to
        // record is decided by T-145. Creating them loads nothing; a build without the muxer reports "not available".
        services.AddSingleton<ICameraRecordingWriterFactory>(static _ => new FFmpegCameraRecordingWriterFactory());
        // T-148: the recorder also starts the dashcams (the last minutes in memory, saved on an event).
        services.AddSingleton<ICameraRecorder>(static sp => new CameraRecorder(
            sp.GetRequiredService<CameraStreamHub>(),
            sp.GetRequiredService<ICameraRecordingWriterFactory>(),
            sp.GetRequiredService<ILogger<CameraRecorder>>(),
            sp.GetRequiredService<TimeProvider>()));
        // T-158: timelapses take key frames of the hub's packets (a lease of key frames only, no decoder) into MP4 at 30 fps.
        services.AddSingleton<ICameraTimelapseRecorder>(static sp => new CameraTimelapseRecorder(
            sp.GetRequiredService<CameraStreamHub>(),
            sp.GetRequiredService<ICameraRecordingWriterFactory>(),
            sp.GetRequiredService<ILogger<CameraTimelapseRecorder>>()));
        // T-145: when and where to record (manual, automatic during prints), the folder, the size limit and the rotation;
        // T-160: the same for the timelapses (manual, automatic during prints, a frame every interval).
        // Idle without recordings; quitting waits for running recordings to complete their files (ServiceHost).
        services.AddSingleton(static sp => new CameraRecordingService(
            sp.GetRequiredService<IPrinterMonitor>(),
            sp.GetRequiredService<ICameraRecorder>(),
            CameraRecordingStorage.Instance,
            sp.GetRequiredService<TimeProvider>(),
            sp.GetRequiredService<ILogger<CameraRecordingService>>(),
            CameraRecordingOptions(sp.GetRequiredService<AppEnvironment>()),
            sp.GetRequiredService<ICameraTimelapseRecorder>()));
        services.AddSingleton(static sp => new CameraRecordingObserver(sp.GetRequiredService<CameraRecordingService>()));
        // T-165: the JPEG export of a finished timelapse, only on demand from the tray menu: the decoder reads the file
        // (FFmpeg, MP4), Avalonia / Skia encodes (variant A1, nothing native added); idle without an export. The service keeps
        // the timelapse and the folder being written away from its rotation and counts the folder afterwards.
        services.AddSingleton(static sp => new CameraTimelapseJpegExporter(
            FileJobFeeds(sp),
            AvaloniaJpegSequenceEncoderFactory.Instance,
            sp.GetRequiredService<ILogger<CameraTimelapseJpegExporter>>(),
            sp.GetRequiredService<CameraRecordingService>()));
        // The open dialog of a tray app: a free-standing NSOpenPanel on macOS, Avalonia's dialog with a hidden owner elsewhere.
        services.AddSingleton<IRecordingFilePicker>(static sp => OperatingSystem.IsMacOS()
            ? new MacRecordingFilePicker(sp.GetRequiredService<ILogger<MacRecordingFilePicker>>())
            : new StorageProviderRecordingFilePicker(sp.GetRequiredService<ILogger<StorageProviderRecordingFilePicker>>()));
        // T-164: a timelapse from a finished recording, only on demand from the tray menu: the demuxer reads the packets (no
        // decoder), the recording writer remuxes the chosen key frames (MP4, 30 fps); idle without a job. The service keeps the
        // recording and the file being written away from its rotation and counts the file afterwards.
        services.AddSingleton(static sp => new CameraTimelapseFromRecordingMaker(
            FileJobFeeds(sp),
            sp.GetRequiredService<ICameraRecordingWriterFactory>(),
            sp.GetRequiredService<ILogger<CameraTimelapseFromRecordingMaker>>(),
            sp.GetRequiredService<CameraRecordingService>()));
        services.AddSingleton(static sp => new TimelapseExportNotificationObserver(
            sp.GetRequiredService<CameraTimelapseJpegExporter>(),
            sp.GetRequiredService<INotificationService>(),
            sp.GetRequiredService<ILogger<TimelapseExportNotificationObserver>>(),
            sp.GetRequiredService<CameraTimelapseFromRecordingMaker>()));
        // T-146: what the tray menu, the tooltip, the camera window and the settings window use of the recordings.
        services.AddSingleton<ICameraRecordings>(static sp => new CameraRecordings(
            sp.GetRequiredService<CameraRecordingService>(),
            sp.GetRequiredService<IFolderLauncher>(),
            sp.GetRequiredService<IFileLauncher>(),
            CameraRecordingOptions(sp.GetRequiredService<AppEnvironment>()),
            sp.GetRequiredService<CameraTimelapseJpegExporter>(),
            sp.GetRequiredService<IRecordingFilePicker>(),
            sp.GetRequiredService<CameraTimelapseFromRecordingMaker>()));
        services.AddSingleton(static sp => new RecordingNotificationObserver(
            sp.GetRequiredService<CameraRecordingService>(),
            sp.GetRequiredService<INotificationService>(),
            CameraRecordingOptions(sp.GetRequiredService<AppEnvironment>()).MinFreeBytes,
            sp.GetRequiredService<ILogger<RecordingNotificationObserver>>()));
        AddPrintFailureDetection(services);
        // T-143 decision 3: an unsaved address is tested over a connection of its own, the saved camera through the hub.
        services.AddSingleton<ICameraTester>(static sp => new CameraSnapshotTester(
            sp.GetRequiredService<ICameraFeedFactory>(),
            sp.GetRequiredService<TimeProvider>(),
            sp.GetRequiredService<ILogger<CameraSnapshotTester>>(),
            localNetwork: sp.GetRequiredService<ILocalNetworkPrivacy>(),
            hub: sp.GetRequiredService<CameraStreamHub>()));
        // Created on first use; reading and writing the file happen later (TrayHost loads it in the background).
        services.AddSingleton(cameraWindowStateStore);
        // The widgets of the camera overlay, an explicit list (T-081).
        services.AddSingleton(OverlayWidgets.CreateRegistry());
        // "Done" of the layout mode writes only the printer's overlay section and announces it (T-077, T-091): the monitoring
        // session takes the layout, an open settings window reloads it (T-092).
        services.AddSingleton<ICameraOverlayLayoutWriter>(static sp => new DeferredCameraOverlayLayoutWriter(
            sp.GetRequiredService<ISettingsStore>,
            sp.GetRequiredService<ILogger<CameraOverlayLayoutWriter>>(),
            sp.GetRequiredService<SettingsWriteGate>()));
        // The pin of a camera window writes only that option of the printer and announces it (T-117), like the layout above.
        services.AddSingleton<ICameraWindowTopmostWriter>(static sp => new DeferredCameraWindowTopmostWriter(
            sp.GetRequiredService<ISettingsStore>,
            sp.GetRequiredService<ILogger<CameraWindowTopmostWriter>>(),
            sp.GetRequiredService<SettingsWriteGate>()));
        // A saved camera monitor found on another connector keeps its new device path (user decision 2026-10-23).
        services.AddSingleton<ICameraMonitorPathUpdater>(static sp => new CameraMonitorPathUpdater(
            sp.GetRequiredService<ISettingsStore>,
            sp.GetRequiredService<ILogger<CameraMonitorPathUpdater>>()));
    }

    /// <summary>Whether the screen can be seen on this OS (T-186, macOS T-187, Linux T-262: session lock only); always elsewhere.</summary>
    private static IDisplayActivityService CreateDisplayActivity(IServiceProvider services) =>
        OperatingSystem.IsWindows() ? new WindowsDisplayActivityService()
        : OperatingSystem.IsMacOS() ? new MacDisplayActivityService()
        : OperatingSystem.IsLinux() ? services.GetRequiredService<LogindMonitor>()
        : AlwaysVisibleDisplayActivity.Instance;

    /// <summary>The resume after sleep of this OS (T-151, Linux T-262); none elsewhere.</summary>
    private static ISystemResumeEvents CreateSystemResumeEvents(IServiceProvider services) =>
        OperatingSystem.IsWindows() ? new WindowsSystemResumeEvents()
        : OperatingSystem.IsMacOS() ? new MacSystemResumeEvents()
        : OperatingSystem.IsLinux() ? services.GetRequiredService<LogindMonitor>()
        : NoSystemResumeEvents.Instance;

    /// <summary>
    /// The delays of the automatic close and reopen of the camera windows (T-150 decision 1: 30 s / 10 s); the Debug test
    /// mode may shorten them for the end-to-end tests (T-151).
    /// </summary>
    private static CameraWindowAutoVisibilityOptions CameraWindowAutoOptions(AppEnvironment environment)
    {
        CameraWindowAutoVisibilityOptions options = CameraWindowAutoVisibilityOptions.Default;
#if DEBUG
        if (environment.TestCameraCloseAfter is { } closeAfter)
        {
            options = options with { CloseAfterOffline = closeAfter };
        }

        if (environment.TestCameraOpenAfter is { } openAfter)
        {
            options = options with { OpenAfterOnline = openAfter };
        }
#else
        _ = environment;
#endif
        return options;
    }

    private static IAuxiliaryWindowStateStore CreateAuxiliaryWindowStateStore(IServiceProvider services)
    {
        try
        {
            return new JsonAuxiliaryWindowStateStore(
                services.GetRequiredService<AppEnvironment>().DataDirectory(),
                services.GetRequiredService<ILogger<JsonAuxiliaryWindowStateStore>>(),
                services.GetRequiredService<TimeProvider>());
        }
        catch (InvalidOperationException)
        {
            // No per-user data folder: the window sizes are remembered for this run only.
            return new MemoryAuxiliaryWindowStateStore();
        }
    }

    private static ICameraWindowStateStore CreateCameraWindowStateStore(IServiceProvider services)
    {
        try
        {
            return new JsonCameraWindowStateStore(
                services.GetRequiredService<AppEnvironment>().DataDirectory(),
                services.GetRequiredService<ILogger<JsonCameraWindowStateStore>>(),
                services.GetRequiredService<TimeProvider>());
        }
        catch (InvalidOperationException)
        {
            // No per-user data folder: camera windows are remembered for this run only.
            return new MemoryCameraWindowStateStore();
        }
    }

    /// <summary>
    /// A new view model for the camera window of <paramref name="printerId"/>: from <paramref name="saved"/> when given
    /// ("Apply" in the settings, T-040: monitoring gets the saved settings only after it restarted), otherwise from the
    /// monitored settings; <see langword="null"/> when the printer is not monitored or has no enabled camera. The caller
    /// disposes it when the window closes. Call on the UI thread.
    /// </summary>
    public static CameraViewModel? CreateCameraViewModel(IServiceProvider services, string printerId, PrinterDefinition? saved = null)
    {
        ArgumentNullException.ThrowIfNull(services);
        ArgumentException.ThrowIfNullOrWhiteSpace(printerId);
        PrinterDefinition? printer = saved ?? Monitored(services.GetRequiredService<MonitoredPrinters>(), printerId);
        IDisplayActivityService displayActivity = services.GetRequiredService<IDisplayActivityService>();
        if (OperatingSystem.IsWindows() && displayActivity is WindowsDisplayActivityService windows)
        {
            // Lazily with the first camera window (once; it has its own message thread). It may open while the session is
            // locked (T-151): Start reads the current lock state first.
            windows.Start();
        }
        else if (OperatingSystem.IsMacOS() && displayActivity is MacDisplayActivityService mac)
        {
            // Lazily with the first camera window too (T-187): observers on the main queue, the current state read at once.
            mac.Start();
        }
        else if (displayActivity is LogindMonitor logind)
        {
            // Linux (T-262): the same connection as the resume events, started by whichever comes first.
            logind.Start();
        }

        return printer is not null
            && string.Equals(printer.Id, printerId, StringComparison.OrdinalIgnoreCase)
            && CameraTarget.From(printer) is { } target
            ? new CameraViewModel(
                target,
                services.GetRequiredService<CameraStreamHub>(),
                services.GetRequiredService<IPrinterMonitor>(),
                services.GetRequiredService<MonitoredPrinters>(),
                services.GetRequiredService<IUiDispatcher>(),
                services.GetRequiredService<ICameraWindowStateStore>(),
                services.GetRequiredService<TimeProvider>(),
                services.GetRequiredService<CameraFeedOptions>(),
                services.GetRequiredService<ILogger<CameraViewModel>>(),
                services.GetRequiredService<ICameraMonitorPathUpdater>(),
                services.GetRequiredService<OverlayWidgetRegistry>(),
                services.GetRequiredService<TelemetryHistory>(),
                services.GetRequiredService<CooldownMonitor>(),
                services.GetRequiredService<PrintThumbnails>(),
                services.GetRequiredService<ICameraOverlayLayoutWriter>(),
                services.GetRequiredService<ILocalNetworkPrivacy>(),
                services.GetRequiredService<ICameraWindowTopmostWriter>(),
                services.GetRequiredService<ICameraRecordings>(),
                displayActivity)
            : null;

        static PrinterDefinition? Monitored(MonitoredPrinters monitored, string printerId)
        {
            foreach (PrinterDefinition printer in monitored.Current.Printers ?? [])
            {
                if (string.Equals(printer.Id, printerId, StringComparison.OrdinalIgnoreCase))
                {
                    return printer;
                }
            }

            return null;
        }
    }

    /// <summary>
    /// A new view model for one diagnostics window; the caller disposes it when the window closes (it subscribes to the
    /// monitor). Call on the UI thread.
    /// </summary>
    /// <param name="initialPrinterId">Printer to show first (opened from its submenu); <see langword="null"/> = the first printer.</param>
    public static DiagnosticsViewModel CreateDiagnosticsViewModel(IServiceProvider services, string? initialPrinterId = null)
    {
        ArgumentNullException.ThrowIfNull(services);
        return new DiagnosticsViewModel(
            services.GetRequiredService<IPrinterMonitor>(),
            services.GetRequiredService<MonitoredPrinters>(),
            services.GetRequiredService<TelemetryHistory>(),
            services.GetRequiredService<IUiDispatcher>(),
            services.GetRequiredService<IPrinterInfoSource>(),
            services.GetRequiredService<TimeProvider>(),
            initialPrinterId,
            services.GetRequiredService<CustomPrinterImages>(),
            services.GetRequiredService<ILocalNetworkPrivacy>());
    }

    /// <summary>
    /// A new view model for one settings window; the caller disposes it when the window closes and calls
    /// <see cref="SettingsViewModel.LoadAsync"/> after showing it (creating it touches no files). Call on the UI thread.
    /// </summary>
    /// <param name="screens">The monitors offered for the camera window (T-035); <see langword="null"/>: none.</param>
    /// <param name="cameraWindowPlacer">The open camera windows, placed again by "Apply" (T-040); <see langword="null"/>: none.</param>
    /// <param name="layoutModeLauncher">
    /// The camera windows, whose layout mode "Edit layout in camera window…" starts (T-092); <see langword="null"/>: none.
    /// </param>
    internal static SettingsViewModel CreateSettingsViewModel(IServiceProvider services, IScreenCatalog? screens = null, ICameraWindowPlacer? cameraWindowPlacer = null, ICameraLayoutModeLauncher? layoutModeLauncher = null)
    {
        ArgumentNullException.ThrowIfNull(services);
        AppEnvironment environment = services.GetRequiredService<AppEnvironment>();
        return new SettingsViewModel(
            services.GetRequiredService<ISettingsEditorStore>(),
            services.GetRequiredService<IConnectionTester>(),
            services.GetRequiredService<PasswordPolicy>(),
            cameraTester: services.GetRequiredService<ICameraTester>(),
            logger: services.GetRequiredService<ILogger<SettingsViewModel>>(),
            screens: screens,
            cameraWindowStates: services.GetRequiredService<ICameraWindowStateStore>(),
            cameraWindowPlacer: cameraWindowPlacer,
            timeProvider: services.GetRequiredService<TimeProvider>(),
            autostart: services.GetRequiredService<AutostartOption>().Autostart,
            autostartNeedsInstallation: services.GetRequiredService<AutostartOption>().NeedsInstallation,
            notificationSettings: services.GetRequiredService<SystemNotificationSettingsOption>().Settings,
            widgets: services.GetRequiredService<OverlayWidgetRegistry>(),
            layoutModeLauncher: layoutModeLauncher,
            // A layout saved from a camera window replaces only that layout in an open settings window (T-077 Q3).
            layoutWriter: services.GetRequiredService<ICameraOverlayLayoutWriter>(),
            uiDispatcher: services.GetRequiredService<IUiDispatcher>(),
            localNetwork: services.GetRequiredService<ILocalNetworkPrivacy>(),
            // An option saved by the pin of a camera window replaces only that option in an open settings window (T-117).
            topmostWriter: services.GetRequiredService<ICameraWindowTopmostWriter>())
        {
            // The test mode (never in Release builds) opens the image dialog in its own folder, where the tests put their
            // images (T-067; typing a path into the dialog through UI Automation is not reliable, T-064).
            ImageStartDirectory = environment.IsIsolated ? environment.DataDirectory() : null,
            // macOS (T-019, user decision 2026-10-29): "Open at Login". T-058: the pre-release option on every OS (Q3 a).
            UsesMacTerms = OperatingSystem.IsMacOS(),
            // T-259: "Start after login" and the reason "only from the AppImage" on Linux.
            UsesLinuxTerms = OperatingSystem.IsLinux(),
            // T-260: the choice between Wayland and X11 exists on Linux only.
            ShowsUseX11 = OperatingSystem.IsLinux(),
            // T-260: no window positions and no "always on top" on Wayland.
            ShowsWaylandWindowHint = WindowingCapabilities.Current.IsLimited,
            // T-204 (user decision 2026-11-12): the note that "Automatic" hardware decoding is still software (Windows).
            ShowsHardwareDecodingSoftwareNote = !FFmpegCameraFeedFactory.AutomaticUsesHardware,
            // T-058: "Check now" (Q4 a) and the hint to move the macOS app to Applications first (Q8 a).
            CheckForUpdatesNow = services.GetRequiredService<UpdateOffer>().CheckNowAsync,
            ShowsMoveToApplications = OperatingSystem.IsMacOS() && services.GetRequiredService<UpdateOffer>().NeedsMoveToApplications,
            // T-264: the AppImage lies in a folder the user cannot write to and cannot update itself there.
            ShowsMoveAppImage = OperatingSystem.IsLinux() && services.GetRequiredService<UpdateOffer>().NeedsMoveToApplications,
            // T-181: the error of a refused update feed while the refusal is active.
            FeedRejections = services.GetRequiredService<UpdateOffer>(),
            // T-146: the default folder, whether this build can record and "Open recordings folder".
            Recordings = services.GetRequiredService<ICameraRecordings>(),
            // T-182: "More information" next to the warning about an address outside the local network.
            UrlLauncher = services.GetRequiredService<IUrlLauncher>(),
            // T-154: the detector kinds of this version and the last frames of the bed region editor.
            DetectorRegistrations = services.GetRequiredService<PrintFailureDetectionService>().Detectors,
            LastFrames = services.GetRequiredService<ILastCameraFrames>(),
        };
    }

    /// <summary>
    /// The support actions of the About window (T-048, T-049): the settings of the current run (before the first run the
    /// saved ones), the printer states and the log of the process.
    /// </summary>
    internal static SupportActions CreateSupportActions(IServiceProvider services, SupportLog log)
    {
        ArgumentNullException.ThrowIfNull(services);
        MonitoringSession session = services.GetRequiredService<MonitoringSession>();
        Func<ISettingsStore> store = services.GetRequiredService<ISettingsStore>;
        string version = AboutViewModel.ProductVersion(typeof(AppServices).Assembly);
        AppEnvironment environment = services.GetRequiredService<AppEnvironment>();
        return new SupportActions(
            log,
            async cancellationToken => session.CurrentSettings ?? (await store().LoadAsync(cancellationToken).ConfigureAwait(false)).Settings,
            services.GetRequiredService<IPrinterMonitor>(),
            services.GetRequiredService<IFolderLauncher>(),
            language => SupportEnvironment.Current(version, language, static () => FFmpegCameraFeedFactory.LibraryVersion),
            services.GetRequiredService<TimeProvider>(),
            services.GetRequiredService<ILogger<SupportActions>>())
        {
            // The test mode (never in Release builds, T-044) leaves nothing in the user's folders or clipboard history (T-064).
            BundleStartDirectory = environment.IsIsolated ? environment.DataDirectory() : null,
            KeepCopiesOutOfClipboardHistory = environment.IsIsolated,
        };
    }

#if DEBUG
    /// <summary>
    /// Debug builds only (T-067): what quitting removes after a test app with toasts, the toasts of the test app, its
    /// Start menu shortcut and its toast activator (T-068); <see langword="null"/> without test toasts (never in production).
    /// </summary>
    internal static TestToastCleanup? CreateTestToastCleanup(IServiceProvider services)
    {
        ArgumentNullException.ThrowIfNull(services);
        AppEnvironment environment = services.GetRequiredService<AppEnvironment>();
        return environment.IsIsolated && environment.TestToasts && OperatingSystem.IsWindows()
            ? new TestToastCleanup(
                new WinRtToastHistory(),
                new WindowsShortcutStore(),
                TestToastCleanup.DefaultShortcutPath(),
                new WindowsComServerRegistry(),
                services.GetRequiredService<ILogger<TestToastCleanup>>())
            : null;
    }

    /// <summary>
    /// Debug builds only (T-068): the value of a test switch of <paramref name="environment"/> for the command line of the
    /// test app's toast activator; the instance suffix comes from the process (it is not part of the environment).
    /// </summary>
    private static string? TestSwitch(AppEnvironment environment, string name) => name switch
    {
        AppEnvironment.DataDirectoryVariable => environment.DataDirectory(),
        AppEnvironment.TestToastsVariable => environment.TestToasts ? "1" : null,
        AppEnvironment.TestCredentialPrefixVariable => environment.TestCredentialPrefix,
        AppEnvironment.TestStartDelayVariable => environment.TestStartDelay > TimeSpan.Zero
            ? ((long)environment.TestStartDelay.TotalMilliseconds).ToString(System.Globalization.CultureInfo.InvariantCulture)
            : null,
        _ => Environment.GetEnvironmentVariable(name),
    };
#endif

    private static ISecretStore CreateSecretStore(AppEnvironment environment, ILoggerFactory loggers)
    {
#if DEBUG
        if (environment.IsIsolated)
        {
            // Test mode (T-044): never the user's Credential Manager or Keychain; with the Debug switch of T-067 the Credential Manager
            // under a test prefix (checked by AppEnvironment), which can never be the production one. Session only (user
            // decision 2026-10-22): never written to disk nor roamed, so a crashed run leaves nothing past the logon session.
            return environment.TestCredentialPrefix is { } prefix && OperatingSystem.IsWindows()
                ? new WindowsCredentialSecretStore(prefix, CredentialManagerNative.CredPersistSession)
                : new TestModeSecretStore(environment.DataDirectory());
        }
#endif

        if (OperatingSystem.IsWindows())
        {
            return new WindowsCredentialSecretStore();
        }

        if (OperatingSystem.IsLinux())
        {
            // Linux (T-257): the Secret Service of the session in the login keyring; without one, memory only.
            return new LinuxSecretStore(
                new SecretServiceClient("default", loggers.CreateLogger<SecretServiceClient>()),
                loggers.CreateLogger<LinuxSecretStore>());
        }

        // macOS: the login Keychain (T-021). Any other OS has no store: passwords are unavailable but the app runs.
        return OperatingSystem.IsMacOS() ? new KeychainSecretStore() : new UnsupportedSecretStore();
    }
}
