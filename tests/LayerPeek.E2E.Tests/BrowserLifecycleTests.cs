using Microsoft.Playwright;

using LayerPeek.E2E.Tests.Infrastructure;
using LayerPeek.Tests.Shared;

namespace LayerPeek.E2E.Tests;

/// <summary>The test infrastructure itself: a missing Edge skips, a closed browser leaves no process and no file.</summary>
public sealed class BrowserLifecycleTests(EdgeFixture edge)
{
    [Fact]
    public async Task MissingBrowserIsASkipReasonNotADownload()
    {
        if (edge.SkipReason is not null)
        {
            Assert.Skip(edge.SkipReason);
        }

        string missing = Path.Combine(EdgeFixture.Root, "missing-" + Guid.NewGuid().ToString("N"), "msedge.exe");

        (IBrowser? browser, string? skipReason) = await EdgeLauncher.LaunchAsync(edge.Playwright.Chromium, new BrowserTypeLaunchOptions { ExecutablePath = missing });

        Assert.Null(browser);
        Assert.NotNull(skipReason);
        Assert.Contains("is not installed", skipReason, StringComparison.Ordinal);
        Assert.False(File.Exists(missing));
    }

    [Fact]
    public void ChannelNotInstalledIsRecognizedAsMissingBrowser()
    {
        // The driver's message for Channel = "msedge" without Edge (Playwright 1.63, coreBundle.js _createChromiumChannel).
        PlaywrightException notFound = new("""
            Chromium distribution 'msedge' is not found at C:\Users\someone\AppData\Local\Microsoft\Edge\Application\msedge.exe
            Run "pwsh bin/Debug/netX/playwright.ps1 install msedge"
            """);
        PlaywrightException crashed = new("Browser closed. Target page, context or browser has been closed");

        Assert.True(EdgeLauncher.IsBrowserMissing(notFound));
        Assert.False(EdgeLauncher.IsBrowserMissing(crashed));
    }

    [Fact]
    public void WindowsAndMacOSUseEdge()
    {
        Assert.SkipWhen(OperatingSystem.IsLinux(), "Linux chooses among Chromium, Google Chrome and Edge (see the ForLinux tests).");

        Assert.Same(BrowserChoice.Edge, BrowserChoice.Current);
        Assert.Equal("msedge", BrowserChoice.Current.Channel);
    }

    [Fact]
    public void LinuxPrefersTheDistributionChromiumThenChromeThenEdge()
    {
        string[] all = [.. BrowserChoice.LinuxChromiumPaths, BrowserChoice.LinuxChromePath, BrowserChoice.LinuxEdgePath];

        BrowserChoice chromium = BrowserChoice.ForLinux(all.Contains, static _ => false);
        BrowserChoice olderUbuntu = BrowserChoice.ForLinux(static p => p == "/usr/bin/chromium-browser", static _ => false);
        BrowserChoice chrome = BrowserChoice.ForLinux(static p => p is BrowserChoice.LinuxChromePath or BrowserChoice.LinuxEdgePath, static _ => false);
        BrowserChoice edge = BrowserChoice.ForLinux(static p => p == BrowserChoice.LinuxEdgePath, static _ => false);

        Assert.Equal(("/usr/bin/chromium", (string?)null, (string?)null), (chromium.ExecutablePath, chromium.Channel, chromium.MissingReason));
        Assert.Equal("/usr/bin/chromium-browser", olderUbuntu.ExecutablePath);
        Assert.Equal(("chrome", (string?)null), (chrome.Channel, chrome.ExecutablePath));
        Assert.Same(BrowserChoice.Edge, edge);
    }

    [Fact]
    public void LinuxSkipsASnapChromiumAndSaysWhy()
    {
        Func<string, bool> ubuntu = static p => p == "/usr/bin/chromium-browser";

        BrowserChoice snapOnly = BrowserChoice.ForLinux(ubuntu, static _ => true);
        BrowserChoice snapAndChrome = BrowserChoice.ForLinux(static p => p is "/usr/bin/chromium-browser" or BrowserChoice.LinuxChromePath, static _ => true);
        BrowserChoice none = BrowserChoice.ForLinux(static _ => false, static _ => false);

        Assert.Contains("snap", snapOnly.MissingReason, StringComparison.Ordinal);
        Assert.Equal("chrome", snapAndChrome.Channel);
        Assert.Null(snapAndChrome.MissingReason);
        Assert.Contains("No Chromium, Google Chrome or Microsoft Edge is installed", none.MissingReason, StringComparison.Ordinal);
    }

