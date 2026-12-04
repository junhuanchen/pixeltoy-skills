---
name: pixeltoy-media
description: Convert real media into PixelToy handheld content - turn a MIDI file into a playable .p8 music cartridge, generate on-device wallpapers and palette test patterns, encode/decode Wi-Fi provisioning audio, build tiny SoundFont banks, and control or view a PixelToy device from a PC over UDP. Use whenever the user wants music, GIFs, images, wallpapers, sound, or audio setup for a PixelToy device, mentions provisioning audio, .sf2 banks for device albums, or embedding built-in demo games. Pair with the pixeltoy-cart skill when the output is a game cartridge.
---

# PixelToy media pipeline

Standalone scripts that turn ordinary desktop media into formats the PixelToy device and
its web workbench accept.

Run scripts from this skill directory. Requirements: Python 3 (most tools), `Pillow`
(`embed_midi_p8.py`), Node (the `.js` tools). Each tool prints its flags with `--help`;
references/tools.md explains what each one is for.

## Pick the right script

| The user wants to... | Use | Notes |
|---|---|---|
| play a MIDI song on the device | `scripts/embed_midi_p8.py` | lossless MIDI -> playable PICO-8-style text cart; needs Pillow for cover art |
| test/validate a cart+PNG or cart+GIF web flow | `scripts/test_p8_png_web.js`, `scripts/test_gif_wallpaper_web.js` | browser-side checks for the workbench pipeline |
| give Wi-Fi credentials to a keyboard-less device | `scripts/audio_provision.py` | 16 kHz 2-FSK "v1" provisioning audio; run `--help` for encode/decode modes |
| build a small instrument bank per album | `scripts/trim_sf2.py` | extracts selected presets from a desktop .sf2 |
| test a game or drive the device from a PC | `scripts/udp_controller.py` | shows the device's RGB565 screen and acts as player-0 pad; great for two-player testing |
| add built-in demo games to the workbench lineup | `scripts/embed_builtin_games.js` | deflate+base64-embeds .p8 carts into the workbench HTML; point `CART_LIST` at the carts |
| decorative wallpapers / palette tests | `scripts/generate_palette_wallpapers.ps1`, `generate_topdown_tide.ps1`, `generate_ultimate_beach.ps1`, `generate_night_micro_motion.ps1` | PowerShell; open one to see the output path it writes |

## Working rules

- Check dependencies before promising an output: `python -c "import PIL"` for the MIDI
  tool, `node --version` for the JS tools.
- Run the matching check after changing a tool: `pytest scripts/test_audio_provision.py`,
  `python scripts/test_udp_controller.py`, `node scripts/test_midi_cart_web.js`, etc.
- When a generated cart is the deliverable, hand it to the `pixeltoy-cart` skill's
  `validate_cart.py` before telling the user it is ready.
- These tools write plain files; loading them onto a device is always done through the
  PixelToy web workbench served alongside the device.
