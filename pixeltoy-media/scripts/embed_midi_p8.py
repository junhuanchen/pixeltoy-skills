#!/usr/bin/env python3
"""Embed losslessly compressed MIDI in a compatible PICO-8 text cart."""

from __future__ import annotations

import argparse
import base64
import struct
import textwrap
import zlib
from collections import defaultdict
from dataclasses import dataclass
from pathlib import Path

from PIL import Image, ImageEnhance, ImageOps


PICO8_PALETTE = (
    (0, 0, 0), (29, 43, 83), (126, 37, 83), (0, 135, 81),
    (171, 82, 54), (95, 87, 79), (194, 195, 199), (255, 241, 232),
    (255, 0, 77), (255, 163, 0), (255, 236, 39), (0, 228, 54),
    (41, 173, 255), (131, 118, 156), (255, 119, 168), (255, 204, 170),
)


@dataclass
class Note:
    start: int
    end: int
    channel: int
    pitch: int
    velocity: int
    program: int


def read_vlq(data: bytes, position: int, end: int) -> tuple[int, int]:
    value = 0
    for _ in range(4):
        if position >= end:
            raise ValueError("truncated variable-length quantity")
        byte = data[position]
        position += 1
        value = (value << 7) | (byte & 0x7f)
        if not byte & 0x80:
            return value, position
    raise ValueError("invalid variable-length quantity")


def parse_midi(data: bytes) -> tuple[int, list[Note], list[tuple[int, int]]]:
    if len(data) < 14 or data[:4] != b"MThd":
        raise ValueError("not a Standard MIDI file")
    header_size, fmt, track_count, division = struct.unpack(">IHHH", data[4:14])
    if fmt not in (0, 1) or not track_count or division & 0x8000 or not division:
        raise ValueError("only PPQN MIDI format 0/1 is supported")
    position = 8 + header_size
    notes: list[Note] = []
    tempos: list[tuple[int, int]] = [(0, 500_000)]
    for _ in range(track_count):
        if position + 8 > len(data) or data[position:position + 4] != b"MTrk":
            raise ValueError("missing MIDI track")
        size = int.from_bytes(data[position + 4:position + 8], "big")
        position += 8
        end = position + size
        if end > len(data):
            raise ValueError("truncated MIDI track")
        tick = 0
        running = 0
        programs = [0] * 16
        active: dict[tuple[int, int], list[tuple[int, int, int]]] = defaultdict(list)
        while position < end:
            delta, position = read_vlq(data, position, end)
            tick += delta
            status = data[position]
            if status < 0x80:
                if not running:
                    raise ValueError("running status without status byte")
                status = running
            else:
                position += 1
                if status < 0xf0:
                    running = status
            if status == 0xff:
                kind = data[position]
                position += 1
                length, position = read_vlq(data, position, end)
                if position + length > end:
                    raise ValueError("truncated meta event")
                if kind == 0x51 and length == 3:
                    tempos.append((tick, int.from_bytes(data[position:position + 3], "big")))
                position += length
                continue
            if status in (0xf0, 0xf7):
                length, position = read_vlq(data, position, end)
                position += length
                if position > end:
                    raise ValueError("truncated sysex event")
                continue
            kind, channel = status & 0xf0, status & 0x0f
            count = 1 if kind in (0xc0, 0xd0) else 2
            if position + count > end:
                raise ValueError("truncated channel event")
            a = data[position]
            b = data[position + 1] if count == 2 else 0
            position += count
            if kind == 0xc0:
                programs[channel] = a
            elif kind == 0x90 and b:
                active[channel, a].append((tick, b, programs[channel]))
            elif kind in (0x80, 0x90) and active[channel, a]:
                start, velocity, program = active[channel, a].pop(0)
                notes.append(Note(start, tick, channel, a, velocity, program))
        position = end
    tempos = sorted(dict(tempos).items())
    return division, notes, tempos


