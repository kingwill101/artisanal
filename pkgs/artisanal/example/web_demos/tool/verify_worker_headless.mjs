// Dependency-free end-to-end check for the Worker-hosted browser demo.
//
// Serves build/web over a local static HTTP server, launches headless Chrome
// via the DevTools protocol, and verifies worker.html: worker first-frame ready
// signal, container sizing, focus-scoped keyboard/paste/wheel behavior,
// container resize, stop/restart lifecycle (Worker terminate), q exit, and
// absence of errors. Pixel readback is unavailable because the canvas context
// lives in the Worker, so repaint checks compare deterministic screenshots.
//
// Usage: node tool/verify_worker_headless.mjs
// Set CHROME_BIN to override the browser binary.
import http from 'node:http';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import crypto from 'node:crypto';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const exampleDir = path.resolve(fileURLToPath(new URL('..', import.meta.url)));
const webRoot = path.join(exampleDir, 'build', 'web');

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.mjs': 'text/javascript; charset=utf-8',
  '.wasm': 'application/wasm',
  '.map': 'application/json',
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

if (!fs.existsSync(path.join(webRoot, 'worker.html'))) {
  console.error('Missing build/web/worker.html. Run tool/build.sh first.');
  process.exit(1);
}

const server = http.createServer((req, res) => {
  const urlPath = decodeURIComponent(new URL(req.url ?? '/', 'http://localhost').pathname);
  const requested = urlPath === '/' ? '/index.html' : urlPath;
  const file = path.resolve(webRoot, '.' + requested);
  if (file !== webRoot && !file.startsWith(webRoot + path.sep)) {
    res.writeHead(403);
    res.end('Forbidden');
    return;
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
const serverPort = server.address().port;

const chrome = findChrome();
if (!chrome) {
  console.error('No Chrome/Chromium found. Set CHROME_BIN and retry.');
  server.close();
  process.exit(2);
}

const userDataDir = fs.mkdtempSync(path.join(os.tmpdir(), 'artisanal-worker-demo-'));
const chromeProcess = spawn(chrome, [
  '--headless=new',
  '--disable-gpu',
  '--no-first-run',
  '--no-default-browser-check',
  '--remote-debugging-port=0',
  `--user-data-dir=${userDataDir}`,
  '--window-size=900,700',
  '--hide-scrollbars',
  'about:blank',
], { stdio: 'ignore' });

const consoleErrors = [];
const exceptions = [];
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

async function waitFor(predicate, description, timeoutMs = 8000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    if (await predicate()) return;
    await sleep(50);
  }
  throw new Error('Timed out waiting for ' + description);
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
  const code = special ? special.code : (isSpecial ? key : 'Key' + key.toUpperCase());
  const keyCode = special ? special.keyCode : (isSpecial ? 0 : key.toUpperCase().charCodeAt(0));
  const base = {
    key,
    code,
    windowsVirtualKeyCode: keyCode,
    nativeVirtualKeyCode: keyCode,
    modifiers,
  };
  await send('Input.dispatchKeyEvent', { type: 'rawKeyDown', ...base });
  await send('Input.dispatchKeyEvent', { type: 'keyUp', ...base });
  await sleep(200);
}

async function captureScreenshot() {
  const response = await send('Page.captureScreenshot', { format: 'png' });
  return response.result?.data ?? '';
}

async function screenshotHash() {
  return crypto.createHash('sha256').update(await captureScreenshot()).digest('hex');
}

function pngDimensions(base64) {
  const buffer = Buffer.from(base64.slice(0, 33), 'base64');
  if (buffer.length >= 24 && buffer.toString('ascii', 12, 16) === 'IHDR') {
    return { width: buffer.readUInt32BE(16), height: buffer.readUInt32BE(20) };
  }
  return null;
}

const GEOMETRY_EXPR = `(() => {
  const canvas = document.querySelector('#demo canvas');
  const demo = document.getElementById('demo');
  if (!canvas || !demo) return null;
  const rect = canvas.getBoundingClientRect();
  return {
    parentId: canvas.parentElement?.id ?? '',
    width: rect.width,
    height: rect.height,
    cssWidth: canvas.style.width,
    cssHeight: canvas.style.height,
    demoClientWidth: demo.clientWidth,
    demoClientHeight: demo.clientHeight,
    readyAttr: canvas.getAttribute('data-artisanal-ready'),
    focusedAttr: canvas.getAttribute('data-artisanal-focused'),
    focused: document.activeElement === canvas,
  };
})()`;

const summary = { checks: [] };
try {
  const debugPortFile = path.join(userDataDir, 'DevToolsActivePort');
  await waitFor(() => fs.existsSync(debugPortFile), 'Chrome DevTools port', 8000);
  const debugPort = fs.readFileSync(debugPortFile, 'utf8').split('\n')[0].trim();

  let target;
  for (let attempt = 0; attempt < 50 && !target; attempt++) {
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
  await send('Page.navigate', { url: `http://127.0.0.1:${serverPort}/worker.html` });

  await waitFor(async () => {
    return await evaluate(`(() => {
      const canvas = document.querySelector('#demo canvas');
      return !!canvas
        && canvas.getAttribute('data-artisanal-ready') === 'true'
        && !document.getElementById('loading');
    })()`);
  }, 'worker first frame ready signal / loading overlay removal');
  await sleep(200);

  assert((await evaluate('window.counterDemo.ready().then(() => true)')) === true, 'worker ready future did not resolve');
  assert((await evaluate('window.counterDemo.isReady()')) === true, 'worker handle isReady false after ready');

  const initialGeometry = await evaluate(GEOMETRY_EXPR);
  assert(initialGeometry, 'worker canvas missing');
  assert(initialGeometry.parentId === 'demo', `worker canvas mounted in #${initialGeometry.parentId}`);
  assert(initialGeometry.readyAttr === 'true', 'missing data-artisanal-ready');
  assert(initialGeometry.width === initialGeometry.demoClientWidth, `worker canvas width ${initialGeometry.width} != container content ${initialGeometry.demoClientWidth}`);
  assert(initialGeometry.height === initialGeometry.demoClientHeight, `worker canvas height ${initialGeometry.height} != container content ${initialGeometry.demoClientHeight}`);
  const initialShot = await screenshotHash();
  summary.initial = {
    width: initialGeometry.width,
    height: initialGeometry.height,
  };
  summary.checks.push('worker first frame ready signal; canvas sized from container, not window');

  // Focus is required; unfocused keys must not repaint or be prevented.
  await evaluate(`(() => {
    window.__probe = { docKeys: [], canvasKeys: [] };
    const canvas = document.querySelector('#demo canvas');
    document.addEventListener('keydown', (event) => {
      window.__probe.docKeys.push({ key: event.key, prevented: event.defaultPrevented });
    });
    canvas.addEventListener('keydown', (event) => {
      window.__probe.canvasKeys.push({ key: event.key, prevented: event.defaultPrevented });
    });
    return true;
  })()`);
  assert((await evaluate('window.counterDemo.isFocused()')) === false, 'worker host should not autofocus by default');
  await pressKey('ArrowUp');
  await pressKey(' ');
  const unfocusedProbe = await evaluate('window.__probe');
  assert(unfocusedProbe.docKeys.length === 2, `expected 2 unfocused key events, got ${JSON.stringify(unfocusedProbe.docKeys)}`);
  assert(unfocusedProbe.docKeys.every((entry) => entry.prevented === false), 'unfocused key was preventDefaulted');
  assert((await screenshotHash()) === initialShot, 'unfocused key repainted the worker canvas');
  summary.checks.push('unfocused keys are not prevented and do not repaint');

  // Click-to-focus; click is not forwarded to mouse mode because mouse defaults false.
  const center = await evaluate(`(() => {
    const r = document.querySelector('#demo canvas').getBoundingClientRect();
    return { x: r.left + r.width / 2, y: r.top + r.height / 2 };
  })()`);
  await send('Input.dispatchMouseEvent', { type: 'mousePressed', x: center.x, y: center.y, button: 'left', clickCount: 1 });
  await send('Input.dispatchMouseEvent', { type: 'mouseReleased', x: center.x, y: center.y, button: 'left', clickCount: 1 });
  await sleep(200);
  const focusedGeometry = await evaluate(GEOMETRY_EXPR);
  assert(focusedGeometry.focused, 'clicking worker canvas did not focus it');
  assert(focusedGeometry.focusedAttr === 'true', 'missing data-artisanal-focused');
  assert((await evaluate('window.counterDemo.isFocused()')) === true, 'worker handle isFocused false after click');

  const focusedBase = await screenshotHash();
  await pressKey('ArrowUp');
  const afterUp = await screenshotHash();
  assert(afterUp !== focusedBase, 'ArrowUp did not repaint the worker canvas');
  const canvasKeys = await evaluate('window.__probe.canvasKeys');
  assert(canvasKeys.some((entry) => entry.key === 'ArrowUp' && entry.prevented === true), `focused worker key was not preventDefaulted: ${JSON.stringify(canvasKeys)}`);
  await pressKey('k');
  const afterK = await screenshotHash();
  assert(afterK !== afterUp, 'k did not repaint the worker canvas');
  await pressKey('ArrowDown');
  const afterDown = await screenshotHash();
  assert(afterDown === afterUp, 'ArrowDown did not return to the count=1 frame');
  await pressKey('j');
  const afterJ = await screenshotHash();
  await pressKey('ArrowUp');
  const againUp = await screenshotHash();
  assert(againUp === afterUp, 'ArrowUp did not reproduce count=1 after reset');
  await pressKey('ArrowDown');
  const againDown = await screenshotHash();
  assert(againDown === afterJ, 'ArrowDown did not return to the count=0 focused frame');
  summary.checks.push('click-to-focus, focused input round-trips, and key preventDefault');

  // blur()/focus() gating through the handle. Screenshot hashes include the
  // canvas focus ring, so capture per-focus-state baselines.
  await evaluate('window.counterDemo.blur()');
  await sleep(100);
  assert((await evaluate('window.counterDemo.isFocused()')) === false, 'handle.blur() did not blur worker canvas');
  const blurredBase = await screenshotHash();
  await pressKey('ArrowUp');
  assert((await screenshotHash()) === blurredBase, 'keys still repaint after worker blur');
  await evaluate('window.counterDemo.focus()');
  await sleep(100);
  assert((await evaluate('window.counterDemo.isFocused()')) === true, 'handle.focus() did not focus worker canvas');
  const focusBase = await screenshotHash();
  await pressKey('ArrowUp');
  const focusUp = await screenshotHash();
  assert(focusUp !== focusBase, 'ArrowUp after worker focus() did not repaint');
  await pressKey('ArrowDown');
  assert((await screenshotHash()) === focusBase, 'ArrowDown after worker focus() did not restore count=0');
  summary.checks.push('blur()/focus() gate worker keyboard capture and restore input');

  // Wheel not captured by default; focused paste intercepted and forwarded.
  const wheelResult = await evaluate(`(() => {
    const canvas = document.querySelector('#demo canvas');
    const event = new WheelEvent('wheel', { deltaY: 120, bubbles: true, cancelable: true });
    const notCanceled = canvas.dispatchEvent(event);
    return { notCanceled, prevented: event.defaultPrevented };
  })()`);
  assert(wheelResult.notCanceled === true && wheelResult.prevented === false, `worker wheel was captured without mouse option: ${JSON.stringify(wheelResult)}`);
  const pasteResult = await evaluate(`(() => {
    const canvas = document.querySelector('#demo canvas');
    const data = new DataTransfer();
    data.setData('text/plain', 'pasted worker text');
    const event = new ClipboardEvent('paste', { clipboardData: data, bubbles: true, cancelable: true });
    const notCanceled = canvas.dispatchEvent(event);
    return { notCanceled, prevented: event.defaultPrevented };
  })()`);
  assert(pasteResult.notCanceled === false && pasteResult.prevented === true, `worker focused paste not intercepted: ${JSON.stringify(pasteResult)}`);
  assert((await screenshotHash()) === focusBase, 'worker paste changed counter state unexpectedly');
  summary.checks.push('wheel not captured by default; focused paste intercepted and forwarded');

  // Container resize via ResizeObserver -> Worker OffscreenCanvas + repaint.
  const beforeResize = await screenshotHash();
  await evaluate(`(() => {
    const demo = document.getElementById('demo');
    demo.style.width = '520px';
    demo.style.height = '300px';
    return true;
  })()`);
  await waitFor(async () => {
    const info = await evaluate(GEOMETRY_EXPR);
    return info && info.width === info.demoClientWidth && info.height === info.demoClientHeight
      && info.demoClientWidth === 518 && info.demoClientHeight === 298;
  }, 'worker container resize to update canvas CSS size');
  await sleep(250);
  const resizedGeometry = await evaluate(GEOMETRY_EXPR);
  assert(resizedGeometry.width === 518 && resizedGeometry.height === 298, `worker canvas rect ${resizedGeometry.width}x${resizedGeometry.height} != 518x298`);
  const resizedShot = await screenshotHash();
  assert(resizedShot !== beforeResize, 'worker resize did not repaint the canvas');

  await evaluate('window.counterDemo.blur()');
  await sleep(100);
  const resizedUnfocused = await screenshotHash();
  await evaluate('window.counterDemo.focus()');
  await sleep(80);
  const resizedBase = await screenshotHash();
  await pressKey('ArrowUp');
  const resizedUp = await screenshotHash();
  assert(resizedUp !== resizedBase, 'ArrowUp after worker resize did not repaint');
  await pressKey('ArrowDown');
  assert((await screenshotHash()) === resizedBase, 'ArrowDown after worker resize did not return to baseline');
  await pressKey('ArrowUp');
  const resizedUpAgain = await screenshotHash();
  assert(resizedUpAgain === resizedUp, 'worker count=1 frame not reproducible after resize');
  await pressKey('ArrowDown');
  summary.checks.push('container resize updates worker viewport and input still works');

  // stop() terminates the Worker, detaches listeners, and removes the canvas.
  await evaluate('window.counterDemo.stop()');
  const exitedAfterStop = await evaluate('window.counterDemo.exited().then(() => true)');
  assert(exitedAfterStop === true, 'exited future did not resolve after worker stop()');
  assert((await evaluate('document.querySelector("#demo canvas") === null')), 'worker stop() did not remove canvas');
  assert((await evaluate('window.counterDemo.isFocused()')) === false, 'worker isFocused true after stop()');
  const stoppedShot = await screenshotHash();
  await pressKey('ArrowUp');
  assert((await screenshotHash()) === stoppedShot, 'keys after worker stop() changed the page');
  summary.checks.push('stop() terminates worker, removes canvas, detaches listeners, resolves exited');

  // Restart creates a fresh Worker/canvas and fresh count=0 state.
  await evaluate('window.counterDemo.start()');
  await waitFor(async () => {
    return await evaluate(`(() => {
      const canvas = document.querySelector('#demo canvas');
      return !!canvas && canvas.getAttribute('data-artisanal-ready') === 'true';
    })()`);
  }, 'restarted worker ready');
  await sleep(200);
  const restartedGeometry = await evaluate(GEOMETRY_EXPR);
  assert(restartedGeometry, 'worker canvas missing after restart');
  assert(restartedGeometry.width === 518 && restartedGeometry.height === 298, 'restarted worker canvas size differs');
  const restartedShot = await screenshotHash();
  assert(restartedShot === resizedUnfocused, 'restarted worker did not start from a fresh count=0 unfocused frame');
  await evaluate('window.counterDemo.focus()');
  await sleep(80);
  const restartedBase = await screenshotHash();
  await pressKey('ArrowUp');
  const restartedUp = await screenshotHash();
  assert(restartedUp !== restartedBase, 'restarted worker did not repaint on ArrowUp');
  await pressKey('ArrowDown');
  assert((await screenshotHash()) === restartedBase, 'restarted worker did not return to count=0');
  summary.checks.push('start() creates a fresh worker/canvas state without duplicate listeners');

  // Model-initiated quit (q) tears down main-thread canvas and resolves exited.
  await pressKey('q');
  await waitFor(async () => (await evaluate('document.querySelector("#demo canvas") === null')), 'worker canvas removal after q quit');
  assert((await evaluate('window.counterDemo.exited().then(() => true)')) === true, 'exited future did not resolve after worker q quit');
  await pressKey('ArrowUp');
  summary.checks.push('q quits the worker program via exit message, removes canvas, resolves exited');

  // 9. Worker mouse mode: click/drag/wheel forwarded to the Worker program.
  await send('Page.navigate', { url: `http://127.0.0.1:${serverPort}/worker.html?mouse=1` });
  await waitFor(async () => {
    return await evaluate(`(() => {
      const canvas = document.querySelector('#demo canvas');
      return !!canvas && canvas.getAttribute('data-artisanal-ready') === 'true';
    })()`);
  }, 'worker mouse-mode ready');
  await sleep(180);
  await evaluate('window.counterDemo.focus()');
  await sleep(100);
  const mouseBase = await screenshotHash();
  const mouseCenter = await evaluate(`(() => {
    const r = document.querySelector('#demo canvas').getBoundingClientRect();
    return { x: r.left + r.width / 2, y: r.top + r.height / 2 };
  })()`);
  await send('Input.dispatchMouseEvent', { type: 'mousePressed', x: mouseCenter.x, y: mouseCenter.y, button: 'left', clickCount: 1 });
  await send('Input.dispatchMouseEvent', { type: 'mouseReleased', x: mouseCenter.x, y: mouseCenter.y, button: 'left', clickCount: 1 });
  await sleep(250);
  const afterClick = await screenshotHash();
  assert(afterClick !== mouseBase, 'mouse click was not forwarded to the Worker model');
  const mouseLine = await evaluate(`(() => {
    const canvas = document.querySelector('#demo canvas');
    return { focusedAttr: canvas.getAttribute('data-artisanal-focused') };
  })()`);
  assert(mouseLine.focusedAttr === 'true', 'mouse-mode canvas lost focus attribute');

  await send('Input.dispatchMouseEvent', { type: 'mousePressed', x: mouseCenter.x, y: mouseCenter.y, button: 'left', clickCount: 1 });
  await send('Input.dispatchMouseEvent', { type: 'mouseMoved', x: mouseCenter.x + 24, y: mouseCenter.y + 16, button: 'left', buttons: 1 });
  await send('Input.dispatchMouseEvent', { type: 'mouseReleased', x: mouseCenter.x + 24, y: mouseCenter.y + 16, button: 'left', clickCount: 1 });
  await sleep(250);
  const afterDrag = await screenshotHash();
  assert(afterDrag !== afterClick, 'mouse drag was not forwarded to the Worker model');

  await send('Input.dispatchMouseEvent', {
    type: 'mouseWheel',
    x: mouseCenter.x,
    y: mouseCenter.y,
    deltaX: 0,
    deltaY: 120,
  });
  await sleep(250);
  const afterWheel = await screenshotHash();
  assert(afterWheel !== afterDrag, 'mouse wheel was not forwarded to the Worker model');

  const focusedWheel = await evaluate(`(() => {
    const canvas = document.querySelector('#demo canvas');
    const event = new WheelEvent('wheel', { deltaY: 120, bubbles: true, cancelable: true, clientX: 20, clientY: 20 });
    const notCanceled = canvas.dispatchEvent(event);
    return { notCanceled, prevented: event.defaultPrevented };
  })()`);
  assert(focusedWheel.notCanceled === false && focusedWheel.prevented === true, `focused mouse-mode wheel was not captured: ${JSON.stringify(focusedWheel)}`);
  await sleep(200);
  const afterSyntheticWheel = await screenshotHash();
  assert(afterSyntheticWheel !== afterWheel, 'synthetic focused wheel did not reach the Worker model');

  await evaluate('window.counterDemo.blur()');
  await sleep(80);
  const unfocusedWheel = await evaluate(`(() => {
    const canvas = document.querySelector('#demo canvas');
    const event = new WheelEvent('wheel', { deltaY: 120, bubbles: true, cancelable: true, clientX: 20, clientY: 20 });
    const notCanceled = canvas.dispatchEvent(event);
    return { notCanceled, prevented: event.defaultPrevented };
  })()`);
  assert(unfocusedWheel.notCanceled === true && unfocusedWheel.prevented === false, `blurred mouse-mode wheel was captured: ${JSON.stringify(unfocusedWheel)}`);
  summary.checks.push('mouse:true forwards click/drag/wheel to Worker model and gates wheel on focus');

  // 10. Device-pixel-ratio 2 emulation before load: worker still sizes from the
  // container CSS box and repaints through a DPR-2 backing store.
  await send('Emulation.setDeviceMetricsOverride', {
    width: 900,
    height: 700,
    deviceScaleFactor: 2,
    mobile: false,
  });
  await send('Page.navigate', { url: `http://127.0.0.1:${serverPort}/worker.html` });
  await waitFor(async () => {
    return await evaluate(`(() => {
      const canvas = document.querySelector('#demo canvas');
      return !!canvas && canvas.getAttribute('data-artisanal-ready') === 'true';
    })()`);
  }, 'worker DPR=2 ready');
  await sleep(200);
  const dprValue = await evaluate('devicePixelRatio');
  assert(dprValue === 2, 'CDP DPR=2 emulation did not take effect');
  const dprGeometry = await evaluate(GEOMETRY_EXPR);
  assert(dprGeometry, 'DPR=2 worker canvas missing');
  assert(
    dprGeometry.width === dprGeometry.demoClientWidth && dprGeometry.height === dprGeometry.demoClientHeight,
    `DPR=2 canvas CSS size ${dprGeometry.width}x${dprGeometry.height} != container ${dprGeometry.demoClientWidth}x${dprGeometry.demoClientHeight}`,
  );
  await evaluate('window.counterDemo.focus()');
  await sleep(100);
  const dprPng = pngDimensions(await captureScreenshot());
  const dprBase = await screenshotHash();
  await pressKey('ArrowUp');
  const dprUp = await screenshotHash();
  assert(dprUp !== dprBase, 'DPR=2 ArrowUp did not repaint the worker canvas');
  await pressKey('ArrowDown');
  assert((await screenshotHash()) === dprBase, 'DPR=2 ArrowDown did not return to baseline');
  summary.dpr2 = {
    devicePixelRatio: dprValue,
    cssWidth: dprGeometry.width,
    cssHeight: dprGeometry.height,
    screenshotWidth: dprPng?.width ?? null,
    screenshotHeight: dprPng?.height ?? null,
  };
  summary.checks.push('devicePixelRatio=2 emulation: worker sizes from container CSS box and repaints round-trip');
  await send('Emulation.clearDeviceMetricsOverride');
  await sleep(150);

  assert(consoleErrors.length === 0, 'console errors: ' + consoleErrors.join(' | '));
  assert(exceptions.length === 0, 'uncaught exceptions: ' + exceptions.join(' | '));
  summary.checks.push('no console errors or uncaught exceptions');

  console.log(JSON.stringify({ ok: true, ...summary }, null, 2));
  await cleanup();
  process.exit(0);
} catch (error) {
  console.error(JSON.stringify({ ok: false, error: String(error), summary, consoleErrors, exceptions }, null, 2));
  await cleanup();
  process.exit(1);
}
