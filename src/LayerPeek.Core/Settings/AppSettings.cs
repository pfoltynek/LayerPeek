using System.Collections.ObjectModel;

using LayerPeek.Core.Cameras;
using LayerPeek.Core.Cameras.Overlay;
using LayerPeek.Core.Printers;

namespace LayerPeek.Core.Settings;

/// <summary>
/// Application settings persisted between runs. Never contains secrets (see <see cref="Secrets.ISecretStore"/>).
/// </summary>
public sealed record AppSettings
{
    public static TimeSpan DefaultPollingInterval { get; } = TimeSpan.FromSeconds(5);

    public static TimeSpan MinPollingInterval { get; } = TimeSpan.FromSeconds(1);

    public static TimeSpan MaxPollingInterval { get; } = TimeSpan.FromMinutes(5);

    /// <summary>Settings used on first run or when the stored settings cannot be read.</summary>
    public static AppSettings Default { get; } = new();

    /// <summary>How often printers are polled; within <see cref="MinPollingInterval"/>–<see cref="MaxPollingInterval"/>.</summary>
    public TimeSpan PollingInterval
    {
        get;
        init
        {
            ArgumentOutOfRangeException.ThrowIfLessThan(value, MinPollingInterval);
            ArgumentOutOfRangeException.ThrowIfGreaterThan(value, MaxPollingInterval);
            field = value;
        }
    } = DefaultPollingInterval;

    /// <summary>
    /// Language of the texts: one of <see cref="AppLanguages.Supported"/>, or <see langword="null"/> to follow the
    /// system (the default). Number and date formats always follow the system.
    /// </summary>
    public string? Language
    {
        get;
        init
        {
            if (value is not null && !AppLanguages.IsSupported(value))
            {
                throw new ArgumentException($"Unsupported language code '{value}'.", nameof(value));
            }

            field = value;
        }
    }

    /// <summary>
    /// Detailed logging (T-047): the log file takes <c>Debug</c> messages too, applied at load and on every save, without a
    /// restart.
    /// Off by default (<c>Information</c>); meant to be turned on only while troubleshooting.
    /// </summary>
    public bool DebugLogging { get; init; }

    /// <summary>
    /// Linux (T-256, user decision 2026-11-28): the windows use X11 (XWayland in a Wayland session) instead of the native
    /// Wayland backend, which is the default. Read once at the start (<see cref="JsonSettingsStore.ReadUseX11"/>), so a change
    /// applies after a restart; ignored on Windows and macOS.
    /// </summary>
    public bool UseX11 { get; init; }

    /// <summary>
    /// Whether updates offer pre-release versions (T-017): the user's explicit choice, or <see langword="null"/> while the user
    /// never set it; the running version then decides (<see cref="Updates.PrereleaseUpdates.Offered"/>).
    /// </summary>
    public bool? OfferPrereleaseUpdates { get; init; }

    /// <summary>
    /// "Check for updates automatically" (T-058, decision Q2 a: on by default): shortly after the start and then once a day the
    /// app asks GitHub for a newer version. Off: no automatic request; the manual check of the settings window still works.
    /// </summary>
    public bool CheckForUpdates { get; init; } = true;

    /// <summary>
    /// Whether the app starts after logon, as the user last chose it in the settings window (T-201), or
    /// <see langword="null"/> while the user never chose. The state itself belongs to the OS (Startup folder shortcut, Login
    /// Item); this only remembers the choice so that the install hook of Velopack, which also runs for a reinstall over an
    /// existing installation (<c>winget upgrade</c>), switches the autostart on only when the user did not switch it off.
    /// Written on macOS too, where no install hook reads it. Not part of the diagnostic bundle (<see cref="SettingsExport"/>).
    /// </summary>
    public bool? StartAtLogin { get; init; }

    /// <summary>
    /// Opacity of the background of the overlay widget cards in whole percent (T-077): one value for the camera windows of
    /// all printers, within <see cref="CameraOverlayOpacity.MinPercent"/>–<see cref="CameraOverlayOpacity.MaxPercent"/>,
    /// <see cref="CameraOverlayOpacity.DefaultPercent"/> by default.
    /// </summary>
    public int CameraOverlayOpacityPercent
    {
        get;
        init
        {
            CameraOverlayOpacity.Validate(value, nameof(value));
            field = value;
        }
    } = CameraOverlayOpacity.DefaultPercent;

