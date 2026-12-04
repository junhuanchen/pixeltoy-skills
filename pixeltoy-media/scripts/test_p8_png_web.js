'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const html = fs.readFileSync(
  path.join(__dirname, '../web-studio/f/net_cfg.html'), 'utf8');
const generator = [...html.matchAll(/<script>([\s\S]*?)<\/script>/g)]
  .map(match => match[1])
  .find(script => script.includes('root.PixelToyP8Png'));
assert.ok(generator, 'the self-contained HTML must include the P8.PNG converter');
const context = {
  Blob, DecompressionStream, Response, TextEncoder, Uint8Array, URL
};
context.globalThis = context;
vm.runInNewContext(generator, context);

async function main() {
  const sourcePath = path.join(
    __dirname, '../pico-8/Celeste/celeste.p8.png');
  const source = new Uint8Array(fs.readFileSync(sourcePath));
  const result = await context.PixelToyP8Png.convert(
    source, 'celeste.p8.png');

  assert.equal(result.name, 'celeste.p8');
  assert.equal(result.bytes.length, 66244);
  assert.equal(
    crypto.createHash('sha256').update(result.bytes).digest('hex'),
    '0dd4b3e0a58d9375b2e8497cea33805b327e1910cd95fcfac2ef0002db57a9bb');
  const text = Buffer.from(result.bytes).toString('latin1');
  for (const section of ['__lua__', '__gfx__', '__gff__', '__map__', '__sfx__', '__music__'])
    assert.ok(text.includes(`${section}\n`), `converted Cart must include ${section}`);
  assert.ok(text.includes('function _init()'));

  const legacyCode = new TextEncoder().encode('a=1\n');
  const legacyLiterals = '_\n 0123456789abcdefghijklmnopqrstuvwxyz!#%(){}[]<>+=/*:;.,~';
  const legacyPayload = Uint8Array.from([
    0x3a, 0x63, 0x3a, 0,
    0, legacyCode.length,
    0, 0,
    ...legacyCode.map(value => legacyLiterals.indexOf(String.fromCharCode(value)))
  ]);
  assert.deepEqual(
    Array.from(context.PixelToyP8Png.decompressLegacy(legacyPayload)),
    Array.from(legacyCode));

  assert.equal(
    context.PixelToyP8Png.normalizeRemoteUrl(
      'https://www.lexaloffle.com/bbs/cposts/pe/petal_quest-12.p8.png'),
    'https://www.lexaloffle.com/bbs/cposts/pe/petal_quest-12.p8.png');
  for (const url of [
    'http://www.lexaloffle.com/bbs/cposts/pe/cart.p8.png',
    'https://example.com/cart.p8.png',
    'https://www.lexaloffle.com/private/cart.p8.png',
    'https://user@example.com/bbs/cposts/pe/cart.p8.png'
  ]) assert.throws(() => context.PixelToyP8Png.normalizeRemoteUrl(url));

  const wrongSize = source.slice();
  wrongSize[19] = 159;
  await assert.rejects(
    context.PixelToyP8Png.convert(wrongSize, 'wrong.p8.png'),
    /must be 160x205 pixels/);

  await assert.rejects(
    context.PixelToyP8Png.convert(Uint8Array.of(1, 2, 3), 'bad.p8.png'),
    /not a PNG file/);

  console.log('P8.PNG browser converter tests passed');
}

main().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
