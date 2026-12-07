#!/bin/bash
# BC-250 toolkit local build: HLX output at the display's height (not the title's fixed 4K) and a render size
# below it. Swaps kyty_emulator and kytyps5-run.sh in the AppImage's user copy
# (~/.local/share/KytyPS5-Native/appimage), keeping the originals as *.orig.
#   ./toolkit-install.sh          install the build from _Build/
#   ./toolkit-install.sh --revert put the originals back
# A new Kyty AppImage version replaces the whole copy (upstream sync_program): rebuild and run this again.
set -euo pipefail
SRC=$(cd "$(dirname "$0")" && pwd)
DST=${XDG_DATA_HOME:-$HOME/.local/share}/KytyPS5-Native/appimage
[ -d "$DST" ] || { echo "no Kyty copy at $DST (start a game or the launcher once)"; exit 1; }
if ! flock -n "${XDG_DATA_HOME:-$HOME/.local/share}/KytyPS5-Native/.running" true; then
	echo "a game is running: close it first"; exit 1
fi
if [ "${1:-}" = --revert ]; then
	for f in kyty_emulator kytyps5-run.sh; do
		[ -f "$DST/$f.orig" ] && mv -f "$DST/$f.orig" "$DST/$f" && echo "restored $f"
	done
	exit 0
fi
BIN=$SRC/_Build/kyty_emulator
[ -x "$BIN" ] || BIN=$(find "$SRC/_Build" -maxdepth 3 -type f -name kyty_emulator -perm -u+x | head -1)
[ -x "$BIN" ] || { echo "no built kyty_emulator under $SRC/_Build"; exit 1; }
# The upstream sync recopies the program but leaves *.orig: back the originals up again for each new VERSION.
ver=$(cat "$DST/VERSION" 2>/dev/null || echo unknown)
[ "$(cat "$DST/.toolkit-orig-version" 2>/dev/null)" = "$ver" ] || fresh=1
for f in kyty_emulator kytyps5-run.sh; do
	if [ -n "${fresh:-}" ] || [ ! -f "$DST/$f.orig" ]; then cp -p "$DST/$f" "$DST/$f.orig"; fi
done
echo "$ver" > "$DST/.toolkit-orig-version"
install -m 755 "$BIN" "$DST/kyty_emulator.new" && mv -f "$DST/kyty_emulator.new" "$DST/kyty_emulator"
install -m 755 "$SRC/tools/kytyps5-native/kytyps5-run.sh" "$DST/kytyps5-run.sh.new" && mv -f "$DST/kytyps5-run.sh.new" "$DST/kytyps5-run.sh"
echo "installed $(git -C "$SRC" rev-parse --short HEAD)+toolkit-output into $DST (originals: *.orig)"
