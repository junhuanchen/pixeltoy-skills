'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const zlib = require('node:zlib');

const html = fs.readFileSync(
  path.join(__dirname, '../web-studio/f/net_cfg.html'), 'utf8');
  const blocks = [...html.matchAll(/<script>([\s\S]*?)<\/script>/g)]
    .map(match => match[1]);
  assert.equal(blocks.length, 4);
  // Two-page structure: the provisioning form lives inside the home view and
  // there is no separate setup view.
  assert.equal([...html.matchAll(/<section id="([^"]+-view)"/g)].length, 2,
    'page must expose exactly two views');
  assert.ok(!html.includes('id="setup-view"'),
    'standalone setup view must be merged into the home view');
  const firstUsePosition = html.indexOf('id="home-setup"');
  const pico8GuidePosition = html.indexOf('id="home-guide"');
  const faqPosition = html.indexOf('id="home-faq"');
  assert.ok(firstUsePosition >= 0 && firstUsePosition < pico8GuidePosition,
    'PICO-8 guide must sit after first-use instructions');
  assert.equal(faqPosition, -1,
    'the FAQ section moved to manual.html and must not return here');
  assert.match(html, /manual-link/,
    'the guide must link to the product manual that carries the FAQ');
  const toolMenu = html.match(/<div id="tool-menu" class="tool-menu">([\s\S]*?)<\/div>/);
  assert.ok(toolMenu, 'device content must expose a category menu');
  assert.equal([...toolMenu[1].matchAll(/data-board=/g)].length, 2,
    'device content must have exactly two top-level categories');
  const createToolOrder = ['cart-tool', 'midi-tool', 'wallpaper-tool']
    .map(id => html.indexOf(`id="${id}"`));
  assert.ok(createToolOrder.every((position, index) =>
    position >= 0 && (index === 0 || position > createToolOrder[index - 1])),
  'Create Carts must list games, music, and wallpapers in that order');
  assert.match(html, /midiHeading: '音乐卡带生成'/,
    'the MIDI creator should be presented as Music Cart');
  assert.match(html, /wallpaperCartCreate: '壁纸卡带生成'/,
    'the wallpaper creator category should be presented as wallpaper generation');
  assert.match(html, /midiHeading: 'Music Cart'/,
    'the English MIDI creator heading should be Music Cart');
  assert.match(html, /function loadMidiFiles\(files\)/,
    'uploaded and built-in MIDI must share the regular import flow');
  assert.match(html, /loadMidiFiles\(\[file\]\)/,
    'the built-in MIDI sample must appear as a regular imported track');
  assert.match(html, /<details id="cart-tool" class="tool-section" data-category="create" hidden>/,
    'game Cart creation must be directly grouped under Create Carts');
  assert.match(html, /<details id="wallpaper-tool" class="tool-section" data-category="create" hidden>/,
    'wallpaper Cart creation must have a separate section under Create Carts');
  assert.match(html, /<section id="library-tool" class="tool-section" data-category="manage" hidden>/);
  assert.match(html, /gameLibrary: '预置卡带库'/,
    'the library heading should identify preloaded Carts');
  assert.match(html, /gameLibraryIntro: '选择卡带即可推送到设备运行。欢迎向我提交有趣的卡带。'/,
    'the preloaded Cart library should invite submissions');
  assert.match(html, /<section id="storage-tool" class="tool-section" data-category="manage" hidden>/,
    'the Cart library and device storage must be directly visible under Manage Carts');
  assert.match(html, /<section id="ota-tool" class="tool-section" data-category="manage" hidden>/,
    'firmware OTA must be directly visible under Manage Carts');
  assert.match(html, /id="ota-url"[\s\S]*?id="ota-start"/,
    'the OTA tool must expose a firmware URL field and an update action');
  assert.match(html, /otaHeading: '固件升级（OTA）'/,
    'the OTA tool must have a Chinese heading');
  assert.match(html, /searchParams\.get\('ota'\)/,
    'the studio must accept an OTA firmware URL from the page query string');
  assert.match(html, /currentBaseUrl\}\/api\/ota/,
    'the studio must submit firmware URLs to the device OTA endpoint');
  assert.ok(!html.includes('class="tool-board"') && !html.includes('data-tool='),
    'category selection must not lead to an extra tool-selection level');
  assert.ok(!html.includes('.sf2'),
    'the web UI must not advertise or accept retired SF2 uploads');
  assert.match(html, /id="load-builtin-reversi"/,
    'game creation must offer the built-in Reversi source');
  assert.match(html, /id="scan-other-devices"[\s\S]*?data-i18n="scanOtherDevices"/,
    'the device view must offer an explicit scan for additional devices');
  assert.match(html, /id="home-found-manage-hint"[\s\S]*?data-i18n="homeOpenManageHint"/,
    'the home device card must explicitly link to device management');
  assert.match(html, /setInterval\(refreshKnownDevicePresence, 5000\)/,
    'saved device presence must be refreshed every five seconds');
  assert.match(html, /id="controller-device-mode"[\s\S]*?value="0"[\s\S]*?value="2"[\s\S]*?value="3"[\s\S]*?value="1"/,
    'the web controller must list online, P1, P2, then offline modes');
  assert.match(html, /deviceModeDisconnectHint: '切换模式会重启设备。网页将失去连接，且不能再控制硬件；需要三击设备 BOOT 键进入配网/,
    'the mode control must warn that web hardware control will be lost');
  assert.match(html, /function encodePacket\(ssidText, passwordText\)[\s\S]*?0x58, 1,[\s\S]*?packet\.set\(password, passwordOffset \+ 1\)/,
    'browser audio provisioning must use the firmware-compatible v1 packet');
  assert.ok(!html.includes('obfuscatePassword') && !html.includes('nextProvisionSalt'),
    'browser audio provisioning must not send the unsupported obfuscated v2 packet');
  assert.match(html, /PROVISION_CREDENTIALS_KEY = 'pixeltoy-provision-credentials'/,
    'audio provisioning credentials must persist across page refreshes');
  assert.match(html, /const played = await playProvision\(packet\);[\s\S]*?sendButton\.disabled = false;[\s\S]*?await waitForDevice\(20\)/,
    'the replay button must be restored before device discovery finishes');
  assert.match(html, /const MAX_KNOWN_DEVICES = 2/,
    'the known-device cap is two');
  assert.match(html, /async function scanSubnetDevices[\s\S]*?maxDevices = MAX_KNOWN_DEVICES/,
    'additional-device discovery must collect up to the known-device cap');
  assert.match(html, /item\.id === 'reversi'[\s\S]*?textarea\.value = source/,
    'the Reversi button must load the full source into the editor');
  for (const [name, sourcePath] of [
    ['BUILTIN_SIMPLE_LOVE_MIDI_BASE64', '../music/zjl/midi/简单爱.mid'],
    ['BUILTIN_RELENTLESS_GIF_BASE64', '../gifs/relentless.gif']
  ]) {
    const match = html.match(new RegExp('const ' + name + '\\s*=\\s*`([\\s\\S]*?)`\\.replace'));
    assert.ok(match, `${name} must be embedded in the static HTML`);
    assert.deepEqual(Buffer.from(match[1].replace(/\s/g, ''), 'base64'),
      fs.readFileSync(path.join(__dirname, sourcePath)),
      `${name} must match its source asset`);
  }
  assert.match(html, /source\.setPeriodicWave\(midiPreviewPeriodicWave\(context, note\.program\)\)/,
    'browser MIDI preview must select a waveform from each note’s instrument');
  assert.match(html, /Math\.pow\(\(note\.velocity \|\| 90\) \/ 127, 2\)/,
    'browser MIDI preview must apply the device-style velocity curve');
  assert.match(html, /createDynamicsCompressor\(\)/,
    'browser MIDI preview must limit dense passages');
  assert.match(html, /previewGainNode\.gain\.value = percent \/ 100/,
    'MIDI preview volume slider must control the active output gain');
  assert.match(html, /gifWallpaperMidiHeader\(fileOverride = null\)/,
    'wallpaper conversion must accept an explicit MIDI background');
  assert.match(html, /decodeEmbeddedBase64\(BUILTIN_SIMPLE_LOVE_MIDI_BASE64\)[\s\S]*?SIMPLE LOVE\.mid/,
    'the built-in wallpaper preview must pair its GIF with Simple Love MIDI');
  assert.match(html, /convertGifWallpaperFile\(file, midiFile\)/,
    'the built-in MIDI file must reach wallpaper Cart generation');
  assert.ok(!html.includes('id="error-toast"'),
    'status messages must not use the detached bottom-right toast');
  assert.match(html, /\.tool-status \{ position: sticky;/,
    'the shared status area must remain visible while the content page scrolls');
  assert.ok(html.indexOf('id="tool-status"') > html.indexOf('id="tool-menu"') &&
      html.indexOf('id="tool-status"') < html.indexOf('id="cart-tool"'),
    'the shared status area must sit below category tabs and above the tools');
  const topBarStart = html.indexOf('<div class="top-bar">');
  const pageNavStart = html.indexOf('<nav class="page-nav"');
  const controllerLauncherStart = html.indexOf('id="controller-launcher"');
  assert.ok(controllerLauncherStart > topBarStart && controllerLauncherStart < pageNavStart,
    'controller launcher must be located in the top language bar');
  assert.ok(!html.includes('id="diagnostics"') && !html.includes('discovery-log'),
    'on-page discovery diagnostics were removed');
  assert.match(html, /data-player="0" data-bit="4">Z\(A\)<\/button>/,
    'Player 1 A button must show its Z key mapping');
  assert.match(html, /data-player="0" data-bit="5">X\(B\)<\/button>/,
    'Player 1 B button must show its X key mapping');
  for (const [bit, key, direction] of [
    [2, 'W', 'Up'], [0, 'A', 'Left'], [3, 'S', 'Down'], [1, 'D', 'Right']
  ]) {
    assert.match(html, new RegExp(
      `data-player="1" data-bit="${bit}" aria-label="Player 2 ${direction} \\(${key}\\)">${key}<\\/button>`),
    `Player 2 ${direction.toLowerCase()} must show keyboard key ${key}`);
  }
  assert.match(html, /data-player="1" data-bit="4">F\(A\)<\/button>/,
    'Player 2 A button must show its F key mapping');
  assert.match(html, /data-player="1" data-bit="5">G\(B\)<\/button>/,
    'Player 2 B button must show its G key mapping');
  assert.match(html, /controllerHint: 'P1：方向键、Z\(A\)、X\(B\)；P2：W\/A\/S\/D 移动，F\(A\)、G\(B\) 操作。'/,
    'controller hint must summarize the visible keyboard mappings');
  const homeStart = html.indexOf('id="start-view"');
  const deviceStart = html.indexOf('id="device-view"');
  const ssidInHome = html.indexOf('id="ssid"', homeStart) < deviceStart;
  assert.ok(ssidInHome, 'Wi‑Fi setup inputs must be inside the home view');
  assert.ok(html.includes('lexaloffle.com') && html.includes('pico-8_manual.html'),
    'home guide must link to official PICO‑8 resources');
  const manualHtml = fs.readFileSync(
    path.join(__dirname, '../web-studio/f/manual.html'), 'utf8');
  assert.ok(manualHtml.includes('P2 CLIENT / CONNECTING') &&
      manualHtml.includes('WAIT P1') && manualHtml.includes('WIFI / CONNECTED'),
    'the manual must explain provisioning and local-link screen states');

// The last block contains all page logic (discovery, scan, cart paste,
// controllers). Stub the DOM elements it touches at load time.
const elements = new Map();
function makeElement(id) {
  if (!elements.has(id)) {
    elements.set(id, {
      id,
      disabled: false,
      hidden: false,
      value: '',
      textContent: '',
      placeholder: '',
      innerHTML: '',
      files: [],
      children: [],
      onclick: null,
      type: '',
      className: '',
      dataset: {},
      style: {},
      classList: { add() {}, remove() {} },
      attributes: {},
      setAttribute(name, value) { this.attributes[name] = String(value); },
      getAttribute(name) { return this.attributes[name] ?? null; },
      removeAttribute() {},
      addEventListener() {},
      append() {},
      appendChild() {},
      replaceChildren() {},
      querySelectorAll() { return []; },
      scrollTo() {}
    });
  }
  return elements.get(id);
}

function resetElements() {
  for (const element of elements.values()) {
    element.disabled = false;
    element.hidden = false;
    element.value = '';
    element.textContent = '';
    element.onclick = null;
  }
}

const ids = [
  'lang-zh', 'lang-en', 'send', 'stop', 'status', 'tool-status',
  'tool-status-message', 'tool-status-close', 'ssid',
  'password', 'device-address', 'connect-host', 'scan-lan', 'scan-stop',
  'scan-status', 'scan-progress', 'device-discovery-panel',
  'toggle-device-discovery', 'device-card', 'device-tools', 'device-name',
  'device-id', 'device-ip', 'device-model', 'device-version', 'device-time',
  'device-switcher', 'active-device-label', 'device-list',
  'scan-other-devices', 'stop-device-scan',
  'controller-launcher', 'controller-close', 'controller-boot',
  'controller-warning', 'controller-device-mode', 'controller-mode-apply',
  'cart-file', 'push-cart', 'cart-url', 'run-cart-url', 'remote-cart-fallback',
  'remote-cart-download', 'cart-paste', 'cart-paste-size', 'run-cart-paste',
  'cart-draft-recovery', 'restore-cart-draft', 'delete-cart-draft',
  'load-builtin-reversi',
  'ai-template', 'ai-preset-source', 'ai-copy-prompt', 'ai-check-result',
  'storage-file', 'upload-storage', 'format-storage', 'storage-list',
  'storage-summary',
  'refresh-storage', 'midi-file', 'midi-cover', 'midi-cover-preview',
  'midi-track-list', 'midi-manage', 'midi-capacity', 'midi-capacity-summary',
  'midi-preview-progress', 'midi-preview-seek', 'midi-preview-time',
  'midi-selection-summary', 'midi-remove-preview', 'select-all-midi',
  'clear-selected-midi', 'remove-selected-midi', 'midi-speed',
  'midi-speed-value', 'midi-volume', 'midi-volume-value', 'midi-play-mode',
  'midi-start-mode', 'midi-initial-track', 'midi-reset-on-track', 'midi-stats',
  'download-midi-cart', 'push-midi-cart', 'load-builtin-midi',
  'preview-builtin-wallpaper', 'start-view', 'setup-view',
  'device-view', 'tool-menu',
  'midi-tool', 'cart-tool', 'library-tool', 'storage-tool', 'ota-tool',
  'ota-url', 'ota-start',
  'provision-result', 'provision-result-text', 'go-to-device',
  'retry-setup', 'setup-fallback', 'home-found-device', 'home-found-detail',
  'home-found-manage-hint',
  'home-setup', 'game-grid', 'scan-lan', 'scan-stop',
  'connection-dot', 'connection-text',
  'image-cart-file', 'image-cart-preview', 'download-image-cart', 'push-image-cart',
  'gif-wallpaper-file', 'gif-wallpaper-midi', 'gif-wallpaper-meta', 'gif-wallpaper-preview',
  'gif-wallpaper-colors', 'gif-wallpaper-fps', 'gif-wallpaper-frames',
  'download-gif-wallpaper', 'push-gif-wallpaper',
  'device-address', 'scan-progress'
];
for (const id of ids) makeElement(id);
makeElement('page-nav');
makeElement('tool-menu');
const categoryButtons = ['create', 'manage'].map(category => {
  const button = makeElement(`category-${category}`);
  button.dataset.board = category;
  return button;
});
const toolSections = [
  ['cart-tool', 'create'], ['midi-tool', 'create'], ['wallpaper-tool', 'create'],
  ['library-tool', 'manage'], ['storage-tool', 'manage'], ['ota-tool', 'manage']
].map(([id, category]) => {
  const section = makeElement(id);
  section.dataset.category = category;
  return section;
});
const navButtons = [
  'nav-start', 'nav-setup', 'nav-device', 'open-setup', 'open-device'
];
for (const id of navButtons) makeElement(id);

const context = {
  console,
  TextEncoder,
  TextDecoder,
  URL,
  Blob,
  Response,
  DecompressionStream,
  atob,
  File: typeof File !== 'undefined' ? File : class File {},
  Uint8Array,
  Promise,
  Date,
  Math,
  setTimeout,
  clearTimeout,
  setInterval,
  clearInterval,
  JSON,
  Number,
  String,
  Array,
  Object,
  RegExp,
  performance: { now: () => 0 },
  localStorage: {
    _data: new Map(),
    getItem(key) { return this._data.has(key) ? this._data.get(key) : null; },
    setItem(key, value) { this._data.set(key, String(value)); },
    removeItem(key) { this._data.delete(key); }
  },
  navigator: { language: 'zh-CN' },
  AbortController,
  fetch: async () => {
    throw new Error('fetch disabled in diagnostics test');
  },
  document: {
    documentElement: { lang: 'zh-CN' },
    title: '',
    getElementById: makeElement,
    createElement: tag => makeElement(`created-${tag}`),
    querySelectorAll(selector) {
      if (selector === '.tool-section') return toolSections;
      if (selector === '#tool-menu [data-board]') return categoryButtons;
      return [];
    },
    querySelector(selector) {
      const idMatch = selector.match(/^#([\w-]+)/);
      if (idMatch) return makeElement(idMatch[1]);
      if (selector.startsWith('.')) return makeElement(selector.slice(1));
      if (selector === 'button') return makeElement('qs-button');
      return null;
    },
    addEventListener() {},
    visibilityState: 'visible'
  },
  window: { addEventListener() {}, scrollTo() {} },
  location: { href: 'http://localhost/' }
};
context.globalThis = context;
vm.createContext(context);
// Run the full page logic. On boot the page shows the start view and the
// device finder probes candidates; with the offline fetch stub below every
// probe fails fast, so no real network requests are issued.
// Block order matters: page logic references PixelToyP8Png (block 0),
// PixelToyMidiCart (block 1), and PixelToyGifWallpaper (block 2).
vm.runInContext(blocks[0], context);
vm.runInContext(blocks[1], context);
vm.runInContext(blocks[2], context);
vm.runInContext(blocks[3], context);

// Expose pure helpers for direct assertions.
const helpers = vm.runInContext(`
  ({
    text, isFullCartText, wrappedCartForLua, subnetPrefix, isValidScanPrefix,
    normalizeScanPrefix, trimMidiPreviewLeadIn, formatMidiPreviewTime,
    cartPasteTooLargeText: text('cartPasteTooLarge', {size: '30', limit: '252'}),
    messages
  })
`, context);

async function main() {
  const packetHex = Array.from(vm.runInContext(
    "encodePacket('TestWiFi', '12345678')", context), byte => byte.toString(16).padStart(2, '0')).join('');
  assert.equal(packetHex, '5058010012085465737457694669083132333435363738a6c8',
    'browser audio packet must match the firmware v1 reference vector');
  vm.runInContext("document.getElementById('ssid').value = 'Home WiFi'; document.getElementById('password').value = 'secret123'; saveProvisionCredentials(); document.getElementById('ssid').value = ''; document.getElementById('password').value = ''; loadProvisionCredentials();", context);
  assert.equal(makeElement('ssid').value, 'Home WiFi',
    'SSID must be restored from local storage');
  assert.equal(makeElement('password').value, 'secret123',
    'Wi-Fi password must be restored from local storage');
  const portalSource = fs.readFileSync(path.join(__dirname, '../esp/wifi_provision.c'), 'utf8');
  const deviceHttpSource = fs.readFileSync(path.join(__dirname, '../esp/device_http.c'), 'utf8');
  const deviceModeSource = fs.readFileSync(path.join(__dirname, '../esp/device_mode.c'), 'utf8');
  assert.match(portalSource, /id=lang-zh[\s\S]*?id=lang-en/,
    'the firmware setup portal must provide Chinese and English language controls');
  assert.match(portalSource, /title:'PixelToy Setup'[\s\S]*?scan:'Scan Wi-Fi'[\s\S]*?connect:'Connect'/,
    'the firmware setup portal must contain English translations for core actions');
  assert.match(deviceHttpSource, /packet\[0\] == 0xfe[\s\S]*?wifi_credentials_set_device_mode\(packet\[1\]\)/,
    'the firmware control endpoint must persist web-requested device modes');
  assert.match(deviceModeSource, /current_mode == 2 \? 3 : current_mode == 3 \? 1 : 2/,
    'physical double-click mode order must be P1, P2, then offline');

  const reversi = vm.runInContext(
    "BUILTIN_GAMES.find(game => game.id === 'reversi')", context);
  assert.ok(reversi, 'the embedded game set must include Reversi');
  assert.deepEqual(zlib.inflateRawSync(Buffer.from(reversi.payload, 'base64')),
    fs.readFileSync(path.join(__dirname, '../pico-8/reversi_safe.p8')),
    'the preview button must use the complete built-in Reversi Cart');
  const loadReversiButton = makeElement('load-builtin-reversi');
  await loadReversiButton.onclick({ currentTarget: loadReversiButton });
  assert.match(makeElement('cart-paste').value, /^pico-8 cartridge/m,
    'loading Reversi must populate the Cart editor with full source');
  assert.equal(makeElement('run-cart-paste').disabled, false,
    'loading Reversi must enable the existing parse-and-run action');
  vm.runInContext('saveGameCartDraftNow()', context);
  const savedDraft = 'function _init() end\nfunction _draw() end';
  context.localStorage.setItem('pixeltoy-game-cart-draft', savedDraft);
  vm.runInContext('initGameCartDraftRecovery()', context);
  assert.equal(makeElement('cart-draft-recovery').hidden, false,
    'a stored game draft must show the recovery controls');
  makeElement('restore-cart-draft').onclick();
  assert.equal(makeElement('cart-paste').value, savedDraft,
    'restoring a draft must refill the game source editor');
  assert.equal(makeElement('run-cart-paste').disabled, false,
    'restoring a draft must enable the existing parse-and-run action');
  vm.runInContext('saveGameCartDraftNow()', context);
  assert.equal(context.localStorage.getItem('pixeltoy-game-cart-draft'), savedDraft,
    'editing or restoring a draft must persist the current source locally');
  vm.runInContext('initGameCartDraftRecovery()', context);
  makeElement('delete-cart-draft').onclick();
  assert.equal(context.localStorage.getItem('pixeltoy-game-cart-draft'), null,
    'the recovery controls must let users delete the saved draft');
  assert.equal(makeElement('cart-draft-recovery').hidden, true,
    'deleting a draft must hide the recovery controls');
  // i18n parity between languages.
  const zh = Object.keys(helpers.messages.zh);
  const en = Object.keys(helpers.messages.en);
  const missing = zh.filter(key => !en.includes(key));
  assert.deepEqual(missing, [], `missing English keys: ${missing.join(', ')}`);
  // Every data-i18n reference in the HTML must exist in both dictionaries.
  const usedKeys = new Set();
  for (const match of html.matchAll(/data-i18n(?:-placeholder)?="([^"]+)"/g)) {
    usedKeys.add(match[1]);
  }
  const absent = [...usedKeys].filter(key => !zh.includes(key) || !en.includes(key));
  assert.deepEqual(absent, [],
    `i18n keys referenced by HTML but missing in dictionaries: ${absent.join(', ')}`);
  const apiDocsUrl = 'https://www.lexaloffle.com/dl/docs/pico-8_manual.html';
  assert.ok((await vm.runInContext('aiPromptForTemplate()', context)).includes(apiDocsUrl),
    'Chinese AI prompt must include the official PICO-8 manual');
  vm.runInContext("language = 'en';", context);
  assert.ok((await vm.runInContext('aiPromptForTemplate()', context)).includes(apiDocsUrl),
    'English AI prompt must include the official PICO-8 manual');
  const promptCases = [
    ['reversi', 'local two-player and single-player vs CPU'],
    ['gold_miner', 'both players control separate swinging claws at the same time'],
    ['ten_drops', 'random mode']
  ];
  for (const [template, expected] of promptCases) {
    makeElement('ai-template').value = template;
    assert.ok((await vm.runInContext('aiPromptForTemplate()', context)).includes(expected),
      `${template} prompt must describe a mechanic present in its built-in Cart`);
  }
  makeElement('ai-template').value = 'gold_miner';
  makeElement('ai-preset-source').value = 'reversi';
  const recreationPrompt = await vm.runInContext('aiPromptForTemplate()', context);
  const reversiSource = fs.readFileSync(
    path.join(__dirname, '../pico-8/reversi_safe.p8'), 'utf8');
  assert.ok(recreationPrompt.includes(reversiSource),
    'selected preset prompt must include the complete decoded source');
  assert.match(recreationPrompt, /Recreate the “Reversi” Cart/,
    'selected preset prompt must explicitly request recreating that Cart');
  assert.ok(!recreationPrompt.includes('Co-op Gold Miner for two players'),
    'selected preset source must take precedence over an unrelated template');
  makeElement('ai-preset-source').value = '';
  makeElement('ai-template').value = 'reversi';
  vm.runInContext("language = 'zh'; renderAiCheck('function _init() end\\nfunction _draw() end', true);", context);
  assert.equal(makeElement('ai-check-result').textContent,
    helpers.messages.zh.aiCheckPassed,
    'successful pasted Lua validation must show a visible success message');
  assert.equal(makeElement('ai-check-result').dataset.state, 'success',
    'successful pasted Lua validation must be marked as success');
  categoryButtons[0].onclick();
  assert.equal(vm.runInContext("document.getElementById('tool-menu').hidden", context), false,
    'category filters must stay visible while showing a category');
  assert.equal(vm.runInContext("document.getElementById('midi-tool').hidden", context), false,
    'Create Carts must show the MIDI creator directly');
  assert.equal(vm.runInContext("document.getElementById('cart-tool').hidden", context), false,
    'Create Carts must show game creation directly');
  assert.equal(vm.runInContext("document.getElementById('wallpaper-tool').hidden", context), false,
    'Create Carts must show wallpaper creation directly');
  assert.equal(vm.runInContext("document.getElementById('library-tool').hidden", context), true,
    'Create Carts must filter out management content');
  assert.equal(vm.runInContext("document.getElementById('ota-tool').hidden", context), true,
    'Create Carts must filter out firmware updates');
  categoryButtons[1].onclick();
  assert.equal(vm.runInContext("document.getElementById('library-tool').hidden", context), false,
    'Manage Carts must show the Cart library directly');
  assert.equal(vm.runInContext("document.getElementById('storage-tool').hidden", context), false,
    'Manage Carts must show device storage directly');
  assert.equal(vm.runInContext("document.getElementById('ota-tool').hidden", context), false,
    'Manage Carts must show firmware updates directly');
  assert.ok(!/<details id="(?:library-tool|storage-tool)"/.test(html),
    'Cart library and device storage must not require a disclosure/expand action');
  assert.equal(categoryButtons[1].getAttribute('aria-pressed'), 'true',
    'the selected category must be announced as pressed');
  makeElement('nav-device').onclick();
  assert.equal(categoryButtons[0].getAttribute('aria-pressed'), 'true',
    'opening Device & content must select Create Carts by default');
  assert.equal(categoryButtons[1].getAttribute('aria-pressed'), 'false',
    'opening Device & content must leave Manage Carts unselected');
  assert.equal(vm.runInContext("document.getElementById('cart-tool').hidden", context), false,
    'opening Device & content must show game creation without an extra category click');

  const p1Info = {
    type: 'pixeltoy', id: 'DEVICE-P1-A1B2', name: 'PixelToy',
    model: 'PX01', version: '1', ip: '192.168.1.37', hostname: 'pixeltoy.local', deviceMode: 0
  };
  const p2Info = { ...p1Info, id: 'DEVICE-P2-C3D4', ip: '192.168.1.38' };
  vm.runInContext("knownDevices = []; selectedDeviceId = '';", context);
  vm.runInContext(`showDevice(${JSON.stringify(p1Info)}, 1, 1, 'http://192.168.1.37', false, true)`, context);
  const originalFetch = context.fetch;
  context.fetch = async url => {
    const match = String(url).match(/^http:\/\/([^/]+)\/api\/info$/);
    if (match?.[1] === p1Info.ip) return { ok: true, json: async () => p1Info };
    if (match?.[1] === p2Info.ip) return { ok: true, json: async () => p2Info };
    if (String(url).endsWith('/api/control')) return { ok: true };
    throw new Error('No test device at this address');
  };
  const originalCandidates = context.discoveryCandidates;
  context.discoveryCandidates = () => [`http://${p2Info.ip}`];
  vm.runInContext("homeDeviceAvailable = false; currentView = 'start';", context);
  await vm.runInContext('runFinder()', context);
  assert.equal(vm.runInContext('knownDevices.length', context), 1,
    'background discovery must not add a second device to the list');
  assert.equal(vm.runInContext('currentBaseUrl', context), `http://${p1Info.ip}`,
    'background discovery must not switch away from the selected device');
  context.discoveryCandidates = originalCandidates;
  vm.runInContext('homeDeviceAvailable = true;', context);
  const originalScanSubnetDevices = context.scanSubnetDevices;
  context.scanSubnetDevices = async (range, onStatus, maxSeconds, maxDevices, onDeviceFound) => {
    const first = { info: p1Info, url: `http://${p1Info.ip}` };
    const second = { info: p2Info, url: `http://${p2Info.ip}` };
    onDeviceFound(first);
    onStatus({ range, done: '16', total: '256', count: '1' });
    assert.equal(vm.runInContext('activeScan !== null', context), true,
      'selecting the first scanned device must not cancel the remaining scan');
    onDeviceFound(second);
    onStatus({ range, done: '256', total: '256', count: '2' });
    return { devices: [first, second], cancelled: false, complete: true };
  };
  vm.runInContext("knownDevices = []; selectedDeviceId = ''; currentView = 'device';", context);
  assert.equal(await vm.runInContext("scanOtherDevices('192.168.1.')", context), true,
    'device scan must complete after selecting the first result');
  assert.equal(vm.runInContext('selectedDeviceId', context), p1Info.id,
    'the first scanned device must be selected automatically');
  assert.equal(vm.runInContext('knownDevices.length', context), 2,
    'later scan results must still be remembered');
  assert.equal(makeElement('scan-progress').value, 256,
    'scan progress must continue updating after the first device is selected');
  context.scanSubnetDevices = originalScanSubnetDevices;
  vm.runInContext(`knownDevices = [${JSON.stringify(p1Info)}]; selectedDeviceId = '${p1Info.id}'; currentBaseUrl = 'http://${p1Info.ip}';`, context);
  const scannedDevices = await vm.runInContext(
    "scanSubnetDevices('192.168.1', null, 5, 4)", context);
  assert.equal(Array.from(scannedDevices.devices, item => item.info.id).join(','),
    [p1Info.id, p2Info.id].join(','), 'an explicit subnet scan must collect multiple devices');
  for (const found of scannedDevices.devices) {
    vm.runInContext(
      `rememberDiscoveredDevice(${JSON.stringify(found.info)}, ${JSON.stringify(found.url)})`,
      context);
  }
  assert.equal(vm.runInContext('knownDevices.length', context), 2,
    'scanned devices must be added to the device list');
  assert.equal(vm.runInContext('selectedDeviceId', context), p1Info.id,
    'finding another device must not change the active device automatically');
  assert.equal(await vm.runInContext("selectKnownDevice('DEVICE-P2-C3D4')", context), true,
    'the user must be able to select a discovered device');
  assert.equal(vm.runInContext('selectedDeviceId', context), p2Info.id,
    'the selected device ID must be remembered as active');
  assert.equal(vm.runInContext('currentBaseUrl', context), `http://${p2Info.ip}`,
    'device actions must target the selected device address');
  assert.equal(context.localStorage.getItem('pixeltoy-selected-device'), p2Info.id,
    'the selected device must persist between sessions');
  const historicalLabel = vm.runInContext(`(() => {
    knownDevicePresence.set('HISTORY', 'offline');
    return homeDeviceSeenLabel({
      id: 'HISTORY', lastSeen: new Date(Date.now() - 65000).toISOString()
    });
  })()`, context);
  assert.equal(historicalLabel, '掉线设备 · 1 分钟前',
    'the home device card must show offline state and relative last-seen time');
  assert.equal(vm.runInContext(`(() => {
    knownDevicePresence.set('ONLINE-HISTORY', 'online');
    return homeDeviceSeenLabel({id: 'ONLINE-HISTORY'});
  })()`, context), '在线设备',
  'a reachable saved device must not be reported as offline');
  const generationBeforeReset = vm.runInContext('controlGeneration', context);
  await vm.runInContext(`(async () => {
    resetControllerTransport();
    await new Promise(resolve => setTimeout(resolve, 0));
  })()`, context);
  assert.equal(vm.runInContext('controlGeneration', context), generationBeforeReset + 1,
    'controller recovery must invalidate requests from the previous device session');
  assert.equal(vm.runInContext('controlSending.every(value => !value)', context), true,
    'controller recovery must leave both control senders ready for new input');
  context.fetch = originalFetch;
  vm.runInContext('homeDeviceAvailable = false;', context);

  // Device workflow errors and successes share the sticky status panel.
  vm.runInContext("currentView = 'device'; setStatus('controllerFailed', {error: 'Failed to fetch'});", context);
  assert.equal(makeElement('tool-status').hidden, false,
    'device operation status must be visible beside Create/Manage');
  assert.equal(makeElement('tool-status-message').textContent,
    '控制器连接失败：Failed to fetch');
  assert.equal(makeElement('tool-status').dataset.state, 'error');
  assert.equal(makeElement('tool-status').getAttribute('role'), 'alert');
  vm.runInContext("setStatus('gifWallpaperPushed');", context);
  assert.equal(makeElement('tool-status-message').textContent,
    'GIF 壁纸已上传，设备正在重启。');
  assert.equal(makeElement('tool-status').dataset.state, 'success');
  makeElement('tool-status-close').onclick();
  assert.equal(makeElement('tool-status').hidden, true,
    'users must be able to dismiss the shared status message');
  vm.runInContext("currentView = 'start'; setStatus('controllerFailed', {error: 'Failed to fetch'});", context);
  assert.equal(makeElement('status').textContent,
    '控制器连接失败：Failed to fetch',
    'home-view feedback must remain in its original home status location');
  assert.equal(makeElement('tool-status').hidden, true);

  // Raw Lua is wrapped into a full text Cart under the byte limits.
  const lua = 'function _init() x=1 end\nfunction _draw() cls() print(x,64,64) end\n';
  const wrapped = helpers.wrappedCartForLua(lua);
  assert.ok(wrapped.startsWith('pico-8 cartridge // http://www.pico-8.com\nversion 42\n__lua__\n'));
  assert.ok(wrapped.endsWith(lua));
  assert.equal(helpers.isFullCartText(wrapped), true);
  assert.equal(helpers.isFullCartText(lua), false);
  assert.equal(helpers.isFullCartText('-- comment only'), false);

  // Existing section headers must not be double-wrapped.
  const cart = 'pico-8 cartridge // http://www.pico-8.com\nversion 42\n__lua__\nfunction _init() end\n__gfx__\n';
  assert.equal(helpers.isFullCartText(cart), true);

  // Subnet memory helpers.
  assert.equal(helpers.subnetPrefix('192.168.1.37'), '192.168.1.');
  assert.equal(helpers.subnetPrefix('10.0.0.4'), '10.0.0.');
  assert.equal(helpers.subnetPrefix('172.20.10.4'), '172.20.10.');
  assert.equal(helpers.subnetPrefix('172.32.10.4'), '');
  assert.equal(helpers.subnetPrefix(''), '');
  assert.equal(helpers.isValidScanPrefix('192.168.1.'), true);
  assert.equal(helpers.isValidScanPrefix('192.168.1.1'), false);
  assert.equal(helpers.isValidScanPrefix('10.0.0.'), true);
  assert.equal(helpers.isValidScanPrefix('172.20.10.'), true);
  assert.equal(helpers.isValidScanPrefix('172.32.10.'), false);
  assert.equal(helpers.isValidScanPrefix('192.168.999.'), false);

  // MIDI preview parser must yield note events from a real MIDI file.
  const realMidi = new Uint8Array(fs.readFileSync(
    path.join(__dirname, '..', 'music', 'zjl', 'midi', '安靜.mid')));
  const preview = vm.runInContext(
    'PixelToyMidiCart.parseMidiPreview(' +
    `new Uint8Array(${JSON.stringify(Array.from(realMidi))})` +
    ')', context);
  assert.ok(preview.events.length > 100,
    `MIDI preview must contain notes, got ${preview.events.length}`);
  assert.ok(preview.tempos.length >= 1, 'MIDI preview must include tempo map');
  assert.ok(preview.events.every(note =>
    Number.isInteger(note.tick) && note.tick >= 0 &&
    Number.isInteger(note.pitch) && note.pitch >= 0 && note.pitch <= 127),
    'MIDI preview events must have valid tick/pitch');

  // Scan prefix normalization.
  assert.equal(helpers.normalizeScanPrefix('192.168.1.'), '192.168.1.');
  assert.equal(helpers.normalizeScanPrefix('192.168.5'), '192.168.5.');
  assert.equal(helpers.normalizeScanPrefix('8'), '192.168.8.');
  assert.equal(helpers.normalizeScanPrefix('192.168.1.37'), '192.168.1.37.');

  // MIDI preview must start at the first audible note instead of preserving
  // an arbitrary silent lead-in from the source file.
  const previewNotes = [{ start: 4.5, end: 5 }, { start: 5.25, end: 6 }];
  assert.equal(helpers.trimMidiPreviewLeadIn(previewNotes), 4.5);
  assert.deepEqual(previewNotes, [{ start: 0, end: 0.5 }, { start: 0.75, end: 1.5 }]);
  assert.equal(helpers.formatMidiPreviewTime(0), '0:00');
  assert.equal(helpers.formatMidiPreviewTime(65.9), '1:05');

  // --- Auto-discovery success path regression -----------------------------
  // A saved device must still be found by the boot discovery loop and the
  // found-device UI path must not throw after the scanner additions.
  resetElements();
  context.localStorage._data.clear();
  context.localStorage.setItem('pixeltoy-device', JSON.stringify({
    id: 'A1B2', name: 'PixelToy-A1B2', model: 'PX01',
    version: 'test', ip: '192.168.1.37', hostname: 'pixeltoy.local',
    lastSeen: new Date().toISOString()
  }));
  let controllerPingOk = true;
  const autoContext = {
    ...context,
    AbortController,
    fetch: async (url, options) => {
      assert.ok(String(url).startsWith('http://'), `auto-discovery must probe http, got ${url}`);
      if (String(url).endsWith('/api/info') && !controllerPingOk) {
        throw new Error('device unreachable');
      }
      return {
        ok: true,
        json: async () => ({
          type: 'pixeltoy', id: 'A1B2',
          name: 'PixelToy-A1B2', ip: '192.168.1.37',
          hostname: 'pixeltoy.local', model: 'PX01', version: 'test'
        })
      };
    }
  };
  autoContext.globalThis = autoContext;
  vm.createContext(autoContext);
  vm.runInContext(blocks[3], autoContext);
  assert.equal(vm.runInContext('currentView', autoContext), 'start',
    'page must open on the home view');
  assert.equal(vm.runInContext('homeDeviceAvailable', autoContext), false,
    'no device available at boot until the finder runs');
  // The merged home page runs one probe at boot: a saved device is detected
  // and shown as a banner on the home view without navigating away.
  await new Promise(resolve => setTimeout(resolve, 1200));
  assert.equal(vm.runInContext('homeDeviceAvailable', autoContext), true,
    'auto-discovery must set homeDeviceAvailable');
  assert.equal(vm.runInContext('currentView', autoContext), 'start',
    'home probe must stay on the merged home view');
  assert.equal(vm.runInContext(
    "document.getElementById('home-found-device').hidden", autoContext), false,
    'found device must show the home banner');
  assert.equal(vm.runInContext(
    "document.getElementById('home-setup').open", autoContext), false,
    'setup panel must stay collapsed when a device is found');
  assert.equal(vm.runInContext(
    "document.getElementById('controller-launcher').hidden", autoContext), true,
    'controller launcher must stay hidden on Home');
  assert.equal(vm.runInContext('connectionState', autoContext), 'online',
    'connection status must become online after discovery');
  assert.ok(autoContext.localStorage.getItem('pixeltoy-subnets'),
    'found device must record its subnet');
  // Opening Device afterwards uses the already-stored device card.
  vm.runInContext('showView(\'device\', true);', autoContext);
  assert.equal(vm.runInContext(
    "document.getElementById('device-card').hidden", autoContext), false,
    'device card must be visible after opening Device');
  assert.equal(vm.runInContext(
    "document.getElementById('controller-launcher').hidden", autoContext), false,
    'controller launcher must show in the top navigation on Device');
  // Controller unreachable warning: shown on ping failure, hidden on recovery.
  vm.runInContext(
    "controllerPingFailures = 3; showControllerRefresh(true); setConnectionState('offline');",
    autoContext);
  assert.equal(vm.runInContext(
    "document.getElementById('controller-warning').hidden", autoContext), false,
    'controller warning must appear when the device is unreachable');
  assert.equal(vm.runInContext('connectionState', autoContext), 'offline',
    'connection status must show offline after ping failures');
  controllerPingOk = true;
  vm.runInContext('controllerPingFailures = 0;', autoContext);
  await vm.runInContext('pingController()', autoContext);
  assert.equal(vm.runInContext(
    "document.getElementById('controller-warning').hidden", autoContext), true,
    'controller warning must hide after the device recovers');
  assert.equal(vm.runInContext('connectionState', autoContext), 'online',
    'connection status must recover to online');
  console.log('auto-discovery success path: OK');
  vm.runInContext('stopFinder();', context);
  vm.runInContext('stopFinder();', autoContext);
  // No-device home view: after the probe fails, the setup panel is expanded.
  vm.runInContext('showView(\'start\', true); homeDeviceAvailable = false;', context);
  await new Promise(resolve => setTimeout(resolve, 500));
  assert.equal(vm.runInContext(
    "document.getElementById('home-setup').open", context), true,
    'setup panel must expand when no device is found');
  vm.runInContext('stopFinder();', context);
  // Local-only device preview must open the device page without persisting
  // the simulated device or changing subnet history.
  const storedBeforePreview = Array.from(context.localStorage._data.entries());
  context.location.href = 'https://example.com/?preview=device';
  assert.equal(vm.runInContext('startLocalDevicePreview()', context), false,
    'device preview must be ignored on remote hosts');
  context.location.href = 'http://localhost/?preview=device';
  assert.equal(vm.runInContext('startLocalDevicePreview()', context), true,
    'local device preview query must be accepted');
  assert.equal(vm.runInContext('currentView', context), 'device',
    'local device preview must open Device & content');
  assert.equal(vm.runInContext(
    "document.getElementById('device-name').textContent", context), 'PixelToy-Preview',
    'device page must show the simulated device');
  assert.deepEqual(Array.from(context.localStorage._data.entries()), storedBeforePreview,
    'preview must not persist simulated device data');
  await vm.runInContext(
    'Promise.all([pingController(), pingController(), pingController(), reconnectDevice()])', context);
  assert.equal(vm.runInContext('connectionState', context), 'online',
    'preview connection must remain online without real-device heartbeats');
  assert.equal(vm.runInContext('controllerPingFailures', context), 0,
    'preview heartbeat must not accumulate failures');
  assert.equal(vm.runInContext('controllerReconnecting', context), false,
    'preview must not start automatic reconnection');
  vm.runInContext('stopFinder();', context);
  // Console noise-free report.
  console.log('web-studio diagnostics: all assertions passed');
  // The page keeps finder retry timers alive; force-exit after assertions.
  process.exit(0);
}

main().catch(error => {
  console.error(error);
  process.exitCode = 1;
});
