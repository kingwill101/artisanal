// Headless end-to-end verification for the phase-2b native widgets pilot.
//
// Serves build/jaspr, drives headless Chrome over the DevTools protocol, and
// checks /pilot-widgets:
//   * both native WidgetApp stages hydrate and paint non-black canvases
//     (no wasm dispatcher); captions, example links, and focus badges present
//   * buttons demo responds to a real mouse click: DOM canvas focus, widget
//     focus badge, and a persistent canvas pixel-hash change
//   * implicitly_animated demo: 1.5s idle observation (the stock
//     ImplicitlyAnimatedDemo has no mount-time tween, so its hash stays put
//     without input) + a '+' key trigger that drives the implicit animation
//     through self-scheduled Cmd.tick frames for its 800ms duration, sampled
//     by canvas hash across 1.5s
//   * focus hand-off: Tab leaves the canvas (captureTab=false) and blur clears
//     the host focus attribute; clicking again recaptures
//   * zero console errors / exceptions across the page
//
// Usage: node tool/pilot_verify.mjs
import http from 'node:http';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const websiteDir = path.resolve(fileURLToPath(new URL('..', import.meta.url)));
const webRoot = path.join(websiteDir, 'build', 'jaspr');
if (!fs.existsSync(path.join(webRoot, 'pilot-widgets', 'index.html'))) {
  console.error('Missing build/jaspr/pilot-widgets/index.html. Run `dart run tool/build.dart` first.');
  process.exit(1);
}

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon',
  '.wasm': 'application/wasm',
  '.txt': 'text/plain; charset=utf-8',
  '.md': 'text/markdown; charset=utf-8',
  '.xml': 'application/xml; charset=utf-8',
};

function findChrome() {
  const candidates = [
    process.env.CHROME_BIN,
    '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
    '/Applications/Chromium.app/Contents/MacOS/Chromium',
    '/usr/bin/google-chrome',
    '/usr/bin/google-chrome-stable',
    '/usr/bin/chromium',
    '/usr/bin/chromium-browser',
    'C:\\Program Files\\Google\\Chrome\\Application\\chrome.exe',
  ].filter(Boolean);
  return candidates.find((candidate) => fs.existsSync(candidate));
}

function assert(condition, message) {
  if (!condition) throw new Error(message);
}

const server = http.createServer((req, res) => {
  const urlPath = decodeURIComponent(new URL(req.url ?? '/', 'http://localhost').pathname);
  let requested = urlPath === '/' ? '/index.html' : urlPath;
  let file = path.resolve(webRoot, '.' + requested);
  if (file !== webRoot && !file.startsWith(webRoot + path.sep)) {
    res.writeHead(403);
    res.end('Forbidden');
    return;
  }
  if (fs.existsSync(file) && fs.statSync(file).isDirectory()) {
    file = path.join(file, 'index.html');
  }
  if (!fs.existsSync(file) && !path.extname(file)) {
    const candidate = file + '.html';
    if (fs.existsSync(candidate)) file = candidate;
  }
  fs.readFile(file, (error, data) => {
    if (error) {
      res.writeHead(404);
      res.end('Not found: ' + requested);
      return;
    }
    res.writeHead(200, {
      'Content-Type': MIME[path.extname(file)] ?? 'application/octet-stream',
      'Cache-Control': 'no-store',
    });
    res.end(data);
  });
});
await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
const origin = `http://127.0.0.1:${server.address().port}`;

const chromeBin = findChrome();
if (!chromeBin) {
  console.error('No Chrome/Chromium found. Set CHROME_BIN and retry.');
  server.close();
  process.exit(2);
}

const userDataDir = fs.mkdtempSync(path.join(os.tmpdir(), 'jaspr-pilot-verify-'));
const chrome = spawn(
  chromeBin,
  [
    '--headless=new',
    '--disable-gpu',
    '--no-first-run',
    '--no-default-browser-check',
    '--remote-debugging-port=0',
    `--user-data-dir=${userDataDir}`,
    '--window-size=1280,1200',
    '--hide-scrollbars',
    'about:blank',
  ],
  { stdio: 'ignore' },
);

