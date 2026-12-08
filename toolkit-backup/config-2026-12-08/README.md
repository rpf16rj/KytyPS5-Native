# GTA VI (PPSA38500) config backup, 2026-12-08

Snapshot of `~/.config/KytyPS5-Native/` before it was reset to MastaG's defaults.
- `patches/PPSA38500.xml`: MastaG's patches plus the toolkit entries:
  - CPU LOD/Traffic and the FPS counter;
  - "Saida 1080p/1440p";
  - "Render …" scales (scale 1.0 and 960p on a 1080 TV assert; see the Note fields);
  - "960p".
- `env/PPSA38500`: the toolkit lines (RADV_DIRECTMESH, KYTY_HLX_PROTON), KYTY_UPSCALE_PRESET=quality and KYTY_ACM_ASYNC=1.
- `menu/`, `vblank/`: the in-game menu choice and refresh-rate override at that time.
- `backup-PPSA38500-*`, `restore-PPSA38500-taa-960p.sh`: the earlier test backups.
- `tools/kyty-sampler.py`: per-second GPU/CPU sampler. `tools/selfmap.py`: SELF vaddr → file offset mapper.

To restore, copy the folders back into `~/.config/KytyPS5-Native/` with the game closed.
