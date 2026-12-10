KytyPS5-Native for the **AMD BC-250**, built from the [`bc250-toolkit` branch](https://github.com/@REPOSITORY@/tree/bc250-toolkit) (`@VERSION@`): MastaG's [`bc250`](https://github.com/MastaG/KytyPS5-Native/tree/bc250) plus the changes used by the [BC-250 SteamOS Real Toolkit](https://github.com/rpf16rj/bc250-steamos-real-toolkit) (listed below). All emulator work is MastaG's and KytyPS5's; this fork only carries the toolkit's additions on top of it. No games, firmware, keys or saves are included: use only game files you obtained legally.

## Install

- **With the toolkit (recommended):** Emulators → KytyPS5-Native → Install, then choose the fork as the source. The toolkit sets up the kernel parameters, the GPU helper and the Steam shortcuts, and updates from this repository afterwards.
- **By hand:** exactly as MastaG's AppImage (`--doctor`, `--install-helper`, `--add-shortcuts`). See the [requirements in MastaG's release notes](https://github.com/MastaG/KytyPS5-Native/blob/bc250/packaging/appimage/RELEASE-NOTES.md). The embedded update information points at this repository's latest release.

Problems specific to this build go to the [toolkit's issues](https://github.com/rpf16rj/bc250-steamos-real-toolkit/issues); emulator problems that also happen on MastaG's nightly go to [MastaG's repository](https://github.com/MastaG/KytyPS5-Native).
