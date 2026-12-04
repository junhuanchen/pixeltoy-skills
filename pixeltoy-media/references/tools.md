# Tools

Standalone helpers. Run them from a checkout of this repo. Python tools need Python 3;
`embed_midi_p8.py` needs `Pillow`; `embed_builtin_games.js` needs Node.

## embed_midi_p8.py — MIDI → playable cartridge
Losslessly compresses a MIDI into a compatible PICO-8 text cart so a device can play it.
```
python tools/embed_midi_p8.py --help
```
Depends on `Pillow` (uses the PICO-8 palette for cover art). See its docstring for flags.

## audio_provision.py — Wi-Fi provisioning over sound
Encodes/decodes PixelToy "v1 2-FSK" provisioning audio (16 kHz, 1200/2200 Hz tones).
Used to hand Wi-Fi credentials to a device that has no keyboard.
```
python tools/audio_provision.py --help
```

## trim_sf2.py — small SoundFont banks
Builds a tiny `.sf2` holding only selected bank/program presets from a known-good desktop
SoundFont, for per-album instrument banks. Not an interactive editor.
```
python tools/trim_sf2.py --help
```

## udp_controller.py — desktop pad + live video
Controls a device over UDP and shows its broadcast RGB565 screen (tkinter window); also a
PC player-0 pad (see button bit map at the top of the file). Good for testing two-player.
```
python tools/udp_controller.py --help
```

## embed_builtin_games.js — built-in demo lineup
Deflate-compresses and base64-embeds `.p8` carts into the workbench HTML so they appear as
built-in picks that the page pushes to the device. Point `CART_LIST` at your carts.
```
node tools/embed_builtin_games.js
```

## generate_*.ps1 — wallpaper / palette assets
PowerShell generators for on-device wallpapers and palette test patterns:
`generate_palette_wallpapers.ps1`, `generate_topdown_tide.ps1`, `generate_ultimate_beach.ps1`,
`generate_night_micro_motion.ps1`. Open one to see the output path it writes to.

## tests/
`test_*.py` / `test_*.js` are the checks for the tools above (run the matching one with
`pytest` / `node` from the repo root).
