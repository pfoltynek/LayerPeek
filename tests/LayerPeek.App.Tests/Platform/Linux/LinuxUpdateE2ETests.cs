#if DEBUG
using System.Diagnostics;
using System.Runtime.Versioning;
using System.Text.Json.Nodes;
using System.Xml.Linq;

using Microsoft.Extensions.Logging.Abstractions;

using LayerPeek.App.Composition;
using LayerPeek.App.Notifications;
using LayerPeek.App.SingleInstance;
using LayerPeek.Tests.Shared;

namespace LayerPeek.App.Tests.Platform.Linux;

/// <summary>
/// End-to-end test of the update of the Linux AppImage through Velopack (T-264, the counterpart of the macOS test of T-058), on
/// demand only (<c>LAYERPEEK_E2E=1</c> on Linux with FUSE and <c>mksquashfs</c>) and in a temporary folder: the Debug app
/// packed by build/linux/pack-appimage.sh twice from one build as the version of the worktree and the next patch version,
/// the older AppImage "installed" into a folder the user can write to, the newer one served as a local folder feed through
/// <see cref="AppEnvironment.TestUpdateSourceVariable"/>; no network. The unsigned feed of vpk is rejected (T-181), the one
/// signed with the test key is offered. The click on the update notification is the instance command a click sends; the app
/// downloads, quits and <c>UpdateNix</c> replaces the AppImage file in place. The updated AppImage reports the new version
/// (its <c>sq.version</c>) and starts again. The app runs in the isolated test mode (its menu entry goes into the test data
/// folder, never the user's menu); Velopack downloads into <c>/var/tmp</c> (fixed by Velopack on Linux), which the test
/// cleans of what it added.
/// </summary>
[SupportedOSPlatform("linux")]
public sealed class LinuxUpdateE2ETests
{
    private const string Rid = "linux-x64";

    /// <summary>The version of this worktree (<c>Directory.Build.props</c>): the installed one.</summary>
    private static string Running { get; } = XDocument.Load(Path.Combine(TestWorktree.Root, "Directory.Build.props")).Descendants("Version").Single().Value.Trim();

    /// <summary>The next patch version: the update in the feed.</summary>
    private static string Next { get; } = NextPatch(Running);

    private static readonly TimeSpan Timeout = TimeSpan.FromSeconds(90);

