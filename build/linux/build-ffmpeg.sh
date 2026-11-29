#!/bin/bash
#
# Builds the native FFmpeg libraries of the camera for linux-x64 (T-262) from the official FFmpeg source tarball, the
# same one as Windows and macOS: shared, LGPL version 3 or later (no --enable-gpl, no --enable-nonfree), only what
# LayerPeek.Camera.FFmpeg uses (RTSP over TCP and raw H.264 files, the H.264 decoder, swscale to BGRA) and the MP4 muxer
# of camera recording (T-147). Software decoding only; hardware decoding on Linux is T-263.
#
# Called by build/FFmpeg.targets on the first Linux build (the tarball is already downloaded and SHA256-verified there);
# it can also be run by hand with the same arguments. Needs clang, make, nasm, tar, xz, cmp (diffutils) and readelf
# (binutils); nothing is installed. The cache key in build/FFmpeg.targets includes this file and the distribution
# (/etc/os-release), so any change here and a build on another system (host vs. the Ubuntu 24.04 build container,
# T-253) go into separate cache folders.
#
#   build-ffmpeg.sh <tarball> <top folder inside the tarball> <work folder (created)> <output folder (must not exist)>
#
# Output: <output>/lib/libavformat.so.63, libavcodec.so.63, libavutil.so.61, libswscale.so.10 (the file names are the
# sonames; DT_RPATH $ORIGIN, so each finds its siblings in its own folder before any system copy), <output>/LICENSE.txt
# (COPYING.LGPLv3 of the source) and <output>/BUILD.txt (version, toolchain, glibc requirement and the configure line).

set -euo pipefail

if [ "$#" -ne 4 ]; then
    echo "usage: $0 <tarball> <archive folder> <work folder> <output folder>" >&2
    exit 2
fi

TARBALL="$1"
ARCHIVE_FOLDER="$2"
WORK="$3"
OUT="$4"

# The libraries the application loads (FFmpeg.AutoGen names avformat-63, avcodec-63, avutil-61, swscale-10).
LIBRARIES="libavformat.so.63 libavcodec.so.63 libavutil.so.61 libswscale.so.10"

# The configure line (documented in docs/prerequisites.md; keep it in sync with the Windows and macOS scripts). The same
# set as macOS without its hardware decoder:
# --enable-muxer=mp4 (T-147): recording remuxes the RTSP H.264 packets into fragmented MP4 (configure adds the mov muxer
# and its fixed dependencies itself). --disable-autodetect: no system library (zlib, libdrm, VA-API, xcb …) is picked up,
# so the libraries need nothing but glibc. --cc=clang: the same compiler on every Linux system and in the container.
# The RPATH is not a configure flag (configure expands "$" in --extra-ldflags): see SHARED_LINK_FLAGS below.
CONFIGURE_FLAGS=(
    --enable-shared --disable-static
    --enable-version3
    --disable-programs --disable-doc --disable-debug
    --disable-autodetect
    --disable-everything
    --disable-avdevice --disable-avfilter --disable-swresample
    --enable-network
    --enable-protocol=tcp,file
    --enable-demuxer=rtsp,h264
    --enable-muxer=mp4
    --enable-parser=h264
    --enable-decoder=h264
    --enable-pthreads
    --arch=x86_64
    --cc=clang
)

# Appended to ffbuild/config.mak after configure, for the links of the shared libraries only: DT_RPATH $ORIGIN
# (--disable-new-dtags: DT_RPATH is searched before LD_LIBRARY_PATH and the system folders, DT_RUNPATH after
# LD_LIBRARY_PATH) points at the folder of the library, so libavformat never pulls in a libavcodec of the distribution.
# SHFLAGS is expanded twice by make (it holds $$(@F)), so "$" is written "$$$$"; the single quotes keep the shell of the
# recipe from expanding $ORIGIN.
SHARED_LINK_FLAGS="SHFLAGS += -Wl,--disable-new-dtags '-Wl,-rpath,\$\$\$\$ORIGIN'"

fail() {
    echo "build-ffmpeg.sh: $*" >&2
    exit 1
}

[ -f "$TARBALL" ] || fail "the source tarball $TARBALL does not exist."
[ ! -e "$OUT" ] || fail "the output folder $OUT already exists."
for tool in clang make nasm tar xz cmp readelf; do
    command -v "$tool" > /dev/null 2>&1 \
        || fail "$tool was not found. Install the build tools (docs/prerequisites.md, Linux): Ubuntu/Debian: sudo apt install clang make nasm diffutils xz-utils binutils; Arch: sudo pacman -S --needed clang make nasm diffutils xz binutils."
done

mkdir -p "$WORK"
tar -xf "$TARBALL" -C "$WORK"
SOURCE="$WORK/$ARCHIVE_FOLDER"
[ -x "$SOURCE/configure" ] || fail "the tarball has no $ARCHIVE_FOLDER/configure."
grep -q "^9\.0\." "$SOURCE/VERSION" || fail "the tarball is not FFmpeg 9.0.x (VERSION: $(cat "$SOURCE/VERSION" 2>/dev/null))."
PREFIX="$WORK/prefix"