    /// <summary>
    /// "Close the camera window when the printer is switched off" (T-150, user decision 2026-11-03: one option for all
    /// printers, on by default): the open camera window of a printer that stays offline closes and opens again once the
    /// printer is back, see <see cref="CameraWindowAutoVisibility"/>. Off: the windows stay as the user left them.
    /// </summary>
    public bool CameraWindowAutoClose { get; init; } = true;

    /// <summary>
    /// The frame rate limit of the mini preview of every camera window (T-185, user decision 2026-11-11): whole frames per
    /// second within <see cref="Cameras.MiniPreviewFrameRate.Min"/>–<see cref="Cameras.MiniPreviewFrameRate.Max"/>, or
    /// <see langword="null"/> for no limit ("Smooth"); <see cref="Cameras.MiniPreviewFrameRate.Default"/> ("Balanced") by
    /// default. The normal window and full screen are never limited.
    /// </summary>
    public int? MiniPreviewFrameRate
    {
        get;
        init
        {
            Cameras.MiniPreviewFrameRate.Validate(value, nameof(value));
            field = value;
        }
    } = Cameras.MiniPreviewFrameRate.Default;

    /// <summary>
    /// "Show the frame rate in the mini preview" (T-251, user decision 2026-11-22): one option for every camera window, on
    /// by default. The mini preview then shows the frame rate it really shows and its limit in the top left corner of the
    /// picture while it streams.
    /// </summary>
    public bool ShowMiniPreviewFrameRate { get; init; } = true;

    /// <summary>
    /// "Hardware decoding" of the camera video (T-203, user decision 2026-11-12): one value for every camera,
    /// <see cref="CameraHardwareDecoding.Automatic"/> by default. Applied by the decoder from its next key frame on.
    /// </summary>
    public CameraHardwareDecoding CameraHardwareDecoding
    {
        get;
        init
        {
            if (value is not (CameraHardwareDecoding.Automatic or CameraHardwareDecoding.Off))
            {
                throw new ArgumentOutOfRangeException(nameof(value), value, "Unknown hardware decoding setting.");
            }

            field = value;
        }
    }

    /// <summary>Folder and size limit of the camera recordings (T-145); whether a printer records is per printer.</summary>
    public Cameras.Recording.CameraRecordingSettings Recording
    {
        get;
        init
        {
            ArgumentNullException.ThrowIfNull(value);
            field = value;
        }
    } = Cameras.Recording.CameraRecordingSettings.Default;

    /// <summary>
    /// Global settings of the print failure detection (T-153): master switch (off by default), alarm repeat, alarm snapshots
    /// and sampling interval; whether a printer is watched is <see cref="PrinterDefinition.Detection"/>.
    /// </summary>
    public Detection.PrintFailureDetectionSettings Detection
    {
        get;
        init
        {
            ArgumentNullException.ThrowIfNull(value);
            field = value;
        }
    } = Core.Detection.PrintFailureDetectionSettings.Default;

    public NotificationSettings Notifications
    {
        get;
        init
        {
            ArgumentNullException.ThrowIfNull(value);
            field = value;
        }
    } = new();

    /// <summary>Configured printers with unique (case-insensitive) ids. The list is a read-only copy.</summary>
    public IReadOnlyList<PrinterDefinition> Printers
    {
        get;
        init => field = CopyValidated(value);
    } = ReadOnlyCollection<PrinterDefinition>.Empty;