def quantize_cover(path: Path) -> list[str]:
    image = Image.open(path).convert("RGB")
    resampling = getattr(Image, "Resampling", Image)
    image = ImageOps.fit(image, (128, 128), method=resampling.LANCZOS)
    image = ImageEnhance.Contrast(image).enhance(1.08)
    rows: list[str] = []
    for y in range(128):
        row = []
        for x in range(128):
            if (x - 63.5) ** 2 + (y - 63.5) ** 2 > 63.0 ** 2:
                row.append("0")
                continue
            red, green, blue = image.getpixel((x, y))
            index = min(range(16), key=lambda color: (
                (red - PICO8_PALETTE[color][0]) ** 2
                + (green - PICO8_PALETTE[color][1]) ** 2
                + (blue - PICO8_PALETTE[color][2]) ** 2
            ))
            row.append(f"{index:x}")
        rows.append("".join(row))
    return rows


def midi_duration(division: int, notes: list[Note],
                  tempos: list[tuple[int, int]]) -> float:
    last_tick = max((note.end for note in notes), default=division * 4)
    elapsed_us = 0
    tick = 0
    tempo = 500_000
    for change_tick, next_tempo in tempos:
        if change_tick >= last_tick:
            break
        if change_tick > tick:
            elapsed_us += (change_tick - tick) * tempo / division
            tick = change_tick
        tempo = next_tempo
    elapsed_us += (last_tick - tick) * tempo / division
    return elapsed_us / 1_000_000


