-- PixelToy / PICO-8-style minimal program.
-- Copy everything below into the __lua__ section of a .p8 cart.
-- Draw space is 128x128. Logic in _update, rendering in _draw.

px, py = 60, 60   -- player position (start near centre)
vx, vy = 0, 0     -- (unused here; keep for your own movement)

function _init()
  -- runs once at load; set up your starting state here
  score = 0
end

function _update()
  -- runs ~30 times per second: read input and update state
  if btn(0) then px -= 1 end        -- left
  if btn(1) then px += 1 end        -- right
  if btn(2) then py -= 1 end        -- up
  if btn(3) then py += 1 end        -- down
  px = max(4, min(124, px))         -- keep on screen
  py = max(4, min(124, py))

  if btnp(5) then                   -- X button to reset
    px, py = 60, 60
  end
end

function _draw()
  -- runs after _update: draw the frame
  cls(5)                            -- background
  rect(0,0,127,127,7)              -- border
  circfill(px, py, 5, 8)           -- the player dot
  print("score "..score, 2, 2, 7)
end