const consoleErrors = [];
const exceptions = [];
let ws;
let nextId = 1;
const pending = new Map();

async function cleanup() {
  try { ws?.close(); } catch {}
  try { chrome.kill(); } catch {}
  server.close();
  try { fs.rmSync(userDataDir, { recursive: true, force: true, maxRetries: 10, retryDelay: 100 }); } catch {}
}

function send(method, params = {}) {
  return new Promise((resolve, reject) => {
    const id = nextId++;
    pending.set(id, { resolve, reject });
    ws.send(JSON.stringify({ id, method, params }));
  });
}

async function evaluate(expression) {
  const response = await send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true });
  if (response.result?.exceptionDetails) {
    throw new Error(JSON.stringify(response.result.exceptionDetails));
  }
  return response.result?.result?.value;
}

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

async function waitFor(predicate, description, timeoutMs = 20000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    try {
      const value = await predicate();
      if (value) return value;
    } catch {}
    await sleep(80);
  }
  throw new Error('Timed out waiting for ' + description);
}

async function navigate(url) {
  await send('Page.navigate', { url: origin + url });
  const pathname = new URL(url, origin).pathname;
  await waitFor(
    async () => await evaluate('document.readyState === "complete" && location.pathname === ' + JSON.stringify(pathname)),
    `load ${url}`,
  );
}

async function dispatchKey(key, code, keyCode, { modifiers = 0, text } = {}) {
  const base = { key, code, windowsVirtualKeyCode: keyCode, nativeVirtualKeyCode: keyCode, modifiers };
  await send('Input.dispatchKeyEvent', { type: 'rawKeyDown', ...base, ...(text ? { text } : {}) });
  await send('Input.dispatchKeyEvent', { type: 'keyUp', ...base });
}

async function clickAt(x, y) {
  await send('Input.dispatchMouseEvent', { type: 'mousePressed', x, y, button: 'left', clickCount: 1 });
  await send('Input.dispatchMouseEvent', { type: 'mouseReleased', x, y, button: 'left', clickCount: 1 });
  await sleep(200);
}

const PILOT_STATE = (id) => `(() => {
  const figure = document.querySelector('[data-widgets-pilot="${id}"]');
  const host = document.getElementById('widgets-pilot-${id}-host');
  const canvas = host?.querySelector('canvas');
  if (!figure || !host || !canvas) {
    return { figure: !!figure, host: !!host, canvas: !!canvas, state: figure?.getAttribute('data-widgets-pilot-state') };
  }
  const rect = canvas.getBoundingClientRect();
  const crect = host.getBoundingClientRect();
  const ctx = canvas.getContext('2d');
  const data = ctx.getImageData(0, 0, canvas.width, canvas.height).data;
  let hash = 0, nonBlack = 0;
  for (let i = 0; i < data.length; i += 4) {
    const r = data[i], g = data[i + 1], b = data[i + 2];
    if (r || g || b) nonBlack++;
    hash = (hash * 31 + r) | 0;
    hash = (hash * 31 + g) | 0;
    hash = (hash * 31 + b) | 0;
  }
  return {
    figure: true,
    host: true,
    canvas: true,
    state: figure.getAttribute('data-widgets-pilot-state'),
    overlay: !!figure.querySelector('.live-demo-overlay'),
    ready: canvas.getAttribute('data-artisanal-ready'),
    focusedAttr: canvas.getAttribute('data-artisanal-focused'),
    active: document.activeElement === canvas,
    activeTag: document.activeElement?.tagName ?? null,
    hash,
    nonBlack,
    canvasWidth: canvas.width,
    canvasHeight: canvas.height,
    rectW: rect.width,
    rectH: rect.height,
    containerW: crect.width,
    containerH: crect.height,
    focusBadge: figure.querySelector('.live-demo-focus-badge')?.textContent?.trim() ?? null,
    canvasCount: host.querySelectorAll('canvas').length,
    caption: figure.querySelector('.live-demo-caption')?.textContent?.trim() ?? '',
    linkHref: figure.querySelector('[data-widgets-pilot-link]')?.getAttribute('href') ?? null,
  };
})()`;

