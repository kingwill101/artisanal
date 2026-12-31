// Headless end-to-end verification for the Jaspr spike build.
//
// Serves build/jaspr, drives headless Chrome over the DevTools protocol, and
// checks the four proofs:
//   A. docs page rendered from the real docs/concepts/architecture.md
//   B. counter live embed: container sizing, focus-gated keys, stop/restart cleanup
//   C. partial snippet + full run: build-time source slice, details, live logs demo
//   D. registry example page /examples/logs from examples.json
//
// Usage: node tool/verify_site.mjs
import http from 'node:http';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const spikeDir = path.resolve(fileURLToPath(new URL('..', import.meta.url)));
const webRoot = path.join(spikeDir, 'build', 'jaspr');
if (!fs.existsSync(path.join(webRoot, 'index.html'))) {
  console.error('Missing build/jaspr/index.html. Run `jaspr build` first.');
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

const userDataDir = fs.mkdtempSync(path.join(os.tmpdir(), 'jaspr-spike-'));
const chrome = spawn(
  chromeBin,
  [
    '--headless=new',
    '--disable-gpu',
    '--no-first-run',
    '--no-default-browser-check',
    '--remote-debugging-port=0',
    `--user-data-dir=${userDataDir}`,
    '--window-size=1280,960',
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

async function waitFor(predicate, description, timeoutMs = 12000) {
  const deadline = Date.now() + timeoutMs;
  let last;
  while (Date.now() < deadline) {
    try {
      last = await predicate();
      if (last) return last;
    } catch {}
    await sleep(80);
  }
  throw new Error('Timed out waiting for ' + description);
}

async function navigate(url) {
  await send('Page.navigate', { url: origin + url });
  await waitFor(async () => await evaluate('document.readyState === "complete" && location.pathname === ' + JSON.stringify(url)), `load ${url}`);
}

async function pressKey(key) {
  const special = {
    ArrowUp: { code: 'ArrowUp', keyCode: 38 },
    ArrowDown: { code: 'ArrowDown', keyCode: 40 },
    q: { code: 'KeyQ', keyCode: 81 },
    r: { code: 'KeyR', keyCode: 82 },
  }[key] ?? { code: 'Key' + key.toUpperCase(), keyCode: key.toUpperCase().charCodeAt(0) };
  const base = { key, code: special.code, windowsVirtualKeyCode: special.keyCode, nativeVirtualKeyCode: special.keyCode };
  await send('Input.dispatchKeyEvent', { type: 'rawKeyDown', ...base });
  await send('Input.dispatchKeyEvent', { type: 'keyUp', ...base });
  await sleep(250);
}

async function clickAt(x, y) {
  await send('Input.dispatchMouseEvent', { type: 'mousePressed', x, y, button: 'left', clickCount: 1 });
  await send('Input.dispatchMouseEvent', { type: 'mouseReleased', x, y, button: 'left', clickCount: 1 });
  await sleep(150);
}

async function clickSelector(selector) {
  const rect = await evaluate(`(() => {
    const el = document.querySelector(${JSON.stringify(selector)});
    if (!el) return null;
    el.scrollIntoView({ block: 'center' });
    const r = el.getBoundingClientRect();
    return { x: r.x + r.width / 2, y: r.y + r.height / 2, w: r.width, h: r.height };
  })()`);
  assert(rect && rect.w > 0 && rect.h > 0, `selector not visible: ${selector}`);
  await clickAt(rect.x, rect.y);
}

const CANVAS_STATE = (demoId) => `(() => {
  const container = document.getElementById('live-demo-${demoId}');
  const canvas = container?.querySelector('canvas');
  if (!container || !canvas) return { container: !!container, canvas: !!canvas };
  const rect = canvas.getBoundingClientRect();
  const crect = container.getBoundingClientRect();
  const ctx = canvas.getContext('2d');
  const data = ctx.getImageData(0, 0, canvas.width, canvas.height).data;
  let hash = 0, nonBlack = 0;
  for (let i = 0; i < data.length; i += 4) {
    if (data[i] || data[i + 1] || data[i + 2]) nonBlack++;
  }
  for (let i = 0; i < data.length; i += 97) {
    hash = (hash * 31 + data[i]) | 0;
  }
  return {
    container: true,
    canvas: true,
    ready: canvas.getAttribute('data-artisanal-ready'),
    focusedAttr: canvas.getAttribute('data-artisanal-focused'),
    active: document.activeElement === canvas,
    hash,
    nonBlack,
    canvasWidth: canvas.width,
    canvasHeight: canvas.height,
    rectW: rect.width,
    rectH: rect.height,
    containerW: crect.width,
    containerH: crect.height,
    canvasStyleW: canvas.style.width,
    canvasStyleH: canvas.style.height,
    demoState: container.getAttribute('data-demo-state'),
  };
})()`;

const summary = { checks: [], consoleErrors, exceptions };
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

  // ---- Homepage: two live demos on one page + design structure ----
  await navigate('/');
  await waitFor(async () => {
    const s = await evaluate(`(() => {
      const c = document.querySelector('#live-demo-counter canvas');
      const l = document.querySelector('#live-demo-logs canvas');
      return !!c && !!l && c.getAttribute('data-artisanal-ready') === 'true' && l.getAttribute('data-artisanal-ready') === 'true';
    })()`);
    return s;
  }, 'homepage demos ready', 20000);
  const home = await evaluate(`(() => ({
    h1: document.querySelector('h1')?.innerText.replace(/\\s+/g, ' ').trim(),
    hasCommand: document.body.innerText.includes('dart pub add artisanal'),
    canvasCount: document.querySelectorAll('.live-demo canvas').length,
    statCards: document.querySelectorAll('.home-stat').length,
    hasFooter: !!document.querySelector('.site-footer'),
  }))()`);
  assert(home.h1?.includes('Terminal apps.'), 'homepage hero heading missing');
  assert(home.hasCommand, 'homepage command pill missing');
  assert(home.canvasCount === 2, `expected 2 live demos on home, got ${home.canvasCount}`);
  assert(home.statCards === 3, 'expected 3 stat cards');
  summary.checks.push({ name: 'homepage structure + two live demos', ok: true, detail: home });

  // ---- Proof B: counter page ----
  await navigate('/proof/counter');
  await waitFor(async () => {
    const s = await evaluate(CANVAS_STATE('counter'));
    return s.canvas && s.ready === 'true' && s.nonBlack > 0 ? s : null;
  }, 'counter demo ready', 15000);
  let s = await evaluate(CANVAS_STATE('counter'));
  assert(Math.abs(s.rectW - s.containerW) <= 2, `canvas width ${s.rectW} != container ${s.containerW}`);
  assert(Math.abs(s.rectH - s.containerH) <= 2, `canvas height ${s.rectH} != container ${s.containerH}`);
  assert(Math.abs(s.rectH - 280) <= 2, `container height should be 280, got ${s.rectH}`);
  summary.checks.push({ name: 'B: canvas sized from 280px container', ok: true, detail: { rectW: s.rectW, rectH: s.rectH, canvasW: s.canvasWidth, canvasH: s.canvasHeight } });

  const unfocusedHash = s.hash;
  await evaluate('document.body.focus()');
  await pressKey('ArrowUp');
  await sleep(200);
  let s2 = await evaluate(CANVAS_STATE('counter'));
  assert(s2.hash === unfocusedHash, 'key press while unfocused changed the canvas');
  assert(!s2.active && !s2.focusedAttr, 'canvas should not be focused yet');
  summary.checks.push({ name: 'B: keys are focus-gated (unfocused ArrowUp ignored)', ok: true });

  await clickSelector('#live-demo-counter canvas');
  await sleep(250);
  let s3 = await evaluate(CANVAS_STATE('counter'));
  assert(s3.active && s3.focusedAttr === 'true', 'clicking canvas did not focus it');
  await pressKey('ArrowUp');
  await sleep(250);
  let s4 = await evaluate(CANVAS_STATE('counter'));
  assert(s4.hash !== s3.hash, 'focused ArrowUp did not repaint the counter');
  summary.checks.push({ name: 'B: click focuses canvas; ArrowUp repaints', ok: true });

  // Resize from the container side.
  await evaluate(`document.querySelector('.live-demo').style.width = '480px'`);
  await waitFor(async () => {
    const c = await evaluate(CANVAS_STATE('counter'));
    return c.containerW <= 482 && c.rectW > 0 ? c : null;
  }, 'container resize propagated', 5000);
  const resized = await evaluate(CANVAS_STATE('counter'));
  assert(Math.abs(resized.rectW - resized.containerW) <= 2, 'canvas did not follow resized container');
  summary.checks.push({ name: 'B: ResizeObserver resizes canvas from container', ok: true, detail: { rectW: resized.rectW, containerW: resized.containerW } });

  // Stop removes the host (dispose), Run starts a fresh one.
  await clickSelector('[data-live-demo-toggle="counter"]');
  await waitFor(async () => await evaluate(`!document.querySelector('#live-demo-counter') && !!document.querySelector('.live-demo-idle')`), 'stop unmounts host', 5000);
  await clickSelector('[data-live-demo-toggle="counter"]');
  await waitFor(async () => {
    const c = await evaluate(CANVAS_STATE('counter'));
    return c.canvas && c.ready === 'true' && c.nonBlack > 0 ? c : null;
  }, 'run remounts host', 8000);
  summary.checks.push({ name: 'B: Stop unmounts/stops host, Run re-mounts', ok: true });

  // ---- Proof A: docs page from real source ----
  await navigate('/docs/concepts/architecture');
  const docs = await evaluate(`(() => {
    const h1s = [...document.querySelectorAll('h1')].map((h) => h.innerText.trim());
    return {
      title: document.title,
      h1s,
      description: document.querySelector('.content-header p')?.innerText.trim(),
      sidebarGroups: [...document.querySelectorAll('.sidebar-group h3')].map((h) => h.innerText.trim()),
      sidebarLinks: [...document.querySelectorAll('.sidebar a')].map((a) => a.getAttribute('href')),
      toc: [...document.querySelectorAll('aside.toc a')].map((a) => a.innerText.trim()),
      internalTuiLink: [...document.querySelectorAll('.content a')].some((a) => a.getAttribute('href') === '/docs/guides/tui'),
      hasTable: !!document.querySelector('.content table'),
      hasCodeBlock: !!document.querySelector('.content pre code'),
    };
  })()`);
  assert(docs.title === 'How Artisanal fits together | Artisanal', `unexpected title: ${docs.title}`);
  assert(docs.h1s.length === 1 && docs.h1s[0] === 'How Artisanal fits together', `h1s: ${JSON.stringify(docs.h1s)}`);
  assert(docs.description && docs.description.length > 20, 'description missing');
  for (const group of ['Getting Started', 'Concepts', 'Behaviors', 'Components', 'Guides', 'Reference', 'Examples', 'Spike proofs']) {
    assert(docs.sidebarGroups.includes(group), `sidebar group missing: ${group}`);
  }
  assert(docs.sidebarLinks.includes('/docs/concepts/architecture'), 'sidebar link to architecture missing');
  assert(docs.sidebarLinks.includes('/docs/docs_index'), 'sidebar link to docs index missing');
  assert(docs.toc.length > 0, 'TOC empty');
  assert(docs.internalTuiLink, 'relative .md link was not rewritten to /docs/guides/tui');
  assert(docs.hasTable && docs.hasCodeBlock, 'markdown table/code block missing');
  summary.checks.push({ name: 'A: architecture doc from real file (title/description/sidebar/TOC/link rewrite)', ok: true, detail: { title: docs.title, groups: docs.sidebarGroups.length, toc: docs.toc.length } });

  // ---- Proof C: partial snippet + full run ----
  await navigate('/proof/snippet');
  await waitFor(async () => {
    const c = await evaluate(CANVAS_STATE('logs'));
    return c.canvas && c.ready === 'true' && c.nonBlack > 0 ? c : null;
  }, 'logs demo ready', 15000);
  const snippet = await evaluate(`(() => {
    const pre = document.querySelector('.snippet-window > pre');
    const details = document.querySelector('details.snippet-more');
    return {
      partial: pre?.textContent ?? '',
      meta: document.querySelector('.snippet-window .window-meta')?.innerText ?? '',
      hasDetails: !!details,
      summary: details?.querySelector('summary')?.innerText ?? '',
      full: details?.querySelector('pre')?.textContent ?? '',
    };
  })()`);
  const actualLines = fs.readFileSync(path.join(spikeDir, '..', 'pkgs/artisanal/example/tui/logs_demo.dart'), 'utf8').split('\n').slice(0, 15).join('\n');
  assert(snippet.partial.trimEnd() === actualLines.trimEnd(), 'partial snippet does not match lines 1-15 of the real file');
  assert(snippet.meta.includes('lines 1-15'), `unexpected meta: ${snippet.meta}`);
  assert(snippet.hasDetails && snippet.summary.includes('Show full source'), 'show-more details missing');
  assert(snippet.full.includes('class LogDemoModel') && snippet.full.includes('class LogModel'), 'full source not embedded in details');
  assert(!snippet.partial.includes('class LogDemoModel'), 'partial slice unexpectedly includes later lines');
  summary.checks.push({ name: 'C: partial lines 1-15 match source file; details holds full source', ok: true, detail: { meta: snippet.meta, partialLength: snippet.partial.length, fullLength: snippet.full.length } });

  const logsHash1 = (await evaluate(CANVAS_STATE('logs'))).hash;
  await sleep(1200);
  const logsHash2 = (await evaluate(CANVAS_STATE('logs'))).hash;
  assert(logsHash1 !== logsHash2, 'logs demo did not repaint under frameTick');
  summary.checks.push({ name: 'C/D: logs demo frameTick repaints over time', ok: true, detail: { hash1: logsHash1, hash2: logsHash2 } });

  // Focus + q quits the logs program; host teardown removes canvas.
  await clickSelector('#live-demo-logs canvas');
  await pressKey('q');
  await waitFor(async () => await evaluate(`!document.querySelector('#live-demo-logs canvas')`), 'q quits logs demo', 5000);
  summary.checks.push({ name: 'C: q quits program and cleans up canvas', ok: true });

  // ---- Proof D: /examples/logs generated from examples.json ----
  await navigate('/docs/examples/tui/logs');
  await waitFor(async () => {
    const c = await evaluate(CANVAS_STATE('logs'));
    return c.canvas && c.ready === 'true' && c.nonBlack > 0 ? c : null;
  }, 'example logs demo ready', 15000);
  const example = await evaluate(`(() => ({
    title: document.querySelector('.content-header h1')?.innerText.trim(),
    description: document.querySelector('.content-header p')?.innerText.trim(),
    body: document.querySelector('.content')?.innerText ?? '',
    pills: [...document.querySelectorAll('.example-meta .pill')].map((p) => p.innerText.trim()),
    sourceFile: document.querySelector('.example-source-note')?.innerText ?? '',
    code: document.querySelector('.snippet-window pre code')?.innerText ?? '',
    fullInDetails: document.querySelector('details.snippet-more pre code')?.innerText ?? '',
  }))()`);
  const registry = JSON.parse(fs.readFileSync(path.join(spikeDir, '..', 'website/scripts/examples.json'), 'utf8'));
  const logsEntry = registry.entries.find((e) => e.slug === 'logs');
  assert(example.title === 'Log Explorer', `unexpected h1: ${example.title}`);
  assert(example.description === logsEntry.tagline, `description mismatch: ${example.description}`);
  assert(example.pills.includes('browser-live'), `missing browser-live pill: ${example.pills}`);
  assert(example.sourceFile.includes('pkgs/artisanal/example/tui/logs_demo.dart'), 'source path missing');
  assert(example.code.includes('class LogDemoModel') && example.code.includes('class LogModel'), 'full logs source not rendered from entrySource file');
  summary.checks.push({ name: 'D: /docs/examples/tui/logs title/description/source from examples.json + entrySource', ok: true, detail: { title: example.title, pills: example.pills } });

  // Every examples.json entry has a built page under its category (5 slugs
  // repeat across categories, so unqualified /examples/<slug> would collide).
  const examplesDir = path.join(webRoot, 'docs', 'examples');
  const builtExamplePages = [];
  const walkExamples = (dir) => {
    for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
      const full = path.join(dir, entry.name);
      if (entry.isDirectory()) walkExamples(full);
      else if (entry.name === 'index.html' && full !== path.join(examplesDir, 'index.html')) builtExamplePages.push(full);
    }
  };
  walkExamples(examplesDir);
  const missing = registry.entries.filter((e) => !fs.existsSync(path.join(examplesDir, e.category, e.slug, 'index.html')));
  assert(missing.length === 0, `missing example routes: ${missing.slice(0, 5).map((e) => e.category + '/' + e.slug)}`);
  const uniqueEntries = new Set(registry.entries.map((e) => `${e.category}/${e.slug}`));
  assert(builtExamplePages.length === uniqueEntries.size, `expected ${uniqueEntries.size} built example pages, got ${builtExamplePages.length}`);
  summary.checks.push({ name: `D: all ${registry.entries.length} registry entries have distinct category-qualified static routes`, ok: true, detail: { builtExamplePages: builtExamplePages.length, uniqueEntries: uniqueEntries.size } });

  // Duplicate slugs keep separate content per category.
  const dup = ['selection', 'file-picker', 'git-diff', 'hot_reload_test', 'layout'];
  for (const slug of dup) {
    const categories = registry.entries.filter((e) => e.slug === slug).map((e) => e.category);
    assert(categories.length === 2, `expected 2 entries for duplicate slug ${slug}`);
    await navigate(`/docs/examples/${categories[0]}/${slug}`);
    const first = await evaluate(`document.querySelector('.example-source-note')?.innerText ?? ''`);
    await navigate(`/docs/examples/${categories[1]}/${slug}`);
    const second = await evaluate(`document.querySelector('.example-source-note')?.innerText ?? ''`);
    assert(first !== second, `duplicate slug ${slug} pages are identical`);
  }
  summary.checks.push({ name: 'D: duplicate slugs across categories render distinct source pages', ok: true });

  // Non-live example page still renders source + honest note.
  const buttonsEntry = registry.entries.find((e) => e.slug === 'buttons');
  await navigate(`/docs/examples/${buttonsEntry.category}/${buttonsEntry.slug}`);
  const nonLive = await evaluate(`(() => ({
    title: document.querySelector('.content-header h1')?.innerText.trim(),
    note: document.querySelector('.example-note')?.innerText ?? '',
    hasCode: !!document.querySelector('.snippet-window pre code'),
    hasLive: !!document.querySelector('.live-demo'),
  }))()`);
  assert(nonLive.hasCode && !nonLive.hasLive, 'non-compiled example should show source without live canvas');
  assert(nonLive.note.includes('examples.json'), 'non-compiled example should include honest note');
  summary.checks.push({ name: 'D: other registry pages render source with honest no-demo note', ok: true, detail: nonLive });

  // ---- Gaussian checks: static assets referenced by pages return 200 ----
  const assetUrls = await evaluate(`[...document.querySelectorAll('script[src], link[rel="stylesheet"][href], img[src]')].map((el) => el.src ?? el.href)`);
  for (const url of assetUrls) {
    const res = await fetch(url);
    assert(res.ok, `asset not 200: ${url} -> ${res.status}`);
  }
  summary.checks.push({ name: 'assets referenced by last page return 200', ok: true, detail: { count: assetUrls.length } });

  // llms.txt and _redirects are generated/copied as static assets.
  const llmsRes = await fetch(origin + '/llms.txt');
  assert(llmsRes.ok, `llms.txt returned ${llmsRes.status}`);
  const llmsText = await llmsRes.text();
  assert(llmsText.startsWith('# Artisanal'), 'llms.txt header missing');
  assert(llmsText.includes('/docs/docs_index') && llmsText.includes('/docs/examples/tui/logs'), 'llms.txt links missing');
  const redirectsRes = await fetch(origin + '/_redirects');
  assert(redirectsRes.ok, `_redirects returned ${redirectsRes.status}`);
  const redirectsText = await redirectsRes.text();
  assert(redirectsText.includes('/docs/architecture /docs/concepts/architecture 301'), '_redirects content missing');
  summary.checks.push({ name: 'llms.txt and _redirects served from static output', ok: true, detail: { llmsBytes: llmsText.length, redirectsBytes: redirectsText.length } });

  assert(exceptions.length === 0, `runtime exceptions: ${exceptions.join('\n')}`);
  assert(consoleErrors.length === 0, `console errors: ${consoleErrors.join('\n')}`);
  summary.checks.push({ name: 'no console errors or uncaught exceptions', ok: true });

  console.log(JSON.stringify(summary, null, 2));
} catch (error) {
  console.error('VERIFY FAILED:', error.message);
  console.error(JSON.stringify({ ...summary, failure: String(error) }, null, 2));
  process.exitCode = 1;
} finally {
  await cleanup();
}
