#!/bin/bash
#
# Renders the PNG icons of the Linux package (T-266) from the SVG sources of the app icon into
# build/linux/appimage/icons/hicolor/<size>x<size>/apps/LayerPeek.png (the hicolor theme layout, copied into the AppDir
# and, by the integration into the application menu, into ~/.local/share/icons/hicolor). 16, 24 and 32 px come from the
# simplified design for small sizes (app-icon-small.svg, T-025), as the 16 and 32 px of the Windows .ico; 48 px and larger
# from the full design (app-icon.svg). The scalable icon is app-icon.svg itself (copied by build/linux/pack-appimage.sh).
# The PNGs are committed, so the build container needs no SVG renderer; run this after a change of the SVGs. Needs
# rsvg-convert (librsvg: Ubuntu/Debian librsvg2-bin, Arch librsvg).
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
icons="$repo_root/src/LayerPeek.App/Assets/AppIcon"
out="$repo_root/build/linux/appimage/icons/hicolor"

command -v rsvg-convert > /dev/null || { echo "rsvg-convert was not found (librsvg)." >&2; exit 1; }
for size in 16 24 32 48 64 128 256 512; do
    source="$icons/app-icon.svg"
    if [ "$size" -le 32 ]; then source="$icons/app-icon-small.svg"; fi
    mkdir -p "$out/${size}x${size}/apps"
    rsvg-convert -w "$size" -h "$size" -o "$out/${size}x${size}/apps/LayerPeek.png" "$source"
done
echo "Icons rendered into $out"