    [Fact]
    public async Task TheAppImageUpdatesItselfFromALocalFeed()
    {
        Assert.SkipUnless(
            OperatingSystem.IsLinux() && Environment.GetEnvironmentVariable("LAYERPEEK_E2E") == "1" && File.Exists("/usr/bin/mksquashfs"),
            "On demand only: LAYERPEEK_E2E=1 on Linux with mksquashfs (packs the Debug app as an AppImage and updates it in a temporary folder).");
        CancellationToken cancellationToken = TestContext.Current.CancellationToken;
        string run = Path.Combine(TestDirectories.ShortRoot, "u" + Guid.NewGuid().ToString("N")[..8]);
        string install = Path.Combine(run, "install");
        string data = Path.Combine(run, "data");
        string feed = Path.Combine(run, "feed");
        string suffix = "e2e-" + Guid.NewGuid().ToString("N")[..8];
        string[] varTmpBefore = VarTmpEntries();
        Directory.CreateDirectory(install);
        Directory.CreateDirectory(feed);
        try
        {
            string older = await PackAsync(run, Running, cancellationToken);
            string newerOut = Path.GetDirectoryName(await PackAsync(run, Next, cancellationToken))!;
            foreach (string name in new[] { $"LayerPeek-{Next}-{Rid}-full.nupkg", $"releases.{Rid}.json" })
            {
                File.Copy(Path.Combine(newerOut, name), Path.Combine(feed, name));
            }

            string appImage = Path.Combine(install, "LayerPeek.AppImage");
            File.Copy(older, appImage);
            File.SetUnixFileMode(appImage, File.GetUnixFileMode(older));
            Assert.Equal(Running, await ManifestVersionAsync(appImage, run, cancellationToken));
            await WriteSettingsAsync(data, cancellationToken);
            Dictionary<string, string> variables = new()
            {
                [AppEnvironment.DataDirectoryVariable] = data,
                [InstanceTransports.SuffixVariable] = suffix,
                [AppEnvironment.TestUpdateSourceVariable] = feed,
            };

            // 0. The feed of vpk has no signature (T-181): the installed version rejects it and offers nothing.
            using (Process unsigned = StartApp(appImage, variables))
            {
                try
                {
                    await UntilAsync(() => Log(data).Contains($"releases.{Rid}.json was rejected (SignatureMissing", StringComparison.Ordinal), unsigned, data, "the update check to reject the unsigned feed", cancellationToken);
                    Assert.DoesNotContain($"version {Next} is available", Log(data), StringComparison.Ordinal);
                    Send(data, suffix, new InstanceCommand(InstanceCommandKind.Quit));
                    await WaitForExitAsync(unsigned, data, "the app to quit after the rejected feed", cancellationToken);
                }
                finally
                {
                    Stop(unsigned);
                }
            }

            TestUpdateFeed.SignFile(Path.Combine(feed, $"releases.{Rid}.json"), Rid);

            // 1. The installed version finds the next one in the signed feed.
            using (Process first = StartApp(appImage, variables))
            {
                try
                {
                    await UntilAsync(() => Log(data).Contains($"version {Next} is available", StringComparison.Ordinal), first, data, "the update check to find the new version", cancellationToken);

                    // 2. The click on the update notification: download, quit, UpdateNix applies.
                    Send(data, suffix, new InstanceCommand(InstanceCommandKind.Toast, ToastLaunchArgument.Update));
                    await WaitForExitAsync(first, data, "the app to quit for the update", cancellationToken);
                    Assert.Contains($"Update {Next} downloaded; the app quits and the updater applies it.", Log(data), StringComparison.Ordinal);
                }
                finally
                {
                    Stop(first);
                }
            }

            await WaitUntilAsync(async () => !UpdaterRuns() && await ManifestVersionAsync(appImage, run, cancellationToken) == Next, "UpdateNix to replace the AppImage", cancellationToken);

            // 3. The same file, the new version, still executable; the folder holds nothing else of the update.
            Assert.Equal([appImage], Directory.EnumerateFiles(install));
            Assert.NotEqual(UnixFileMode.None, File.GetUnixFileMode(appImage) & UnixFileMode.UserExecute);

            // 4. The updated AppImage starts again and quits normally.
            using Process second = StartApp(appImage, variables);
            try
            {
                string offered = $"Update check: version {Next} found by an earlier check is offered.";
                await UntilAsync(() => Log(data).Contains(offered, StringComparison.Ordinal), second, data, "the updated app to start its services", cancellationToken);
                Send(data, suffix, new InstanceCommand(InstanceCommandKind.Quit));
                await WaitForExitAsync(second, data, "the updated app to quit", cancellationToken);
            }
            finally
            {
                Stop(second);
            }
        }
        finally
        {
            foreach (string added in VarTmpEntries().Except(varTmpBefore, StringComparer.Ordinal).Where(static path => Path.GetFileName(path).Contains("velopack", StringComparison.OrdinalIgnoreCase)))
            {
                TestContext.Current.SendDiagnosticMessage($"Removing what Velopack left in /var/tmp: {added}");
                if (Directory.Exists(added))
                {
                    Directory.Delete(added, recursive: true);
                }
                else
                {
                    File.Delete(added);
                }
            }

            TestDirectories.Delete(run);
        }
    }

    private static string NextPatch(string version)
    {
        Version parsed = Version.Parse(version.Split('-')[0]);
        return $"{parsed.Major}.{parsed.Minor}.{parsed.Build + 1}";
    }

