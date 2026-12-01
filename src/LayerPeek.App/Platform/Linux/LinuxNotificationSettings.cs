using System.Globalization;

using Microsoft.Extensions.Logging;

using LayerPeek.App.Notifications;

namespace LayerPeek.App.Platform.Linux;

/// <summary>
/// The notification side of the settings window on Linux (T-258, user decision 2026-11-28): the desktop has no per-app
/// switch the app could read, so the state is always "allowed" (the warning "notifications are turned off" and its button
/// stay hidden) and <see cref="Open"/> opens nothing. The test notification (T-101) goes to the notification server like
/// every notification; without a server it fails (the result says so).
/// </summary>
internal sealed partial class LinuxNotificationSettings(IUserNotificationCenter center, Func<CultureInfo> textCulture, ILogger<LinuxNotificationSettings> logger) : ISystemNotificationSettings
{
    private readonly IUserNotificationCenter _center = center ?? throw new ArgumentNullException(nameof(center));
    private readonly Func<CultureInfo> _textCulture = textCulture ?? throw new ArgumentNullException(nameof(textCulture));
    private readonly ILogger<LinuxNotificationSettings> _logger = logger ?? throw new ArgumentNullException(nameof(logger));

    public Task<SystemNotificationState> ReadStateAsync(CancellationToken cancellationToken) =>
        Task.FromResult(SystemNotificationState.Allowed);

    public Task<bool> RequestPermissionAsync(CancellationToken cancellationToken) => Task.FromResult(true);

    public async Task<TestNotificationOutcome> SendTestAsync(bool playSound, CancellationToken cancellationToken)
    {
        try
        {
            if (!await _center.RequestAuthorizationAsync(cancellationToken).ConfigureAwait(false))
            {
                LogNoServer(_logger);
                return TestNotificationOutcome.Failed;
            }

            CultureInfo culture = _textCulture();
            _center.Post(new UserNotificationRequest(
                TestNotification.Identifier,
                TestNotification.Title(culture),
                TestNotification.Body(culture),
                playSound,
                ToastLaunchArgument.Settings));
            LogTestPosted(_logger, playSound);
            return TestNotificationOutcome.Sent;
        }
        catch (OperationCanceledException) when (cancellationToken.IsCancellationRequested)
        {
            return TestNotificationOutcome.Failed;
        }
        catch (Exception ex)
        {
            LogTestFailed(_logger, ex);
            return TestNotificationOutcome.Failed;
        }
    }

    /// <summary>Nothing to open: desktops differ and offer no address for an app's notification settings.</summary>
    public void Open()
    {
    }

    [LoggerMessage(Level = LogLevel.Information, Message = "Test notification handed to the notification server (sound: {PlaySound}).")]
    private static partial void LogTestPosted(ILogger logger, bool playSound);

    [LoggerMessage(Level = LogLevel.Warning, Message = "The test notification was not sent: no notification server in this session.")]
    private static partial void LogNoServer(ILogger logger);

    [LoggerMessage(Level = LogLevel.Error, Message = "Sending the test notification failed.")]
    private static partial void LogTestFailed(ILogger logger, Exception exception);
}
