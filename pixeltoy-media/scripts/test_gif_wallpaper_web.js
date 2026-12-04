'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const html = fs.readFileSync(
  path.join(__dirname, '../web-studio/f/net_cfg.html'), 'utf8');
const generator = [...html.matchAll(/<script>([\s\S]*?)<\/script>/g)]
  .map(match => match[1])
  .find(script => script.includes('root.PixelToyGifWallpaper'));
assert.ok(generator, 'the self-contained HTML must include the GIF wallpaper converter');
assert.match(generator, /disposal.*packed >> 2.*& 7/,
  'GIF disposal must be read from the packed bits 2-4');
const context = { TextEncoder, Uint8Array, Uint8ClampedArray, Map };
context.globalThis = context;
vm.runInNewContext(generator, context);
const { decodeGif, sampleFrames, buildWallpaper, buildWallpaperAdaptive,
  quantizePreview, MAX_SAMPLED_FRAMES, MAX_LUA_BYTES } =
  context.PixelToyGifWallpaper;

function solidFrame(rgb) {
  const rgba = new Uint8ClampedArray(128 * 128 * 4);
  for (let offset = 0; offset < rgba.length; offset += 4) {
    rgba[offset] = rgb[0];
    rgba[offset + 1] = rgb[1];
    rgba[offset + 2] = rgb[2];
    rgba[offset + 3] = 255;
  }
  return rgba;
}

function checkerFrame(rgbA, rgbB, inverse) {
  const rgba = new Uint8ClampedArray(128 * 128 * 4);
  for (let y = 0; y < 128; y++) {
    for (let x = 0; x < 128; x++) {
      const offset = (y * 128 + x) * 4;
      const rgb = ((x + y) % 2 === (inverse ? 1 : 0)) ? rgbA : rgbB;
      rgba[offset] = rgb[0];
      rgba[offset + 1] = rgb[1];
      rgba[offset + 2] = rgb[2];
      rgba[offset + 3] = 255;
    }
  }
  return rgba;
}

function boxDownscaleTo128(rgba, sourceWidth, sourceHeight) {
  const output = new Uint8ClampedArray(128 * 128 * 4);
  const scaleX = sourceWidth / 128;
  const scaleY = sourceHeight / 128;
  for (let y = 0; y < 128; y++) {
    for (let x = 0; x < 128; x++) {
      const startX = Math.floor(x * scaleX);
      const endX = Math.max(startX + 1, Math.ceil((x + 1) * scaleX));
      const startY = Math.floor(y * scaleY);
      const endY = Math.max(startY + 1, Math.ceil((y + 1) * scaleY));
      let r = 0; let g = 0; let b = 0; let count = 0;
      for (let sourceY = startY; sourceY < endY && sourceY < sourceHeight; sourceY++) {
        for (let sourceX = startX; sourceX < endX && sourceX < sourceWidth; sourceX++) {
          const offset = (sourceY * sourceWidth + sourceX) * 4;
          r += rgba[offset];
          g += rgba[offset + 1];
          b += rgba[offset + 2];
          count++;
        }
      }
      if (!count) count = 1;
      const outputOffset = (y * 128 + x) * 4;
      output[outputOffset] = Math.round(r / count);
      output[outputOffset + 1] = Math.round(g / count);
      output[outputOffset + 2] = Math.round(b / count);
      output[outputOffset + 3] = 255;
    }
  }
  return output;
}