    /// <summary>The Debug app packed as an AppImage of <paramref name="version"/> by build/linux/pack-appimage.sh; returns it.</summary>
    private static async Task<string> PackAsync(string run, string version, CancellationToken cancellationToken)
    {
        string source = Path.Combine(TestWorktree.Root, "src", "LayerPeek.App", "bin", "Debug", "net11.0");
        Assert.True(File.Exists(Path.Combine(source, "LayerPeek.dll")) && File.Exists(Path.Combine(source, "LayerPeek")), $"The Debug app is not built in {source}.");
        string output = Path.Combine(run, "out-" + version);
        string notes = Convert.ToBase64String(System.Text.Encoding.UTF8.GetBytes($"- E2E {version}\n"));
        (int code, string stdout, string stderr) = await RunToolAsync(
            "bash",
            [Path.Combine(TestWorktree.Root, "build", "linux", "pack-appimage.sh"), version, Rid, source, output, notes, "LayerPeek E2E", "LayerPeek tests"],
            cancellationToken,
            start =>
            {
                start.WorkingDirectory = TestWorktree.Root;
                string temp = Path.Combine(run, "tmp");
                Directory.CreateDirectory(temp);
                start.Environment["TMPDIR"] = temp;
            });
        Assert.True(code == 0, $"pack-appimage.sh {version} ended with {code}: {stdout}{stderr}");
        return Path.Combine(output, $"LayerPeek-{Rid}.AppImage");
    }

    /// <summary>The version in <c>usr/bin/sq.version</c> of the AppImage, extracted with its own runtime (no FUSE needed).</summary>
    private static async Task<string> ManifestVersionAsync(string appImage, string run, CancellationToken cancellationToken)
    {
        string folder = Path.Combine(run, "extract-" + Guid.NewGuid().ToString("N")[..8]);
        Directory.CreateDirectory(folder);
        try
        {
            (int code, _, string error) = await RunToolAsync(appImage, ["--appimage-extract", "usr/bin/sq.version"], cancellationToken, start => start.WorkingDirectory = folder);
            string manifest = Path.Combine(folder, "squashfs-root", "usr", "bin", "sq.version");
            Assert.True(code == 0 && File.Exists(manifest), $"--appimage-extract of {appImage} ended with {code}: {error}");
            return XDocument.Load(manifest).Descendants().Single(static e => e.Name.LocalName == "version").Value.Trim();
        }
        finally
        {
            Directory.Delete(folder, recursive: true);
        }
    }

    private static Process StartApp(string appImage, IReadOnlyDictionary<string, string> variables)
    {
        ProcessStartInfo start = new(appImage) { UseShellExecute = false, RedirectStandardOutput = true, RedirectStandardError = true };
        foreach (string name in start.Environment.Keys.Where(static name => name.StartsWith("LAYERPEEK_", StringComparison.Ordinal)).ToList())
        {
            start.Environment.Remove(name);
        }

        // The Debug app is not self-contained: the runtime of the test host.
        start.Environment["DOTNET_ROOT"] = Environment.GetEnvironmentVariable("DOTNET_ROOT") is { Length: > 0 } root
            ? root
            : Path.GetFullPath(Path.Combine(Path.GetDirectoryName(typeof(object).Assembly.Location)!, "..", "..", ".."));
        foreach ((string name, string value) in variables)
        {
            start.Environment[name] = value;
        }

        Process process = Process.Start(start) ?? throw new InvalidOperationException("The test app did not start.");
        process.OutputDataReceived += static (_, _) => { };
        process.ErrorDataReceived += static (_, _) => { };
        process.BeginOutputReadLine();
        process.BeginErrorReadLine();
        return process;
    }

    private static bool UpdaterRuns()
    {
        Process[] updaters = Process.GetProcessesByName("UpdateNix");
        foreach (Process updater in updaters)
        {
            updater.Dispose();
        }

        return updaters.Length > 0;
    }

    private static string[] VarTmpEntries() =>
        Directory.Exists("/var/tmp") ? [.. Directory.EnumerateFileSystemEntries("/var/tmp").Order(StringComparer.Ordinal)] : [];

