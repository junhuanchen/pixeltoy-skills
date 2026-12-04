# API surface

PixelToy is **compatible with PICO-8 games** and executes their Lua cartridges. This page
documents the core API that game code can rely on — the same shape as PICO-8, so tutorials
and existing cartridges mostly carry over. This doc describes the programming surface,
not the implementation. Where PixelToy adds capability beyond PICO-8 it is called out
under *Device extensions*.

## Entry points

```lua
function _init()   end    -- run once at load
function _update() end    -- run once per frame (logic)
function _draw()   end    -- run once per frame after _update (render)
function _music()  end    -- optional, per music step
```

## Coordinate system

Draw space is **128×128**, origin top-left. The physical panel is 240×296, but a cartridge
is authored for 128×128 and the device scales/pads it — author to 128×128 for compatibility.

## Input

```lua
btn(i, [player])   -- true while held. 0..3 = left,right,up,down; 4 = ❌/O; 5 = ❎/X
btnp(i, [player])  -- true only on the frame the button is first pressed
```

PixelToy supports two devices playing the same game locally; `player` selects which pad.
See [authoring.md](authoring.md) for two-player cartridges.

## Drawing

```lua
cls([c])                 -- clear screen to colour c
pset(x,y,[c]); pget(x,y) -- single pixel
line(x1,y1,x2,y2,[c])
rect(x1,y1,x2,y2,[c]); rectfill(...)
circ(x,y,r,[c]);   circfill(...)
spr(n,x,y,[w,h],[flip])  -- draw sprite n from the sprite sheet
sspr(sx,sy,sw,sh,x,y,[w,h],[flip])
print(text,x,y,[c],[width])
map([camx,camy],[cellx,celly],[w,h],[player])
tline(...)               -- textured line (ground/parallax)
```

## Colours & palette

Stock palette is 16 indexed colours (0–15). `pal(a,b)` remaps colour `a` to `b` for
`spr`/`print`/`map`; `pal()` resets. `palt([t])` sets transparency (colour 0 by default).

## Sprites & map

The editor/sheet layout matches PICO-8: `__gfx__` sprites (8×8, indexed), `__map__` tile map.
Load with `load(x,y,data…)`, save with `mget`/`mset`.

## Audio

```lua
sfx(n,[channel],[duration],[system])  -- play sound effect n
music([track],[fade])                 -- play music track
sstop([channel])
volume(...)                           -- gain control
```

Music/SFX live in the `__sfx__` / `__music__` sections of a `.p8`.

## Device extensions

PixelToy extends the API beyond what PICO-8 games use (extended colour use, richer
animation and music). **These extras are device-specific and do not carry over to other
places PICO-8 games run.** For portable and AI-generated games, target the
core API above; treat extensions as optional polish guarded by a feature check.

See [compatibility.md](compatibility.md).
