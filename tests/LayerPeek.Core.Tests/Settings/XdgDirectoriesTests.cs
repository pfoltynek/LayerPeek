using LayerPeek.Core.Settings;

namespace LayerPeek.Core.Tests.Settings;

/// <summary>T-255: the XDG base directories and the videos folder of xdg-user-dirs, from given inputs only.</summary>
public sealed class XdgDirectoriesTests
{
    private static readonly string Home = Path.Combine(Path.GetTempPath(), "home", "maker");

    [Fact]
    public void UnknownVariableIsRefused() =>
        Assert.Throws<ArgumentOutOfRangeException>(() => XdgDirectories.BaseDirectory("XDG_RUNTIME_DIR", static _ => null, Home));

    [Fact]
    public void VideosFolderOfUserDirsRelativeToTheHome()
    {
        // As xdg-user-dirs-update writes it for a Czech desktop.
        const string userDirs = """
            # This file is written by xdg-user-dirs-update
            XDG_DESKTOP_DIR="$HOME/Plocha"
            XDG_VIDEOS_DIR="$HOME/Videa"
            """;

        Assert.Equal(Path.Combine(Home, "Videa"), XdgDirectories.UserDirectory(XdgDirectories.VideosDir, userDirs, Home));
    }

    [Fact]
    public void VideosFolderMayBeAnAbsolutePath()
    {
        string absolute = Path.Combine(Path.GetTempPath(), "media", "videos");
        string userDirs = $"XDG_VIDEOS_DIR=\"{absolute}\"\n";

        // Only paths starting with "/" are absolute in the file (Linux); elsewhere the value is ignored.
        Assert.Equal(absolute.StartsWith('/') ? absolute : null, XdgDirectories.UserDirectory(XdgDirectories.VideosDir, userDirs, Home));
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("XDG_MUSIC_DIR=\"$HOME/Music\"")]
    [InlineData("# XDG_VIDEOS_DIR=\"$HOME/Videa\"")]
    [InlineData("XDG_VIDEOS_DIR=$HOME/Videa")]
    [InlineData("XDG_VIDEOS_DIR=\"Videa\"")]
    [InlineData("XDG_VIDEOS_DIR=\"$HOME/\"")]
    public void NoUsableVideosFolder(string? userDirs) =>
        // Missing file, other keys, comments, unquoted or relative values, and the home itself (a disabled folder).
        Assert.Null(XdgDirectories.UserDirectory(XdgDirectories.VideosDir, userDirs, Home));

    [Fact]
    public void TheLastAssignmentWins()
    {
        const string userDirs = "XDG_VIDEOS_DIR=\"$HOME/Videos\"\r\nXDG_VIDEOS_DIR=\"$HOME/Filmy\"\r\n";

        Assert.Equal(Path.Combine(Home, "Filmy"), XdgDirectories.UserDirectory(XdgDirectories.VideosDir, userDirs, Home));
    }
}
