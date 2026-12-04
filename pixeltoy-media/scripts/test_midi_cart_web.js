'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const zlib = require('node:zlib');

const html = fs.readFileSync(path.join(__dirname, '../web-studio/f/net_cfg.html'), 'utf8');
assert.match(html, /id="select-all-midi"/);
assert.match(html, /id="clear-selected-midi"/);
assert.match(html, /id="remove-selected-midi"/);
const generator = [...html.matchAll(/<script>([\s\S]*?)<\/script>/g)]
  .map(match => match[1])
  .find(script => script.includes('root.PixelToyMidiCart'));
assert.ok(generator, 'the self-contained HTML must include the MIDI generator');
const context = {
  Blob, CompressionStream, Response, TextEncoder, Uint8Array,
  btoa: value => Buffer.from(value, 'binary').toString('base64')
};
context.globalThis = context;
vm.runInNewContext(generator, context);
const { parseMidi, parseMidiPreview, analyzeMidi, estimateMidiCart, buildMidiCart } =
  context.PixelToyMidiCart;

const midi = Uint8Array.from([
  0x4d, 0x54, 0x68, 0x64, 0x00, 0x00, 0x00, 0x06,
  0x00, 0x00, 0x00, 0x01, 0x00, 0x60,
  0x4d, 0x54, 0x72, 0x6b, 0x00, 0x00, 0x00, 0x0c,
  0x00, 0x90, 0x3c, 0x40,
  0x60, 0x80, 0x3c, 0x40,
  0x00, 0xff, 0x2f, 0x00
]);

async function main() {
  const simpleLove = new Uint8Array(fs.readFileSync(
    path.join(__dirname, '..', 'music', 'zjl', 'midi', '简单爱.mid')));
  const simpleLovePreview = parseMidiPreview(simpleLove);
  assert.ok(simpleLovePreview.events.length > 100,
    'built-in Simple Love sample must parse into browser preview notes');
  assert.ok(simpleLovePreview.events.some(note => note.program !== 0),
    'preview notes must retain MIDI program changes for instrument selection');
  assert.ok(simpleLovePreview.events.every(note =>
    Number.isInteger(note.velocity) && Number.isInteger(note.volume) &&
    Number.isInteger(note.expression) && Number.isInteger(note.pan) &&
    Number.isInteger(note.pitchBend)),
  'preview notes must retain velocity and channel controller state');

  const metadata = parseMidi(midi);
  assert.equal(metadata.format, 0);
  assert.equal(metadata.trackCount, 1);
  assert.equal(metadata.noteCount, 1);
  assert.equal(metadata.duration, 0.5);

  const result = await buildMidiCart({
    tracks: [
      { midi, title: 'First MIDI' },
      { midi, title: 'Second MIDI' }
    ], speed: 100, gfxRows: []
  });
  assert.match(result.text, /^pico-8 cartridge/m);
  assert.match(result.text, /--\[\[pixeltoy-midi-v2\n2\n/);
  assert.match(result.text, /titles=\{"First MIDI","Second MIDI"\}/);
  assert.match(result.text, /initial_volume=100 autoplay=true album_loop=true/);
  assert.match(result.text, /elseif album_loop then play_song\(1\)/);
  assert.match(result.text, /cart_midi\("play",false,volume\)/);
  const embedded = result.text.match(
    /--\[\[pixeltoy-midi-v2\n2\n(\d+) (\d+)\n(\d+) (\d+)\n([A-Za-z0-9+/=\n]+)\n\]\]/
  );
  assert.ok(embedded);
  assert.equal(Number(embedded[1]), midi.length);
  assert.equal(Number(embedded[3]), midi.length);
  const payload = embedded[5].replace(/\n/g, '');
  let offset = 0;
  for (const compressedSize of [Number(embedded[2]), Number(embedded[4])]) {
    const encodedSize = Math.ceil(compressedSize / 3) * 4;
    const compressed = Buffer.from(payload.slice(offset, offset + encodedSize), 'base64');
    assert.equal(compressed.length, compressedSize);
    assert.deepEqual(zlib.inflateSync(compressed), Buffer.from(midi));
    offset += encodedSize;
  }
  assert.equal(result.tracks.length, 2);
  assert.equal(result.noteCount, 2);
  assert.ok(result.size < 258048);
  const prepared = await analyzeMidi(midi);
  const estimate = estimateMidiCart({
    tracks: [{ title: 'Prepared MIDI', ...prepared }], speed: 120, volume: 0,
    initialTrack: 1, autoplay: false, albumLoop: false, resetOnTrack: true
  });
  assert.ok(estimate.luaSize > prepared.compressedSize);
  const configured = await buildMidiCart({
    tracks: [{ midi, title: 'Prepared MIDI', prepared: { ...prepared, title: 'Old title' } }], speed: 120, volume: 0,
    initialTrack: 1, autoplay: false, albumLoop: false, resetOnTrack: true
  });
  assert.match(configured.text, /speed=120 volume=0/);
  assert.match(configured.text, /titles=\{"Prepared MIDI"\}/);
  assert.match(configured.text, /autoplay=false album_loop=false reset_on_track=true/);
  const luaText = configured.text.slice(configured.text.indexOf('__lua__\n') + 8, -1);
  assert.equal(Buffer.byteLength(luaText), estimate.luaSize);
  await assert.rejects(
    buildMidiCart({ tracks: Array.from({ length: 65 }, () => ({ midi, title: 'Track' })) }),
    /between 1 and 64 tracks/
  );
  await assert.rejects(
    buildMidiCart({ tracks: [{ midi: new Uint8Array(256 * 1024 + 1), title: 'Too Big' }] }),
    /Track 1 MIDI must be between 1 byte and 256 KiB/
  );
  await assert.rejects(
    buildMidiCart({ tracks: [{ midi, title: '中文标题' }] }),
    /Track 1 title must contain 1-40 ASCII characters/
  );
  await assert.rejects(
    buildMidiCart({ tracks: [{ midi, title: 'Too Loud' }], volume: 160 }),
    /Volume must be between 0 and 150/
  );
  console.log('MIDI Cart browser generator tests passed');
}

main().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