    /// <summary>
    /// These settings with <paramref name="updated"/> as the camera window monitor of printer <paramref name="printerId"/>
    /// (case-insensitive) while it still is <paramref name="expected"/> (user decision 2026-10-23: the device path follows
    /// the monitor to another connector); the same instance when the printer is not configured, has another monitor or
    /// nothing would change. Nothing else changes.
    /// </summary>
    public AppSettings WithCameraMonitor(string printerId, Cameras.CameraMonitorId expected, Cameras.CameraMonitorId updated)
    {
        ArgumentNullException.ThrowIfNull(printerId);
        ArgumentNullException.ThrowIfNull(expected);
        ArgumentNullException.ThrowIfNull(updated);
        for (int i = 0; i < Printers.Count; i++)
        {
            PrinterDefinition printer = Printers[i];
            if (string.Equals(printer.Id, printerId, StringComparison.OrdinalIgnoreCase))
            {
                Cameras.CameraWindowDefaults window = printer.Camera.Window;
                if (window.Monitor != expected || expected == updated)
                {
                    return this;
                }

                PrinterDefinition[] printers = [.. Printers];
                printers[i] = printer with { Camera = printer.Camera with { Window = window with { Monitor = updated } } };
                return this with { Printers = printers };
            }
        }

        return this;
    }

    /// <summary>
    /// These settings with <paramref name="code"/> as the detected model of printer <paramref name="printerId"/>
    /// (case-insensitive); the same instance when the printer is not configured or already has that code, so that callers
    /// save only real changes. Nothing else changes (the image choice stays as the user set it).
    /// </summary>
    public AppSettings WithDetectedModel(string printerId, PrinterModelCode code)
    {
        ArgumentNullException.ThrowIfNull(printerId);
        for (int i = 0; i < Printers.Count; i++)
        {
            PrinterDefinition printer = Printers[i];
            if (string.Equals(printer.Id, printerId, StringComparison.OrdinalIgnoreCase))
            {
                if (printer.DetectedModel == code)
                {
                    return this;
                }

                PrinterDefinition[] printers = [.. Printers];
                printers[i] = printer with { DetectedModel = code };
                return this with { Printers = printers };
            }
        }

        return this;
    }

    /// <summary>
    /// "Use these thresholds for all printers" (T-079, nozzle and bed since T-109): these settings with
    /// <paramref name="thresholds"/> as the cool-down thresholds of every printer; the same instance when every printer
    /// already has them. Nothing else changes.
    /// </summary>
    /// <exception cref="ArgumentOutOfRangeException"><paramref name="thresholds"/> are not valid (<see cref="Cooldown.CooldownThreshold"/>).</exception>
    public AppSettings WithCooldownThresholdsForAllPrinters(Cooldown.CooldownThresholds thresholds)
    {
        IReadOnlyList<PrinterDefinition> printers = Cooldown.CooldownThreshold.ApplyToAll(Printers, thresholds);
        return ReferenceEquals(printers, Printers) ? this : this with { Printers = printers };
    }

    /// <summary>
    /// These settings with <paramref name="layout"/> as the camera overlay layout of printer <paramref name="printerId"/>
    /// (case-insensitive); the same instance when the printer is not configured or already has it. Nothing else changes.
    /// The settings window uses it to take over a layout saved from the camera window while it keeps its other unsaved
    /// changes (T-077 Q3, <see cref="ICameraOverlayLayoutWriter.LayoutSaved"/>).
    /// </summary>
    public AppSettings WithCameraOverlayLayout(string printerId, CameraOverlayLayout layout)
    {
        ArgumentNullException.ThrowIfNull(printerId);
        ArgumentNullException.ThrowIfNull(layout);
        for (int i = 0; i < Printers.Count; i++)
        {
            PrinterDefinition printer = Printers[i];
            if (string.Equals(printer.Id, printerId, StringComparison.OrdinalIgnoreCase))
            {
                if (printer.Camera.Overlay == layout)
                {
                    return this;
                }

                PrinterDefinition[] printers = [.. Printers];
                printers[i] = printer with { Camera = printer.Camera with { Overlay = layout } };
                return this with { Printers = printers };
            }
        }

        return this;
    }

