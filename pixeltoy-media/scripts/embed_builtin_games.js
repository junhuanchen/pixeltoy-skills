'use strict';
/*
 * Embed the six built-in PICO-8 carts into web-studio/f/net_cfg.html.
 *
 * Each cart is deflate-compressed and base64-encoded so it can be decoded in
 * the browser with DecompressionStream('deflate-raw') before being pushed to
 * the device through the existing /api/push upload path.
 *
 * Run from the repository root:  node tools/embed_builtin_games.js
 */

const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');

const CART_LIST = [
  { id: 'triple_town', title: '三重镇', file: 'pico-8/triple_town_safe.p8' },
  { id: 'reversi', title: '翻转棋', file: 'pico-8/reversi_safe.p8' },
  { id: 'ten_drops', title: '十滴水', file: 'pico-8/ten_drops_safe.p8' },
  { id: 'gold_miner', title: '双人黄金矿工', file: 'pico-8/gold_miner_safe.p8' },
  { id: 'beach_wave', title: '海浪', file: 'pico-8/palette-wallpapers/ultimate_beach_64_dynamic.p8' },
  { id: 'tidal_day', title: '海滩', file: 'pico-8/tidal_day.p8' }
];

const HTML_PATH = path.join(__dirname, '..', 'web-studio', 'f', 'net_cfg.html');
const MARKER_START = '// __BUILTIN_GAMES_START__';
const MARKER_END = '// __BUILTIN_GAMES_END__';

function embedPayload(sourcePath) {
  const raw = fs.readFileSync(sourcePath);
  const compressed = zlib.deflateRawSync(raw);
  return compressed.toString('base64');
}

function buildGameSource() {
  const games = CART_LIST.map(game => ({
    id: game.id,
    title: game.title,
    fileName: path.basename(game.file),
    payload: embedPayload(path.join(__dirname, '..', game.file))
  }));
  return `const BUILTIN_GAMES = ${JSON.stringify(games)};`;
}

function main() {
  const html = fs.readFileSync(HTML_PATH, 'utf8');
  const startIndex = html.indexOf(MARKER_START);
  const endIndex = html.indexOf(MARKER_END);
  if (startIndex < 0 || endIndex < 0 || endIndex < startIndex) {
    console.error(`markers not found correctly in ${HTML_PATH}`);
    process.exit(1);
  }
  const source = buildGameSource();
  const block =
    `${MARKER_START}\n${source}\n${MARKER_END}`;
  const next = html.slice(0, startIndex) + block + html.slice(endIndex + MARKER_END.length);
  fs.writeFileSync(HTML_PATH, next);
  let size = 0;
  for (const game of CART_LIST) size += fs.statSync(path.join(__dirname, '..', game.file)).size;
  console.log(`embedded ${CART_LIST.length} carts (${size} bytes raw) into net_cfg.html`);
}

main();
