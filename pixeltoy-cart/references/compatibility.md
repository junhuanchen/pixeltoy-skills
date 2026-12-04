# Compatibility

PixelToy is **compatible with PICO-8 games** and extends the format with its own device
API (extended colour use, richer animation and audio).

What to expect:
- Core PICO-8 APIs (drawing, input, sprites/map, `pal`, basic `sfx`/`music`) are the stable
  target and what the examples and templates use.
- **Timing, memory limits, and some edge cases can differ** from a PC running PICO-8 games.
- PixelToy's extended colour / animation / audio capability is **device-specific and not
  portable** to other places PICO-8 games run. Guard any such feature and keep a core fallback.
- Games are authored to a 128×128 draw space; the device scales/pads onto its panel. Do not
  assume the physical 240×296 resolution in your game.

Checklist before shipping a game (including AI-generated ones) to a real device:
1. Only call functions from [api.md](api.md); no assumptions about internal state.
2. No PICO-8 behaviour you haven't verified on hardware.
3. Test both a single device and the two-device local link if you use `btn(i, player)`.
4. Keep frame logic in `_update()` and rendering in `_draw()`.
