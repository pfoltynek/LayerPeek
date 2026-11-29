using LayerPeek.App.Platform.Linux;
using LayerPeek.Core.Cameras;

namespace LayerPeek.App.Tests.Platform.Linux;

/// <summary>
/// T-260: a Linux monitor is identified by its EDID (manufacturer, product code, serial number) and named by the EDID's
/// monitor name with its output, else by the output alone (user decision 2026-11-28). The EDIDs are the base blocks of
/// three real monitors (a Lenovo portable monitor on DP, a Philips monitor on HDMI and a laptop panel without serial
/// number or name).
/// </summary>
public sealed class LinuxMonitorIdentityTests
{
    private const string LenovoM14t =
        "00ffffffffffff0030aefd63000000000d230104a51e13783aa7e5a3544a9e250e5054a54b16d100d1c0b300a940950081008180b30ff550c0" +
        "a080782850302036002ebd1000001c000000fc004d3134742047656e320a202020000000fd00324b1e5f15010a202020202020000000ff0056" +
        "393045583137520a2020202001cb";

    private const string Philips243V5 =
        "00ffffffffffff00410cd1c0d72600003119010380341d782a2ac5a4564f9e280f5054bd4b00d1c0b300950081c0950f818001010101023a80" +
        "1871382d40582c450009252100001e000000ff005a563031353439303039393433000000fc0050484c2032343356350a202020000000fd0038" +
        "4c1e5311000a2020202020200187";

    private const string LaptopPanel =
        "00ffffffffffff0030ae494100000000001e0104b51e1378e20cf1ae523cb9230c505400000001010101010101010101010101010101a4c340" +
        "50b008fc73082088002ebc1000001b0000000000000000000000000000000000000000000f00ff0a3cff0a3c2700034c839341000000fe0041" +
        "544e413430594b31352d3020010f";

    [Fact]
    public void TheEdidGivesManufacturerProductSerialAndName()
    {
        MonitorEdid edid = MonitorEdid.TryParse(Convert.FromHexString(LenovoM14t))!;

        Assert.Equal("LEN", edid.Manufacturer);
        Assert.Equal(0x63FD, edid.ProductCode);
        Assert.Equal(0u, edid.SerialNumber);
        Assert.Equal("V90EX17R", edid.SerialText);
        Assert.Equal("M14t Gen2", edid.Name);
        Assert.Equal("edid:LEN-63FD-V90EX17R", edid.DevicePath);
    }

    [Fact]
    public void TheSerialTextIsPreferredOverTheBinarySerial()
    {
        MonitorEdid edid = MonitorEdid.TryParse(Convert.FromHexString(Philips243V5))!;

        Assert.Equal("PHL", edid.Manufacturer);
        Assert.Equal(0x26D7u, edid.SerialNumber);
        Assert.Equal("PHL 243V5", edid.Name);
        Assert.Equal("edid:PHL-C0D1-ZV01549009943", edid.DevicePath);
    }

    [Fact]
    public void ABinarySerialAloneIsEnough()
    {
        byte[] bytes = Convert.FromHexString(Philips243V5);
        bytes[75] = 0x10; // the serial descriptor (tag 0xFF at 72 + 3) becomes a dummy descriptor

        MonitorEdid edid = MonitorEdid.TryParse(bytes)!;

        Assert.Null(edid.SerialText);
        Assert.Equal("edid:PHL-C0D1-000026D7", edid.DevicePath);
    }

    [Fact]
    public void APanelWithoutSerialHasNoDevicePath()
    {
        MonitorEdid edid = MonitorEdid.TryParse(Convert.FromHexString(LaptopPanel))!;

        Assert.False(edid.HasSerial);
        Assert.Null(edid.Name); // only an unspecified text descriptor (0xFE)
        Assert.Null(edid.DevicePath);
    }

    public static TheoryData<string> NoEdids => new()
    {
        string.Empty,
        LenovoM14t[..200], // shorter than the base block
        "01" + LenovoM14t[2..], // wrong header
        LenovoM14t[..16] + "0000" + LenovoM14t[20..], // no manufacturer letters
    };

    [Theory]
    [MemberData(nameof(NoEdids))]
    public void InvalidEdidsAreRejected(string hex) => Assert.Null(MonitorEdid.TryParse(Convert.FromHexString(hex)));

    [Fact]
    public void AMonitorIsNamedByItsModelAndOutput()
    {
        List<string> asked = [];

        (string name, string? path) = LinuxMonitorIdentity.Of("HDMI-A-1", output =>
        {
            asked.Add(output);
            return Convert.FromHexString(Philips243V5);
        });

        Assert.Equal("PHL 243V5 (HDMI-A-1)", name);
        Assert.Equal("edid:PHL-C0D1-ZV01549009943", path);
        Assert.Equal(["HDMI-A-1"], asked);
        Assert.True(CameraMonitorId.IsValidDevicePath(path));
    }

    [Fact]
    public void WithoutAnEdidNameOrSerialTheOutputIdentifiesTheMonitor()
    {
        Assert.Equal(("eDP-1", (string?)null), LinuxMonitorIdentity.Of("eDP-1", _ => Convert.FromHexString(LaptopPanel)));
        Assert.Equal(("DisplayPort-0", (string?)null), LinuxMonitorIdentity.Of("DisplayPort-0", _ => null));
        Assert.Equal(("DP-2", (string?)null), LinuxMonitorIdentity.Of("DP-2", _ => [1, 2, 3]));
    }

    [Theory]
    [InlineData(null)]
    [InlineData("")]
    [InlineData("  ")]
    public void AScreenWithoutNameHasNoIdentity(string? output)
    {
        bool asked = false;

        (string name, string? path) = LinuxMonitorIdentity.Of(output, _ =>
        {
            asked = true;
            return null;
        });

        Assert.Equal(string.Empty, name);
        Assert.Null(path);
        Assert.False(asked);
    }

    [Theory]
    [InlineData("../../etc")]
    [InlineData("*")]
    [InlineData("DP-?")]
    [InlineData("..")]
    public void OutputNamesThatAreNoConnectorAreNotLookedUp(string output) => Assert.Null(LinuxMonitorIdentity.ReadEdid(output));

    [Fact]
    public void AnOutputThatDoesNotExistHasNoEdid() => Assert.Null(LinuxMonitorIdentity.ReadEdid("NO-SUCH-OUTPUT-260"));
}