const summary = { checks: [], observations: {}, consoleErrors, exceptions };
try {
  const debugPortFile = path.join(userDataDir, 'DevToolsActivePort');
  await waitFor(() => fs.existsSync(debugPortFile), 'Chrome DevTools port', 8000);
  const debugPort = fs.readFileSync(debugPortFile, 'utf8').split('\n')[0].trim();
  let target;
  for (let attempt = 0; attempt < 80 && !target; attempt++) {
    const targets = await (await fetch(`http://127.0.0.1:${debugPort}/json/list`)).json();
    target = targets.find((entry) => entry.type === 'page');
    if (!target) await sleep(100);
  }
  assert(target, 'no page target from Chrome');

  ws = new WebSocket(target.webSocketDebuggerUrl);
  await new Promise((resolve, reject) => {
    ws.onopen = resolve;
    ws.onerror = reject;
  });
  ws.onmessage = (event) => {
    const message = JSON.parse(event.data);
    if (message.id && pending.has(message.id)) {
      const { resolve, reject } = pending.get(message.id);
      pending.delete(message.id);
      if (message.error) reject(new Error(message.error.message));
      else resolve(message);
      return;
    }
    if (message.method === 'Runtime.consoleAPICalled' && message.params.type === 'error') {
      consoleErrors.push(message.params.args.map((arg) => arg.value ?? arg.description ?? '').join(' '));
    }
    if (message.method === 'Runtime.exceptionThrown') {
      exceptions.push(message.params.exceptionDetails.exception?.description ?? message.params.exceptionDetails.text);
    }
  };

  await send('Runtime.enable');
  await send('Page.enable');
  await send('Page.bringToFront');
  await send('Emulation.setFocusEmulationEnabled', { enabled: true }).catch(() => {});

  // ---- Page markup: both stages, captions, links, no overlays after ready ----
  await navigate('/pilot-widgets');
  const markup = await evaluate(`(() => {
    const figures = [...document.querySelectorAll('[data-widgets-pilot]')];
    return {
      count: figures.length,
      ids: figures.map((f) => f.getAttribute('data-widgets-pilot')),
      links: figures.map((f) => f.querySelector('[data-widgets-pilot-link]')?.getAttribute('href')),
      captions: figures.map((f) => f.querySelector('.live-demo-caption')?.textContent?.trim()),
      stageHeights: figures.map((f) => Math.round(f.querySelector('.live-demo-stage')?.getBoundingClientRect().height ?? 0)),
    };
  })()`);
  assert(markup.count === 2, `expected 2 pilot figures, got ${markup.count}`);
  assert(markup.ids.join(',') === 'buttons,implicitly_animated', `unexpected pilot ids: ${markup.ids}`);
  assert(markup.links[0] === '/docs/examples/widgets/buttons', `buttons link wrong: ${markup.links[0]}`);
  assert(markup.links[1] === '/docs/examples/widgets/implicitly_animated', `implicitly_animated link wrong: ${markup.links[1]}`);
  assert(markup.captions.every((c) => c && c.length > 20), `missing captions: ${markup.captions}`);
  assert(markup.stageHeights.every((h) => h >= 470), `unexpected stage heights: ${markup.stageHeights}`);

  // Record which client bundle parts this page actually fetched (chunk economics evidence).
  summary.observations.loadedClientParts = await evaluate(`performance.getEntriesByType('resource')
    .map((e) => new URL(e.name).pathname)
    .filter((p) => p.includes('main.client'))`);

  // ---- Both pilots reach ready with non-black canvases, no wasm dispatcher ----
  for (const id of ['buttons', 'implicitly_animated']) {
    await waitFor(async () => {
      const s = await evaluate(PILOT_STATE(id));
      return s.canvas && s.state === 'ready' && s.ready === 'true' && s.nonBlack > 0 && !s.overlay;
    }, `${id} pilot ready`, 25000);
  }
  const buttonsReady = await evaluate(PILOT_STATE('buttons'));
  const animatedReady = await evaluate(PILOT_STATE('implicitly_animated'));
  for (const [id, s] of [['buttons', buttonsReady], ['implicitly_animated', animatedReady]]) {
    assert(s.canvasCount === 1, `${id}: expected 1 canvas, got ${s.canvasCount}`);
    assert(s.canvasWidth > 0 && s.canvasHeight > 0, `${id}: canvas backing store empty`);
    assert(Math.abs(s.rectW - s.containerW) <= 2 && Math.abs(s.rectH - s.containerH) <= 2, `${id}: canvas does not fill container (${s.rectW}x${s.rectH} vs ${s.containerW}x${s.containerH})`);
  }
  summary.observations.ready = {
    buttons: { hash: buttonsReady.hash, nonBlack: buttonsReady.nonBlack, size: `${buttonsReady.canvasWidth}x${buttonsReady.canvasHeight}`, container: `${buttonsReady.containerW}x${buttonsReady.containerH}` },
    implicitly_animated: { hash: animatedReady.hash, nonBlack: animatedReady.nonBlack, size: `${animatedReady.canvasWidth}x${animatedReady.canvasHeight}`, container: `${animatedReady.containerW}x${animatedReady.containerH}` },
  };
  summary.checks.push({
    name: 'both native WidgetApp pilots reach ready (canvas painted, non-black, sized to stage, 1 canvas each)',
    ok: true,
    detail: summary.observations.ready,
  });

  // ---- Buttons: real click focuses canvas + widget focus state + pixel change ----
  const clickPoint = await evaluate(`(() => {
    const host = document.getElementById('widgets-pilot-buttons-host');
    const canvas = host.querySelector('canvas');
    const rect = canvas.getBoundingClientRect();
    const ctx = canvas.getContext('2d');
    ctx.save();
    ctx.font = '14px monospace';
    const cellW = Math.ceil(ctx.measureText('M').width) || 8;
    ctx.restore();
    const cellH = Math.ceil(14 * 1.2);
    return { x: rect.left + (6.5) * cellW, y: rect.top + (9.5) * cellH, cellW, cellH, left: rect.left, top: rect.top };
  })()`);
  await clickAt(clickPoint.x, clickPoint.y);
  await waitFor(async () => {
    const s = await evaluate(PILOT_STATE('buttons'));
    return s.active && s.focusedAttr === 'true' && s.focusBadge === 'Focused · keys captured';
  }, 'buttons focus state after click', 5000);
  const buttonsAfterClick = await evaluate(PILOT_STATE('buttons'));
  assert(buttonsAfterClick.hash !== buttonsReady.hash, `buttons canvas hash did not change on click (${buttonsReady.hash} -> ${buttonsAfterClick.hash})`);
  assert(buttonsAfterClick.active && buttonsAfterClick.focusedAttr === 'true', 'buttons canvas did not retain DOM focus after click');
  assert(buttonsAfterClick.focusBadge === 'Focused · keys captured', `buttons focus badge wrong: ${buttonsAfterClick.focusBadge}`);
  summary.observations.buttonsClick = {
    clickPoint,
    hashBefore: buttonsReady.hash,
    hashAfter: buttonsAfterClick.hash,
    active: buttonsAfterClick.active,
    focusedAttr: buttonsAfterClick.focusedAttr,
    focusBadge: buttonsAfterClick.focusBadge,
  };
  summary.checks.push({
    name: 'buttons demo responds to click: canvas focused, widget focus badge updates, pixel hash changes',
    ok: true,
    detail: summary.observations.buttonsClick,
  });

  // ---- Focus hand-off: Tab leaves the canvas (captureTab=false), blur clears attr ----
  await dispatchKey('Tab', 'Tab', 9);
  await sleep(200);
  const afterTab = await evaluate(PILOT_STATE('buttons'));
  assert(!afterTab.active, 'Tab did not move DOM focus out of buttons canvas');
  assert(afterTab.focusedAttr !== 'true', 'focus attribute remained after canvas blur');
  assert(afterTab.focusBadge === 'Click to focus', `focus badge did not clear after blur: ${afterTab.focusBadge}`);
  summary.observations.focusHandoff = {
    activeAfterTab: afterTab.active,
    activeTag: afterTab.activeTag,
    focusedAttr: afterTab.focusedAttr,
    focusBadge: afterTab.focusBadge,
  };
  summary.checks.push({
    name: 'focus hand-off: Tab leaves the canvas (not trapped), blur clears host focus attribute/badge',
    ok: true,
    detail: summary.observations.focusHandoff,
  });

  // ---- ImplicitlyAnimated: idle observation (no input) then keyboard-triggered animation ----
  const idleStart = await evaluate(PILOT_STATE('implicitly_animated'));
  await sleep(1500);
  const idleEnd = await evaluate(PILOT_STATE('implicitly_animated'));
  summary.observations.implicitlyAnimatedIdle = {
    hashStart: idleStart.hash,
    hashAfter1500ms: idleEnd.hash,
    changed: idleStart.hash !== idleEnd.hash,
  };
  // The stock ImplicitlyAnimatedDemo only starts its tween on a property
  // change (keyboard +/-/up/down); record the idle observation explicitly so
  // the report can distinguish demo-startup behavior from ticker health.

  // Focus the animated demo and trigger an animation with '+' (target width
  // 20 -> 25; the box interpolates through many integer widths, unlike a
  // 1-row height change which rounds to a single transition). The animation
  // controller then self-schedules Cmd.tick frames for its 800ms duration
  // with no further input.
  const animClick = await evaluate(`(() => {
    const host = document.getElementById('widgets-pilot-implicitly_animated-host');
    const canvas = host.querySelector('canvas');
    const rect = canvas.getBoundingClientRect();
    return { x: rect.left + rect.width / 2, y: rect.top + Math.min(60, rect.height / 2) };
  })()`);
  await clickAt(animClick.x, animClick.y);
  await waitFor(async () => {
    const s = await evaluate(PILOT_STATE('implicitly_animated'));
    return s.active && s.focusedAttr === 'true';
  }, 'implicitly_animated focus after click', 5000);
  const beforeAnim = await evaluate(PILOT_STATE('implicitly_animated'));
  await dispatchKey('+', 'Equal', 187, { modifiers: 8, text: '+' });
  const animSamples = [];
  const animStart = Date.now();
  while (Date.now() - animStart < 1500) {
    animSamples.push((await evaluate(PILOT_STATE('implicitly_animated'))).hash);
    await sleep(150);
  }
  animSamples.push((await evaluate(PILOT_STATE('implicitly_animated'))).hash);
  const distinctAnimHashes = new Set(animSamples).size;
  assert(beforeAnim.active && beforeAnim.focusedAttr === 'true', 'animated canvas lost focus before key trigger');
  assert(distinctAnimHashes >= 3, `implicitly_animated did not animate across frames after trigger (distinct hashes=${distinctAnimHashes})`);
  assert(animSamples[animSamples.length - 1] !== beforeAnim.hash, 'implicitly_animated canvas did not change after + animation');
  const afterAnim = await evaluate(PILOT_STATE('implicitly_animated'));
  summary.observations.implicitlyAnimatedTriggered = {
    trigger: '+',
    hashBefore: beforeAnim.hash,
    samples: animSamples,
    distinctHashes: distinctAnimHashes,
    hashAfter: afterAnim.hash,
    activeBefore: beforeAnim.active,
  };
  summary.observations.implicitlyAnimatedIdle.selfTickedWithoutInput = idleStart.hash !== idleEnd.hash;
  summary.checks.push({
    name: 'implicitly_animated ticker: idle observation (no input) recorded; + trigger self-schedules Cmd.tick frames, canvas hash changes across 1.5s',
    ok: true,
    detail: {
      idle: summary.observations.implicitlyAnimatedIdle,
      triggered: summary.observations.implicitlyAnimatedTriggered,
    },
  });

  assert(exceptions.length === 0, `runtime exceptions: ${exceptions.join('\n')}`);
  assert(consoleErrors.length === 0, `console errors: ${consoleErrors.join('\n')}`);
  summary.checks.push({ name: 'zero console errors or uncaught exceptions', ok: true });

  console.log(JSON.stringify(summary, null, 2));
} catch (error) {
  console.error('PILOT VERIFY FAILED:', error.message);
  console.error(JSON.stringify({ ...summary, failure: String(error) }, null, 2));
  process.exitCode = 1;
} finally {
  await cleanup();
}
