# PixelToy Skills

[中文](README.zh-CN.md)

Agent Skills for designing **PICO-8-compatible games** with AI. They let Claude Code,
Kilo, or any assistant supporting the [Agent Skills](https://agentskills.io) format
write, validate, and ship text-cartridge games (`.p8`) that run on the PixelToy
handheld.

This repository is a toolset for AI-assisted game design — not a product page and not
a sale. The games run on PixelToy, which plays PICO-8 games and extends the format
with a few device-specific features; the skills document exactly that surface so an AI
can produce working carts on the first try.

## Skills in this repo

| Skill | What it gives your AI |
|---|---|
| [`pixeltoy-cart`](pixeltoy-cart/) | Write, edit, and validate `.p8` game cartridges (PICO-8-game compatible, with PixelToy's extended API): API surface, cart format, compatibility checklist, working example games, and a `validate_cart.py` linter for AI-generated carts. |
| [`pixeltoy-media`](pixeltoy-media/) | Convert MIDI / audio / images into device content: playable music carts, wallpapers, Wi-Fi provisioning audio, small .sf2 banks, and PC-side device control over UDP. |

## Install

Copy a skill folder into your assistant's skills directory:

- **Claude Code** — personal: copy `pixeltoy-cart/` to `~/.claude/skills/`; per-project:
  to `<project>/.claude/skills/`.
- **Kilo** — copy to `<project>/.kilo/skills/` or the global skills directory.
- **Other Agent-Skills-compatible agents** — put the folder where the agent scans skills
  (`SKILL.md` + resources keep their relative layout).

Nothing to build: skills are plain Markdown plus scripts. `validate_cart.py` runs on a
stock Python 3.

## Typical flow

> "Make me a snake game for my PixelToy."

The AI starts from `pixeltoy-cart/assets/template.p8`, codes against the documented API,
runs `validate_cart.py`, and hands back a `.p8` you upload through the PixelToy web
workbench served next to the device.

> "Turn this MIDI into something my device can play."

`pixeltoy-media/scripts/embed_midi_p8.py` produces a playable cart.

## Notes

- Timing, memory, and edge cases can differ between environments where PICO-8 games
  run, so test AI-generated carts on real hardware before calling them working. The
  skills bake this check into their workflow.
- On-device loading goes through the PixelToy web workbench served alongside the device.

## Attribution

PixelToy is an independent device, not affiliated with or endorsed by Lexaloffle
Software. PICO-8 is created by Lexaloffle Software; mentions here are functional
compatibility statements only.

Contact: [@junhuanchen](https://github.com/junhuanchen).
