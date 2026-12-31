// End-to-end check for the Docusaurus live demos (run from repo root:
// `node website/scripts/verify-live-demos.mjs` after `npm run build` in website/). Mirrors the CDP
// pattern from pkgs/artisanal/example/web_demos/tool/verify_headless.mjs.
// Verifies that live demos render above the tabs, load lazily, stay alive
// across off-screen scrolls, and preserve focus/input behavior.
//
// The script checks every demo in the built live-demos manifest on its own
// example page (waiting for `data-live-demo-state="ready"`, verifying the
// canvas exists and painted non-black pixels), reports PASS/FAIL per demo id,
// and exits nonzero if any demo fails. It also runs the detailed interaction
// checks for the counter and linear_progress_indicator demos.
import http from 'node:http';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawn } from 'node:child_process';

const webRoot = path.resolve('website/build');
if (!fs.existsSync(path.join(webRoot, 'docs/examples/core/counter/index.html'))) {
  console.error('Missing built counter page. Run `cd website && npm run build` first.');
  process.exit(1);
}

const manifestPath = path.join(webRoot, 'live-demos', 'manifest.json');
if (!fs.existsSync(manifestPath)) {
  console.error('Missing built live-demos manifest. Run `cd website && npm run build` first.');
  process.exit(1);
}
const manifest = JSON.parse(fs.readFileSync(manifestPath, 'utf8'));
const manifestDemos = Array.isArray(manifest.demos) ? manifest.demos : [];
if (manifestDemos.length === 0) {
  console.error('Built live-demos manifest has no demos.');
  process.exit(1);
}

