using LayerPeek.App.Platform.Linux;

namespace LayerPeek.App.Tests.Platform.Linux;

/// <summary>
/// The windowing backend of Linux (T-256, user decision 2026-11-28): Wayland by default; X11 by the switch, the variable
/// (both before the setting), without a Wayland session, or by the setting.
/// </summary>
public sealed class LinuxWindowingTests
{
    private static readonly Dictionary<string, string?> WaylandSession = new() { ["WAYLAND_DISPLAY"] = "wayland-0" };

    [Fact]
    public void AWaylandSessionUsesWaylandByDefault()
    {
        LinuxWindowingChoice choice = LinuxWindowing.Select([], Env(WaylandSession), () => false);

        Assert.Equal(new LinuxWindowingChoice(LinuxWindowingBackend.Wayland, LinuxWindowingReason.Default), choice);
    }

    [Fact]
    public void TheSettingSwitchesToX11()
    {
        LinuxWindowingChoice choice = LinuxWindowing.Select([], Env(WaylandSession), () => true);

        Assert.Equal(new LinuxWindowingChoice(LinuxWindowingBackend.X11, LinuxWindowingReason.Setting), choice);
    }

    [Fact]
    public void TheSwitchWinsAndTheSettingIsNotRead()
    {
        LinuxWindowingChoice choice = LinuxWindowing.Select(["--test", "--x11"], Env(WaylandSession), () => throw new InvalidOperationException("not read"));

        Assert.Equal(new LinuxWindowingChoice(LinuxWindowingBackend.X11, LinuxWindowingReason.CommandLine), choice);
    }

    [Fact]
    public void TheVariableWinsOverTheSetting()
    {
        Dictionary<string, string?> environment = new(WaylandSession) { ["LAYERPEEK_X11"] = "1" };

        LinuxWindowingChoice choice = LinuxWindowing.Select([], Env(environment), () => throw new InvalidOperationException("not read"));

        Assert.Equal(new LinuxWindowingChoice(LinuxWindowingBackend.X11, LinuxWindowingReason.EnvironmentVariable), choice);
    }

    [Theory]
    [InlineData("0")]
    [InlineData("")]
    [InlineData("yes")]
    public void OtherValuesOfTheVariableAreIgnored(string value)
    {
        Dictionary<string, string?> environment = new(WaylandSession) { ["LAYERPEEK_X11"] = value };

        Assert.Equal(LinuxWindowingBackend.Wayland, LinuxWindowing.Select([], Env(environment), () => false).Backend);
    }

    [Theory]
    [InlineData("--X11")]
    [InlineData("x11")]
    [InlineData("--x11=1")]
    public void OnlyTheExactSwitchCounts(string argument) =>
        Assert.Equal(LinuxWindowingBackend.Wayland, LinuxWindowing.Select([argument], Env(WaylandSession), () => false).Backend);

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    public void WithoutAWaylandSessionX11IsUsed(string? waylandDisplay)
    {
        Dictionary<string, string?> environment = new() { ["WAYLAND_DISPLAY"] = waylandDisplay, ["DISPLAY"] = ":0" };

        LinuxWindowingChoice choice = LinuxWindowing.Select([], Env(environment), () => false);

        Assert.Equal(new LinuxWindowingChoice(LinuxWindowingBackend.X11, LinuxWindowingReason.NoWaylandSession), choice);
    }

    [Fact]
    public void TheNamesAreTheDocumentedOnes()
    {
        Assert.Equal("--x11", LinuxWindowing.X11Argument);
        Assert.Equal("LAYERPEEK_X11", LinuxWindowing.X11Variable);
    }

    private static Func<string, string?> Env(Dictionary<string, string?> values) =>
        name => values.TryGetValue(name, out string? value) ? value : null;
}
