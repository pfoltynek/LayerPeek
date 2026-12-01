namespace LayerPeek.E2E.Tests.Infrastructure;

/// <summary>
/// Which installed browser the tests drive: on Windows and macOS always Microsoft Edge (Playwright channel
/// <c>msedge</c>); on Linux the distribution's Chromium (by its path), else Google Chrome (channel <c>chrome</c>), else
/// Microsoft Edge (T-274). Nothing is ever downloaded: without any of them the browser tests are skipped.
/// </summary>
/// <param name="Name">Shown in the skip reason.</param>
/// <param name="Channel">Playwright channel, or <see langword="null"/> when <paramref name="ExecutablePath"/> is used.</param>
/// <param name="ExecutablePath">The browser executable, or <see langword="null"/> when <paramref name="Channel"/> is used.</param>
/// <param name="ProcessName">A part of the browser's process name (to recognize its processes).</param>
/// <param name="MissingReason">Why no browser can run (none installed, only a snap), or <see langword="null"/>.</param>
internal sealed record BrowserChoice(string Name, string? Channel, string? ExecutablePath, string ProcessName, string? MissingReason = null)
{
    /// <summary>Playwright's name of the installed stable Edge.</summary>
    public const string EdgeChannel = "msedge";

    /// <summary>Playwright's name of the installed stable Google Chrome.</summary>
    public const string ChromeChannel = "chrome";

    /// <summary>Where Playwright looks for the channels on Linux (Playwright 1.63, coreBundle.js _createChromiumChannel).</summary>
    public const string LinuxChromePath = "/opt/google/chrome/chrome";

    public const string LinuxEdgePath = "/opt/microsoft/msedge/msedge";

    /// <summary>The distribution packages of Chromium (Arch, Fedora, openSUSE: chromium; Debian: chromium; older Ubuntu: chromium-browser).</summary>
    public static readonly string[] LinuxChromiumPaths = ["/usr/bin/chromium", "/usr/bin/chromium-browser"];

    public static readonly BrowserChoice Edge = new("Microsoft Edge", EdgeChannel, null, "edge");

    /// <summary>The browser of this machine.</summary>
    public static readonly BrowserChoice Current = OperatingSystem.IsLinux() ? ForLinux(File.Exists, IsSnap) : Edge;

    /// <summary>
    /// The first usable browser on Linux. A Chromium that is only a snap (Ubuntu since 20.04: <c>chromium-browser</c>
    /// is a wrapper of <c>/snap/bin/chromium</c>) is not used: the snap's confinement keeps it from the profile under
    /// the reserved temporary directory and from Playwright's debugging pipe.
    /// </summary>
    internal static BrowserChoice ForLinux(Func<string, bool> exists, Func<string, bool> isSnap)
    {
        bool snapOnly = false;
        foreach (string path in LinuxChromiumPaths)
        {
            if (!exists(path))
            {
                continue;
            }

            if (isSnap(path))
            {
                snapOnly = true;
                continue;
            }

            return new BrowserChoice("Chromium", null, path, "chrom");
        }

        if (exists(LinuxChromePath))
        {
            return new BrowserChoice("Google Chrome", ChromeChannel, null, "chrom");
        }

        if (exists(LinuxEdgePath))
        {
            return Edge;
        }

        string reason = snapOnly
            ? "Only the snap of Chromium is installed, which cannot run the browser tests (snap confinement)."
                + " Install Chromium as a distribution package or Google Chrome (.deb/.rpm) to run them."
            : "No Chromium, Google Chrome or Microsoft Edge is installed, browser tests are skipped."
                + " Install the distribution's Chromium package to run them.";
        return new BrowserChoice("Chromium", null, null, "chrom", reason);
    }

    /// <summary>
    /// Whether <paramref name="path"/> leads to a snap: a link into <c>/snap/</c>, or a small wrapper script that starts
    /// <c>/snap/bin/...</c> (Ubuntu's transitional <c>chromium-browser</c> package).
    /// </summary>
    internal static bool IsSnap(string path)
    {
        string? target = new FileInfo(path).ResolveLinkTarget(returnFinalTarget: true)?.FullName;
        if (target is not null && (target.StartsWith("/snap/", StringComparison.Ordinal) || target.EndsWith("/snap", StringComparison.Ordinal)))
        {
            return true;
        }

        return IsSnapWrapper(ReadHead(target ?? path));
    }

    internal static bool IsSnapWrapper(string head) =>
        head.StartsWith("#!", StringComparison.Ordinal) && head.Contains("/snap/bin/", StringComparison.Ordinal);

    private static string ReadHead(string path)
    {
        try
        {
            using FileStream stream = File.OpenRead(path);
            byte[] buffer = new byte[4096];
            int read = stream.ReadAtLeast(buffer, buffer.Length, throwOnEndOfStream: false);
            return System.Text.Encoding.Latin1.GetString(buffer, 0, read);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            return string.Empty;
        }
    }
}
