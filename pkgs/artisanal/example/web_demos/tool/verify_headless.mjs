// Dependency-free end-to-end check for the browser counter demo.
//
// Serves build/web over a local static HTTP server, launches headless Chrome
// via the DevTools protocol, then verifies rendering, key input, resize, and
// teardown. Requires Node 22+ (for built-in WebSocket/fetch) and Chrome.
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

async function pressKey(key, modifiers = 0) {
  const specialCodes = {
    ArrowUp: 38,
    ArrowDown: 40,
    ArrowLeft: 37,
    ArrowRight: 39,
    Enter: 13,
    Escape: 27,
    Tab: 9,
    Backspace: 8,
  };
  const isSpecial = key.length > 1;
  const code = isSpecial ? key : 'Key' + key.toUpperCase();
  const keyCode = isSpecial ? (specialCodes[key] ?? key.toUpperCase().charCodeAt(0)) : key.toUpperCase().charCodeAt(0);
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
  const canvas = document.querySelector('canvas');
  if (!canvas) return null;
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
    innerWidth,
    innerHeight,
    dpr: devicePixelRatio,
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
  await send('Page.navigate', { url: `http://127.0.0.1:${serverPort}/` });

  await waitFor(async () => {
    return await evaluate(`!!document.querySelector('canvas') && !document.getElementById('loading')`);
  }, 'first frame / loading overlay removal');
  await sleep(150);

  const initial = await evaluate(HASH_EXPR);
  assert(initial, 'canvas missing');
  assert(initial.nonBlack > 1000, `canvas looks blank (${initial.nonBlack} non-black pixels)`);
  const expectedWidth = Math.ceil(initial.innerWidth * initial.dpr);
  const expectedHeight = Math.ceil(initial.innerHeight * initial.dpr);
  assert(
    initial.width === expectedWidth && initial.height === expectedHeight,
    `canvas backing size ${initial.width}x${initial.height} does not match viewport ${expectedWidth}x${expectedHeight}`,
  );
  summary.initial = { width: initial.width, height: initial.height, nonBlack: initial.nonBlack };
  summary.checks.push('first frame rendered, loading overlay removed');

  await pressKey('ArrowUp');
  const afterUp = await evaluate(HASH_EXPR);
  assert(afterUp.hash !== initial.hash, 'ArrowUp did not repaint the canvas');

  await pressKey('k');
  const afterK = await evaluate(HASH_EXPR);
  assert(afterK.hash !== afterUp.hash, 'k did not repaint the canvas');

  await pressKey('ArrowDown');
  const afterDown = await evaluate(HASH_EXPR);
  assert(afterDown.hash === afterUp.hash, 'ArrowDown did not return to the count=1 frame');

  await pressKey('j');
  const afterJ = await evaluate(HASH_EXPR);
  assert(afterJ.hash === initial.hash, 'j did not return to the count=0 frame');
  summary.checks.push('keyboard input updates state and repaints (ArrowUp/k/ArrowDown/j)');

  await send('Emulation.setDeviceMetricsOverride', {
    width: 500,
    height: 420,
    deviceScaleFactor: 1,
    mobile: false,
  });
  await sleep(300);
  const resized = await evaluate(HASH_EXPR);
  assert(resized.width === 500 && resized.height === 420, `canvas did not resize to 500x420 (got ${resized.width}x${resized.height})`);
  assert(resized.hash !== initial.hash, 'resize did not repaint the view with the new size');

  await pressKey('ArrowUp');
  const resizedUp = await evaluate(HASH_EXPR);
  assert(resizedUp.hash !== resized.hash, 'ArrowUp after resize did not repaint');
  await pressKey('ArrowDown');
  const resizedDown = await evaluate(HASH_EXPR);
  assert(resizedDown.hash === resized.hash, 'ArrowDown after resize did not return to baseline frame');
  summary.checks.push('window resize updates viewport, canvas size, and input still works');

  await pressKey('q');
  await sleep(250);
  const afterQuit = await evaluate(HASH_EXPR);
  await pressKey('ArrowUp');
  const afterQuitUp = await evaluate(HASH_EXPR);
  assert(afterQuitUp.hash === afterQuit.hash, 'program still repaints after q / Cmd.quit()');
  summary.checks.push('q quits the program and detaches DOM listeners');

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