    private static async Task WriteSettingsAsync(string data, CancellationToken cancellationToken)
    {
        Directory.CreateDirectory(data);
        JsonObject settings = new()
        {
            ["version"] = 2,
            ["language"] = "en",
            ["checkForUpdates"] = true,
            ["offerPrereleaseUpdates"] = true,
            ["notifications"] = new JsonObject { ["enabled"] = false },
            ["printers"] = new JsonArray(),
        };
        await File.WriteAllTextAsync(Path.Combine(data, "settings.json"), settings.ToJsonString(), cancellationToken);
    }

    private static void Send(string data, string suffix, InstanceCommand command)
    {
        using SingleInstanceGuard guard = new(
            InstanceTransports.ForCurrentPlatform("-" + suffix, AppEnvironment.ForTests(data)),
            NullLogger<SingleInstanceGuard>.Instance);
        InstanceRole role = guard.Start(command, static _ => { });
        Assert.True(role == InstanceRole.Forwarded, $"{role}. The log:{Environment.NewLine}{Log(data)}");
    }

    private static void Stop(Process app)
    {
        if (!app.HasExited)
        {
            app.Kill(entireProcessTree: true);
            app.WaitForExit(10_000);
        }
    }

    private static string Log(string data)
    {
        string logs = Path.Combine(data, AppEnvironment.TestLogFolderName);
        return Directory.Exists(logs)
            ? string.Join('\n', Directory.EnumerateFiles(logs).Order(StringComparer.Ordinal).Select(static file =>
            {
                using FileStream stream = new(file, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
                using StreamReader reader = new(stream);
                return reader.ReadToEnd();
            }))
            : string.Empty;
    }

    private static async Task UntilAsync(Func<bool> condition, Process app, string data, string what, CancellationToken cancellationToken)
    {
        Stopwatch elapsed = Stopwatch.StartNew();
        while (!condition())
        {
            Assert.False(app.HasExited, $"The test app ended while waiting for {what}. Its log:{Environment.NewLine}{Log(data)}");
            Assert.True(elapsed.Elapsed < Timeout, $"Waited {Timeout.TotalSeconds:0} s for {what}. The log:{Environment.NewLine}{Log(data)}");
            await Task.Delay(200, cancellationToken);
        }
    }

    private static async Task WaitForExitAsync(Process app, string data, string what, CancellationToken cancellationToken)
    {
        try
        {
            await app.WaitForExitAsync(cancellationToken).WaitAsync(Timeout, cancellationToken);
        }
        catch (TimeoutException)
        {
            Assert.Fail($"Waited {Timeout.TotalSeconds:0} s for {what}. The log:{Environment.NewLine}{Log(data)}");
        }
    }

    private static async Task WaitUntilAsync(Func<Task<bool>> condition, string what, CancellationToken cancellationToken)
    {
        Stopwatch elapsed = Stopwatch.StartNew();
        while (!await condition())
        {
            Assert.True(elapsed.Elapsed < Timeout, $"Waited {Timeout.TotalSeconds:0} s for {what}.");
            await Task.Delay(500, cancellationToken);
        }
    }

    private static async Task<(int ExitCode, string Output, string Error)> RunToolAsync(string tool, IReadOnlyList<string> arguments, CancellationToken cancellationToken, Action<ProcessStartInfo>? configure = null)
    {
        ProcessStartInfo start = new(tool) { UseShellExecute = false, RedirectStandardOutput = true, RedirectStandardError = true };
        foreach (string argument in arguments)
        {
            start.ArgumentList.Add(argument);
        }

        configure?.Invoke(start);
        using Process process = Process.Start(start) ?? throw new InvalidOperationException($"{tool} did not start.");
        Task<string> output = process.StandardOutput.ReadToEndAsync(cancellationToken);
        Task<string> error = process.StandardError.ReadToEndAsync(cancellationToken);
        await process.WaitForExitAsync(cancellationToken).WaitAsync(TimeSpan.FromMinutes(5), cancellationToken);
        return (process.ExitCode, await output, await error);
    }
}
#endif