    /// <summary>
    /// These settings with <paramref name="topmost"/> as the "always on top" option of the camera window of printer
    /// <paramref name="printerId"/> (case-insensitive) in <paramref name="mode"/> (T-117); the same instance when the printer
    /// is not configured or already has it. Nothing else changes, like <see cref="WithCameraOverlayLayout"/>.
    /// </summary>
    /// <exception cref="ArgumentOutOfRangeException"><paramref name="mode"/> is full screen.</exception>
    public AppSettings WithCameraWindowTopmost(string printerId, CameraWindowMode mode, bool topmost)
    {
        ArgumentNullException.ThrowIfNull(printerId);
        if (mode is not (CameraWindowMode.Normal or CameraWindowMode.Mini))
        {
            throw new ArgumentOutOfRangeException(nameof(mode), mode, "Only the normal window and the mini preview have an always-on-top option.");
        }

        for (int i = 0; i < Printers.Count; i++)
        {
            PrinterDefinition printer = Printers[i];
            if (string.Equals(printer.Id, printerId, StringComparison.OrdinalIgnoreCase))
            {
                CameraWindowDefaults window = printer.Camera.Window.WithTopmost(mode, topmost);
                if (ReferenceEquals(window, printer.Camera.Window))
                {
                    return this;
                }

                PrinterDefinition[] printers = [.. Printers];
                printers[i] = printer with { Camera = printer.Camera with { Window = window } };
                return this with { Printers = printers };
            }
        }

        return this;
    }

    /// <summary>
    /// "Use this layout for all printers" (T-077 Q1): these settings with <paramref name="layout"/> as the camera overlay of
    /// every printer, also of those whose camera is off; the same instance when every printer already has it.
    /// </summary>
    public AppSettings WithCameraOverlayLayoutForAllPrinters(CameraOverlayLayout layout)
    {
        IReadOnlyList<PrinterDefinition> printers = CameraOverlayLayout.ApplyToAll(Printers, layout);
        return ReferenceEquals(printers, Printers) ? this : this with { Printers = printers };
    }

    // Value equality including the printer list (the synthesized one would compare the list by reference).
    public bool Equals(AppSettings? other) =>
        other is not null
        && PollingInterval == other.PollingInterval
        && string.Equals(Language, other.Language, StringComparison.Ordinal)
        && DebugLogging == other.DebugLogging
        && UseX11 == other.UseX11
        && OfferPrereleaseUpdates == other.OfferPrereleaseUpdates
        && CheckForUpdates == other.CheckForUpdates
        && StartAtLogin == other.StartAtLogin
        && CameraOverlayOpacityPercent == other.CameraOverlayOpacityPercent
        && CameraWindowAutoClose == other.CameraWindowAutoClose
        && MiniPreviewFrameRate == other.MiniPreviewFrameRate
        && ShowMiniPreviewFrameRate == other.ShowMiniPreviewFrameRate
        && CameraHardwareDecoding == other.CameraHardwareDecoding
        && Recording == other.Recording
        && Detection == other.Detection
        && Notifications == other.Notifications
        && Printers.SequenceEqual(other.Printers);

    public override int GetHashCode()
    {
        HashCode hash = default;
        hash.Add(PollingInterval);
        hash.Add(Language);
        hash.Add(DebugLogging);
        hash.Add(UseX11);
        hash.Add(OfferPrereleaseUpdates);
        hash.Add(CheckForUpdates);
        hash.Add(StartAtLogin);
        hash.Add(CameraOverlayOpacityPercent);
        hash.Add(CameraWindowAutoClose);
        hash.Add(MiniPreviewFrameRate);
        hash.Add(ShowMiniPreviewFrameRate);
        hash.Add(CameraHardwareDecoding);
        hash.Add(Recording);
        hash.Add(Detection);
        hash.Add(Notifications);
        hash.Add(Printers.Count);
        return hash.ToHashCode();
    }

    private static ReadOnlyCollection<PrinterDefinition> CopyValidated(IReadOnlyList<PrinterDefinition> printers)
    {
        ArgumentNullException.ThrowIfNull(printers);

        PrinterDefinition[] copy = [.. printers];
        // Ids are compared case-insensitively because they become secret keys and some OS credential stores ignore case.
        HashSet<string> ids = new(copy.Length, StringComparer.OrdinalIgnoreCase);
        foreach (PrinterDefinition? printer in copy)
        {
            if (printer is null)
            {
                throw new ArgumentException("Printer list must not contain null entries.", nameof(printers));
            }

            if (!ids.Add(printer.Id))
            {
                throw new ArgumentException($"Duplicate printer id '{printer.Id}'.", nameof(printers));
            }
        }

        return new ReadOnlyCollection<PrinterDefinition>(copy);
    }
}