function main() {
  // Decode a real repository GIF, then evenly sample down to the allowed cap.
  const source = new Uint8Array(fs.readFileSync(
    path.join(__dirname, '..', 'artifacts', 'hello_world.gif')));
  const decoded = decodeGif(source);
  assert.equal(decoded.width, 256);
  assert.equal(decoded.height, 256);
  assert.ok(decoded.frames.length >= 2, 'sample GIF must be animated');
  assert.ok(decoded.frames[0].rgba.length === decoded.width * decoded.height * 4);
  const sampled = sampleFrames(decoded.frames, MAX_SAMPLED_FRAMES);
  assert.equal(sampled.length, Math.min(MAX_SAMPLED_FRAMES, decoded.frames.length));
  assert.equal(sampled[0], decoded.frames[0]);
  assert.equal(sampled[sampled.length - 1], decoded.frames[decoded.frames.length - 1]);
  const targeted = decodeGif(source, 16);
  assert.equal(targeted.totalFrames, decoded.frames.length);
  assert.equal(targeted.frames.length, Math.min(16, decoded.frames.length));

  // Long GIFs sample across the entire source timeline without buffering all
  // decoded frames at once (skipped when no long GIF is present locally).
  const gifDirectory = path.join(__dirname, '..', 'gifs');
  if (fs.existsSync(gifDirectory)) {
    for (const name of fs.readdirSync(gifDirectory)) {
      if (!/\.gif$/i.test(name)) continue;
      let longTargeted = null;
      try {
        longTargeted = decodeGif(
          new Uint8Array(fs.readFileSync(path.join(gifDirectory, name))), 8);
      } catch (error) {
        continue;
      }
      if (longTargeted.totalFrames > 128) {
        assert.equal(longTargeted.frames.length, 8);
        break;
      }
    }
  }

  // Full real-GIF pipeline with a simple box downscaler (the page uses the
  // browser Canvas for the same scaling step).
  const scaledFrames = sampled.map(frame =>
    boxDownscaleTo128(frame.rgba, decoded.width, decoded.height));
  const realResult = buildWallpaperAdaptive(
    scaledFrames, 128, 128, {
      name: 'hello_world.gif', fps: 10, maxFrames: 16
    });
  assert.ok(realResult.colors <= 64);
  assert.ok(realResult.frameCount >= 8 && realResult.frameCount <= MAX_SAMPLED_FRAMES);
  assert.ok(realResult.luaBytes < MAX_LUA_BYTES,
    `real GIF Lua section must fit: ${realResult.luaBytes}`);
  assert.ok(realResult.size < 258048);

  // Build a tiny 128x128 two-frame wallpaper and enforce the Cart budgets.
  const frames = [solidFrame([255, 0, 0]), solidFrame([0, 0, 255])];
  const result = buildWallpaper(frames, 128, 128, { name: 'test.gif', fps: 10 });
  assert.ok(result.text.startsWith('pico-8 cartridge // http://www.pico-8.com'));
  assert.ok(result.text.includes('-- gif dynamic wallpaper: test.gif'),
    'dynamic wallpaper marker must be present for the selective Lua budget');
  assert.ok(result.text.includes('__lua__'));
  assert.ok(result.text.includes('__gfx__'));
  assert.ok(result.text.includes('has_p64='));
  assert.ok(result.text.includes('first_data={'));
  assert.ok(result.text.includes('deltas={'));
  assert.ok(result.text.includes('p64anim_set(0,0,0,128,128,first_rle)'));
  assert.ok(result.text.includes('p64anim_delta(0,deltas'));
  const firstBody = result.text.match(/first_data=\{\n([\s\S]*?)\n\}/)[1].split('\n');
  assert.ok(firstBody.length >= 1, 'first_data must contain data strings');
  assert.ok(firstBody.slice(0, -1).every(line => line.endsWith(',')),
    'first_data string rows need commas between entries');
  assert.ok(!firstBody[firstBody.length - 1].endsWith(','),
    'first_data final entry must not carry a trailing comma');
  assert.ok(result.colors <= 64);
  assert.equal(result.frameCount, 2);
  assert.equal(result.fps, 10);
  assert.ok(result.luaBytes < 60000);
  assert.ok(result.size < 258048);
  assert.ok(result.frames[0] instanceof Uint8ClampedArray);

  const midiWallpaper = buildWallpaper(frames, 128, 128, {
    name: 'music.gif', fps: 10,
    backgroundMidiHeader: '--[[picopico-midi-v2\n1\n1 1\n\n]]'
  });
  assert.equal(midiWallpaper.backgroundMidi, true);
  assert.ok(midiWallpaper.text.includes('bgm_enabled=true'));
  assert.ok(midiWallpaper.text.includes('cart_midi("play",true,bgm_volume)'));

  // Preview quantization must be usable independently of Cart generation.
  const previewFrames = [solidFrame([220, 120, 40]), solidFrame([10, 90, 200])];
  assert.equal(quantizePreview(previewFrames, 128, 128, 16), previewFrames);
  assert.ok(previewFrames[0] instanceof Uint8ClampedArray);

  // User-tunable quality/rate/frame controls stay within safe limits.
  const configured = buildWallpaper(frames, 128, 128, {
    name: 'configured.gif', fps: 20, colors: 16
  });
  assert.equal(configured.fps, 20);
  assert.ok(configured.colors <= 16);
  const adaptiveConfigured = buildWallpaperAdaptive(frames, 128, 128, {
    name: 'configured.gif', fps: 15, colors: 32, maxFrames: 12
  });
  assert.equal(adaptiveConfigured.fps, 15);
  assert.ok(adaptiveConfigured.colors <= 32);
  assert.ok(adaptiveConfigured.frameCount <= 12);

  assert.throws(() => decodeGif(Uint8Array.of(1, 2, 3)), /not a GIF file/);
  assert.throws(
    () => buildWallpaper([solidFrame([0, 0, 0])], 128, 128, { name: 'x' }),
    /2-64 sampled frames/);
  assert.throws(
    () => buildWallpaper(frames, 96, 96, { name: 'x' }),
    /must be 128x128/);
  let overError = null;
  try {
    buildWallpaper([
      checkerFrame([255, 0, 0], [0, 0, 255], false),
      checkerFrame([255, 0, 0], [0, 0, 255], true)
    ], 128, 128, { name: 'noisy.gif', colors: 16 });
  } catch (caught) {
    overError = caught;
  }
  assert.ok(overError, 'over-budget build must throw');
  assert.ok(typeof overError.luaBytes === 'number');
  assert.ok(overError.luaBytes > MAX_LUA_BYTES);
  let adaptiveOver = null;
  try {
    buildWallpaperAdaptive([
      checkerFrame([255, 0, 0], [0, 0, 255], false),
      checkerFrame([255, 0, 0], [0, 0, 255], true)
    ], 128, 128, { name: 'noisy.gif', colors: 64, maxFrames: 16 });
  } catch (caught) {
    adaptiveOver = caught;
  }
  assert.ok(adaptiveOver && Array.isArray(adaptiveOver.attempts));
  assert.ok(adaptiveOver.attempts.length >= 3);
  assert.ok(adaptiveOver.attempts.every(attempt =>
    typeof attempt.luaBytes === 'number' && attempt.luaBytes > 0));

  console.log('GIF wallpaper browser converter tests passed');
}

main();