    [Fact]
    public void UbuntuTransitionalChromiumScriptIsASnapWrapper()
    {
        // Ubuntu 24.04, package chromium-browser 2:1snap1-0ubuntu2: /usr/bin/chromium-browser.
        Assert.True(BrowserChoice.IsSnapWrapper("#! /bin/sh\n\nexec /snap/bin/chromium \"$@\"\n"));
        Assert.False(BrowserChoice.IsSnapWrapper("#!/bin/sh\nexec /usr/lib/chromium/chromium \"$@\"\n"));
        Assert.False(BrowserChoice.IsSnapWrapper("\u007fELF\u0002\u0001 /snap/bin/"));
    }

    [Fact]
    public void LinkIntoSnapIsASnap()
    {
        Assert.SkipWhen(OperatingSystem.IsWindows(), "Symbolic links need extra rights on Windows; the check is used on Linux only.");

        string directory = Path.Combine(EdgeFixture.Root, "snap-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(directory);
        try
        {
            string script = Path.Combine(directory, "chromium");
            File.WriteAllText(script, "#!/bin/sh\nexec /usr/lib/chromium/chromium \"$@\"\n");
            string toScript = Path.Combine(directory, "via-link");
            File.CreateSymbolicLink(toScript, script);
            string toSnap = Path.Combine(directory, "snap-link");
            File.CreateSymbolicLink(toSnap, "/snap/bin/chromium");

            Assert.False(BrowserChoice.IsSnap(script));
            Assert.False(BrowserChoice.IsSnap(toScript));
            Assert.True(BrowserChoice.IsSnap(toSnap));
        }
        finally
        {
            Directory.Delete(directory, recursive: true);
        }
    }

    [Fact]
    public void OnlyTheBrowserProfileSwitchMarksAnOwnProcess()
    {
        string marker = EdgeFixture.ProcessMarker;
        string profile = marker + "tmp" + Path.DirectorySeparatorChar + "playwright_chromiumdev_profile-AbC123";

        // Every Edge process of a run carries the profile, quoted (renderer, utility) or not (crashpad handler).
        Assert.True(OwnProcesses.IsOwnCommandLine($"msedge.exe --type=renderer --user-data-dir=\"{profile}\" --lang=en-US", marker));
        Assert.True(OwnProcesses.IsOwnCommandLine($"msedge.exe --type=crashpad-handler --user-data-dir={profile} /prefetch:4", marker));
        Assert.True(OwnProcesses.IsOwnCommandLine($"\"--user-data-dir={profile}\" --headless", marker));
        Assert.True(OwnProcesses.IsOwnCommandLine($"--user-data-dir={profile}", marker));
        // Paths and switch names are case-insensitive on Windows only.
        Assert.Equal(OperatingSystem.IsWindows(), OwnProcesses.IsOwnCommandLine($"msedge.exe --USER-DATA-DIR={profile.ToUpperInvariant()}", marker));
        // The switch only counts as an argument of its own and with the path right after it (one optional quote).
        Assert.False(OwnProcesses.IsOwnCommandLine($"tool.exe --x--user-data-dir={profile}", marker));
        Assert.False(OwnProcesses.IsOwnCommandLine($"tool.exe --user-data-dir=\"\"{profile}", marker));
        Assert.False(OwnProcesses.IsOwnCommandLine($"tool.exe --user-data-dir= {profile}", marker));
        // Sibling directories whose name starts like the reserved one (the marker ends with a separator).
        Assert.False(OwnProcesses.IsOwnCommandLine($"msedge.exe --user-data-dir=\"{EdgeFixture.Root}2{Path.DirectorySeparatorChar}p\"", marker));
        Assert.False(OwnProcesses.IsOwnCommandLine($"msedge.exe --user-data-dir={EdgeFixture.Root}", marker));
        // The user's own Edge opening a file that lies there, or a shell deleting the directory, is not ours.
        Assert.False(OwnProcesses.IsOwnCommandLine($"msedge.exe \"{profile}{Path.DirectorySeparatorChar}page.html\"", marker));
        Assert.False(OwnProcesses.IsOwnCommandLine($"cmd.exe /c rmdir /s /q \"{marker}\"", marker));
        // The user's Edge with its own profile, also one that merely mentions the path elsewhere.
        Assert.False(OwnProcesses.IsOwnCommandLine($"msedge.exe --user-data-dir=\"C:\\Users\\someone\\Edge\" --load-extension=\"{marker}x\"", marker));
        // A sibling directory with the same prefix.
        Assert.False(OwnProcesses.IsOwnCommandLine($"msedge.exe --user-data-dir=\"{EdgeFixture.Root}.Other{Path.DirectorySeparatorChar}p\"", marker));
    }

    [Fact]
    public void PsOutputIsParsedIntoCommandLinesById()
    {
        string output = "    1 /sbin/launchd\n"
            + "  812 /Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge --headless --user-data-dir=/tmp/a b/p\n"
            + "65536   two  spaces inside  \n"
            + "  not-a-pid ignored\n"
            + "  77\n"
            + "\n";

        Dictionary<int, string> commandLines = OwnProcesses.ParsePsOutput(output);

        Assert.Equal(3, commandLines.Count);
        Assert.Equal("/sbin/launchd", commandLines[1]);
        Assert.Equal("/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge --headless --user-data-dir=/tmp/a b/p", commandLines[812]);
        Assert.Equal("two  spaces inside  ", commandLines[65536]);
    }

    [Fact]
    public void PsSnapshotContainsThisProcess()
    {
        Assert.SkipUnless(OperatingSystem.IsMacOS(), "One ps call is used on macOS only (Windows: NtQueryInformationProcess, Linux: /proc).");

        Dictionary<int, string> commandLines = OwnProcesses.PsCommandLines();

        Assert.Contains("LayerPeek.E2E.Tests", commandLines[Environment.ProcessId], StringComparison.Ordinal);
        Assert.True(commandLines.Count > 1);
    }

    [Fact(Timeout = 120_000)]
    public async Task DisposedRigReleasesThePrinterAndProxyPorts()
    {
        CancellationToken cancellationToken = TestContext.Current.CancellationToken;
        PrinterRig rig = await PrinterRig.StartAsync(cancellationToken);
        int printerPort;
        int proxyPort;
        try
        {
            printerPort = rig.Printer.BaseAddress.Port;
            proxyPort = (await rig.OpenProxyAsync(cancellationToken)).Port;
            Assert.True(IsListening(printerPort));
            Assert.True(IsListening(proxyPort));
        }
        finally
        {
            await rig.DisposeAsync();
        }

        Assert.False(IsListening(printerPort));
        Assert.False(IsListening(proxyPort));
    }

    [Fact]
    public void SharedBrowserRunsUnderTheReservedDirectory()
    {
        if (edge.SkipReason is not null)
        {
            Assert.Skip(edge.SkipReason);
        }

        // Otherwise the leak check of the fixture (processes outliving the run) would find nothing by construction.
        List<System.Diagnostics.Process> running = OwnProcesses.Find(EdgeFixture.ProcessMarker);
        try
        {
            Assert.Contains(running, static p => p.ProcessName.Contains(BrowserChoice.Current.ProcessName, StringComparison.OrdinalIgnoreCase));
        }
        finally
        {
            running.ForEach(static p => p.Dispose());
        }
    }

    [Fact]
    public async Task ClosedBrowserLeavesNoProcessAndNoProfile()
    {
        if (edge.SkipReason is not null)
        {
            Assert.Skip(edge.SkipReason);
        }

        string profile = Path.Combine(EdgeFixture.Root, "profile-" + Guid.NewGuid().ToString("N"));
        // Unique: the browser processes carry it in --user-data-dir.
        string marker = profile;
        (IBrowserContext? context, string? skipReason) = await EdgeLauncher.LaunchPersistentAsync(edge.Playwright.Chromium, profile);
        Assert.Null(skipReason);
        try
        {
            IPage page = await context!.NewPageAsync();
            await page.SetContentAsync("<p id=alive>alive</p>");
            Assert.Equal("alive", await page.Locator("#alive").TextContentAsync());
            // The detection of own processes works: the running browser is found by its profile directory.
            List<System.Diagnostics.Process> running = OwnProcesses.Find(marker);
            Assert.NotEmpty(running);
            running.ForEach(static p => p.Dispose());
        }
        finally
        {
            await context!.CloseAsync();
        }

        Assert.Empty(await OwnProcesses.WaitForExitOrKillAsync(marker, TimeSpan.FromSeconds(15)));
        Directory.Delete(profile, recursive: true);
        Assert.False(Directory.Exists(profile));
    }

    /// <summary>OS listener table (a refused connect to loopback takes seconds on Windows).</summary>
    private static bool IsListening(int port) => TcpListenerTable.IsListening(port);
}
