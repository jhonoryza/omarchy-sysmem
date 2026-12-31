# SysMem

Compact live RAM + AMD GPU VRAM pressure in the [Omarchy](https://omarchy.org/)
bar. The bar shows a single fixed-width indicator for whichever metric is more
pressured — a mini level bar, the RAM-chip or GPU glyph, and the percentage —
coloured green under 70%, yellow 70–90%, red at 90% and above with a subtle
pulse. Click it for a popup with RAM/VRAM gauges, swap/zram, the top processes
by RSS, and a 60-second RAM% sparkline.

![SysMem preview](preview.png)

## Install

```bash
omarchy plugin add https://github.com/jhonoryza/omarchy-sysmem --enable
```

Pick the `right` section when prompted (or any section you prefer).

## Remove

```bash
omarchy plugin remove vm.sysmem
```

Or manually:

1. Delete the plugin folder:
   ```bash
   rm -rf ~/.config/omarchy/plugins/vm.sysmem
   ```
2. Remove the `"id": "vm.sysmem"` entry from the bar layout in `~/.config/omarchy/shell.json`.
3. Restart the shell:
   ```bash
   omarchy restart shell
   ```

## Usage

- **Bar:** mini level bar + metric glyph + percentage for whichever of RAM or
  VRAM is higher (e.g. `30%`). RAM uses the memory-chip glyph, VRAM the GPU
  card glyph. VRAM is omitted entirely when no readable AMD GPU is present.
  The width is fixed from the widest strings, so the bar never shifts as values
  change.
- **Hover:** tooltip with full used/total and percentage for RAM and VRAM
  (e.g. `RAM 9.6G/31.3G (31%)`, `VRAM 1.8G/8.0G (22%)`).
- **Left click:** opens the popup panel:
  - RAM and VRAM gauges with used / free / total and percentage
  - swap/zram usage when `/proc/swaps` has entries
  - top 5 processes by RSS (`comm`, PID, memory)
  - 60-second RAM% sparkline
  - `r` refreshes, `Esc` closes
- **Right / middle click:** refreshes the reading immediately.

## Settings

| Key | Type | Default | Description |
|-----|------|---------|-------------|
| `refreshSeconds` | integer 1–10 | 2 | Sampling interval in seconds |

## Requirements

- Omarchy with Quickshell
- `bash`, `awk`, `ps` (procps)
- RAM: always available via `/proc/meminfo`
- Swap: `/proc/swaps` (optional; section hidden when empty)
- VRAM: an AMD GPU with readable `mem_info_vram_*` sysfs nodes (hidden otherwise)

## How it works

`sysmem.sh` prints one JSON line per run with RAM used/total (MiB, from
`/proc/meminfo`), AMD VRAM used/total when present (MiB, from
`/sys/class/drm/card*/device/mem_info_vram_*`), swap/zram entries (from
`/proc/swaps`) and the top 5 processes by RSS (`ps`). `BarWidget.qml` formats
the values, keeps the rolling 60-second RAM history, drives the compact bar
indicator and colours/pulses it by threshold. `Panel.qml` renders the popup
from that state (including the Canvas sparkline). No daemon, no root, no
external dependencies.

## Changelog

- **1.1.1** — Larger RAM-chip / GPU glyph in the compact bar indicator (matches the size of neighbouring bar icons).
- **1.1.0** — Compact single-indicator bar (higher of RAM/VRAM %, fixed width
  ~62px, VRAM hidden when unavailable); click popup with RAM/VRAM gauges,
  swap/zram, top 5 processes by RSS and a 60s RAM% sparkline; RAM-chip / GPU
  glyphs, tabular digits, and a subtle pulse at ≥90%.
- **1.0.1** — Fixed bar spacing: width math now measures the real 5px level bar
  and icon widths, keeping padding symmetric and restoring the icon labels.
- **1.0.0** — Initial release: live RAM + AMD VRAM usage in the bar.

## License

[MIT](LICENSE)
