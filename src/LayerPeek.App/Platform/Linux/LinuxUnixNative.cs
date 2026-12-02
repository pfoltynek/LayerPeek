using System.Runtime.InteropServices;
using System.Runtime.Versioning;

namespace LayerPeek.App.Platform.Linux;

/// <summary>
/// The few libc calls of the Linux single-instance guard (T-261): who this process is and who owns a folder; and whether
/// the folder of the AppImage can take its update (T-264). glibc is
/// loaded by its soname <c>libc.so.6</c> from the system search path only (never from the app's folder,
/// <see cref="DllImportSearchPath.SafeDirectories"/>); it is already loaded in every process, so the loader returns that
/// copy. Blittable signatures only (<c>[LibraryImport]</c>, Native AOT safe).
/// <para>
/// <c>statx</c> instead of <c>lstat</c>: <c>struct statx</c> has one documented layout on every architecture (glibc
/// 2.28+, kernel 4.11+), whereas <c>struct stat</c> of glibc differs between x64, arm64 and 32-bit targets, so no
/// architecture-specific offsets are hard-coded here.
/// </para>
/// </summary>
[SupportedOSPlatform("linux")]
internal static unsafe partial class LinuxUnixNative
{
    private const string LibC = "libc.so.6";

    /// <summary><c>ENOENT</c>: the path does not exist.</summary>
    public const int NoSuchFile = 2;

    /// <summary><c>ENOTDIR</c>: a part of the path is not a folder (the path cannot exist).</summary>
    public const int NotADirectory = 20;

    // <fcntl.h> / <linux/stat.h>
    private const int AtCurrentDirectory = -100;
    private const int AtSymlinkNoFollow = 0x100;
    private const uint StatxType = 0x1;
    private const uint StatxMode = 0x2;
    private const uint StatxUid = 0x8;

    /// <summary><c>struct statx</c> is 256 bytes; the buffer has exactly that size.</summary>
    private const int StatxBufferBytes = 256;

    // Offsets in struct statx: u32 stx_mask (0), u32 stx_blksize (4), u64 stx_attributes (8), u32 stx_nlink (16),
    // u32 stx_uid (20), u32 stx_gid (24), u16 stx_mode (28).
    private const int StatxMaskOffset = 0;
    private const int StatxUidOffset = 20;
    private const int StatxModeOffset = 28;

    /// <summary>The effective user id of this process (never fails).</summary>
    public static uint EffectiveUserId() => GetEUid();

    /// <summary><c>statx</c> of <paramref name="path"/> without following a symbolic link at its end.</summary>
    /// <param name="mode">The whole <c>st_mode</c>: the file type (<c>S_IFMT</c>) and the permission bits.</param>
    /// <returns>0, or the <c>errno</c> of the failure (<see cref="NoSuchFile"/>: no such path).</returns>
    public static int LStat(string path, out uint mode, out uint ownerId)
    {
        ArgumentException.ThrowIfNullOrEmpty(path);
        byte* buffer = stackalloc byte[StatxBufferBytes];
        new Span<byte>(buffer, StatxBufferBytes).Clear();
        uint wanted = StatxType | StatxMode | StatxUid;
        if (Statx(AtCurrentDirectory, path, AtSymlinkNoFollow, wanted, buffer) != 0)
        {
            mode = 0;
            ownerId = 0;
            return Marshal.GetLastPInvokeError();
        }

        if ((*(uint*)(buffer + StatxMaskOffset) & wanted) != wanted)
        {
            // The file system did not report the type, mode or owner: never trust a folder on a guess.
            mode = 0;
            ownerId = 0;
            return -1;
        }

        mode = *(ushort*)(buffer + StatxModeOffset);
        ownerId = *(uint*)(buffer + StatxUidOffset);
        return 0;
    }

    // <unistd.h>: access(2) mode bits.
    private const int WriteAccess = 2;
    private const int ExecuteAccess = 1;

    /// <summary>
    /// Whether this process may create and rename files in <paramref name="folder"/> (T-264: where Velopack replaces the
    /// AppImage of an update): <c>access(folder, W_OK | X_OK)</c>, which also answers for read-only mounts (<c>EROFS</c>).
    /// </summary>
    public static bool CanWriteInto(string folder)
    {
        ArgumentException.ThrowIfNullOrEmpty(folder);
        return Access(folder, WriteAccess | ExecuteAccess) == 0;
    }

    [LibraryImport(LibC, EntryPoint = "geteuid")]
    [DefaultDllImportSearchPaths(DllImportSearchPath.SafeDirectories)]
    private static partial uint GetEUid();

    [LibraryImport(LibC, EntryPoint = "statx", SetLastError = true, StringMarshalling = StringMarshalling.Utf8)]
    [DefaultDllImportSearchPaths(DllImportSearchPath.SafeDirectories)]
    private static partial int Statx(int directoryDescriptor, string path, int flags, uint mask, byte* buffer);

    [LibraryImport(LibC, EntryPoint = "access", StringMarshalling = StringMarshalling.Utf8)]
    [DefaultDllImportSearchPaths(DllImportSearchPath.SafeDirectories)]
    private static partial int Access(string path, int mode);
}
