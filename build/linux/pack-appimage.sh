#!/bin/bash
#
# Packs the Linux release (T-265) in the build container (build/linux/container.sh, called by scripts/release-build.ps1):
# builds LayerPeek.AppDir from the Native AOT publish folder and the files of build/linux/appimage, then vpk pack makes
# the AppImage, the Velopack package and the update feed of the channel <rid> in <output folder> (must not exist).
#
#   pack-appimage.sh <version> <rid> <publish folder> <output folder> <release notes, base64> <title> <authors>
#
# AppDir (the AppImage specification, https://github.com/AppImage/AppImageKit/wiki/AppDir; vpk takes a folder named
# *.AppDir as it is and ignores --icon / --categories): AppRun, LayerPeek.desktop and LayerPeek.png (+ .DirIcon) at the
# root; usr/bin with the publish folder without debug symbols (*.pdb, *.dbg: never released, decided 2026-10-21), where
# vpk adds its updater UpdateNix and the manifest sq.version (Velopack's Linux locator wants the executable in usr/bin);
# usr/share/applications with LayerPeek.desktop and the hidden LayerPeek.MiniPreview.desktop (app-id of the mini
# preview, T-260) and usr/share/icons/hicolor with the PNGs of build/linux/render-icons.sh and the SVG of the app icon.
# The application menu integration of the app (T-265) copies the two .desktop files and the icons from there.
set -euo pipefail

if [ "$#" -ne 7 ]; then
    echo "usage: $0 <version> <rid> <publish folder> <output folder> <release notes base64> <title> <authors>" >&2
    exit 2
fi
VERSION="$1"; RID="$2"; PUBLISH="$3"; OUT="$4"; NOTES_BASE64="$5"; TITLE="$6"; AUTHORS="$7"

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
assets="$repo_root/build/linux/appimage"
fail() { echo "pack-appimage.sh: $*" >&2; exit 1; }

[ -x "$PUBLISH/LayerPeek" ] || fail "$PUBLISH has no executable LayerPeek."
[ ! -e "$OUT" ] || fail "the output folder $OUT already exists."
command -v mksquashfs > /dev/null || fail "mksquashfs was not found (squashfs-tools, build/linux/Containerfile)."

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
appdir="$work/LayerPeek.AppDir"
mkdir -p "$appdir/usr/bin" "$appdir/usr/share/applications"

# The publish folder without debug symbols.
(cd "$PUBLISH" && tar --exclude='*.pdb' --exclude='*.dbg' -cf - .) | tar -xf - -C "$appdir/usr/bin"

cp "$assets/LayerPeek.desktop" "$assets/LayerPeek.MiniPreview.desktop" "$appdir/usr/share/applications/"
# Exactly one .desktop at the root: AppRun and the AppImage tools read it.
cp "$assets/LayerPeek.desktop" "$appdir/LayerPeek.desktop"
mkdir -p "$appdir/usr/share/icons"
cp -r "$assets/icons/hicolor" "$appdir/usr/share/icons/"
mkdir -p "$appdir/usr/share/icons/hicolor/scalable/apps"
cp "$repo_root/src/LayerPeek.App/Assets/AppIcon/app-icon.svg" "$appdir/usr/share/icons/hicolor/scalable/apps/LayerPeek.svg"
cp "$assets/icons/hicolor/256x256/apps/LayerPeek.png" "$appdir/LayerPeek.png"
ln -s LayerPeek.png "$appdir/.DirIcon"
cat > "$appdir/AppRun" <<'APPRUN'
#!/bin/sh
# Starts the app of this AppImage (T-265); $APPIMAGE and $APPDIR come from the AppImage runtime.
HERE="$(dirname "$(readlink -f "$0")")"
exec "$HERE/usr/bin/LayerPeek" "$@"
APPRUN
chmod 755 "$appdir/AppRun"

notes="$work/release-notes.md"
printf '%s' "$NOTES_BASE64" | base64 -d > "$notes"

mkdir -p "$OUT"
(cd "$repo_root" && dotnet tool restore > /dev/null)
(cd "$repo_root" && dotnet vpk --skip-updates pack \
    --packId LayerPeek --packVersion "$VERSION" --packDir "$appdir" --mainExe LayerPeek \
    --packTitle "$TITLE" --packAuthors "$AUTHORS" \
    --channel "$RID" -r "$RID" --releaseNotes "$notes" --delta None --outputDir "$OUT")
echo "AppImage of $VERSION ($RID) in $OUT"
