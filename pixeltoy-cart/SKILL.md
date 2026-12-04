---
name: pixeltoy-cart
description: Author, modify, and validate game cartridges for the PixelToy retro handheld - plain-text .p8 files in the PICO-8-style text format with Lua. Use this skill whenever the user mentions PixelToy, a PixelToy handheld or web workbench, a .p8 cartridge, or asks for a mini-game / toy game / retro game to run on the device, even if they don't say "cartridge". Also use when editing or debugging existing .p8 or PICO-8-style Lua game files here, or when an AI-generated game must be checked before loading onto real hardware.
---

# PixelToy cartridge authoring

PixelToy is a retro handheld that is **compatible with PICO-8 games**: a game is one
plain-text `.p8` file with Lua, and PixelToy extends the format with its own device API.
The API is deliberately small and stable, which is what makes AI-authored games practical.
Extended device features are device-specific — for anything that must work everywhere
PICO-8 games run, target the core API and treat extensions as optional polish
(see references/compatibility.md before shipping to hardware).

## Golden rules

1. Author to a **128x128 draw space**. The physical panel is 240x296 but the device
   scales/pads the 128x128 frame — never code against 240/296.
2. `_init()` sets up state, `_update()` runs logic (~30 fps), `_draw()` renders.
   Never mix logic and drawing.
3. Call **only functions from references/api.md**. If a game needs something the API
   doesn't have, implement it yourself in plain Lua or simplify the feature.
4. Palette is 16 indexed colours (0-15). Use `pal()`/`palt()` only when you mean to.

## Workflow for a new game

1. Copy `assets/template.p8` as the starting cart (or start from `assets/minimal.lua`
   pasted into the `__lua__` section of the template).
2. Write the game. Before inventing mechanics, look at `examples/` — working carts say
   more than prose:
   - `hello-world.lua` / `movement.lua` — bare code patterns
   - `tennis.p8`, `hold20.p8`, `rockets.p8` — complete single-player games with art/audio
   - `tank_link8.p8` — two-player via `btn(i, player)`
   - `map.p8` / `dice.p8` — sprite sheet + tile map usage
3. Validate before delivering:
   ```
   python scripts/validate_cart.py path/to/cart.p8
   ```
   Fix every error. Treat warnings (unknown API calls, missing header) as "check this
   against api.md / compatibility.md", not as automatic blockers.
4. Deliver the `.p8` file and tell the user to load it with the PixelToy web workbench
   served alongside the device (upload the .p8, play). Remind them that on-device
   testing is still required — see the checklist in references/compatibility.md.

## Modifying an existing cart

Read the whole file first; sections after `__lua__` are data the device needs intact.
Change only `__lua__` (plus `__gfx__` rows if adding art, ideally by editing hex rows
that already exist). Re-run validate_cart.py after editing.

## Reading guide

- `references/api.md` — the full callable surface: entry points, drawing, input, colours,
  sprites/map, audio, and which device extensions are non-portable.
- `references/cart-format.md` — file layout, section list, two-player pattern, loading.
- `references/compatibility.md` — what differs from stock PICO-8 and the pre-ship checklist.

## Audio for carts

Hand-authoring `__sfx__`/`__music__` data rows is error-prone. To put real music in a
cart, use the companion `pixeltoy-media` skill (`embed_midi_p8.py` converts a MIDI into a
playable cart). Otherwise reuse the sfx sections already present in `examples/`.