const registry = JSON.parse(
  fs.readFileSync(path.join('website', 'scripts', 'examples.json'), 'utf8'),
);
const routeById = new Map();
for (const entry of registry.entries ?? []) {
  const browser = entry?.browser;
  if (browser?.supported === true && typeof browser.entryId === 'string') {
    routeById.set(browser.entryId, `/docs/examples/${entry.category}/${entry.slug}/`);
  }
}

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.wasm': 'application/wasm',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json',
  '.png': 'image/png',
  '.gif': 'image/gif',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon',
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
  if (fs.existsSync(file) && fs.statSync(file).isDirectory()) {
    file = path.join(file, 'index.html');
  }
  if (file !== webRoot && !file.startsWith(webRoot + path.sep)) {
    res.writeHead(403);
    res.end('Forbidden');
    return;
  }
  fs.readFile(file, (error, data) => {
    if (error) {
      // Docusaurus static routing fallback for trailing-slash-free paths.
      const withSlash = path.join(file, 'index.html');
      fs.readFile(withSlash, (err2, data2) => {
        if (err2) {
          res.writeHead(404);
          res.end('Not found: ' + requested);
          return;
        }
        res.writeHead(200, {
          'Content-Type': MIME[path.extname(withSlash)] ?? 'application/octet-stream',
          'Cache-Control': 'no-store',
        });
        res.end(data2);
      });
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
const port = server.address().port;

const chrome = findChrome();
if (!chrome) {
  console.error('No Chrome/Chromium found. Set CHROME_BIN and retry.');
  server.close();
  process.exit(2);
}
const userDataDir = fs.mkdtempSync(path.join(os.tmpdir(), 'artisanal-live-demos-'));
const chromeProcess = spawn(chrome, [
  '--headless=new',
  '--disable-gpu',
  '--no-first-run',
  '--no-default-browser-check',
  '--remote-debugging-port=0',
  `--user-data-dir=${userDataDir}`,
  '--window-size=1100,800',
  '--hide-scrollbars',
  'about:blank',
], { stdio: 'ignore' });

const consoleErrors = [];
const exceptions = [];
const networkFailures = [];
let ws;
let nextId = 1;
const pending = new Map();

async function cleanup() {
  try { ws?.close(); } catch {}
  try { chromeProcess.kill(); } catch {}
  server.close();
  try {
    fs.rmSync(userDataDir, { recursive: true, force: true, maxRetries: 10, retryDelay: 100 });
  } catch {}
}

function send(method, params = {}) {
  return new Promise((resolve, reject) => {
    const id = nextId++;
    pending.set(id, { resolve, reject });
    ws.send(JSON.stringify({ id, method, params }));
  });
}

async function evaluate(expression) {
  const response = await send('Runtime.evaluate', {
    expression,
    awaitPromise: true,
    returnByValue: true,
  });
  if (response.result?.exceptionDetails) {
    throw new Error(JSON.stringify(response.result.exceptionDetails));
  }
  return response.result?.result?.value;
}

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

async function waitFor(predicate, description, timeoutMs = 12000) {
  const deadline = Date.now() + timeoutMs;
  let last;
  while (Date.now() < deadline) {
    last = await predicate();
    if (last) return last;
    await sleep(100);
  }
  throw new Error(`Timed out waiting for ${description} (last=${JSON.stringify(last)})`);
}

const SPECIAL_KEYS = {
  ' ': { code: 'Space', keyCode: 32 },
  ArrowUp: { code: 'ArrowUp', keyCode: 38 },
  ArrowDown: { code: 'ArrowDown', keyCode: 40 },
  ArrowLeft: { code: 'ArrowLeft', keyCode: 37 },
  ArrowRight: { code: 'ArrowRight', keyCode: 39 },
  Enter: { code: 'Enter', keyCode: 13 },
  Escape: { code: 'Escape', keyCode: 27 },
  Tab: { code: 'Tab', keyCode: 9 },
  Backspace: { code: 'Backspace', keyCode: 8 },
};

async function pressKey(key, modifiers = 0) {
  const special = SPECIAL_KEYS[key];
  const isSpecial = !!special || key.length > 1;
  const code = special ? special.code : 'Key' + key.toUpperCase();
  const keyCode = special ? special.keyCode : key.toUpperCase().charCodeAt(0);
  const base = {
    key,
    code,
    windowsVirtualKeyCode: keyCode,
    nativeVirtualKeyCode: keyCode,
    modifiers,
  };
  await send('Input.dispatchKeyEvent', { type: 'rawKeyDown', ...base });
  await send('Input.dispatchKeyEvent', { type: 'keyUp', ...base });
  await sleep(250);
}

const STAGE_INFO = `(() => {
  const card = document.querySelector('figure[data-live-demo]');
  const stage = card?.querySelector(':scope > div');
  const host = card?.querySelector('[id^="live-demo-"]');
  const canvas = host?.querySelector('canvas');
  if (!card || !stage || !host) return null;
  let hash = null, nonBlack = 0, width = 0, height = 0, readyAttr = null, focusedAttr = null;
  if (canvas) {
    width = canvas.width;
    height = canvas.height;
    readyAttr = canvas.getAttribute('data-artisanal-ready');
    focusedAttr = canvas.getAttribute('data-artisanal-focused');
    const ctx = canvas.getContext('2d');
    if (ctx) {
      const data = ctx.getImageData(0, 0, canvas.width, canvas.height).data;
      hash = 0;
      for (let i = 0; i < data.length; i += 4) {
        if (data[i] || data[i + 1] || data[i + 2]) nonBlack++;
      }
      for (let i = 0; i < data.length; i += 17) hash = (hash * 31 + data[i]) | 0;
    }
  }
  const overlay = stage.querySelector('[role="status"], [role="alert"]');
  const badge = [...stage.querySelectorAll('div')].map((el) => el.textContent ?? '').find((t) => t.includes('Click to focus') || t.includes('Focused'));
  return {
    pathname: location.pathname,
    demoId: card.getAttribute('data-live-demo'),
    state: card.getAttribute('data-live-demo-state'),
    hostId: host.id,
    hostClientWidth: host.clientWidth,
    hostClientHeight: host.clientHeight,
    canvasWidth: width,
    canvasHeight: height,
    dpr: devicePixelRatio,
    readyAttr,
    focusedAttr,
    focused: canvas ? document.activeElement === canvas : false,
    nonBlack,
    hash,
    overlay: overlay?.textContent ?? null,
    badge: badge ?? null,
    canvasExists: !!canvas,
  };
})()`;

const summary = { checks: [] };
let currentPage = '';
try {
  const debugPortFile = path.join(userDataDir, 'DevToolsActivePort');
  await waitFor(() => fs.existsSync(debugPortFile), 'Chrome DevTools port', 10000);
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
  let loadResolver = null;
  ws.onmessage = (event) => {
    const message = JSON.parse(event.data);
    if (message.id && pending.has(message.id)) {
      const { resolve, reject } = pending.get(message.id);
      pending.delete(message.id);
      if (message.error) reject(new Error(message.error.message));
      else resolve(message);
      return;
    }
    if (message.method === 'Page.loadEventFired' && loadResolver) {
      const resolve = loadResolver;
      loadResolver = null;
      resolve();
    }
    if (message.method === 'Runtime.consoleAPICalled' && message.params.type === 'error') {
      consoleErrors.push(message.params.args.map((arg) => arg.value ?? arg.description ?? '').join(' '));
    }
    if (message.method === 'Runtime.exceptionThrown') {
      exceptions.push(message.params.exceptionDetails.exception?.description ?? message.params.exceptionDetails.text);
    }
    if (message.method === 'Network.loadingFailed') {
      networkFailures.push(`${message.params.requestId}: ${message.params.errorText}`);
    }
  };
  await send('Runtime.enable');
  await send('Page.enable');
  await send('Network.enable');
  await send('Page.bringToFront');
  await send('Emulation.setFocusEmulationEnabled', { enabled: true }).catch(() => {});

  function resetErrors() {
    consoleErrors.length = 0;
    exceptions.length = 0;
    networkFailures.length = 0;
  }

  function takeErrors() {
    const snapshot = {
      consoleErrors: [...consoleErrors],
      exceptions: [...exceptions],
      networkFailures: [...networkFailures],
    };
    resetErrors();
    return snapshot;
  }

  async function navigate(route, demoId) {
    currentPage = route;
    loadResolver = null;
    const loaded = new Promise((resolve) => {
      loadResolver = resolve;
    });
    const navigation = send('Page.navigate', { url: `http://127.0.0.1:${port}${route}` });
    await Promise.race([navigation, sleep(15000)]);
    await Promise.race([loaded, sleep(15000)]);
    const normalizedRoute = route.endsWith('/') ? route.slice(0, -1) : route;
    await waitFor(async () => {
      let info;
      try {
        info = await evaluate(STAGE_INFO);
      } catch {
        return null;
      }
      if (!info) return null;
      const normalizedPath = info.pathname.endsWith('/')
        ? info.pathname.slice(0, -1)
        : info.pathname;
      return info.demoId === demoId && normalizedPath === normalizedRoute ? info : null;
    }, `live demo card for ${demoId} on ${route}`, 15000);
  }

  async function waitDemoReady(id, timeoutMs = 20000) {
    const info = await waitFor(async () => {
      let state;
      try {
        state = await evaluate(STAGE_INFO);
      } catch {
        return null;
      }
      if (!state) return null;
      if (state.state === 'error') {
        throw new Error(
          `${id}: page reported live demo error: ${state.overlay ?? 'unknown error'}`,
        );
      }
      return state.state === 'ready' &&
        state.readyAttr === 'true' &&
        state.overlay === null &&
        state.hash !== null &&
        state.canvasExists
        ? state
        : null;
    }, `${id} data-live-demo-state=ready`, timeoutMs);
    await sleep(250);
    return await evaluate(STAGE_INFO);
  }

  // ---- Every demo in the built manifest: ready state + painted canvas ----
  const results = [];
  for (const demo of manifestDemos) {
    const route = routeById.get(demo.id);
    const record = { id: demo.id, kind: demo.kind, route: route ?? null, ok: false };
    if (!route) {
      record.error = 'no registry browser entry with this entryId';
      console.log(`FAIL ${demo.id}: ${record.error}`);
      results.push(record);
      continue;
    }
    resetErrors();
    try {
      await navigate(route, demo.id);
      const info = await waitDemoReady(demo.id, 20000);
      assert(info.canvasExists, `${demo.id}: canvas missing`);
      assert(info.nonBlack > 100, `${demo.id}: canvas looks blank (${info.nonBlack})`);
      const demoErrors = takeErrors();
      assert(
        demoErrors.consoleErrors.length === 0,
        `${demo.id}: console errors: ${demoErrors.consoleErrors.join(' | ')}`,
      );
      assert(
        demoErrors.exceptions.length === 0,
        `${demo.id}: uncaught exceptions: ${demoErrors.exceptions.join(' | ')}`,
      );
      assert(
        demoErrors.networkFailures.length === 0,
        `${demo.id}: network failures: ${demoErrors.networkFailures.join(' | ')}`,
      );
      record.ok = true;
      record.canvas = [info.canvasWidth, info.canvasHeight];
      record.host = [info.hostClientWidth, info.hostClientHeight];
      record.nonBlack = info.nonBlack;
    } catch (error) {
      record.error = String(error?.message ?? error);
      const demoErrors = takeErrors();
      if (demoErrors.consoleErrors.length) record.consoleErrors = demoErrors.consoleErrors;
      if (demoErrors.exceptions.length) record.exceptions = demoErrors.exceptions;
      if (demoErrors.networkFailures.length) record.networkFailures = demoErrors.networkFailures;
    }
    if (record.ok) {
      console.log(
        `PASS ${record.id} canvas=${record.canvas[0]}x${record.canvas[1]} nonBlack=${record.nonBlack}`,
      );
    } else {
      console.log(`FAIL ${record.id}: ${record.error}`);
    }
    results.push(record);
  }
  summary.results = results;

  // ---- Counter detailed checks (TEA, deferred chunk) ----
  resetErrors();
  await navigate('/docs/examples/core/counter/', 'counter');
  const counterPlacement = await evaluate(`(() => {
    const figure = document.querySelector('figure[data-live-demo]');
    const tabs = document.querySelector('.tabs-container');
    if (!figure) return null;
    return {
      insideTabs: !!(tabs && tabs.contains(figure)),
      beforeTabs: !tabs || !!(figure.compareDocumentPosition(tabs) & Node.DOCUMENT_POSITION_FOLLOWING),
      visibleHeight: figure.getBoundingClientRect().height,
      tabLabels: [...document.querySelectorAll('[role="tab"]')].map((tab) => tab.textContent),
    };
  })()`);
  assert(counterPlacement, 'counter live demo figure missing');
  assert(!counterPlacement.insideTabs && counterPlacement.beforeTabs, 'counter live demo must render above the tabs');
  assert(counterPlacement.visibleHeight > 0, 'counter live demo is not visible by default');
  assert(!counterPlacement.tabLabels.includes('Preview'), `counter should omit Preview tab without a GIF: ${JSON.stringify(counterPlacement.tabLabels)}`);
  summary.checks.push('counter: live demo renders above tabs with no Preview tab when no GIF');
  const counterInitial = await waitDemoReady('counter');
  assert(counterInitial.canvasExists, 'counter canvas missing');
  assert(counterInitial.nonBlack > 1000, `counter canvas looks blank (${counterInitial.nonBlack})`);
  const ids = await evaluate('window.artisanalLiveDemos.ids.slice()');
  const expectedIds = [...manifestDemos.map((demo) => demo.id)].sort();
  assert(
    JSON.stringify([...ids].sort()) === JSON.stringify(expectedIds),
    `dispatcher ids ${JSON.stringify([...ids].sort())} != manifest ids ${JSON.stringify(expectedIds)}`,
  );
  assert(counterInitial.canvasWidth === Math.ceil(counterInitial.hostClientWidth * counterInitial.dpr), `counter canvas width ${counterInitial.canvasWidth} != host ${counterInitial.hostClientWidth}`);
  assert(counterInitial.canvasHeight === Math.ceil(counterInitial.hostClientHeight * counterInitial.dpr), `counter canvas height ${counterInitial.canvasHeight} != host ${counterInitial.hostClientHeight}`);
  summary.counterInitial = {
    canvas: [counterInitial.canvasWidth, counterInitial.canvasHeight],
    host: [counterInitial.hostClientWidth, counterInitial.hostClientHeight],
    nonBlack: counterInitial.nonBlack,
    badge: counterInitial.badge,
    ids,
  };
  summary.checks.push('counter: lazy load, first frame ready, overlay removed, canvas sized from card container');

  // Focus gating: unfocused keys do not change the canvas.
  await pressKey('ArrowUp');
  const counterUnfocused = await evaluate(STAGE_INFO);
  assert(counterUnfocused.hash === counterInitial.hash, 'unfocused ArrowUp changed counter');
  summary.checks.push('counter: keys ignored while unfocused');

  // Click-to-focus through the card/canvas.
  const counterBox = await evaluate(`(() => {
    const card = document.querySelector('figure[data-live-demo]');
    const canvas = card.querySelector('canvas');
    const r = canvas.getBoundingClientRect();
    return {x: r.left + r.width / 2, y: r.top + r.height / 2};
  })()`);
  await send('Input.dispatchMouseEvent', { type: 'mousePressed', x: counterBox.x, y: counterBox.y, button: 'left', clickCount: 1 });
  await send('Input.dispatchMouseEvent', { type: 'mouseReleased', x: counterBox.x, y: counterBox.y, button: 'left', clickCount: 1 });
  await sleep(250);
  const counterFocused = await evaluate(STAGE_INFO);
  assert(counterFocused.focused, 'clicking counter canvas did not focus it');
  assert(counterFocused.badge.includes('Focused'), `badge not focused: ${counterFocused.badge}`);
  // Mouse is enabled for live demos, so the focusing click itself is
  // delivered to the model (counter shows a mouse-events line). The
  // round-trip baseline is therefore the post-click frame, not the
  // pre-click initial frame.
  const counterBaseline = counterFocused;

  await pressKey('ArrowUp');
  const counterUp = await evaluate(STAGE_INFO);
  assert(counterUp.hash !== counterInitial.hash, 'focused ArrowUp did not repaint counter');
  await pressKey('k');
  const counterK = await evaluate(STAGE_INFO);
  assert(counterK.hash !== counterUp.hash, 'focused k did not repaint counter');
  await pressKey('ArrowDown');
  const counterDown = await evaluate(STAGE_INFO);
  assert(counterDown.hash === counterUp.hash, 'ArrowDown did not restore count=1 frame');
  await pressKey('j');
  const counterJ = await evaluate(STAGE_INFO);
  assert(counterJ.hash === counterBaseline.hash, 'j did not restore count=0 frame');
  summary.checks.push('counter: click-to-focus + ArrowUp/k/ArrowDown/j round-trip via canvas hashes');

  // Resize the card container; canvas backing size follows the container.
  await evaluate(`(() => {
    const stage = document.querySelector('figure[data-live-demo] > div');
    stage.style.width = '520px';
    stage.style.height = '260px';
    return true;
  })()`);
  const counterResized = await waitFor(async () => {
    const state = await evaluate(STAGE_INFO);
    if (!state) return null;
    const expectedW = Math.ceil(state.hostClientWidth * state.dpr);
    const expectedH = Math.ceil(state.hostClientHeight * state.dpr);
    return state.canvasWidth === expectedW && state.canvasHeight === expectedH && state.hash !== counterInitial.hash && state.hostClientWidth === 518 ? state : null;
  }, 'counter container resize repaint', 8000);
  summary.counterResized = {canvas: [counterResized.canvasWidth, counterResized.canvasHeight], host: [counterResized.hostClientWidth, counterResized.hostClientHeight]};
  await pressKey('ArrowUp');
  const counterResizedUp = await evaluate(STAGE_INFO);
  assert(counterResizedUp.hash !== counterResized.hash, 'ArrowUp after resize did not repaint');
  await pressKey('ArrowDown');
  const counterResizedDown = await evaluate(STAGE_INFO);
  assert(counterResizedDown.hash === counterResized.hash, 'ArrowDown after resize did not return to baseline');
  await pressKey('ArrowUp');
  const counterKept = await evaluate(STAGE_INFO);
  assert(counterKept.hash === counterResizedUp.hash, 'ArrowUp did not restore count=1 frame');
  summary.checks.push('counter: container resize updates canvas backing size and still accepts keys');

  // Keep-alive: scrolling off-screen must not stop or restart the session.
  await evaluate(`(() => {
    const spacer = document.createElement('div');
    spacer.id = 'verify-spacer';
    spacer.style.height = '3200px';
    document.body.appendChild(spacer);
    window.scrollTo(0, 0);
    return true;
  })()`);
  await sleep(300);
  await evaluate('window.scrollTo(0, 2600)');
  await sleep(500);
  assert(await evaluate('window.scrollY > 0'), 'page did not scroll off-screen');
  const counterOffscreen = await evaluate(STAGE_INFO);
  assert(counterOffscreen.canvasExists && counterOffscreen.readyAttr === 'true', 'off-screen scroll removed counter canvas');
  assert(counterOffscreen.hash === counterKept.hash, `off-screen scroll changed counter state (hash ${counterOffscreen.hash} vs ${counterKept.hash})`);
  summary.checks.push('counter: off-screen scroll keeps session alive and state intact');

  await evaluate('window.scrollTo(0, 0)');
  await sleep(400);
  const counterReturned = await evaluate(STAGE_INFO);
  assert(counterReturned.canvasExists && counterReturned.readyAttr === 'true', 'return scroll removed counter canvas');
  assert(counterReturned.hash === counterKept.hash, `return scroll restarted counter (hash ${counterReturned.hash} vs ${counterKept.hash})`);
  assert(counterReturned.canvasWidth === counterResized.canvasWidth && counterReturned.canvasHeight === counterResized.canvasHeight, 'return scroll changed canvas size');
  summary.checks.push('counter: return scroll preserves the same session and state');

  // Cleanup spacer for next page.
  await evaluate(`(() => { document.getElementById('verify-spacer')?.remove(); return true; })()`);

  // ---- Widgets page (linear_progress_indicator, generated wrapper) ----
  await navigate('/docs/examples/widgets/linear_progress_indicator/', 'linear_progress_indicator');
  const widgetsPlacement = await evaluate(`(() => {
    const figure = document.querySelector('figure[data-live-demo]');
    const tablist = document.querySelector('[role="tablist"]');
    if (!figure || !tablist) return null;
    return {
      insideTabs: !!figure.closest('.tabs-container'),
      beforeTabs: !!(figure.compareDocumentPosition(tablist) & Node.DOCUMENT_POSITION_FOLLOWING),
      visibleHeight: figure.getBoundingClientRect().height,
      tabLabels: [...document.querySelectorAll('[role="tab"]')].map((tab) => tab.textContent),
    };
  })()`);
  assert(widgetsPlacement, 'widgets live demo or tabs missing');
  assert(!widgetsPlacement.insideTabs && widgetsPlacement.beforeTabs, 'widgets live demo must render above the tabs');
  assert(widgetsPlacement.visibleHeight > 0, 'widgets live demo is not visible by default');
  assert(!widgetsPlacement.tabLabels.includes('Preview'), `widgets page should omit the GIF Preview tab: ${JSON.stringify(widgetsPlacement.tabLabels)}`);
  summary.checks.push('widgets: live demo renders above tabs, GIF preview retired');
  const widgetsInitial = await waitDemoReady('linear_progress_indicator');
  assert(widgetsInitial.canvasExists, 'widgets canvas missing');
  assert(widgetsInitial.nonBlack > 500, `widgets canvas looks blank (${widgetsInitial.nonBlack})`);
  summary.widgetsInitial = {
    canvas: [widgetsInitial.canvasWidth, widgetsInitial.canvasHeight],
    host: [widgetsInitial.hostClientWidth, widgetsInitial.hostClientHeight],
    nonBlack: widgetsInitial.nonBlack,
    badge: widgetsInitial.badge,
  };
  summary.checks.push('widgets: generated wrapper loads WidgetApp and paints first frame');

  const widgetsBox = await evaluate(`(() => {
    const card = document.querySelector('figure[data-live-demo]');
    const canvas = card.querySelector('canvas');
    const r = canvas.getBoundingClientRect();
    return {x: r.left + r.width / 2, y: r.top + r.height / 2};
  })()`);
  await send('Input.dispatchMouseEvent', { type: 'mousePressed', x: widgetsBox.x, y: widgetsBox.y, button: 'left', clickCount: 1 });
  await send('Input.dispatchMouseEvent', { type: 'mouseReleased', x: widgetsBox.x, y: widgetsBox.y, button: 'left', clickCount: 1 });
  await sleep(250);
  const widgetsFocused = await evaluate(STAGE_INFO);
  assert(widgetsFocused.focused, 'clicking widgets canvas did not focus it');
  const widgetsBaseline = widgetsFocused;
  await pressKey('=');
  const widgetsPlus = await evaluate(STAGE_INFO);
  assert(widgetsPlus.hash !== widgetsInitial.hash, 'pressing = did not repaint widgets demo');
  await pressKey('-');
  const widgetsMinus = await evaluate(STAGE_INFO);
  // The indeterminate indicator animates continuously, so exact frame
  // hashes never repeat; compare painted-pixel counts within tolerance
  // plus inequality with the changed (+) frame.
  assert(widgetsMinus.hash !== widgetsPlus.hash, 'pressing - did not repaint widgets demo');
  assert(Math.abs(widgetsMinus.nonBlack - widgetsBaseline.nonBlack) <= Math.max(4, widgetsBaseline.nonBlack * 0.03), 'pressing - did not restore widgets baseline');
  summary.checks.push('widgets: click-to-focus + = / - round-trip updates progress value');

  // Keep-alive on off-screen scroll for widgets too.
  await pressKey('=');
  const widgetsKept = await evaluate(STAGE_INFO);
  assert(widgetsKept.hash !== widgetsInitial.hash, 'pressing = did not set a distinct widgets state');
  await evaluate(`(() => {
    const spacer = document.createElement('div');
    spacer.id = 'verify-spacer';
    spacer.style.height = '3200px';
    document.body.appendChild(spacer);
    window.scrollTo(0, 2600);
    return true;
  })()`);
  await sleep(500);
  assert(await evaluate('window.scrollY > 0'), 'widgets page did not scroll off-screen');
  const widgetsOffscreen = await evaluate(STAGE_INFO);
  assert(widgetsOffscreen.canvasExists && widgetsOffscreen.readyAttr === 'true', 'off-screen scroll removed widgets canvas');
  assert(Math.abs(widgetsOffscreen.nonBlack - widgetsKept.nonBlack) <= Math.max(4, widgetsKept.nonBlack * 0.03), `off-screen scroll changed widgets state (nonBlack ${widgetsOffscreen.nonBlack} vs ${widgetsKept.nonBlack})`);
  await evaluate('window.scrollTo(0, 0)');
  await sleep(400);
  const widgetsReturned = await evaluate(STAGE_INFO);
  assert(widgetsReturned.canvasExists && Math.abs(widgetsReturned.nonBlack - widgetsKept.nonBlack) <= Math.max(4, widgetsKept.nonBlack * 0.03), 'return scroll restarted widgets demo');
  summary.checks.push('widgets: off-screen scroll keeps session alive and state intact');

  assert(consoleErrors.length === 0, 'console errors: ' + consoleErrors.join(' | '));
  assert(exceptions.length === 0, 'uncaught exceptions: ' + exceptions.join(' | '));
  assert(networkFailures.length === 0, 'network failures: ' + networkFailures.join(' | '));
  summary.checks.push('no console errors, uncaught exceptions, or failed network requests');

  const failedDemos = results.filter((record) => !record.ok);
  const payload = {
    ok: failedDemos.length === 0,
    ...summary,
    failed: failedDemos.map((record) => record.id),
  };
  if (failedDemos.length > 0) {
    console.log(JSON.stringify(payload, null, 2));
    await cleanup();
    process.exit(1);
  }
  console.log(JSON.stringify(payload, null, 2));
  await cleanup();
  process.exit(0);
} catch (error) {
  console.error(JSON.stringify({ ok: false, page: currentPage, error: String(error), summary, consoleErrors, exceptions, networkFailures }, null, 2));
  await cleanup();
  process.exit(1);
}
