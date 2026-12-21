<!--
SPDX-FileCopyrightText: © 2026 Xaver Hellauer <xaver@hellauer.bayern>
SPDX-FileCopyrightText: © 2026 Grok <grok@x.ai>
SPDX-License-Identifier: 0BSD
-->

# woat

Obstinate asymmetric tiler for [river](https://codeberg.org/river/river).
Three static spots, and a window does not move unless you move it.

woat is a river window manager in the spirit of
[xoat](https://github.com/seanpringle/xoat). It started from the OCaml
[tinyrwm](https://codeberg.org/river/tinyrwm) client and replaces that
example's floating behaviour. The layout code is a direct port of xoat's
`setup.c` / `spot.c` integer arithmetic, including the portrait rotation.

## Philosophy

Same rules as xoat:

- Asymmetric tiling beats symmetric tiling. A master and a stack is fine only when the stack is itself asymmetric.
- Static tiling beats dynamic or floating tiling. Windows do not move or resize without user input.
- No runtime choice of layouts. Change `Config` in [bin/main.ml](bin/main.ml) and rebuild.
- Apps that remember their size should land in the spot that fits. Three spots are enough: a large working area, a medium one, and a small background. More spots means another monitor.
- Keyboard over mouse. Click-to-focus, not focus-follows-mouse. Avoiding the mouse should not change focus on its own.
- 60:40 is a nice ratio.

## Layout

Landscape, spot 1 on the left (the default). Spot 1 is `spot1_width_pct` of the output and the full height. Spot 2 is the top of what remains, `spot2_height_pct` of the output height. Spot 3 is the rest. The gap is 1px. Percents are clamped to 10..90.

```
-------------------------------
|                   |         |
|                   |    2    |
|         1         |         |
|                   |---------|
|                   |         |
|                   |    3    |
-------------------------------
```

`spot1_align = Right` flips this so spot 1 is on the right. A portrait output (`width < height`) rotates the same numbers: spot 1 stays the large tile, and the two smaller tiles sit in the band beside it.

Several windows may share a spot. They are stacked, not split. Only the top of the stack is shown. A new window is focused, which puts it on top of its spot.

| output | spot start | align | spot 1 | spot 2 |
| --- | --- | --- | --- | --- |
| 0 | SMART | left | 60% | 50% |
| 1, 2, and any further output | SMART | left | 60% | 60% |

`SMART` picks the smallest spot that fits the window's first reported size, trying spot 3, then 2, then 1. `CURRENT` opens in the focused spot. `Fixed` pins every new window to one spot.

## Keys

Super is Mod4.

| Keys | Action |
| --- | --- |
| Super + arrows | Focus the spot in that direction |
| Super + Shift + arrows | Move the focused window that way |
| Super + Tab | Flip the top two windows in the spot |
| Super + grave | Cycle the spot: top window goes to the bottom |
| Super + 1..9 | Raise the nth window in the spot (1 is the top) |
| Super + Escape | Close the focused window |
| Super + Shift + Escape | Exit the Wayland session |
| Super + Menu | Window list for the current spot (`fuzzel --dmenu`) |
| Super + f | Fullscreen |
| Super + m | Maximize (river maximize: the whole output) |
| Super + v | In spot 2 only, extend the window to the bottom of the output |
| Super + h | In spot 3 only, make the window as wide as the output |
| Super + a | Toggle always-on-top |
| Super + x | Launcher (`fuzzel`, standing in for `dmenu_run`) |
| Super + Return | Terminal (`foot`) |
| Super + Page Down / Page Up | Focus the next or previous output |
| Super + Shift + Page Down / Page Up | Move the focused window with it, keeping its spot |

Directional focus follows xoat, including portrait. Pressing toward the side you are already on does nothing. An empty spot still becomes current and the keyboard focus is cleared. A fullscreen window counts as spot 1 for directions. Focusing a different window leaves fullscreen, so the new window is visible.

Clicking a window focuses and raises it. The pointer is not warped on click. Keyboard focus warps the pointer to the top-right of the target spot, and only if it was outside that spot.

Dialogs (windows with a parent) are not tiled. They are centered on the parent and stacked above it. Fixed min/max size hints are respected: the proposed size is clamped, then centered in the spot if the client is smaller, then kept on the output.

## Where river wins

When xoat and river disagree, woat follows river:

- Borders are river's `set_borders` (1px, Royal Blue when focused, Dark Gray otherwise). There is no Xft title bar listing every window in the spot.
- The window list is `fuzzel --dmenu`, not an in-process menu.
- Panels, docks, and notifications are layer-shell surfaces. woat does not manage them and does not read EWMH struts.
- Super+m is river's maximize (`inform_maximized`, fill the output), not xoat's spot-1-only maximize. Super+v and Super+h stay geometry flags and are not reported as maximized.
- Server-side decoration is requested. Clients that only draw their own decorations are left alone.
- The client is told it may fullscreen and maximize, not minimize, and there is no window-menu button.
- Tiled windows ignore client-driven move and resize. Dialogs may be dragged.
- There is no urgency hint. River does not send one.

## Building

Requires OCaml, dune, and a river that implements `river-window-management-v1` version 4 (river 0.4 or newer).

```sh
opam install . --deps-only
dune build --release
dune runtest
```

## Running

```sh
river -c ./_build/default/bin/main
```

After `dune build --release` the installed name is `woat`:

```sh
river -c ./_build/install/default/bin/woat
```

`fuzzel` and `foot` need to be on `PATH`. Change `Config.launcher`, `Config.terminal`, and `Config.menu` if you use something else.
