# Cartridge file format (.p8)

A PixelToy cartridge is one plain-text `.p8` file, structured exactly like a PICO-8 text
cart: a header line, a version line, then sections separated by `__name__` headers.

```
pico-8 cartridge // http://www.pico-8.com
version 36
__lua__
... your code ...
__gfx__
... sprite sheet as hex grid ...
__gff__
__map__
__sfx__
__music__
__label__
```

## Sections that exist in practice

| Section | Contents | Required? |
|---|---|---|
| `__lua__` | game code | yes |
| `__gfx__` | sprite sheet, 8x8 tiles as hex colour indices | only if you draw `spr`/`map` art |
| `__gff__` | per-sprite flip flags | no |
| `__map__` | tile map as hex indices | only with `map()` |
| `__sfx__` / `__music__` | sound effects and track data | only with `sfx`/`music` |
| `__label__` | cartridge cover art shown on the device | optional polish |
| `__wsg__` / `__spr__` / `__gpl__` | other PICO-8 data sections | rarely needed |

A program with no art needs only the header plus `__lua__` — the device fills the rest.
`assets/template.p8` is a valid empty cart to copy; `assets/minimal.lua` is an annotated
playable program to paste into `__lua__`.

## Rules that keep a cart loadable

- Keep each data section in the exact grid format PICO-8 uses (hex characters per row);
  prefer copying whole sections from `examples/` over hand-editing data rows.
- One cart = one self-contained game; do not reference external files from Lua.
- `__lua__` must define `_update()` and `_draw()`; `_init()` for setup.
- Do not hand-write `__sfx__`/`__music__` data — reuse existing sections from the examples
  or convert MIDI input with the `pixeltoy-media` skill's `embed_midi_p8.py`.

## The game loop

- `_init()` — set up state (positions, score). Runs once at load.
- `_update()` — read input, move things, check collisions. Runs ~30 times/s.
- `_draw()` — render. Runs once per frame after `_update()`.

Keep frame logic in `_update()` and all drawing in `_draw()`; mixing them causes
hardware-vs-simulator differences and is the first thing to check when a game behaves
oddly on a device.

## Two-player cartridges

PixelToy can run two devices in the same game locally. Read the second player's input
with the `player` argument — linking two devices is done by the device, not by game code:

```lua
-- player 0 is device A, player 1 is device B / second pad
function _update()
  if btn(0,0) then p0x -= 1 end
  if btn(0,1) then p1x -= 1 end
end
```

Keep both players in the same 128x128 space. `examples/tank_link8.p8` is a complete
two-player cart to study.

## Loading onto a device

Use the PixelToy web workbench (served with the device): choose a `.p8`, upload, play.
For a built-in demo lineup, embed carts with `../pixeltoy-media/scripts/embed_builtin_games.js`.