# A clean environment: only the system tools, so nothing of the shell (CFLAGS, LDFLAGS, PKG_CONFIG_PATH, a make alias,
# MAKEFLAGS of a parent make, a ccache wrapper) can leak into the build.
CLEAN_ENV=(/usr/bin/env -i "HOME=$HOME" "TMPDIR=$WORK" "PATH=/usr/local/bin:/usr/bin:/bin" "LC_ALL=C")

JOBS="$(nproc 2> /dev/null || echo 4)"

echo "Configuring FFmpeg $(cat "$SOURCE/VERSION") ..."
(cd "$SOURCE" && "${CLEAN_ENV[@]}" ./configure "--prefix=$PREFIX" "${CONFIGURE_FLAGS[@]}" > "$WORK/configure.log" 2>&1) \
    || { tail -n 30 "$WORK/configure.log" >&2; fail "configure failed (log: $WORK/configure.log)."; }
grep -q "^License: LGPL version 3 or later" "$WORK/configure.log" || fail "configure did not select the LGPL 3 license."
grep -q "^threading support *pthreads" "$WORK/configure.log" || fail "configure did not select pthreads."
grep -q "^x86 assembler *nasm" "$WORK/configure.log" || fail "configure did not find nasm (the H.264 decoder would be several times slower)."
printf '%s\n' "$SHARED_LINK_FLAGS" >> "$SOURCE/ffbuild/config.mak"

echo "Compiling FFmpeg ($JOBS jobs) ..."
(cd "$SOURCE" && "${CLEAN_ENV[@]}" make "-j$JOBS" > "$WORK/make.log" 2>&1 && "${CLEAN_ENV[@]}" make install > "$WORK/install.log" 2>&1) \
    || { tail -n 30 "$WORK/make.log" >&2; fail "make failed (log: $WORK/make.log)."; }

STAGE="$WORK/out"
mkdir -p "$STAGE/lib"
GLIBC_MAX="0"
for library in $LIBRARIES; do
    # The real file under its soname (libavformat.so.63 is a symbolic link to libavformat.so.63.x.y).
    cp -L "$PREFIX/lib/$library" "$STAGE/lib/$library"
    dynamic="$(readelf -d "$STAGE/lib/$library")"
    machine="$(readelf -h "$STAGE/lib/$library" | awk -F: '/Machine:/ {gsub(/^ +/, "", $2); print $2}')"
    [ "$machine" = "Advanced Micro Devices X86-64" ] || fail "$library is built for '$machine', not x86-64."
    grep -q "(SONAME).*\[$library\]" <<< "$dynamic" || fail "$library has another soname."
    grep -q '(RPATH).*\[\$ORIGIN\]' <<< "$dynamic" || fail "$library has no RPATH \$ORIGIN: $(grep -E 'RPATH|RUNPATH' <<< "$dynamic")"
    # Nothing but the sibling libraries and glibc: never a library of the distribution.
    foreign="$(grep '(NEEDED)' <<< "$dynamic" | sed -E 's/.*\[(.*)\]/\1/' \
        | grep -v -E '^(lib(avformat|avcodec|avutil|swscale)\.so\.[0-9]+|libc\.so\.6|libm\.so\.6|libpthread\.so\.0|libdl\.so\.2)$' || true)"
    [ -z "$foreign" ] || fail "$library depends on $foreign."
    # The newest glibc symbol version the library needs (written to BUILD.txt; the container keeps it at 2.39).
    needed="$(readelf -V --wide "$STAGE/lib/$library" | grep -o 'GLIBC_[0-9.]*' | sed 's/GLIBC_//' | sort -V | tail -n 1)"
    GLIBC_MAX="$(printf '%s\n%s\n' "$GLIBC_MAX" "${needed:-0}" | sort -V | tail -n 1)"
done

cp "$SOURCE/COPYING.LGPLv3" "$STAGE/LICENSE.txt"
{
    echo "FFmpeg $(cat "$SOURCE/VERSION") (official source tarball $(basename "$TARBALL")), built by build/linux/build-ffmpeg.sh"
    echo "License: LGPL version 3 or later"
    echo "Toolchain: $("${CLEAN_ENV[@]}" clang --version | head -n 1)"
    echo "System: $(. /etc/os-release 2> /dev/null && echo "${PRETTY_NAME:-unknown}"), $(ldd --version 2> /dev/null | head -n 1)"
    echo "Needs glibc: $GLIBC_MAX"
    echo "configure --prefix=<staging> ${CONFIGURE_FLAGS[*]}"
    echo "ffbuild/config.mak: $SHARED_LINK_FLAGS"
} > "$STAGE/BUILD.txt"

mv "$STAGE" "$OUT"
echo "FFmpeg libraries ready in $OUT (needs glibc $GLIBC_MAX)"