def build_cart(midi_path: Path, output: Path, title: str, cover: Path | None,
               speed: int,
               extra_tracks: list[tuple[str, Path]] | None = None) -> None:
    track_inputs = [(title, midi_path), *(extra_tracks or [])]
    tracks = []
    for track_title, track_path in track_inputs:
        midi = track_path.read_bytes()
        division, notes, tempos = parse_midi(midi)
        duration = midi_duration(division, notes, tempos)
        compressed = zlib.compress(midi, level=9)
        encoded = "\n".join(textwrap.wrap(
            base64.b64encode(compressed).decode("ascii"), 120))
        tracks.append((track_title.replace('"', "'"), midi, compressed,
                       encoded, len(notes), duration))
    index = "\n".join(f"{len(midi)} {len(compressed)}"
                      for _, midi, compressed, _, _, _ in tracks)
    payload = "\n".join(encoded for _, _, _, encoded, _, _ in tracks)
    titles_lua = ",".join(f'"{track_title}"'
                          for track_title, *_ in tracks)
    durations_lua = ",".join(f"{duration:.3f}"
                             for *_, duration in tracks)
    lua = f'''--[[pixeltoy-midi-v2
{len(tracks)}
{index}
{payload}
]]
titles={{{titles_lua}}}
durations={{{durations_lua}}}
track=1
playing=false
paused=false
speed={speed}
volume=100
position=0
duration=durations[1]
reported_position=-1
angle=0

function play_song(n)
 track=n or track
 playing=false
 position=0
 reported_position=-1
 if type(cart_midi)=="function" then
  if cart_midi("select",track-1) then
   playing=cart_midi("play",false,volume)
  end
  if playing then
   cart_midi("speed",speed)
  end
 end
 if not playing then
  paused=true
 end
end

function select_song(d)
 track=(track-1+d)%#titles+1
 duration=durations[track]
 position=0
 reported_position=-1
 if type(cart_midi)=="function" and cart_midi("select",track-1) then
  playing=false
  paused=true
 end
end

function _init()
 play_song()
end

function _update()
 if btnp(0) then
  if paused and #titles>1 then select_song(-1)
  else
   speed=max(50,speed-10)
   if type(cart_midi)=="function" then cart_midi("speed",speed) end
  end
 end
 if btnp(1) then
  if paused and #titles>1 then select_song(1)
  else
   speed=min(200,speed+10)
   if type(cart_midi)=="function" then cart_midi("speed",speed) end
  end
 end
 if btnp(2) then
  volume=min(200,volume+10)
  if type(cart_midi)=="function" then cart_midi("volume",volume) end
 end
 if btnp(3) then
  volume=max(0,volume-10)
  if type(cart_midi)=="function" then cart_midi("volume",volume) end
 end
 if btnp(4) then
  if playing then
   if type(cart_midi)=="function" then cart_midi("pause") end
   playing=false
  else
   if type(cart_midi)=="function" and cart_midi("resume") then
    playing=true
   else
    play_song()
   end
  end
 end
 if btnp(5) then
  play_song()
 end
 if type(cart_midi)=="function" then
  local active,rp,ci,tc
  local was_playing=playing
  active,paused,rp,duration,speed,volume,ci,tc=cart_midi("status_s")
  if ci and ci>=0 and ci<#titles then track=ci+1 end
  playing=active and not paused
  if was_playing and not active and #titles>1 then
   play_song(track%#titles+1)
   return
  end
  if rp>=0 and rp<=duration and rp!=reported_position then
   position=rp
   reported_position=rp
  elseif playing then
   position=position+1/30*speed/100
  end
  position=max(0,min(duration,position))
 elseif playing then
  position=min(duration,position+1/30)
 end
 if playing then angle=(angle+0.005*speed/100)%1 end
end

function tm(ms)
 local s=flr(ms)
 local m=flr(s/60)
 s=s%60
 return m..":"..(s<10 and "0" or "")..s
end

function _draw()
 cls(1)
 circfill(64,42,40,0)
 circ(64,42,40,6)
 circ(64,42,38,5)
 sspr(0,0,128,128,28,6,72,72)
 circfill(64,42,7,0)
 circ(64,42,7,7)
 local ax=cos(angle)
 local ay=sin(angle)
 line(64+ax*11,42+ay*11,64+ax*35,42+ay*35,7)
 line(64-ay*5,42+ax*5,64+ay*5,42-ax*5,6)
 print(titles[track].." "..track.."/"..#titles,4,84,7)
 local p=duration>0 and min(1,position/duration) or 0
 rectfill(6,96,121,100,5)
 rectfill(6,96,6+115*p,100,12)
 print(tm(position).."/"..tm(duration),4,104,7)
 print((speed/100).."x v"..volume,76,104,6)
 print(paused and "lr:track ud:vol" or "lr:speed ud:vol",4,113,5)
 print("a:pause/resume b:restart",2,121,6)
end'''
    sections = [
        "pico-8 cartridge // http://www.pico-8.com", "version 42", "__lua__", lua,
    ]
    if cover is not None:
        sections.extend(("__gfx__", *quantize_cover(cover)))
    sections.append("")
    cart = "\n".join(sections)
    lua_chars = len(lua.encode("utf-8"))
    if lua_chars >= 65535:
        raise ValueError(f"embedded Lua section is too large: {lua_chars} bytes")
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(cart, encoding="utf-8")
    print(f"generated: {output}")
    for track_title, midi, compressed, encoded, note_count, duration in tracks:
        print(f"track={track_title} midi={len(midi)} bytes, "
              f"compressed={len(compressed)} bytes, embedded={len(encoded)} "
              f"chars, notes={note_count}, duration={duration:.1f}s")


def main() -> None:
    parser = argparse.ArgumentParser(description="Embed MIDI in a PixelToy / PICO-8 compatible cart")
    parser.add_argument("midi", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--title", default=None)
    parser.add_argument("--cover", type=Path, default=None)
    parser.add_argument("--speed", type=int, default=100,
                        help="initial playback speed percent (50..200)")
    parser.add_argument("--track", action="append", default=[],
                        metavar="TITLE=PATH",
                        help="append a MIDI track with an ASCII display title")
    args = parser.parse_args()
    if not 50 <= args.speed <= 200:
        parser.error("--speed must be between 50 and 200")
    extra_tracks = []
    for value in args.track:
        if "=" not in value:
            parser.error("--track must use TITLE=PATH")
        track_title, track_path = value.split("=", 1)
        if not track_title or not track_path:
            parser.error("--track must use non-empty TITLE=PATH")
        extra_tracks.append((track_title, Path(track_path)))
    build_cart(args.midi, args.output, args.title or args.midi.stem, args.cover,
               args.speed, extra_tracks)


if __name__ == "__main__":
    main()
