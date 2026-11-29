using LayerPeek.App.Notifications;
using LayerPeek.App.Platform;
using LayerPeek.App.Platform.Linux;
using LayerPeek.App.Tests.Notifications;
using LayerPeek.App.Tests.Tray;

using Microsoft.Extensions.Logging;

namespace LayerPeek.App.Tests.Platform.Linux;

/// <summary>
/// The notification server of a Linux desktop (T-259): what one <c>Notify</c> call carries for a notification on servers
/// with and without actions and markup, where a click and the "False alarm" button go, the settings window side (no
/// warning, the test notification), and the one log line without a server.
/// </summary>
public sealed class LinuxNotificationCenterTests
{
    private static readonly string[] FullServer = ["actions", "body", "body-markup", "body-images", "persistence", "sound"];

    private static CancellationToken Ct => TestContext.Current.CancellationToken;

    [Fact]
    public void AClickableNotificationHasTheDefaultActionAndTheHintsOfTheApp()
    {
        UserNotificationRequest request = new("id-1", "MK4S", "Print finished\nbenchy.gcode", PlaySound: true, LaunchArgument: "printer=p1");

        NotifyCall call = LinuxNotificationCenter.BuildCall(request, FullServer, replacesId: 0, "LayerPeek");

        Assert.Equal("LayerPeek", call.AppName);
        Assert.Equal("LayerPeek", call.DesktopEntry);
        Assert.Equal("MK4S", call.Summary);
        Assert.Equal("Print finished\nbenchy.gcode", call.Body);
        Assert.Equal(["default", string.Empty], call.Actions);
        Assert.True(call.PlaySound);
        Assert.Null(call.ImageUri);
        Assert.Equal(0u, call.ReplacesId);
    }

    [Fact]
    public void APrintFailureHasItsImageAndButtonWhereTheServerHasActions()
    {
        string image = Path.Combine(Path.GetTempPath(), "alarm 1.jpg");
        UserNotificationRequest request = new("id-2", "MK4S", "Print failure?", PlaySound: false, LaunchArgument: "camera=p1")
        {
            AttachmentPath = image,
            Action = new UserNotificationAction("False alarm", "false-alarm=a1"),
        };

        NotifyCall withActions = LinuxNotificationCenter.BuildCall(request, FullServer, 0, "LayerPeek");
        NotifyCall withoutActions = LinuxNotificationCenter.BuildCall(request, ["body", "body-images"], 0, "LayerPeek");

        Assert.Equal(["default", string.Empty, "button", "False alarm"], withActions.Actions);
        Assert.Equal(new Uri(image).AbsoluteUri, withActions.ImageUri);
        Assert.StartsWith("file:///", withActions.ImageUri, StringComparison.Ordinal);
        Assert.False(withActions.PlaySound);
        // T-259: no button where the server has no actions; the notification itself is still shown with its image.
        Assert.Empty(withoutActions.Actions);
        Assert.Equal(withActions.ImageUri, withoutActions.ImageUri);
    }

    [Fact]
    public void TheBodyIsEscapedOnlyForAServerThatReadsMarkup()
    {
        UserNotificationRequest request = new("id", "A & B", "<x> & <y>", PlaySound: false, LaunchArgument: null);

        Assert.Equal("&lt;x&gt; &amp; &lt;y&gt;", LinuxNotificationCenter.BuildCall(request, FullServer, 0, "LayerPeek").Body);
        Assert.Equal("<x> & <y>", LinuxNotificationCenter.BuildCall(request, ["body"], 0, "LayerPeek").Body);
        // The summary is plain text in the specification.
        Assert.Equal("A & B", LinuxNotificationCenter.BuildCall(request, FullServer, 0, "LayerPeek").Summary);
        // No launch argument: nothing to click.
        Assert.Empty(LinuxNotificationCenter.BuildCall(request, FullServer, 0, "LayerPeek").Actions);
    }

