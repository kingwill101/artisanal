// Dependency-free end-to-end check for the browser counter demo.
//
// Serves build/web over a local static HTTP server, launches headless Chrome
// via the DevTools protocol, then verifies the scoped browser host:
// container sizing, first-frame ready signal, focus-scoped keyboard capture,
// resize via the container, start/stop/restart, and teardown. Requires Node
// 22+ (for built-in WebSocket/fetch) and Chrome.
//
// Usage: node tool/verify_headless.mjs [--keep-open]
// Set CHROME_BIN to override the browser binary.
import http from 'node:http';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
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

if (!fs.existsSync(path.join(webRoot, 'index.html'))) {
  console.error('Missing build/web/index.html. Run tool/build.sh first.');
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

const userDataDir = fs.mkdtempSync(path.join(os.tmpdir(), 'artisanal-web-demo-'));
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

async function waitFor(predicate, description, timeoutMs = 4000) {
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
  Home: { code: 'Home', keyCode: 36 },
  End: { code: 'End', keyCode: 35 },
  PageUp: { code: 'PageUp', keyCode: 33 },
  PageDown: { code: 'PageDown', keyCode: 34 },
  Insert: { code: 'Insert', keyCode: 45 },
  Delete: { code: 'Delete', keyCode: 46 },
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

const HASH_EXPR = `(() => {
  const canvas = document.querySelector('#demo canvas');
  const demo = document.getElementById('demo');
  if (!canvas || !demo) return null;
  const data = canvas.getContext('2d').getImageData(0, 0, canvas.width, canvas.height).data;
  let hash = 0;
  let nonBlack = 0;
  for (let i = 0; i < data.length; i += 4) {
    if (data[i] || data[i + 1] || data[i + 2]) nonBlack++;
  }
  for (let i = 0; i < data.length; i += 17) {
    hash = (hash * 31 + data[i]) | 0;
  }
  return {
    hash,
    nonBlack,
    width: canvas.width,
    height: canvas.height,
    cssWidth: canvas.style.width,
    cssHeight: canvas.style.height,
    demoClientWidth: demo.clientWidth,
    demoClientHeight: demo.clientHeight,
    innerWidth,
    innerHeight,
    dpr: devicePixelRatio,
    readyAttr: canvas.getAttribute('data-artisanal-ready'),
    focused: document.activeElement === canvas,
    focusedAttr: canvas.getAttribute('data-artisanal-focused'),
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
  // Headless Chrome can mark the page hidden after synthetic key input, which
  // pauses rAF/ResizeObserver delivery. Focus emulation keeps the page active.
  await send('Emulation.setFocusEmulationEnabled', { enabled: true }).catch(() => {});
  await send('Page.navigate', { url: `http://127.0.0.1:${serverPort}/` });

  // 1. Ready signal and container-based sizing.
  await waitFor(async () => {
    return await evaluate(`(() => {
      const canvas = document.querySelector('#demo canvas');
      return !!canvas
        && canvas.getAttribute('data-artisanal-ready') === 'true'
        && !document.getElementById('loading');
    })()`);
  }, 'first frame ready signal / loading overlay removal');
  await sleep(150);

  const readyResult = await evaluate('window.counterDemo.ready().then(() => true)');
  assert(readyResult === true, 'ready future did not resolve');

  const initial = await evaluate(HASH_EXPR);
  assert(initial, 'canvas missing');
  assert(initial.readyAttr === 'true', 'canvas missing data-artisanal-ready');
  assert(initial.nonBlack > 1000, `canvas looks blank (${initial.nonBlack} non-black pixels)`);
  const expectedWidth = Math.ceil(initial.demoClientWidth * initial.dpr);
  const expectedHeight = Math.ceil(initial.demoClientHeight * initial.dpr);
  assert(
    initial.width === expectedWidth && initial.height === expectedHeight,
    `canvas backing size ${initial.width}x${initial.height} does not match container ${expectedWidth}x${expectedHeight}`,
  );
  assert(
    initial.width !== Math.ceil(initial.innerWidth * initial.dpr),
    `canvas is still sized to the window (${initial.width} vs ${initial.innerWidth})`,
  );
  summary.initial = {
    width: initial.width,
    height: initial.height,
    demoWidth: initial.demoClientWidth,
    demoHeight: initial.demoClientHeight,
    innerWidth: initial.innerWidth,
    nonBlack: initial.nonBlack,
  };
  summary.checks.push('first frame ready signal; canvas sized from container, not window');

  // 2. Focus scoping: page keys are not prevented and do not reach the model
  // until the canvas is clicked/focused.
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

  assert((await evaluate('window.counterDemo.isFocused()')) === false, 'host should not autofocus by default');
  assert((await evaluate('document.activeElement === document.querySelector("#demo canvas")')) === false, 'canvas focused before click');

  await pressKey('ArrowUp');
  await pressKey(' ');
  await pressKey('PageDown');

  const unfocusedProbe = await evaluate('window.__probe');
  assert(unfocusedProbe.docKeys.length === 3, `expected 3 unfocused key events, got ${JSON.stringify(unfocusedProbe.docKeys)}`);
  assert(
    unfocusedProbe.docKeys.every((entry) => entry.prevented === false),
    `unfocused page keys were preventDefaulted: ${JSON.stringify(unfocusedProbe.docKeys)}`,
  );
  const afterUnfocused = await evaluate(HASH_EXPR);
  assert(afterUnfocused.hash === initial.hash, 'unfocused keys changed the canvas');
  summary.checks.push('unfocused ArrowUp/Space/PageDown are not preventDefaulted and do not repaint');

  // Click-to-focus.
  const center = await evaluate(`(() => {
    const r = document.querySelector('#demo canvas').getBoundingClientRect();
    return { x: r.left + r.width / 2, y: r.top + r.height / 2 };
  })()`);
  await send('Input.dispatchMouseEvent', { type: 'mousePressed', x: center.x, y: center.y, button: 'left', clickCount: 1 });
  await send('Input.dispatchMouseEvent', { type: 'mouseReleased', x: center.x, y: center.y, button: 'left', clickCount: 1 });
  await sleep(200);

  const focused = await evaluate(HASH_EXPR);
  assert(focused.focused, 'clicking the canvas did not focus it');
  assert(focused.focusedAttr === 'true', 'focused attribute missing');
  assert((await evaluate('window.counterDemo.isFocused()')) === true, 'handle.isFocused false after click');
  summary.checks.push('click-to-focus focuses the canvas and marks data-artisanal-focused');

  // Focused keyboard input + defaultPrevented evidence.
  await pressKey('ArrowUp');
  const afterUp = await evaluate(HASH_EXPR);
  assert(afterUp.hash !== initial.hash, 'ArrowUp did not repaint the canvas');
  const afterUpProbe = await evaluate('window.__probe.canvasKeys');
  assert(
    afterUpProbe.some((entry) => entry.key === 'ArrowUp' && entry.prevented === true),
    `focused key was not preventDefaulted: ${JSON.stringify(afterUpProbe)}`,
  );

  await pressKey('k');
  const afterK = await evaluate(HASH_EXPR);
  assert(afterK.hash !== afterUp.hash, 'k did not repaint the canvas');

  await pressKey('ArrowDown');
  const afterDown = await evaluate(HASH_EXPR);
  assert(afterDown.hash === afterUp.hash, 'ArrowDown did not return to the count=1 frame');

  await pressKey('j');
  const afterJ = await evaluate(HASH_EXPR);
  assert(afterJ.hash === initial.hash, 'j did not return to the count=0 frame');
  summary.checks.push('focused input round-trips (ArrowUp/k/ArrowDown/j) and is preventDefaulted');

  // Synthetic cancellable keyboard event proves the handler cancels when
  // focused (returns false from dispatchEvent). ArrowUp bumps count to 1;
  // ArrowDown returns to the count=0 baseline.
  const syntheticCancel = await evaluate(`(() => {
    const canvas = document.querySelector('#demo canvas');
    const event = new KeyboardEvent('keydown', {
      key: 'ArrowUp',
      code: 'ArrowUp',
      bubbles: true,
      cancelable: true,
    });
    const notCanceled = canvas.dispatchEvent(event);
    return { notCanceled, prevented: event.defaultPrevented };
  })()`);
  assert(syntheticCancel.notCanceled === false && syntheticCancel.prevented === true, `synthetic focused key was not canceled: ${JSON.stringify(syntheticCancel)}`);
  assert((await evaluate(HASH_EXPR)).hash === afterUp.hash, 'synthetic ArrowUp did not increment count');
  await pressKey('ArrowDown');
  assert((await evaluate(HASH_EXPR)).hash === initial.hash, 'ArrowDown did not restore count=0');

  // 3. blur()/focus() handle API.
  await evaluate('window.counterDemo.blur()');
  await sleep(100);
  const blurred = await evaluate(HASH_EXPR);
  assert(blurred.focused === false, 'handle.blur() did not blur canvas');
  assert(blurred.focusedAttr === null, 'focused attribute not cleared on blur');
  assert((await evaluate('window.counterDemo.isFocused()')) === false, 'handle.isFocused true after blur');

  await pressKey('ArrowUp');
  const afterBlurredKey = await evaluate(HASH_EXPR);
  assert(afterBlurredKey.hash === initial.hash, 'keys still reach the model after blur');
  const blurredProbe = await evaluate('window.__probe.docKeys');
  assert(
    blurredProbe.at(-1)?.key === 'ArrowUp' && blurredProbe.at(-1)?.prevented === false,
    `key after blur was preventDefaulted: ${JSON.stringify(blurredProbe.at(-1))}`,
  );

  await evaluate('window.counterDemo.focus()');
  await sleep(100);
  assert((await evaluate(HASH_EXPR)).focused === true, 'handle.focus() did not focus the canvas');
  await pressKey('ArrowUp');
  assert((await evaluate(HASH_EXPR)).hash === afterUp.hash, 'ArrowUp after focus() did not repaint');
  await pressKey('ArrowDown');
  assert((await evaluate(HASH_EXPR)).hash === initial.hash, 'ArrowDown after focus() did not restore count=0');
  summary.checks.push('blur()/focus() gate keyboard capture and restore input');

  // 4. Wheel not captured by default; paste is intercepted while focused.
  const wheelResult = await evaluate(`(() => {
    const canvas = document.querySelector('#demo canvas');
    const event = new WheelEvent('wheel', { deltaY: 120, bubbles: true, cancelable: true });
    const notCanceled = canvas.dispatchEvent(event);
    return { notCanceled, prevented: event.defaultPrevented };
  })()`);
  assert(wheelResult.notCanceled === true && wheelResult.prevented === false, `wheel was captured without mouse option: ${JSON.stringify(wheelResult)}`);

  const pasteResult = await evaluate(`(() => {
    const canvas = document.querySelector('#demo canvas');
    const data = new DataTransfer();
    data.setData('text/plain', 'pasted 😀 text');
    const event = new ClipboardEvent('paste', { clipboardData: data, bubbles: true, cancelable: true });
    const notCanceled = canvas.dispatchEvent(event);
    return { notCanceled, prevented: event.defaultPrevented };
  })()`);
  assert(pasteResult.notCanceled === false && pasteResult.prevented === true, `focused paste not intercepted: ${JSON.stringify(pasteResult)}`);
  assert((await evaluate(HASH_EXPR)).hash === initial.hash, 'paste changed counter state unexpectedly');
  summary.checks.push('wheel not captured by default; focused paste is intercepted');

  // 5. Resize via the container element (not the window).
  const windowBefore = await evaluate('({ width: innerWidth, height: innerHeight })');
  await evaluate(`(() => {
    const demo = document.getElementById('demo');
    demo.style.width = '520px';
    demo.style.height = '300px';
    return true;
  })()`);
  await waitFor(async () => {
    const info = await evaluate(HASH_EXPR);
    if (!info) return false;
    return info.width !== initial.width
      && info.width === Math.ceil(info.demoClientWidth * info.dpr)
      && info.height === Math.ceil(info.demoClientHeight * info.dpr);
  }, 'container resize to update canvas backing size');
  await waitFor(async () => {
    const info = await evaluate(HASH_EXPR);
    return info && info.hash !== initial.hash;
  }, 'repaint after container resize');
  const resized = await evaluate(HASH_EXPR);
  assert(resized.innerWidth === windowBefore.width && resized.innerHeight === windowBefore.height, 'window size changed during container resize test');
  assert(resized.demoClientWidth === 518 && resized.demoClientHeight === 298, `unexpected container content size ${resized.demoClientWidth}x${resized.demoClientHeight}`);
  assert(resized.width === Math.ceil(resized.demoClientWidth * resized.dpr), `canvas width ${resized.width} does not match resized container`);
  assert(resized.height === Math.ceil(resized.demoClientHeight * resized.dpr), `canvas height ${resized.height} does not match resized container`);
  assert(resized.nonBlack > 500, `resized canvas looks blank (${resized.nonBlack})`);

  await pressKey('ArrowUp');
  const resizedUp = await evaluate(HASH_EXPR);
  assert(resizedUp.hash !== resized.hash, 'ArrowUp after container resize did not repaint');
  await pressKey('ArrowDown');
  const resizedDown = await evaluate(HASH_EXPR);
  assert(resizedDown.hash === resized.hash, 'ArrowDown after container resize did not return to baseline');
  summary.checks.push('container resize updates canvas size and view; input still works');

  // 6. stop() + restart with a fresh handle; duplicate-listener check.
  await evaluate('window.counterDemo.stop()');
  const exitedAfterStop = await evaluate('window.counterDemo.exited().then(() => true)');
  assert(exitedAfterStop === true, 'exited future did not resolve after stop()');
  assert((await evaluate('document.querySelector("#demo canvas") === null')), 'stop() did not remove the canvas');
  assert((await evaluate('window.counterDemo.isFocused()')) === false, 'isFocused true after stop()');
  await pressKey('ArrowUp');
  summary.checks.push('stop() detaches, removes canvas, and resolves exited');

  await evaluate('window.counterDemo.start()');
  await waitFor(async () => {
    return await evaluate(`(() => {
      const canvas = document.querySelector('#demo canvas');
      return !!canvas && canvas.getAttribute('data-artisanal-ready') === 'true';
    })()`);
  }, 'restarted host ready');
  await sleep(150);
  const restarted = await evaluate(HASH_EXPR);
  assert(restarted, 'canvas missing after restart');
  assert(restarted.width === resized.width && restarted.height === resized.height, 'restarted canvas size differs');
  assert(restarted.hash === resized.hash, 'restarted demo did not start from a fresh count=0 state');
  assert(restarted.nonBlack > 500, 'restarted canvas looks blank');

  await evaluate('window.counterDemo.focus()');
  await sleep(100);
  await pressKey('ArrowUp');
  const restartedUp = await evaluate(HASH_EXPR);
  assert(restartedUp.hash === resizedUp.hash, 'restarted demo did not increment exactly once (duplicate listeners?)');
  summary.checks.push('start() creates a fresh canvas/state without duplicate listeners');

  // 7. Model-initiated quit (q) tears down the host and removes the canvas.
  await pressKey('q');
  await waitFor(async () => (await evaluate('document.querySelector("#demo canvas") === null')), 'canvas removal after q quit');
  const exitedAfterQuit = await evaluate('window.counterDemo.exited().then(() => true)');
  assert(exitedAfterQuit === true, 'exited future did not resolve after q quit');
  await pressKey('ArrowUp');
  summary.checks.push('q quits via Cmd.quit, resolves exited, and removes the canvas');

  // 8. Legacy runBrowserProgram wrapper still works (`?legacy=1`).
  await send('Page.navigate', { url: `http://127.0.0.1:${serverPort}/?legacy=1` });
  await waitFor(async () => {
    return await evaluate(`(() => {
      const canvas = document.querySelector('#demo canvas');
      return !!canvas
        && canvas.getAttribute('data-artisanal-ready') === 'true'
        && !document.getElementById('loading');
    })()`);
  }, 'legacy runBrowserProgram wrapper ready');
  await sleep(150);
  const legacy = await evaluate(HASH_EXPR);
  assert(legacy, 'legacy canvas missing');
  assert(legacy.nonBlack > 1000, `legacy canvas looks blank (${legacy.nonBlack})`);
  assert(legacy.width === Math.ceil(legacy.demoClientWidth * legacy.dpr), 'legacy canvas not sized to container');
  summary.checks.push('runBrowserProgram wrapper still runs and signals first frame');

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
