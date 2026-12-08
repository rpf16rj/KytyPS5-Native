#!/bin/bash
# GTA VI (PPSA38500): back from the frame gen test to 960p + game TAA, 40 FPS patch, 120 Hz, no frame gen.
# Restores the backup of 2026-12-07 (menu, patches, vblank, env) with the upscaler set to TAA.
set -euo pipefail
C=${XDG_CONFIG_HOME:-$HOME/.config}/KytyPS5-Native
B=$C/backup-PPSA38500-taa-960p
flock -n "${XDG_DATA_HOME:-$HOME/.local/share}/KytyPS5-Native/.running" true || { echo "close the game first"; exit 1; }
for d in menu vblank env; do cp -p "$B/$d/PPSA38500" "$C/$d/PPSA38500"; done
cp -p "$B/patches/PPSA38500.xml.enabled" "$C/patches/PPSA38500.xml.enabled"
sed -i 's/^KYTY_UPSCALER=.*/KYTY_UPSCALER=game/' "$C/menu/PPSA38500"
echo "restored: $(tr '\n' ' ' < "$C/menu/PPSA38500")| vblank $(cat "$C/vblank/PPSA38500") Hz"