    [Fact]
    public void AClickAndTheButtonGoToTheHandlerAndOtherAppsAreIgnored()
    {
        using LinuxNotificationCenter center = new(new ListLogger<LinuxNotificationCenter>());
        List<string> clicked = [];
        center.AttachClickHandler(clicked.Add);
        center.RememberForTests(7, "id-7", "camera=p1", "false-alarm=a1");

        center.OnActionInvoked(7, "default");
        center.OnActionInvoked(7, "button");
        center.OnActionInvoked(7, "something-else");
        center.OnActionInvoked(8, "default");

        Assert.Equal(["camera=p1", "false-alarm=a1"], clicked);
    }

    [Fact]
    public async Task AClosedNotificationIsForgotten()
    {
        using LinuxNotificationCenter center = new(new ListLogger<LinuxNotificationCenter>());
        List<string> clicked = [];
        center.AttachClickHandler(clicked.Add);
        center.RememberForTests(7, "id-7", "printer=p1", null);
        Assert.Equal(1, await center.CountDeliveredAsync(Ct));

        center.Forget(7);
        center.OnActionInvoked(7, "default");

        Assert.Empty(clicked);
        Assert.Equal(0, await center.CountDeliveredAsync(Ct));
        Assert.Equal(NotificationSystem.Freedesktop, center.System);
    }

    [Fact]
    public async Task TheSettingsWindowNeverWarnsAndTheTestNotificationGoesToTheServer()
    {
        FakeUserNotificationCenter center = new("LayerPeek") { System = NotificationSystem.Freedesktop };
        LinuxNotificationSettings settings = new(center, static () => System.Globalization.CultureInfo.GetCultureInfo("cs"), new ListLogger<LinuxNotificationSettings>());

        Assert.Equal(SystemNotificationState.Allowed, await settings.ReadStateAsync(Ct));
        Assert.True(await settings.RequestPermissionAsync(Ct));
        Assert.Equal(TestNotificationOutcome.Sent, await settings.SendTestAsync(playSound: true, Ct));
        UserNotificationRequest test = Assert.Single(center.Posted);
        Assert.Equal(TestNotification.Identifier, test.Identifier);
        Assert.Equal(ToastLaunchArgument.Settings, test.LaunchArgument);
        Assert.True(test.PlaySound);
        settings.Open();

        // Without a server the test fails, and the window still shows no warning.
        center.Allowed = false;
        Assert.Equal(TestNotificationOutcome.Failed, await settings.SendTestAsync(playSound: false, Ct));
        Assert.Equal(SystemNotificationState.Allowed, await settings.ReadStateAsync(Ct));
    }

    [Fact]
    public async Task WithoutAServerTheAppLogsOneLineAndRunsOn()
    {
        FakeUserNotificationCenter center = new("LayerPeek") { System = NotificationSystem.Freedesktop, Allowed = false };
        ListLogger<UserNotificationService> log = new();
        using UserNotificationService service = new(center, static () => System.Globalization.CultureInfo.InvariantCulture, log);

        service.ShowUpdateAvailable(new Core.Notifications.UpdateNotification("2.0.0", PlaySound: false));
        service.ShowUpdateAvailable(new Core.Notifications.UpdateNotification("2.0.1", PlaySound: false));
        await Waiting.ForAsync(() => center.AuthorizationRequests >= 2);

        Assert.Single(log.Entries, static entry => entry.Level == LogLevel.Warning && entry.Message.Contains("No notification server", StringComparison.Ordinal));
        Assert.DoesNotContain(log.Entries, static entry => entry.Message.Contains("macOS", StringComparison.Ordinal));
        Assert.Empty(center.Posted);
    }

#if DEBUG
    [Fact]
    public async Task TheTestCleanupOfMacOSLeavesTheLinuxServerAlone()
    {
        // The Debug test mode with real notifications (T-067): the macOS cleanup of the test bundle never runs on Linux.
        FakeUserNotificationCenter center = new("LayerPeek") { System = NotificationSystem.Freedesktop };
        ListLogger<LinuxNotificationCenterTests> log = new();
        using UserNotificationService service = new(center, static () => System.Globalization.CultureInfo.InvariantCulture, new ListLogger<UserNotificationService>());

        await LayerPeek.App.Composition.ServiceHost.RunTestNotificationCleanupAsync(service, log);

        Assert.Empty(log.Entries);
        Assert.Equal(0, center.Removals);
    }
#endif
}
