// Headless end-to-end verification for the Jaspr docs site build.
//
// Serves build/jaspr (the wrangler assets directory), drives headless Chrome
// over the DevTools protocol, and checks:
//   * homepage hero demo browser: 6-tab tablist, single live host, native TEA
//     Dashboard/Earth/Logs (no /live-demos/ assets), Earth tab switch (source
//     label + ready canvas), keyboard arrows, Logs streaming
//   * docs 101 page: real docs_index.md, sidebar IA groups, TOC, link rewrite
//   * logs example: native TEA live demo + streaming frameTick canvas changes
//   * widgets buttons example: native WidgetApp demo (zero /live-demos/
//     requests, deferred native part, click focus/badge/pixel change, Tab blur)
//   * widgets implicitly_animated example: native WidgetApp demo; '+' triggers
//     a tween that self-schedules Cmd.tick frames (canvas hash changes)
//   * widgets dataviz example: native WidgetApp demo (zero /live-demos/
//     requests, deferred native part, ready canvas)
//   * search: header dropdown result + /search results page for "widgets"
//   * full snippets share a window with their live preview
//   * dart highlighting: tok-* spans, HTML escaping, scroll-capped code blocks
//   * console doc page: breadcrumb trail, prev/next links, related examples strip,
//     and 5 scripted live console playback embeds with expected output
//   * ported renderer/args/terminal snippets: 5 live console embeds ready+finished
//   * example pages switch between the running app and highlighted Dart
//   * runnable guide snippet live embed (guides/tui): ready, focus, ArrowUp repaint
//   * native demos from generator meta + native registry coverage (0 exclusions)
//   * category-qualified example routes, llms.txt, _redirects, 404, sitemap
//   * static assets 200, no /live-demos/ output, no GIFs, zero console errors
//
// Usage: node tool/verify_site.mjs
import http from 'node:http';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawn } from 'node:child_process';
import { fileURLToPath } from 'node:url';

const websiteDir = path.resolve(fileURLToPath(new URL('..', import.meta.url)));
const repoRoot = path.resolve(websiteDir, '..');
const webRoot = path.join(websiteDir, 'build', 'jaspr');
if (!fs.existsSync(path.join(webRoot, 'index.html'))) {
  console.error('Missing build/jaspr/index.html. Run `dart run tool/build.dart` first.');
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

const userDataDir = fs.mkdtempSync(path.join(os.tmpdir(), 'jaspr-docs-verify-'));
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
  // Keep the page "visible" so Chrome timer throttling (1s clamp on
  // hidden pages) cannot stall delay-driven demos like progress bars.
  await send('Page.bringToFront').catch(() => {});
  const pathname = new URL(url, origin).pathname;
  await waitFor(
    async () => await evaluate('document.readyState === "complete" && location.pathname === ' + JSON.stringify(pathname)),
    `load ${url}`,
  );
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

async function dispatchKey(key, code, keyCode, { modifiers = 0, text } = {}) {
  const base = { key, code, windowsVirtualKeyCode: keyCode, nativeVirtualKeyCode: keyCode, modifiers };
  await send('Input.dispatchKeyEvent', { type: 'rawKeyDown', ...base, ...(text ? { text } : {}) });
  await send('Input.dispatchKeyEvent', { type: 'keyUp', ...base });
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
    // 'instant': the rect is measured immediately below, so a smooth
    // scroll would leave stale coordinates (clicks land on whatever
    // is under the pre-scroll point — e.g. a demo canvas overlay).
    el.scrollIntoView({ block: 'center', behavior: 'instant' });
    const r = el.getBoundingClientRect();
    return { x: r.x + r.width / 2, y: r.y + r.height / 2, w: r.width, h: r.height };
  })()`);
  assert(rect && rect.w > 0 && rect.h > 0, `selector not visible: ${selector}`);
  await clickAt(rect.x, rect.y);
}

const entryForDemo = (registry, entryId) => {
  const entry = registry.entries.find(
    (item) => item.browser?.supported && item.browser?.entryId === entryId,
  );
  assert(entry, `registry missing browser entry ${entryId}`);
  return entry;
};

const routeForEntry = (entry) => `/docs/examples/${entry.category}/${entry.slug}`;

const expectedSourceLabel = (entry) => {
  const sourcePath = entry.browser.entrySource ?? entry.source;
  const text = fs.readFileSync(path.join(repoRoot, sourcePath), 'utf8');
  const lineCount = text.endsWith('\n') ? text.split(/\r?\n/).length - 1 : text.split(/\r?\n/).length;
  return { sourcePath, lineCount, label: `${lineCount} lines` };
};

const HERO_STATE = `(() => {
  const browser = document.querySelector('[data-hero-demo-browser]');
  if (!browser) return null;
  const tabs = [...browser.querySelectorAll('[role="tab"]')];
  const selected = tabs.filter((tab) => tab.getAttribute('aria-selected') === 'true');
  const figure = browser.querySelector('.live-demo');
  return {
    selectedDemo: browser.getAttribute('data-selected-demo'),
    selectedTabs: selected.map((tab) => tab.getAttribute('data-hero-demo-tab')),
    figureDemo: figure?.getAttribute('data-live-demo') ?? null,
    figureCount: browser.querySelectorAll('.live-demo').length,
    canvasCount: browser.querySelectorAll('canvas').length,
    hostDemo: browser.querySelector('[data-demo]')?.getAttribute('data-demo') ?? null,
    source: browser.querySelector('[data-hero-demo-source]')?.innerText.trim() ?? '',
    sourceHref: browser.querySelector('[data-hero-demo-source-link]')?.getAttribute('href') ?? null,
    caption: browser.querySelector('[data-hero-demo-caption]')?.innerText.trim() ?? '',
    stageHeight: Math.round(figure?.querySelector('.live-demo-stage')?.getBoundingClientRect().height ?? 0),
    oldDashboardGone: !document.querySelector('[data-live-demo="dashboard"]'),
    oldEarthGone: !document.querySelector('[data-live-demo="earth"]'),
  };
})()`;

const CANVAS_STATE = (demoId) => `(() => {
  const container = document.getElementById('live-demo-${demoId}');
  const canvas = container?.querySelector('canvas');
  const figure = document.querySelector('[data-live-demo="${demoId}"]');
  if (!container || !canvas) return { container: !!container, canvas: !!canvas, figure: !!figure, state: figure?.getAttribute('data-live-demo-state') };
  const rect = canvas.getBoundingClientRect();
  const crect = container.getBoundingClientRect();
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
    container: true,
    canvas: true,
    figure: !!figure,
    state: figure?.getAttribute('data-live-demo-state'),
    overlay: !!figure?.querySelector('.live-demo-overlay'),
    focusBadge: figure?.querySelector('.live-demo-focus-badge')?.textContent?.trim() ?? null,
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
    canvasCount: container.querySelectorAll('canvas').length,
    stageHeight: Math.round(figure?.querySelector('.live-demo-stage')?.getBoundingClientRect().height ?? 0),
    output: canvas?.getAttribute('data-live-demo-output') ?? canvas?.getAttribute('data-artisanal-output') ?? '',
    liveOutput: canvas?.getAttribute('data-artisanal-output') ?? '',
    error: canvas?.getAttribute('data-live-demo-error') ?? figure?.getAttribute('data-live-demo-error') ?? '',
    finished: canvas?.getAttribute('data-live-demo-finished') === 'true' || figure?.getAttribute('data-live-demo-finished') === 'true',
    caption: figure?.querySelector('.live-demo-caption')?.innerText ?? '',
  };
})()`;

const liveDemoResourcesRegex = /\/live-demos\//;
const liveDemoWasmRegex = /\/live-demos\/[^/]*\.wasm(?:\?|$)/;
const nativePartRegex = /\/main\.client\.dart\.js_\d+\.part\.js(?:\?|$)/;
const currentResources = () =>
  evaluate(`performance.getEntriesByType('resource').map((entry) => entry.name)`);
const filterResources = (names, regex) => names.filter((name) => regex.test(name));
const basenames = (names) => names.map((name) => name.split('/').pop());
function resourceBytes(names) {
  let total = 0;
  for (const name of new Set(names)) {
    const base = name.split('?')[0].split('/').pop();
    const file = path.join(webRoot, base);
    if (fs.existsSync(file)) total += fs.statSync(file).size;
  }
  return total;
}

function firstDartFullSnippet() {
  const lines = fs
    .readFileSync(path.join(repoRoot, 'docs/components/markdown.md'), 'utf8')
    .split(/\r?\n/);
  for (let i = 0; i < lines.length; i++) {
    if (/^```dart\s+full\s*$/.test(lines[i])) {
      let close = i + 1;
      while (close < lines.length && !/^```\s*$/.test(lines[close])) close++;
      const block = lines.slice(i + 1, close);
      return { block };
    }
  }
  throw new Error('no dart full snippet found in docs/components/markdown.md');
}

// Verify what Jaspr actually rendered, independently of the Dart scanner.
// Example pages also contain source previews and are checked separately.
function countRenderedDocSnippets() {
  const docs = path.join(webRoot, 'docs');
  let count = 0;
  for (const relative of fs.readdirSync(docs, { recursive: true })) {
    if (relative.startsWith('examples' + path.sep) || path.basename(relative) !== 'index.html') continue;
    const html = fs.readFileSync(path.join(docs, relative), 'utf8');
    count += (html.match(/<figure class="run-snippet"/g) ?? []).length;
  }
  return count;
}

const clientFiles = fs.readdirSync(webRoot);
const summary = {
  checks: [], consoleErrors, exceptions,
  deferredParts: clientFiles.filter((name) => nativePartRegex.test('/' + name)).length,
};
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

  // ---- Static output sanity: example routes, llms, redirects, 404, sitemap ----
  const registry = JSON.parse(fs.readFileSync(path.join(websiteDir, 'scripts/examples.json'), 'utf8'));
  const missing = registry.entries.filter(
    (entry) => !fs.existsSync(path.join(webRoot, 'docs', 'examples', entry.category, entry.slug, 'index.html')),
  );
  assert(missing.length === 0, `missing example routes: ${missing.slice(0, 5).map((e) => e.category + '/' + e.slug)}`);
  assert(fs.existsSync(path.join(webRoot, 'docs', 'examples', 'index.html')), 'missing examples gallery');
  assert(fs.existsSync(path.join(webRoot, '404.html')), 'missing root 404.html');
  assert(fs.existsSync(path.join(webRoot, 'sitemap.xml')), 'missing sitemap.xml');
  assert(!fs.existsSync(path.join(webRoot, 'packages')), 'internal packages/ remained in output');
  assert(!fs.existsSync(path.join(webRoot, '.build.manifest')), '.build.manifest remained in output');
  assert(!fs.existsSync(path.join(webRoot, '.dart_tool')), '.dart_tool remained in output');
  summary.checks.push({
    name: `all ${registry.entries.length} registry entries have distinct category-qualified static routes`,
    ok: true,
    detail: { examples: registry.entries.length, gallery: true, notFound: true },
  });

  const llms = fs.readFileSync(path.join(webRoot, 'llms.txt'), 'utf8');
  const llmsLinks = [...llms.matchAll(/https:\/\/artisanal\.dev\/docs\/[^\s)]+/g)].length;
  assert(llms.startsWith('# Artisanal\n'), 'llms.txt header missing');
  assert(llms.includes('/docs/docs_index') && llms.includes('/docs/examples/tui/logs'), 'llms.txt sample links missing');
  const redirects = fs.readFileSync(path.join(webRoot, '_redirects'), 'utf8');
  const ruleLines = redirects.split('\n').filter((line) => / 301$/.test(line));
  assert(redirects.includes('/docs/ARCHITECTURE /docs/architecture 301'), 'legacy uppercase redirect missing');
  assert(redirects.includes('/docs/widget_layout /docs/concepts/widget_layout 301'), 'IA redirect missing');
  const searchIndex = JSON.parse(fs.readFileSync(path.join(webRoot, 'search-index.json'), 'utf8'));
  const docEntries = searchIndex.entries.filter((entry) => entry.kind === 'doc');
  const exampleEntries = searchIndex.entries.filter((entry) => entry.kind === 'example');
  for (const entry of registry.entries) {
    assert(!/\[[^\]]+\]\([^)]+\)/.test(entry.tagline), 'Markdown link in plain-text description for ' + entry.slug);
  }
  assert(exampleEntries.length === registry.entries.length, 'search index counts wrong');
  assert(llmsLinks === docEntries.length + exampleEntries.length, 'llms and search counts differ');
  const docUrls = new Set(docEntries.map(entry => entry.url));
  for (const from of ['/docs/concepts', '/docs/behaviors', '/docs/reference/math_rendering_design', '/docs/guides/experimental/liquid']) {
    const target = ruleLines.find(line => line.startsWith(from + ' '))?.split(' ')[1];
    assert(!docUrls.has(from) && docUrls.has(target), `invalid retired route: ${from}`);
  }
  assert(exampleEntries.every((entry) => !entry.text), 'example source/excerpt bodies leaked into search index');
  summary.checks.push({
    name: 'llms.txt, retired route redirects, search-index counts, 404.html present',
    ok: true,
    detail: { llmsLinks, redirectRules: ruleLines.length, searchDocs: docEntries.length, searchExamples: exampleEntries.length },
  });

  // ---- Native live-demo metadata + registry coverage (zero exclusions) ----
  const readNativeConfig = (name) => {
    const file = path.join(websiteDir, '.native-demos', name);
    return fs.existsSync(file) ? JSON.parse(fs.readFileSync(file, 'utf8')) : { native: [], excluded: {} };
  };
  const nativeConfig = readNativeConfig('native_ids.json');
  const nativeWidgetConfig = readNativeConfig('native_widget_ids.json');
  const nativeIds = new Set(nativeConfig.native ?? []);
  const excludedNative = nativeConfig.excluded ?? {};
  const nativeWidgetIds = new Set(nativeWidgetConfig.native ?? []);
  const excludedNativeWidget = nativeWidgetConfig.excluded ?? {};
  assert(nativeIds.size > 0, 'native_ids.json lists no native TEA demo ids');
  assert(nativeWidgetIds.size > 0, 'native_widget_ids.json lists no native widget demos');
  assert(
    Object.keys(excludedNative).length === 0,
    `native_ids.json lists excluded TEA demos: ${Object.keys(excludedNative).join(', ')}`,
  );
  assert(
    Object.keys(excludedNativeWidget).length === 0,
    `native_widget_ids.json lists excluded widget demos: ${Object.keys(excludedNativeWidget).join(', ')}`,
  );

  const metaPath = path.join(websiteDir, '.native-demos', 'live_demo_meta.json');
  assert(fs.existsSync(metaPath), 'missing .native-demos/live_demo_meta.json');
  const liveMeta = JSON.parse(fs.readFileSync(metaPath, 'utf8'));
  const metaDemos =
    liveMeta && typeof liveMeta.demos === 'object' && liveMeta.demos !== null && !Array.isArray(liveMeta.demos)
      ? liveMeta.demos
      : null;
  assert(metaDemos, 'live_demo_meta.json missing demos map');
  const metaEntries = Object.entries(metaDemos);
  const expectedNativeIds = new Set([...nativeIds, ...nativeWidgetIds]);
  assert(
    metaEntries.length === expectedNativeIds.size && metaEntries.every(([id]) => expectedNativeIds.has(id)),
    `live_demo_meta.json demo ids (${metaEntries.length}) != .native-demos/{native_ids,native_widget_ids}.json union (${expectedNativeIds.size})`,
  );
  for (const [id, meta] of metaEntries) {
    assert(meta && typeof meta === 'object', `live_demo_meta.json entry ${id} is not an object`);
    assert(!('frameTick' in meta || 'mouse' in meta), `runtime flags leaked into metadata for ${id}`);
    assert(
      meta.height === null || meta.height === undefined || typeof meta.height === 'number',
      `live_demo_meta.json entry ${id} height is not a number`,
    );
    const isSnippetId = id.startsWith('snippet_');
    const expectedKind = nativeWidgetIds.has(id)
      ? 'widgets'
      : isSnippetId && meta.kind === 'console'
        ? 'console'
        : isSnippetId && meta.kind === 'terminal'
          ? 'terminal'
          : 'tea';
    assert(meta.kind === expectedKind, `live_demo_meta.json entry ${id} kind ${meta.kind} != ${expectedKind}`);
    if (meta.kind === 'console') {
      assert(isSnippetId, `live_demo_meta.json console kind is only valid for snippets: ${id}`);
      assert(typeof meta.height === 'number', `console snippet ${id} missing numeric height`);
    }
  }
  const registryTeaIds = new Set(
    registry.entries
      .filter((entry) => entry.browser?.supported === true && entry.browser?.kind === 'tea')
      .map((entry) => entry.browser.entryId),
  );
  const registryWidgetIds = new Set(
    registry.entries
      .filter((entry) => entry.browser?.supported === true && entry.browser?.kind === 'widgets')
      .map((entry) => entry.browser.entryId),
  );
  const snippetDemoEntries = metaEntries.filter(([id]) => id.startsWith('snippet_'));
  const widgetSnippets = [...nativeWidgetIds].filter(id => id.startsWith('snippet_'));
  assert(widgetSnippets.includes('snippet_guides_widgets_0'), 'missing widget quick start');
  const expectedSnippetIds = [...nativeIds, ...widgetSnippets].filter((id) => !registryTeaIds.has(id));
  assert(
    snippetDemoEntries.length === expectedSnippetIds.length,
    `live_demo_meta.json has ${snippetDemoEntries.length} snippet demos, expected ${expectedSnippetIds.length}`,
  );
  assert(
    snippetDemoEntries.every(
      ([, meta]) =>
        (meta.kind === 'tea' || meta.kind === 'widgets' || meta.kind === 'console' || meta.kind === 'terminal'),
    ),
    'snippet demos must be TEA/widgets/console/terminal entries',
  );
  const docFenceCount = countRenderedDocSnippets();
  assert(docFenceCount === 122, `expected 122 rendered snippets in docs/, got ${docFenceCount}`);
  const classification = JSON.parse(
    fs.readFileSync(path.join(websiteDir, '.native-demos', 'snippet_classification.json'), 'utf8'),
  );
  const staticSnippets = classification.static ?? [];
  assert(
    staticSnippets.length === 8,
    `expected 8 static dart-full snippets, got ${staticSnippets.length}: ${staticSnippets.map((s) => s.id).join(', ')}`,
  );
  const staticById = new Map(staticSnippets.map((entry) => [entry.id, entry]));
  assert(
    classification.staticByReason?.['dart-io'] === 5 &&
      classification.staticByReason?.['interactive-terminal'] === 1 &&
      classification.staticByReason?.['stdio-sync-input'] === 1 &&
      classification.staticByReason?.['terminal-graphics'] === 1,
    `unexpected static reason breakdown: ${JSON.stringify(classification.staticByReason)}`,
  );
  for (const [id, reason] of [
    ['snippet_components_terminal_2', 'stdio-sync-input'],
    ['snippet_components_terminal_5', 'terminal-graphics'],
    ['snippet_components_uv_2', 'interactive-terminal'],
  ]) {
    assert(staticById.get(id)?.reason === reason, `static snippet ${id} reason != ${reason}: ${JSON.stringify(staticById.get(id))}`);
  }
  const terminalSnippetIds = snippetDemoEntries
    .filter(([, meta]) => meta.kind === 'terminal')
    .map(([id]) => id);
  assert(terminalSnippetIds.length === 10, `expected 10 terminal snippet demos, got ${terminalSnippetIds.length}: ${terminalSnippetIds.join(', ')}`);
  assert(
    nativeIds.size === registryTeaIds.size + expectedSnippetIds.length - widgetSnippets.length,
    `native TEA ids ${nativeIds.size} != ${registryTeaIds.size} registry + ${expectedSnippetIds.length} snippets`,
  );
  assert(
    nativeWidgetIds.size === registryWidgetIds.size + widgetSnippets.length,
    `native widget ids ${nativeWidgetIds.size} != ${registryWidgetIds.size} registry widgets`,
  );
  assert(
    metaEntries.length === registryTeaIds.size + registryWidgetIds.size + expectedSnippetIds.length,
    'native metadata total mismatch',
  );

  const consoleSnippetIds = snippetDemoEntries.filter(([, meta]) => meta.kind === 'console').map(([id]) => id);
  assert(consoleSnippetIds.length > 0, 'no console snippet demos were generated');
  assert(
    consoleSnippetIds.length === 88,
    `expected 88 console snippet demos (54 full + 34 runner fragments), got ${consoleSnippetIds.length}`,
  );
  summary.checks.push({
    name: `native live demos: ${metaEntries.length} metadata entries (${registryTeaIds.size} TEA registry + ${expectedSnippetIds.length} snippets [${consoleSnippetIds.length} console + ${terminalSnippetIds.length} terminal], ${nativeWidgetIds.size} widgets), 0 exclusions; ${docFenceCount} guide examples (${staticSnippets.length} static)`,
    ok: true,
    detail: {
      total: metaEntries.length,
      renderedGuideExamples: docFenceCount,
      snippetDemos: snippetDemoEntries.map(([id]) => id),
      consoleSnippetDemos: consoleSnippetIds,
      terminalSnippetDemos: terminalSnippetIds,
      staticDartFullSnippets: staticSnippets.length,
      staticByReason: classification.staticByReason,
      nativeDemos: metaEntries.length,
      nativeTeaDemos: nativeIds.size,
      nativeWidgetDemos: nativeWidgetIds.size,
      nativeExcluded: Object.keys(excludedNative).length,
      widgetExcluded: Object.keys(excludedNativeWidget).length,
      excludedWidgetIds: Object.keys(excludedNativeWidget),
      excludedWidgetReasons: excludedNativeWidget,
    },
  });

  // Output must not reference GIFs anywhere.
  const gifHits = [];
  const walkOutput = (dir) => {
    for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
      const full = path.join(dir, entry.name);
      if (entry.isDirectory()) walkOutput(full);
      else if (entry.name.endsWith('.mjs')) throw new Error('Unexpected module loader: ' + full);
      else if (/\.(html|js|css|json|txt)$/.test(entry.name)) {
        const text = fs.readFileSync(full, 'utf8');
        if (text.includes('/gifs/') || /\.gif(?=["'?#)\s]|$)/i.test(text)) gifHits.push(path.relative(webRoot, full));
      }
    }
  };
  walkOutput(webRoot);
  assert(gifHits.length === 0, `GIF references found in output: ${gifHits.slice(0, 5).join(', ')}`);
  summary.checks.push({ name: 'no GIF references anywhere in output', ok: true });

  // ---- Homepage: hero tabbed live-demo browser + switch lifecycle ----
  await navigate('/');
  await waitFor(async () => {
    const s = await evaluate(CANVAS_STATE('dashboard'));
    return s.canvas && s.state === 'ready' && s.ready === 'true' && s.nonBlack > 0 && !s.overlay;
  }, 'homepage hero dashboard live demo ready', 30000);

  const dashboardEntry = entryForDemo(registry, 'dashboard');
  const dashboardMeta = expectedSourceLabel(dashboardEntry);
  const homeResources = await currentResources();
  const homeWasm = filterResources(homeResources, liveDemoWasmRegex);
  const homeNativeParts = filterResources(homeResources, nativePartRegex);
  assert(homeWasm.length === 0, `hero dashboard must not fetch live-demos wasm, got ${homeWasm.join(', ')}`);
  assert(homeNativeParts.length > 0, 'hero dashboard did not fetch a native deferred demo part');
  const home = await evaluate(`(() => {
    const browser = document.querySelector('[data-hero-demo-browser]');
    const tabs = [...(browser?.querySelectorAll('[role="tab"]') ?? [])];
    const selected = browser?.querySelector('[role="tab"][aria-selected="true"]');
    const figure = browser?.querySelector('.live-demo');
    return {
      h1: document.querySelector('h1')?.innerText.replace(/\\s+/g, ' ').trim(),
      hasCommand: document.body.innerText.includes('dart pub add artisanal'),
      statCards: document.querySelectorAll('.home-stat').length,
      hasFooter: !!document.querySelector('.site-footer'),
      hasSearch: !!document.querySelector('#site-search-input'),
      hasTablist: !!browser?.querySelector('[role="tablist"]'),
      tabCount: tabs.length,
      tabLabels: tabs.map((tab) => tab.innerText.trim()),
      tabsAccessible: tabs.every(
        (tab) => tab.tagName === 'BUTTON' && tab.getAttribute('role') === 'tab' && tab.hasAttribute('aria-selected'),
      ),
      selectedDemo: browser?.getAttribute('data-selected-demo'),
      selectedTab: selected?.getAttribute('data-hero-demo-tab'),
      selectedAria: selected?.getAttribute('aria-selected'),
      figureDemo: figure?.getAttribute('data-live-demo'),
      hostDemo: browser?.querySelector('[data-demo]')?.getAttribute('data-demo'),
      figureCount: browser?.querySelectorAll('.live-demo').length ?? 0,
      canvasCount: browser?.querySelectorAll('canvas').length ?? 0,
      source: browser?.querySelector('[data-hero-demo-source]')?.innerText.trim(),
      sourceHref: browser?.querySelector('[data-hero-demo-source-link]')?.getAttribute('href'),
      caption: browser?.querySelector('[data-hero-demo-caption]')?.innerText.trim(),
      stageHeight: Math.round(figure?.querySelector('.live-demo-stage')?.getBoundingClientRect().height ?? 0),
      hasExpand: !!figure?.querySelector('.live-demo-expand'),
      focusBadge: figure?.querySelector('.live-demo-focus-badge')?.textContent?.trim(),
    };
  })()`);
  assert(home.h1?.includes('Terminal apps.'), 'homepage hero heading missing');
  assert(home.hasCommand, 'homepage command pill missing');
  assert(home.statCards === 3, `expected 3 stat cards, got ${home.statCards}`);
  assert(home.hasFooter, 'footer missing');
  assert(home.hasSearch, 'header search box missing');
  assert(home.hasTablist, 'hero demo browser tablist missing');
  assert(home.tabCount >= 5, `expected at least 5 hero tabs, got ${home.tabCount}`);
  assert(home.tabsAccessible, 'hero tabs must be button[role=tab][aria-selected] elements');
  assert(
    home.selectedDemo === 'dashboard' && home.selectedTab === 'dashboard' && home.selectedAria === 'true',
    `unexpected initial hero selection: ${JSON.stringify({ selectedDemo: home.selectedDemo, selectedTab: home.selectedTab, selectedAria: home.selectedAria })}`,
  );
  assert(home.figureDemo === 'dashboard' && home.hostDemo === 'dashboard', 'hero initial host demo mismatch');
  assert(home.figureCount === 1 && home.canvasCount === 1, `expected one hero live host, got figures=${home.figureCount} canvases=${home.canvasCount}`);
  assert(home.source.endsWith(dashboardMeta.label), `hero source label mismatch: ${home.source} != ${dashboardMeta.label}`);
  assert(home.sourceHref === routeForEntry(dashboardEntry), `hero Source link mismatch: ${home.sourceHref}`);
  assert(home.caption && home.caption.length > 10, 'hero caption missing');
  assert(Math.abs(home.stageHeight - 580) <= 2, `hero stage height expected ~580, got ${home.stageHeight}`);
  assert(home.hasExpand, 'hero fullscreen expand button missing');
  assert(home.focusBadge === 'Click to focus', `unexpected initial focus badge: ${home.focusBadge}`);

  await evaluate('document.body.focus()');
  await clickSelector('[data-hero-toggle]');
  await waitFor(() => evaluate(`document.querySelector('#hero-demo-panel .demo-source')?.textContent.includes('class DashboardModel')`), 'dashboard source');
  await clickSelector('[data-hero-toggle]');
  await clickSelector('#live-demo-dashboard canvas');
  await waitFor(async () => {
    const s = await evaluate(CANVAS_STATE('dashboard'));
    return s.active && s.focusedAttr === 'true' && s.focusBadge === 'Focused · keys captured' ? s : null;
  }, 'hero dashboard focuses and shows focused badge', 5000);

  const beforeEarth = await evaluate(HERO_STATE);
  const resourcesBeforeEarth = await currentResources();
  const earthEntry = entryForDemo(registry, 'earth');
  const earthMeta = expectedSourceLabel(earthEntry);
  await clickSelector('[data-hero-demo-tab="earth"]');
  const earthSelected = await waitFor(async () => {
    const state = await evaluate(HERO_STATE);
    return state?.selectedDemo === 'earth' &&
      state.selectedTabs?.length === 1 &&
      state.selectedTabs[0] === 'earth' &&
      state.figureDemo === 'earth' &&
      state.hostDemo === 'earth'
      ? state
      : null;
  }, 'Earth tab switches hero demo', 10000);
  assert(earthSelected.figureCount === 1, `expected one host after Earth switch, got ${earthSelected.figureCount}`);
  assert(earthSelected.canvasCount === 1, `expected one canvas after Earth switch, got ${earthSelected.canvasCount}`);
  assert(earthSelected.oldDashboardGone, 'previous dashboard host was not removed on switch');
  assert(earthSelected.source.endsWith(earthMeta.label), `Earth source label mismatch: ${earthSelected.source} != ${earthMeta.label}`);
  assert(earthSelected.sourceHref === routeForEntry(earthEntry), `Earth Source link mismatch: ${earthSelected.sourceHref}`);
  assert(earthSelected.caption && earthSelected.caption !== beforeEarth.caption, 'Earth caption did not update');
  assert(Math.abs(earthSelected.stageHeight - 580) <= 2, `Earth stage height expected ~580, got ${earthSelected.stageHeight}`);

  await waitFor(async () => {
    const s = await evaluate(CANVAS_STATE('earth'));
    return s.canvas && s.state === 'ready' && s.ready === 'true' && s.nonBlack > 0 && !s.overlay ? s : null;
  }, 'Earth live demo ready after tab switch', 30000);
  const earthReady = await evaluate(CANVAS_STATE('earth'));
  assert(earthReady.focusBadge === 'Click to focus', `unexpected Earth focus badge: ${earthReady.focusBadge}`);
  assert(earthReady.canvasWidth > 0 && earthReady.canvasHeight > 0, 'Earth canvas has zero size');
  const resourcesAfterEarth = await currentResources();
  const earthWasm = filterResources(resourcesAfterEarth, liveDemoWasmRegex);
  assert(earthWasm.length === 0, `Earth switch must not fetch live-demos wasm, got ${earthWasm.join(', ')}`);
  const earthLoadedChunks = filterResources(resourcesAfterEarth, nativePartRegex).filter(
    (name) => !resourcesBeforeEarth.includes(name),
  );
  assert(
    earthLoadedChunks.length > 0,
    `Earth activation did not lazy-load a native JS part (before=${resourcesBeforeEarth.length}, after=${resourcesAfterEarth.length})`,
  );

  const keyNav = await evaluate(`(() => {
    const tab = document.querySelector('[data-hero-demo-tab="earth"]');
    if (!tab) return false;
    tab.focus();
    tab.dispatchEvent(new KeyboardEvent('keydown', { key: 'ArrowLeft', bubbles: true, cancelable: true }));
    return true;
  })()`);
  assert(keyNav, 'Earth tab missing for keyboard navigation check');
  await waitFor(async () => {
    const state = await evaluate(`(() => {
      const browser = document.querySelector('[data-hero-demo-browser]');
      return {
        selectedDemo: browser?.getAttribute('data-selected-demo'),
        activeTab: document.activeElement?.getAttribute?.('data-hero-demo-tab') ?? null,
      };
    })()`);
    return state?.selectedDemo === 'dashboard' && state.activeTab === 'dashboard' ? state : null;
  }, 'ArrowLeft moves hero tab selection and focus', 8000);
  await waitFor(async () => {
    const s = await evaluate(CANVAS_STATE('dashboard'));
    return s.canvas && s.state === 'ready' && s.ready === 'true' && !s.overlay ? s : null;
  }, 'dashboard live demo ready after switching back by keyboard', 20000);

  const logsEntry = entryForDemo(registry, 'logs');
  const logsMeta = expectedSourceLabel(logsEntry);
  await clickSelector('[data-hero-demo-tab="logs"]');
  await waitFor(async () => {
    const state = await evaluate(HERO_STATE);
    const s = await evaluate(CANVAS_STATE('logs'));
    return state?.selectedDemo === 'logs' &&
      state.selectedTabs?.length === 1 &&
      state.selectedTabs[0] === 'logs' &&
      state.figureDemo === 'logs' &&
      state.hostDemo === 'logs' &&
      s.canvas &&
      s.state === 'ready' &&
      s.ready === 'true' &&
      s.nonBlack > 0 &&
      !s.overlay
      ? state
      : null;
  }, 'Logs live demo ready after tab switch', 30000);
  const logsState = await evaluate(HERO_STATE);
  assert(logsState.figureCount === 1, `expected one host after Logs switch, got ${logsState.figureCount}`);
  assert(logsState.canvasCount === 1, `expected one canvas after Logs switch, got ${logsState.canvasCount}`);
  assert(logsState.oldEarthGone, 'previous Earth host was not removed on switch');
  assert(logsState.source.endsWith(logsMeta.label), `Logs source label mismatch: ${logsState.source} != ${logsMeta.label}`);
  assert(logsState.sourceHref === routeForEntry(logsEntry), `Logs Source link mismatch: ${logsState.sourceHref}`);
  assert(logsState.caption && logsState.caption !== earthSelected.caption, 'Logs caption did not update');
  assert(Math.abs(logsState.stageHeight - 580) <= 2, `Logs stage height expected ~580, got ${logsState.stageHeight}`);

  const logsBefore = await evaluate(CANVAS_STATE('logs'));
  await sleep(1200);
  const logsAfter = await evaluate(CANVAS_STATE('logs'));
  assert(logsBefore.hash !== logsAfter.hash, 'hero logs demo did not repaint under frameTick');
  const heroAfterLogsResources = await currentResources();
  const heroWasmRequests = filterResources(heroAfterLogsResources, liveDemoWasmRegex);
  assert(heroWasmRequests.length === 0, `hero must not fetch live-demos wasm, got ${heroWasmRequests.join(', ')}`);
  const heroLiveDemoRequests = filterResources(heroAfterLogsResources, liveDemoResourcesRegex);
  assert(
    heroLiveDemoRequests.length === 0,
    `native hero demo must not load /live-demos/ assets, got ${heroLiveDemoRequests.join(', ')}`,
  );

  summary.checks.push({
    name: 'homepage hero demo browser: tablist, native Dashboard/Earth/Logs (no wasm), Earth switch lifecycle, keyboard arrows, Logs streaming',
    ok: true,
    detail: {
      tabs: home.tabLabels,
      stageHeight: home.stageHeight,
      earthSource: earthSelected.source,
      earthChunks: basenames(earthLoadedChunks),
      initialDashboardParts: homeNativeParts.length,
      initialDashboardBytes: resourceBytes(homeNativeParts),
      nativePartsCount: filterResources(heroAfterLogsResources, nativePartRegex).length,
      nativePartsBytes: resourceBytes(filterResources(heroAfterLogsResources, nativePartRegex)),
      wasmRequests: basenames(heroWasmRequests),
      logsSource: logsState.source,
      logsHash: [logsBefore.hash, logsAfter.hash],
    },
  });

  // ---- Docs 101 page ----
  await navigate('/docs/docs_index');
  const docs = await evaluate(`(() => {
    const h1s = [...document.querySelectorAll('h1')].map((h) => h.innerText.trim());
    return {
      title: document.title,
      h1s,
      description: document.querySelector('.content > p:first-child')?.innerText.trim(),
      sidebarGroups: [...document.querySelectorAll('.sidebar-group summary')].map((h) => h.innerText.trim()),
      sidebarLinks: [...document.querySelectorAll('.sidebar a')].map((a) => a.getAttribute('href')),
      toc: [...document.querySelectorAll('aside.toc a')].map((a) => a.innerText.trim()),
      consoleLink: [...document.querySelectorAll('.content a')].some((a) => a.getAttribute('href') === '/docs/components/console'),
      landing: [...document.querySelectorAll('div.sidebar-group a')].filter(a => a.offsetHeight).map(a => a.textContent),
      topics: document.querySelectorAll('#choose-a-starting-point + ul a').length,
      featured: document.querySelectorAll('.hero-demo-tab').length,
    };
  })()`);
  assert(docs.title === 'Introduction | Artisanal', `unexpected title: ${docs.title}`);
  assert(docs.h1s.length === 1 && docs.h1s[0] === 'Introduction', `h1s: ${JSON.stringify(docs.h1s)}`);
  assert(docs.description && docs.description.length > 20, 'docs description missing');
  for (const group of ['Core Concepts', 'Behaviors', 'Prompts & CLI', 'Widgets', 'Text & styling', 'Terminal & rendering', 'Editors', 'Guides', 'API Reference', 'Examples']) {
    assert(docs.sidebarGroups.includes(group), `sidebar group missing: ${group}`);
  }
  assert(!docs.sidebarGroups.includes('Spike proofs'), 'spike proofs group should be gone');
  assert(docs.sidebarLinks.includes('/docs/docs_index'), 'sidebar link to docs_index missing');
  assert(docs.sidebarLinks.includes('/docs/examples'), 'sidebar link to examples missing');
  assert(docs.toc.length > 0, 'docs TOC empty');
  assert(docs.consoleLink, 'relative .md link was not rewritten to /docs/components/console');
  assert(docs.landing.join('|') === 'Introduction|Installation|Quick Start', 'missing entry links ' + docs.landing);
  assert(docs.topics === 6 && docs.featured === 6, 'missing introduction links or showcase');
  await waitFor(async () => (await evaluate(CANVAS_STATE('dashboard'))).nonBlack > 0, 'intro dashboard', 30000);
  await navigate('/docs/installation');
  assert(await evaluate("document.querySelector('.content').innerText.includes('dart pub add artisanal_widgets')"), 'widget installation missing');
  await navigate('/docs/quick-start');
  await waitFor(async () => await evaluate("document.querySelector('.content canvas')?.getAttribute('data-live-demo-output')?.includes('Ready to build')"), 'quick start output', 25000);
  await navigate('/docs/guides/widgets');
  assert(await evaluate(`(() => {
    const group = [...document.querySelectorAll('details.sidebar-group')].find(g => g.querySelector('summary').textContent === 'Widgets');
    return group?.open && [...group.querySelectorAll('a[href*="#"]')].every(a => document.getElementById(a.hash.slice(1)));
  })()`), 'widget links missing');
  summary.checks.push({
    name: 'docs 101 page from real docs/ (title/description/sidebar/TOC/link rewrite)',
    ok: true,
    detail: { title: docs.title, groups: docs.sidebarGroups, toc: docs.toc.length },
  });

  async function checkWindow(id) {
    const result = await evaluate(`(() => {
      const demo = document.querySelector('[data-live-demo="${id}"]');
      const win = demo.closest('.demo-window');
      const pane = win.querySelector('.demo-source');
      const canvas = demo.querySelector('canvas');
      const height = win.offsetHeight;
      win.querySelector('[data-view="Source"]').click();
      const visible = pane.offsetHeight > 0 && getComputedStyle(pane).visibility === 'visible' &&
        win.offsetHeight === height && getComputedStyle(demo).visibility === 'hidden';
      win.querySelector('[data-view="Preview"]').click();
      return {visible, full: pane.textContent, highlighted: !!pane.querySelector('.tok-kw'),
        restored: canvas === demo.querySelector('canvas') && getComputedStyle(demo).visibility === 'visible',
        stageHeight: demo.querySelector('.live-demo-stage').getBoundingClientRect().height};
    })()`);
    assert(result.visible && result.restored && result.highlighted, 'view switch failed for ' + id);
    return result;
  }
  await navigate('/docs/components/markdown');
  const snippet = await checkWindow('snippet_components_markdown_0');
  assert(snippet.full.trimEnd() === firstDartFullSnippet().block.join('\n').trimEnd(), 'markdown source mismatch');
  summary.checks.push({name:'Markdown preview and highlighted source share one window', ok:true});

  // ---- Console doc page: highlighting, breadcrumbs, prev/next, related examples ----
  await navigate('/docs/components/console');
  const lastConsole = 'snippet_components_console_41';
  assert(await evaluate(`document.querySelector('[data-live-demo="${lastConsole}"]').dataset.liveDemoState === 'idle'`), 'offscreen playback started before scrolling');
  const consoleDoc = await evaluate(`(() => {
    const breadcrumbs = document.querySelector('.breadcrumbs');
    const crumbLabels = [...(breadcrumbs?.querySelectorAll('.breadcrumb-link, .breadcrumb-current, .breadcrumb-label') ?? [])].map((e) => e.innerText.trim());
    const crumbLinks = [...(breadcrumbs?.querySelectorAll('a') ?? [])].map((a) => ({ label: a.innerText.trim(), href: a.getAttribute('href') }));
    const nav = document.querySelector('.page-nav');
    const prev = nav?.querySelector('.page-nav-prev');
    const next = nav?.querySelector('.page-nav-next');
    const related = document.querySelector('.related-examples');
    const relatedLinks = [...(related?.querySelectorAll('a') ?? [])].map((a) => a.getAttribute('href'));
    const relatedBadges = [...(related?.querySelectorAll('.pill') ?? [])].map((p) => p.innerText.trim());
    const codePanes = [...document.querySelectorAll('.content .snippet-window pre, .content .code-block pre')];
    const overflowX = codePanes.length ? codePanes.map((p) => getComputedStyle(p).overflowX) : [];
    const maxHeights = codePanes.length ? codePanes.map((p) => getComputedStyle(p).maxHeight) : [];
    const tokCounts = {};
    for (const kind of ['kw', 'str', 'com', 'num', 'type', 'ann']) {
      tokCounts[kind] = document.querySelectorAll('.content .tok-' + kind).length;
    }
    return {
      crumbLabels,
      crumbLinks,
      hasNav: !!nav,
      prevHref: prev?.getAttribute('href') ?? null,
      nextHref: next?.getAttribute('href') ?? null,
      relatedCount: relatedLinks.length,
      relatedLinks,
      relatedBadges,
      tokCounts,
      codePaneCount: codePanes.length,
      allScrollCapped: codePanes.length > 0 && codePanes.every((p) => p.classList.contains('snippet-scroll') && (p.classList.contains('code-block-pre') || !!p.closest('.snippet-window'))),
      allHorizontalAuto: overflowX.length > 0 && overflowX.every((v) => v === 'auto' || v === 'scroll'),
      allMaxHeightCapped: maxHeights.length > 0 && maxHeights.every((v) => v !== 'none' && parseFloat(v) <= 480),
      pageOverflow: document.documentElement.scrollWidth - window.innerWidth,
      textHasEscapedGeneric: (document.querySelector('.content')?.textContent ?? '').includes('<String>[]'),
      rawInnerHtmlHasInfoTag: (document.querySelector('.content')?.innerHTML ?? '').includes('<info>'),
    };
  })()`);
  assert(consoleDoc.crumbLabels.join('|') === 'Home|Docs|Prompts & CLI|Print and prompt from a CLI', `unexpected console breadcrumbs: ${consoleDoc.crumbLabels}`);
  assert(consoleDoc.crumbLinks.some((l) => l.label === 'Home' && l.href === '/'), `Home breadcrumb missing: ${JSON.stringify(consoleDoc.crumbLinks)}`);
  assert(consoleDoc.crumbLinks.some((l) => l.label === 'Docs' && l.href === '/docs/docs_index'), `Docs breadcrumb missing: ${JSON.stringify(consoleDoc.crumbLinks)}`);
  assert(consoleDoc.hasNav && consoleDoc.nextHref === '/docs/components/args', `console page next link wrong: ${consoleDoc.hasNav} ${consoleDoc.nextHref}`);
  assert(consoleDoc.relatedCount > 0, 'console doc page has no related examples strip');
  assert(consoleDoc.relatedLinks.every((href) => href.startsWith('/docs/examples/')), `unexpected related hrefs: ${consoleDoc.relatedLinks}`);
  assert(consoleDoc.relatedLinks.some((href) => href === '/docs/examples/widgets/debug_console' || href === '/docs/examples/core/lipgloss-console-tags'), `console related examples missing console entries: ${consoleDoc.relatedLinks}`);
  assert(consoleDoc.relatedBadges.includes('live') && consoleDoc.relatedBadges.includes('static'), `related examples missing live/static badges: ${consoleDoc.relatedBadges}`);
  for (const kind of ['kw', 'str', 'com', 'num', 'type', 'ann']) {
    assert(consoleDoc.tokCounts[kind] > 0, `console doc missing tok-${kind} spans: ${JSON.stringify(consoleDoc.tokCounts)}`);
  }
  assert(consoleDoc.codePaneCount > 0 && consoleDoc.allScrollCapped, `console doc code panes not scroll-capped (${consoleDoc.codePaneCount})`);
  assert(consoleDoc.allHorizontalAuto, 'console doc code panes missing horizontal scroll');
  assert(consoleDoc.allMaxHeightCapped, 'console doc code panes not max-height capped');
  assert(consoleDoc.pageOverflow <= 1, `console doc page overflows horizontally by ${consoleDoc.pageOverflow}px`);
  assert(consoleDoc.textHasEscapedGeneric, 'escaped <String>[] generic text missing from console doc');
  assert(!consoleDoc.rawInnerHtmlHasInfoTag, 'raw <info> tag leaked into console doc HTML');
  summary.checks.push({
    name: 'console doc: breadcrumbs, prev/next, related examples (live/static), Dart highlighting, escaped HTML, scroll-capped code',
    ok: true,
    detail: {
      breadcrumbs: consoleDoc.crumbLabels,
      next: consoleDoc.nextHref,
      related: consoleDoc.relatedLinks,
      tokCounts: consoleDoc.tokCounts,
      codePanes: consoleDoc.codePaneCount,
    },
  });

  // ---- Console doc full programs: live scripted playback embeds ----
  const consoleSnippetExpectations = [
    {
      id: 'snippet_components_console_0',
      label: 'quick start',
      contains: ['Hello, Ada Lovelace', '> Ada Lovelace', '> y'],
    },
    {
      id: 'snippet_components_console_13',
      label: 'prompt validators',
      contains: ['Email: ada@example.com', 'Port: 8080', 'Name: Ada Lovelace', '> ada@example.com'],
    },
    {
      id: 'snippet_components_console_26',
      label: 'inline animations',
      contains: ['Downloading'],
      // Redraw-in-place frames render "Downloading [====] 100% …"; the
      // plain-mode "Downloading 100%" line format is gone by design.
      matches: [/Downloading \[[^\]]*\] 100%/],
    },
    {
      id: 'snippet_components_console_39',
      label: 'stream routing',
      contains: ['stdout: report.csv', 'stderr: Skipped row 3'],
    },
    {
      id: 'snippet_components_console_40',
      label: 'status messages',
      contains: ['Tests passed', 'Publish cancelled'],
    },
  ];
  consoleSnippetExpectations.push(
    {id:'snippet_components_console_4', label:'release', contains:['Packages','Checks passed']},
    {id:'snippet_components_console_6', label:'tags', contains:['Information message','Success!']},
    {id:'snippet_components_console_17', label:'table', contains:['Package','Widgets']},
  );
  const consoleSnippetDetails = {};
  for (const expectation of consoleSnippetExpectations) {
    const { id } = expectation;
    assert(metaDemos[id], `live_demo_meta.json missing console snippet ${id}`);
    assert(metaDemos[id].kind === 'console', `console snippet ${id} kind != console`);
    await evaluate(`document.querySelector('[data-live-demo="${id}"]')?.scrollIntoView({ block: 'center' })`);
    await waitFor(
      async () => {
        const s = await evaluate(CANVAS_STATE(id));
        return (
          s.canvas &&
          s.state === 'ready' &&
          s.ready === 'true' &&
          s.nonBlack > 0 &&
          !s.overlay &&
          s.error === '' &&
          s.finished &&
          expectation.contains.every((needle) => s.output.includes(needle)) &&
          (expectation.matches ?? []).every((pattern) => pattern.test(s.output))
        );
      },
      `console snippet ${expectation.label} (${id}) live scripted output`,
      30000,
    );
    const s = await evaluate(CANVAS_STATE(id));
    assert(s.output.length > 0, `console snippet ${id} produced no output`);
    assert(Math.abs(s.stageHeight - 320) <= 4, `console snippet ${id} stage height ${s.stageHeight} != ~320`);
    assert(
      s.caption.toLowerCase().includes('scripted console playback'),
      `console snippet ${id} missing scripted playback caption: ${s.caption}`,
    );
    for (const needle of expectation.contains) {
      assert(s.output.includes(needle), `console snippet ${id} output missing ${JSON.stringify(needle)}: ${s.output.slice(0, 400)}`);
    }
    for (const pattern of expectation.matches ?? []) {
      assert(pattern.test(s.output), `console snippet ${id} output missing ${pattern}: ${s.output.slice(0, 400)}`);
    }
    if (id === 'snippet_components_console_39' || id === 'snippet_components_console_40') {
      const layout = await evaluate(`(() => {
        const demo = document.querySelector('[data-live-demo="${id}"]');
        const frame = demo.closest('.demo-window');
        const source = frame.querySelector('.demo-source');
        const tabs = frame.querySelector('.demo-switch');
        const original = frame.style.cssText;
        frame.querySelector('[data-view="Split"]').click();
        try {
          frame.style.cssText += ';width:760px;max-width:none';
          const output = demo.getBoundingClientRect();
          const code = source.getBoundingClientRect();
          const paired = code.width > 0 && code.right <= output.left + 1 &&
            output.width > 0 && tabs.offsetWidth > 0 && getComputedStyle(demo).visibility === 'visible';
          frame.style.width = '340px';
          const compact = tabs.offsetWidth > 0 && source.getBoundingClientRect().bottom <= demo.getBoundingClientRect().top + 1;
          frame.querySelector('[data-view="Preview"]').click();
          return { paired, compact };
        } finally {
          frame.style.cssText = original;
        }
      })()`);
      assert(layout.paired && layout.compact, `invalid console layout ${id}: ${JSON.stringify(layout)}`);
    }
    consoleSnippetDetails[id] = {
      state: s.state,
      finished: s.finished,
      stageHeight: s.stageHeight,
      outputChars: s.output.length,
      outputPreview: s.output.slice(0, 240),
    };
  }
  summary.checks.push({
    name: 'console doc full programs: 8 scripted live console embeds ready with expected output',
    ok: true,
    detail: consoleSnippetDetails,
  });

  // ---- Console doc runner fragments: wrapped scripted live console demos ----
  const consoleRunnerExpectations = [
    {
      id: 'snippet_components_console_1',
      label: 'configure a console',
      contains: [],
      allowEmptyOutput: true,
    },
    {
      id: 'snippet_components_console_2',
      label: 'testing configuration',
      contains: [],
      allowEmptyOutput: true,
    },
    {
      id: 'snippet_components_console_3',
      label: 'basic output',
      contains: ['Loading... done', 'Missing configuration'],
    },
    {
      id: 'snippet_components_console_5',
      label: 'alert boxes',
      contains: ['This is an important alert!', 'This is a multi-line alert', '- Point 1'],
    },
    {
      id: 'snippet_components_console_7',
      label: 'custom styles',
      contains: ['My Brand', 'Important content'],
    },
    {
      id: 'snippet_components_console_8',
      label: 'direct styling',
      contains: ['Styled text'],
    },
    {
      id: 'snippet_components_console_9',
      label: 'text input',
      contains: ['> Ada Lovelace', '> ada@example.com'],
    },
    {
      id: 'snippet_components_console_10',
      label: 'confirm dialogs',
      contains: ['> y'],
    },
    {
      id: 'snippet_components_console_11',
      label: 'selection prompts',
      contains: ['You chose: Option 2', 'Selected color: Green', '> 1'],
    },
    {
      id: 'snippet_components_console_12',
      label: 'password input',
      contains: ['Enter your password:', '> ••••••••'],
    },
    {
      id: 'snippet_components_console_14',
      label: 'simple tasks',
      contains: ['Processing files'],
      // Console.task clears its line on done; the needle only exists
      // transiently while the task runs, so sightings are tracked.
      transient: true,
    },
    {
      id: 'snippet_components_console_15',
      label: 'complex tasks',
      contains: ['Step 1: Preparing', 'Step 2: Deploying', 'Step 3: Verifying'],
    },
    {
      id: 'snippet_components_console_16',
      label: 'task group',
      contains: ['Setup', 'Install dependencies', 'Completed 3 task(s)', 'All tasks completed successfully'],
    },
    {
      id: 'snippet_components_console_18',
      label: 'trees',
      contains: ['Folder 1', 'File 1.txt'],
    },
    {
      id: 'snippet_components_console_19',
      label: 'progress bars',
      // Redraw-in-place: 'Downloading' is transient (bar line), completion
      // leaves only the done message on screen.
      contains: ['Downloading', '100% complete'],
      transient: true,
    },
    {
      id: 'snippet_components_console_20',
      label: 'listings',
      contains: ['Item 1', 'First level'],
    },
    {
      id: 'snippet_components_console_21',
      label: 'components helper',
      contains: ['Heads up!', 'Version', '1.2.3'],
    },
    {
      id: 'snippet_components_console_22',
      label: 'verbosity control',
      contains: [],
      allowEmptyOutput: true,
    },
    {
      id: 'snippet_components_console_23',
      label: 'interactive mode',
      contains: ['Using default settings'],
    },
    {
      id: 'snippet_components_console_24',
      label: 'terminal detection',
      // terminalWidth now resolves to the pane width (ambient), so the
      // printed width varies; the dark-background line is stable.
      contains: ['ColorProfile.trueColor', '\ntrue'],
    },
    {
      id: 'snippet_components_console_25',
      label: 'desktop notifications',
      contains: ['Notification accepted: false', 'Grant browser notification permission'],
    },
    {
      id: 'snippet_components_console_27',
      label: 'diff comment anchors',
      contains: ["lib/example.dart:right line 13", "print('Bar')"],
    },
    {
      id: 'snippet_components_console_28',
      label: 'programmatic anchor access',
      contains: ['lib/example.dart:right line 13', 'lib/example.dart:right line 10'],
    },
    {
      id: 'snippet_components_console_29',
      label: 'diff comment selection',
      contains: ['Selected line in lib/example.dart', "print('Bar')"],
    },
    {
      id: 'snippet_components_console_30',
      label: 'diff set selection',
      contains: ['Selected line 12'],
    },
    {
      id: 'snippet_components_console_31',
      label: 'diff selection state',
      contains: ['Anchor: lib/example.dart:+12', 'Selected after clear: null'],
    },
    {
      id: 'snippet_components_console_32',
      label: 'diff display modes',
      contains: ['lib/example.dart'],
    },
    {
      id: 'snippet_components_console_33',
      label: 'diff custom styles',
      contains: ["print('Bar')", 'lib/example.dart'],
    },
    {
      id: 'snippet_components_console_34',
      label: 'diff styles from colors',
      contains: ['Theme-aware diff styles applied: unified'],
    },
    {
      id: 'snippet_components_console_35',
      label: 'diff model api',
      contains: ['File: lib/example.dart → lib/example.dart', '  +1 -0'],
    },
    {
      id: 'snippet_components_console_36',
      label: 'diff non-interactive mode',
      contains: ["print('Bar')", 'lib/example.dart'],
    },
    {
      id: 'snippet_components_console_37',
      label: 'renderer options string renderer',
      contains: [],
      allowEmptyOutput: true,
    },
    {
      id: 'snippet_components_console_38',
      label: 'renderer options terminal renderer',
      contains: [],
      allowEmptyOutput: true,
    },
    {
      id: 'snippet_components_console_41',
      label: 'integration with args',
      contains: ['My Command', 'This command uses the console', 'Hello, test!', '> test'],
    },
  ];
  const consoleRunnerIds = consoleRunnerExpectations.map((expectation) => expectation.id);
  const consolePageLiveDemos = await evaluate(`(() => {
    const ids = [...document.querySelectorAll('.content [data-live-demo^="snippet_components_console_"]')]
      .map((el) => el.getAttribute('data-live-demo'));
    const codeBlocks = [...document.querySelectorAll('.content .code-block')];
    return { count: ids.length, unique: [...new Set(ids)].sort(), codeBlocks: codeBlocks.length };
  })()`);
  assert(
    consolePageLiveDemos.count === 42 && consolePageLiveDemos.unique.length === 42,
    `expected 42 console embeds (8 full + 34 runner) on console page, got ${consolePageLiveDemos.count} (${consolePageLiveDemos.unique.join(', ')})`,
  );
  assert(
    consoleRunnerIds.length === 34 && consoleRunnerIds.every((id) => consolePageLiveDemos.unique.includes(id)),
    `console page missing runner embeds: ${consoleRunnerIds.filter((id) => !consolePageLiveDemos.unique.includes(id)).join(', ')}`,
  );
  assert(
    consolePageLiveDemos.codeBlocks === 0,
    `expected 0 static plain-dart code blocks on console page, got ${consolePageLiveDemos.codeBlocks}`,
  );
  const consoleRunnerDetails = {};
  for (const expectation of consoleRunnerExpectations) {
    const { id } = expectation;
    assert(metaDemos[id], `live_demo_meta.json missing console runner snippet ${id}`);
    assert(metaDemos[id].kind === 'console', `console runner snippet ${id} kind != console`);
    assert(metaDemos[id].height === 320, `console runner snippet ${id} height != 320`);
    await evaluate(`document.querySelector('[data-live-demo="${id}"]')?.scrollIntoView({ block: 'center' })`);
    const transientSeen = new Set();
    await waitFor(
      async () => {
        const s = await evaluate(CANVAS_STATE(id));
        for (const needle of expectation.contains) {
          if (s.output?.includes(needle)) transientSeen.add(needle);
        }
        const needlesSatisfied = expectation.contains.every(
          (needle) => s.output?.includes(needle) || transientSeen.has(needle),
        );
        return (
          s.canvas &&
          s.state === 'ready' &&
          s.ready === 'true' &&
          !s.overlay &&
          s.error === '' &&
          s.finished &&
          (expectation.allowEmptyOutput || expectation.transient || s.output.length > 0) &&
          needlesSatisfied
        );
      },
      `console runner fragment ${expectation.label} (${id}) live scripted output`,
      expectation.timeoutMs ?? 60000,
    );
    const s = await evaluate(CANVAS_STATE(id));
    assert(s.output.length > 0 || expectation.allowEmptyOutput || expectation.transient, `console runner snippet ${id} produced no output`);
    assert(Math.abs(s.stageHeight - 320) <= 4, `console runner snippet ${id} stage height ${s.stageHeight} != ~320`);
    assert(
      s.caption.toLowerCase().includes('scripted console playback'),
      `console runner snippet ${id} missing scripted playback caption: ${s.caption}`,
    );
    for (const needle of expectation.contains) {
      assert(
        s.output.includes(needle) || transientSeen.has(needle),
        `console runner snippet ${id} output missing ${JSON.stringify(needle)}: ${s.output.slice(0, 400)}`,
      );
    }
    consoleRunnerDetails[id] = {
      state: s.state,
      finished: s.finished,
      stageHeight: s.stageHeight,
      outputChars: s.output.length,
      outputPreview: s.output.slice(0, 240),
    };
  }
  summary.checks.push({
    name: 'console doc runner fragments: 34 wrapped scripted live console embeds ready+finished with expected output',
    ok: true,
    detail: consoleRunnerDetails,
  });

  // ---- Ported web-compile snippet embeds on renderer / args / terminal docs ----
  const portedSnippetExpectations = [
    {
      id: 'snippet_concepts_renderer_0',
      route: '/docs/concepts/renderer',
      label: 'renderer quick start',
      contains: ['Hello from TerminalRenderer', 'ColorProfile.ansi256'],
    },
    {
      id: 'snippet_concepts_renderer_1',
      route: '/docs/concepts/renderer',
      label: 'renderer auto-detect',
      contains: ['Auto-detected colors'],
    },
    {
      id: 'snippet_concepts_renderer_5',
      route: '/docs/concepts/renderer',
      label: 'renderer color profile',
      contains: ['ColorProfile.ascii'],
    },
    {
      id: 'snippet_components_args_0',
      route: '/docs/components/args',
      label: 'args serve command',
      contains: ['My Application', 'serve', 'Start the development server.'],
    },
    {
      id: 'snippet_components_terminal_4',
      route: '/docs/components/terminal',
      label: 'shared stdin stream',
      contains: [],
      allowEmptyOutput: true,
    },
  ];
  const portedSnippetDetails = {};
  for (const expectation of portedSnippetExpectations) {
    const { id } = expectation;
    assert(metaDemos[id], `live_demo_meta.json missing ported snippet ${id}`);
    assert(metaDemos[id].kind === 'console', `ported snippet ${id} kind != console`);
    await navigate(expectation.route);
    await evaluate(`document.querySelector('[data-live-demo="${id}"]')?.scrollIntoView({ block: 'center' })`);
    await waitFor(
      async () => {
        const s = await evaluate(CANVAS_STATE(id));
        return (
          s.canvas &&
          s.state === 'ready' &&
          s.ready === 'true' &&
          s.nonBlack > 0 &&
          !s.overlay &&
          s.finished &&
          expectation.contains.every((needle) => s.output.includes(needle))
        );
      },
      `ported console snippet ${expectation.label} (${id}) live scripted output`,
      30000,
    );
    const s = await evaluate(CANVAS_STATE(id));
    assert(
      expectation.allowEmptyOutput || s.output.length > 0,
      `ported console snippet ${id} produced no output`,
    );
    if (s.output.length === 0) {
      assert(expectation.allowEmptyOutput, `ported console snippet ${id} output is empty`);
    }
    assert(Math.abs(s.stageHeight - 320) <= 4, `ported console snippet ${id} stage height ${s.stageHeight} != ~320`);
    assert(
      s.caption.toLowerCase().includes('scripted console playback'),
      `ported console snippet ${id} missing scripted playback caption: ${s.caption}`,
    );
    for (const needle of expectation.contains) {
      assert(s.output.includes(needle), `ported console snippet ${id} output missing ${JSON.stringify(needle)}: ${s.output.slice(0, 400)}`);
    }
    portedSnippetDetails[id] = {
      route: expectation.route,
      state: s.state,
      finished: s.finished,
      stageHeight: s.stageHeight,
      outputChars: s.output.length,
      outputPreview: s.output.slice(0, 240),
    };
  }
  summary.checks.push({
    name: 'ported renderer/args/terminal snippets: 5 live console embeds ready+finished with expected output',
    ok: true,
    detail: portedSnippetDetails,
  });

  // ---- Interactive terminal snippets: canvas-driven StdioTerminal/Console ----
  const terminalDetails = {};
  async function waitTerminalReady(id, needle) {
    return waitFor(
      async () => {
        const s = await evaluate(CANVAS_STATE(id));
        return (
          s.canvas &&
          s.state === 'ready' &&
          s.ready === 'true' &&
          s.nonBlack > 0 &&
          !s.overlay &&
          s.error === '' &&
          s.liveOutput.includes(needle)
            ? s
            : null
        );
      },
      `terminal snippet ${id} ready showing ${JSON.stringify(needle)}`,
      20000,
    );
  }
  async function focusTerminal(id) {
    await clickSelector(`#live-demo-${id} canvas`);
    await waitFor(async () => {
      const s = await evaluate(CANVAS_STATE(id));
      return s.active && s.focusedAttr === 'true' ? s : null;
    }, `terminal snippet ${id} focuses`, 5000);
  }
  async function typeTerminalText(text) {
    for (const ch of text) {
      const upper = ch.toUpperCase();
      await dispatchKey(ch, 'Key' + upper, upper.charCodeAt(0), { text: ch });
      await sleep(60);
    }
  }
  async function waitTerminalFinished(id, needle) {
    return waitFor(
      async () => {
        const s = await evaluate(CANVAS_STATE(id));
        return s.finished && s.output.includes(needle) && s.error === '' ? s : null;
      },
      `terminal snippet ${id} finished with ${JSON.stringify(needle)}`,
      12000,
    );
  }

  assert(metaDemos['snippet_components_bubbles_0']?.kind === 'terminal', 'bubbles_0 should be a terminal snippet');
  await navigate('/docs/components/bubbles');
  await evaluate(`document.querySelector('[data-live-demo="snippet_components_bubbles_0"]')?.scrollIntoView({ block: 'center' })`);
  const bubblesBefore = await waitTerminalReady('snippet_components_bubbles_0', 'Name:');
  assert(bubblesBefore.caption.toLowerCase().includes('click'), `terminal embed missing default focus caption: ${bubblesBefore.caption}`);
  assert(!bubblesBefore.caption.toLowerCase().includes('scripted console playback'), 'terminal embed must not show scripted playback caption');
  await focusTerminal('snippet_components_bubbles_0');
  await typeTerminalText('Ada');
  await dispatchKey('Enter', 'Enter', 13, { text: '\r' });
  const bubblesDone = await waitTerminalFinished('snippet_components_bubbles_0', 'Hello Ada');
  assert(bubblesDone.liveOutput.includes('Hello Ada'), `bubbles_0 missing completion line: ${bubblesDone.liveOutput}`);
  terminalDetails.snippet_components_bubbles_0 = {
    before: bubblesBefore.liveOutput,
    after: bubblesDone.output,
    finished: bubblesDone.finished,
  };

  // Select (ArrowDown/Enter) followed by a second MultiSelect prompt reusing
  // the same StdioTerminal instance after dispose.
  await evaluate(`document.querySelector('[data-live-demo="snippet_components_bubbles_1"]')?.scrollIntoView({ block: 'center' })`);
  await waitTerminalReady('snippet_components_bubbles_1', 'Choose one');
  await focusTerminal('snippet_components_bubbles_1');
  await dispatchKey('ArrowDown', 'ArrowDown', 40);
  await dispatchKey('Enter', 'Enter', 13, { text: '\r' });
  await waitFor(
    async () => {
      const s = await evaluate(CANVAS_STATE('snippet_components_bubbles_1'));
      return s.liveOutput.includes('Choose many') ? s : null;
    },
    'bubbles_1 second prompt after first terminal Program disposed',
    12000,
  );
  await dispatchKey(' ', 'Space', 32, { text: ' ' });
  await dispatchKey('Enter', 'Enter', 13, { text: '\r' });
  const bubbles1Done = await waitTerminalFinished('snippet_components_bubbles_1', 'multi=[red]');
  assert(bubbles1Done.output.includes('choice=beta'), `bubbles_1 did not apply ArrowDown/Enter: ${bubbles1Done.output}`);
  terminalDetails.snippet_components_bubbles_1 = {
    output: bubbles1Done.output,
    finished: bubbles1Done.finished,
  };

  // Alt-screen TextArea prompt (Ultraviolet renderer + UV input decoder).
  await evaluate(`document.querySelector('[data-live-demo="snippet_components_bubbles_3"]')?.scrollIntoView({ block: 'center' })`);
  await waitTerminalReady('snippet_components_bubbles_3', 'Notes');
  await focusTerminal('snippet_components_bubbles_3');
  await typeTerminalText('Notes');
  await dispatchKey('s', 'KeyS', 83, { modifiers: 2 });
  const bubbles3Done = await waitTerminalFinished('snippet_components_bubbles_3', 'Notes');
  terminalDetails.snippet_components_bubbles_3 = {
    output: bubbles3Done.output,
    finished: bubbles3Done.finished,
  };

  // Console().components.textArea uses the web Console backend + StdioTerminal.
  await navigate('/docs/components/io_components');
  await evaluate(`document.querySelector('[data-live-demo="snippet_components_io_components_1"]')?.scrollIntoView({ block: 'center' })`);
  await waitTerminalReady('snippet_components_io_components_1', 'Notes');
  await focusTerminal('snippet_components_io_components_1');
  await typeTerminalText('Notes');
  await dispatchKey('s', 'KeyS', 83, { modifiers: 2 });
  const ioDone = await waitTerminalFinished('snippet_components_io_components_1', '// Notes');
  terminalDetails.snippet_components_io_components_1 = {
    output: ioDone.output,
    finished: ioDone.finished,
  };

  // Direct StdioTerminal writes/flush snippets finish without input.
  await navigate('/docs/components/terminal');
  for (const [id, needle] of [
    ['snippet_components_terminal_0', 'Hello, terminal!'],
    ['snippet_components_terminal_1', 'Done'],
  ]) {
    assert(metaDemos[id]?.kind === 'terminal', `${id} should be a terminal snippet`);
    await evaluate(`document.querySelector('[data-live-demo="${id}"]')?.scrollIntoView({ block: 'center' })`);
    const s = await waitTerminalFinished(id, needle);
    terminalDetails[id] = { output: s.output, finished: s.finished };
  }
  summary.checks.push({
    name: 'interactive terminal snippets: bubbles prompt embeds driven by CDP keys (typing, ArrowDown/Enter, dispose+reuse across two prompts), TextArea alt-screen, Console().components.textArea, direct terminal writes; zero scripted captions',
    ok: true,
    detail: terminalDetails,
  });

  // Middle-of-group doc has both previous and next links.
  await navigate('/docs/components/args');
  const argsNav = await evaluate(`(() => {
    const nav = document.querySelector('.page-nav');
    const prev = nav?.querySelector('.page-nav-prev');
    const next = nav?.querySelector('.page-nav-next');
    return {
      prevHref: prev?.getAttribute('href') ?? null,
      nextHref: next?.getAttribute('href') ?? null,
      prevTitle: prev?.querySelector('.page-nav-title')?.innerText.trim() ?? null,
      nextTitle: next?.querySelector('.page-nav-title')?.innerText.trim() ?? null,
      annTok: document.querySelectorAll('.content .tok-ann').length,
    };
  })()`);
  assert(argsNav.prevHref === '/docs/components/console', `args prev link wrong: ${argsNav.prevHref}`);
  assert(argsNav.nextHref === '/docs/components/io_components', `args next link wrong: ${argsNav.nextHref}`);
  assert(argsNav.annTok > 0, 'expected @override annotations highlighted on args doc');
  summary.checks.push({
    name: 'docs prev/next works both ways within sidebar category + annotations highlighted',
    ok: true,
    detail: { prev: argsNav.prevHref, next: argsNav.nextHref, pre: argsNav.prevTitle, nextTitle: argsNav.nextTitle },
  });

  // ---- Runnable guide snippet: embedded live demo + source toggle intact ----
  const targetSnippet = { id: 'snippet_guides_tui_0', doc: 'docs/guides/tui.md' };
  assert(metaDemos[targetSnippet.id], `live_demo_meta.json missing runnable snippet ${targetSnippet.id}`);
  const docParts = targetSnippet.doc.replace(/^docs\//, '').replace(/\.mdx?$/, '').split('/');
  if (docParts.length > 1 && ['index', 'readme'].includes(docParts[docParts.length - 1].toLowerCase())) {
    docParts.pop();
  }
  const targetRoute = `/docs/${docParts.join('/')}`;
  await navigate(targetRoute);
  const hasSnippetFigure = await evaluate(`(() => {
    const figure = document.querySelector('[data-live-demo="${targetSnippet.id}"]');
    if (figure) figure.scrollIntoView({ block: 'center' });
    return !!figure;
  })()`);
  assert(hasSnippetFigure, `missing live demo figure for ${targetSnippet.id} on ${targetRoute}`);
  await waitFor(async () => {
    const s = await evaluate(CANVAS_STATE(targetSnippet.id));
    return s.canvas && s.state === 'ready' && s.ready === 'true' && s.nonBlack > 0 && !s.overlay;
  }, `runnable snippet ${targetSnippet.id} live demo ready`, 30000);
  const snippetResources = await currentResources();
  const snippetWasm = filterResources(snippetResources, liveDemoWasmRegex);
  const snippetNativeParts = filterResources(snippetResources, nativePartRegex);
  const snippetLiveDemoResources = filterResources(snippetResources, liveDemoResourcesRegex);
  assert(snippetWasm.length === 0, `snippet demo must not fetch live-demos wasm, got ${snippetWasm.join(', ')}`);
  assert(snippetLiveDemoResources.length === 0, `native snippet must not load /live-demos/ assets, got ${snippetLiveDemoResources.join(', ')}`);
  assert(snippetNativeParts.length > 0, 'snippet demo did not fetch a native deferred JS part');
  const snippetEmbed = await checkWindow(targetSnippet.id);
  assert(snippetEmbed.full.includes('class CounterModel'), 'counter source missing');
  assert(Math.abs(snippetEmbed.stageHeight - 400) <= 4, `expected ~400px snippet demo stage, got ${snippetEmbed.stageHeight}`);
  const snippetBefore = await evaluate(CANVAS_STATE(targetSnippet.id));
  await clickSelector(`#live-demo-${targetSnippet.id} canvas`);
  await waitFor(async () => {
    const s = await evaluate(CANVAS_STATE(targetSnippet.id));
    return s.active && s.focusedAttr === 'true' ? s : null;
  }, 'runnable snippet demo focuses', 5000);
  await pressKey('ArrowUp');
  await waitFor(async () => {
    const s = await evaluate(CANVAS_STATE(targetSnippet.id));
    return s.hash !== snippetBefore.hash ? s : null;
  }, 'runnable snippet demo repaints after ArrowUp', 5000);
  const snippetAfter = await evaluate(CANVAS_STATE(targetSnippet.id));
  assert(snippetAfter.hash !== snippetBefore.hash, 'ArrowUp did not change snippet live canvas');
  summary.checks.push({
    name: `runnable guide snippet live embed: ${targetSnippet.id} on ${targetRoute} (native ready, focus, ArrowUp repaint, 400px stage, source toggle intact)`,
    ok: true,
    detail: {
      demoId: targetSnippet.id,
      route: targetRoute,
      state: snippetAfter.state,
      hashBefore: snippetBefore.hash,
      hashAfter: snippetAfter.hash,
      nativePartsCount: snippetNativeParts.length,
      nativePartsBytes: resourceBytes(snippetNativeParts),
      wasmRequests: basenames(snippetWasm),
      stageHeight: snippetEmbed.stageHeight,
      fullChars: snippetEmbed.full.length,
    },
  });

  // ---- Logs example: live + streaming ----
  await navigate('/docs/examples/tui/logs');
  await waitFor(async () => {
    const s = await evaluate(CANVAS_STATE('logs'));
    return s.canvas && s.state === 'ready' && s.ready === 'true' && s.nonBlack > 0 && !s.overlay;
  }, 'logs example live demo ready', 25000);
  const logs1 = await evaluate(CANVAS_STATE('logs'));
  await sleep(1200);
  const logs2 = await evaluate(CANVAS_STATE('logs'));
  assert(logs1.hash !== logs2.hash, 'logs demo did not repaint under frameTick');
  const logsResources = await currentResources();
  const logsWasm = filterResources(logsResources, liveDemoWasmRegex);
  const logsNativeParts = filterResources(logsResources, nativePartRegex);
  const logsLiveDemoResources = filterResources(logsResources, liveDemoResourcesRegex);
  assert(logsWasm.length === 0, `logs TEA demo must not fetch live-demos wasm, got ${logsWasm.join(', ')}`);
  assert(logsLiveDemoResources.length === 0, `logs TEA demo must not load /live-demos/ assets, got ${logsLiveDemoResources.join(', ')}`);
  assert(logsNativeParts.length > 0, 'logs TEA demo did not fetch a native deferred JS part');
  const logsExampleEntry = registry.entries.find((entry) => entry.category === 'tui' && entry.slug === 'logs');
  const logsSourcePath = logsExampleEntry?.browser?.entrySource ?? logsExampleEntry?.source;
  const logsLines = fs.readFileSync(path.join(repoRoot, logsSourcePath), 'utf8').split(/\r?\n/);
  if (logsLines.length && logsLines[logsLines.length - 1] === '') logsLines.pop();
  const logsPage = await evaluate(`(() => {
    const figure = document.querySelector('.content .example-embed .run-snippet');
    const fullPre = figure?.querySelector('.demo-source');
    const breadcrumbs = document.querySelector('.breadcrumbs');
    const nav = document.querySelector('.page-nav');
    const codePanes = [...document.querySelectorAll('.content .snippet-window pre, .content .code-block pre')];
    return {
      title: document.querySelector('.content-header h1')?.innerText.trim(),

      full: fullPre?.textContent ?? '',
      fullTok: fullPre?.querySelectorAll('.tok-kw, .tok-str, .tok-type, .tok-num, .tok-com, .tok-ann').length ?? 0,
      fullScroll: fullPre?.classList.contains('snippet-scroll') ?? false,
      crumbLabels: [...(breadcrumbs?.querySelectorAll('.breadcrumb-link, .breadcrumb-current, .breadcrumb-label') ?? [])].map((e) => e.innerText.trim()),
      crumbLinks: [...(breadcrumbs?.querySelectorAll('a') ?? [])].map((a) => a.getAttribute('href')),
      prevHref: nav?.querySelector('.page-nav-prev')?.getAttribute('href') ?? null,
      nextHref: nav?.querySelector('.page-nav-next')?.getAttribute('href') ?? null,
      hasRelatedSection: !!document.querySelector('.related-examples'),
      codePaneCount: codePanes.length,
      allScrollCapped: codePanes.length > 0 && codePanes.every((p) => p.classList.contains('snippet-scroll') && getComputedStyle(p).overflowX === 'auto' && getComputedStyle(p).maxHeight !== 'none' && parseFloat(getComputedStyle(p).maxHeight) <= 480),
      pageOverflow: document.documentElement.scrollWidth - window.innerWidth,
      run: [...document.querySelectorAll('.example-run-code code')].map((c) => c.innerText).join('|'),
      sourceNote: document.querySelector('.demo-filename')?.innerText ?? '',
    };
  })()`);
  assert(logsPage.title === 'Log Explorer', `unexpected logs title: ${logsPage.title}`);
  await checkWindow('logs');
  assert(logsPage.full.trimEnd() === logsLines.join('\n').trimEnd(), 'logs source mismatch');
  assert(logsPage.full.includes('class LogDemoModel') && logsPage.full.includes('class LogModel'), 'logs full source not rendered from entrySource');
  assert(logsPage.fullTok > 0 && logsPage.fullScroll, `logs full source not highlighted/scroll-capped: ${logsPage.fullTok} ${logsPage.fullScroll}`);
  assert(logsPage.crumbLabels.join('|') === 'Docs|Examples|TEA runtime recipes|Log Explorer', `unexpected logs breadcrumbs: ${logsPage.crumbLabels}`);
  assert(logsPage.crumbLinks.includes('/docs/docs_index') && logsPage.crumbLinks.includes('/docs/examples') && logsPage.crumbLinks.includes('/docs/examples#tui'), `logs breadcrumb links wrong: ${logsPage.crumbLinks}`);
  assert(logsPage.prevHref === '/docs/examples/tui/layout-splits' && logsPage.nextHref === '/docs/examples/tui/metadata', `logs prev/next wrong: ${logsPage.prevHref} / ${logsPage.nextHref}`);
  assert(!logsPage.hasRelatedSection, 'example page should not render docs related-examples strip');
  assert(logsPage.codePaneCount === 1 && logsPage.allScrollCapped, `example code panes not scroll-capped (${logsPage.codePaneCount})`);
  assert(logsPage.pageOverflow <= 1, `logs example page overflows horizontally by ${logsPage.pageOverflow}px`);
  assert(!logsPage.run && logsPage.sourceNote === logsPage.title, 'example should display its title without a repository command');
  summary.checks.push({
    name: 'logs example: native TEA demo (no wasm), frameTick streaming repaint, shared source window, breadcrumbs, prev/next, example title',
    ok: true,
    detail: { state: logs2.state, hash1: logs1.hash, hash2: logs2.hash, nativePartsCount: logsNativeParts.length, nativePartsBytes: resourceBytes(logsNativeParts), wasmRequests: basenames(logsWasm), fullTok: logsPage.fullTok, codePanes: logsPage.codePaneCount },
  });

  // ---- Widgets buttons example: native WidgetApp, zero /live-demos/ assets ----
  await navigate('/docs/examples/widgets/buttons');
  await waitFor(async () => {
    const s = await evaluate(CANVAS_STATE('buttons'));
    return s.canvas && s.state === 'ready' && s.ready === 'true' && s.nonBlack > 0 && !s.overlay;
  }, 'buttons widget live demo ready', 25000);
  const buttons = await evaluate(CANVAS_STATE('buttons'));
  const buttonsResources = await currentResources();
  const buttonsWasm = filterResources(buttonsResources, liveDemoWasmRegex);
  const buttonsLiveDemoResources = filterResources(buttonsResources, liveDemoResourcesRegex);
  const buttonsNativeParts = filterResources(buttonsResources, nativePartRegex);
  assert(buttonsWasm.length === 0, `widgets buttons must not fetch live-demos wasm, got ${buttonsWasm.join(', ')}`);
  assert(
    buttonsLiveDemoResources.length === 0,
    `native widgets buttons page must make zero /live-demos/ requests, got ${buttonsLiveDemoResources.join(', ')}`,
  );
  assert(buttonsNativeParts.length > 0, 'widgets buttons demo did not fetch a native deferred JS part');
  assert(buttons.canvasCount === 1, `buttons: expected 1 canvas, got ${buttons.canvasCount}`);
  assert(buttons.canvasWidth > 0 && buttons.canvasHeight > 0, 'buttons: canvas backing store empty');
  assert(
    Math.abs(buttons.rectW - buttons.containerW) <= 2 && Math.abs(buttons.rectH - buttons.containerH) <= 2,
    `buttons: canvas does not fill container (${buttons.rectW}x${buttons.rectH} vs ${buttons.containerW}x${buttons.containerH})`,
  );
  assert(Math.abs(buttons.stageHeight - 480) <= 4, `expected ~480px buttons stage, got ${buttons.stageHeight}`);
  assert(buttons.focusBadge === 'Click to focus', `unexpected buttons initial focus badge: ${buttons.focusBadge}`);

  // Folded pilot assertion: a real click focuses the canvas, updates the widget
  // focus badge, and repaints the canvas pixels.
  const buttonsClickPoint = await evaluate(`(() => {
    const host = document.getElementById('live-demo-buttons');
    const canvas = host.querySelector('canvas');
    canvas.scrollIntoView({ block: 'center' });
    const rect = canvas.getBoundingClientRect();
    const ctx = canvas.getContext('2d');
    ctx.save();
    ctx.font = '14px monospace';
    const cellW = Math.ceil(ctx.measureText('M').width) || 8;
    ctx.restore();
    const cellH = Math.ceil(14 * 1.2);
    return { x: rect.left + 6.5 * cellW, y: rect.top + 9.5 * cellH, cellW, cellH };
  })()`);
  await clickAt(buttonsClickPoint.x, buttonsClickPoint.y);
  await waitFor(async () => {
    const s = await evaluate(CANVAS_STATE('buttons'));
    return s.active && s.focusedAttr === 'true' && s.focusBadge === 'Focused · keys captured' ? s : null;
  }, 'buttons focus state after click', 8000);
  const buttonsAfterClick = await evaluate(CANVAS_STATE('buttons'));
  assert(
    buttonsAfterClick.hash !== buttons.hash,
    `buttons canvas hash did not change on click (${buttons.hash} -> ${buttonsAfterClick.hash})`,
  );
  assert(buttonsAfterClick.active && buttonsAfterClick.focusedAttr === 'true', 'buttons canvas did not retain DOM focus after click');

  // Folded pilot assertion: Tab leaves the canvas (captureTab=false) and blur
  // clears the focus attribute + badge.
  await dispatchKey('Tab', 'Tab', 9);
  await sleep(200);
  const buttonsAfterTab = await evaluate(CANVAS_STATE('buttons'));
  assert(!buttonsAfterTab.active, 'Tab did not move DOM focus out of buttons canvas');
  assert(buttonsAfterTab.focusedAttr !== 'true', 'buttons focus attribute remained after canvas blur');
  assert(buttonsAfterTab.focusBadge === 'Click to focus', `buttons focus badge did not clear after blur: ${buttonsAfterTab.focusBadge}`);

  summary.checks.push({
    name: 'widgets buttons example: native WidgetApp (zero /live-demos/ requests, deferred part), click focus/badge/repaint, Tab blur hand-off',
    ok: true,
    detail: {
      state: buttonsAfterClick.state,
      nonBlack: buttons.nonBlack,
      canvasWidth: buttons.canvasWidth,
      nativePartsCount: buttonsNativeParts.length,
      nativePartsBytes: resourceBytes(buttonsNativeParts),
      liveDemoRequestCount: buttonsLiveDemoResources.length,
      hashBefore: buttons.hash,
      hashAfter: buttonsAfterClick.hash,
      focusBadge: buttonsAfterClick.focusBadge,
      blurBadge: buttonsAfterTab.focusBadge,
    },
  });

  for (const [page, ids] of [
    ['guides/widgets', ['snippet_guides_widgets_0', 'row_column', 'buttons']],
    ['behaviors/animation', ['animated_tint', 'implicitly_animated']],
    ['concepts/widget_layout', ['flex_layout', 'layout_builder', 'snippet_concepts_widget_layout_0', 'snippet_concepts_widget_layout_1']],
  ]) {
    await navigate('/docs/' + page);
    for (const id of ids) {
      await evaluate(`document.querySelector('[data-live-demo="${id}"]')?.scrollIntoView({block: 'center'})`);
      await waitFor(async () => {
        const state = await evaluate(CANVAS_STATE(id));
        return state.canvas && state.ready === 'true' && state.nonBlack > 0;
      }, 'widget guide preview ' + id, 25000);
      const split = await evaluate(`document.querySelector('[data-live-demo="${id}"]').closest('.demo-window').querySelector('[data-view="Split"]').checked`);
      assert(split, 'guide should start in split mode: ' + id);
    }
  }
  summary.checks.push({name: 'nine widget guide previews render in Split mode', ok: true});

  for (const slug of ['git-diff', 'tabs', 'simple', 'fullscreen', 'sequence', 'table-resize',
    'list-fancy', 'paginator', 'border_showcase', 'progress-download']) {
    const entry = registry.entries.find(e => e.category === 'tui' && e.slug === slug);
    const id = entry.browser.entryId;
    await navigate(routeForEntry(entry));
    if (slug === 'sequence') {
      // Transient by design: empty view, Cmd.sequence prints then exits in
      // ~1s and the host removes the canvas on exit, so no non-black frame
      // persists to poll. Restart it and assert the canvas is recreated.
      await evaluate(`document.querySelector('[data-live-demo="${id}"] .live-demo-restart')?.click()`);
      await waitFor(async () => {
        const state = await evaluate(CANVAS_STATE(id));
        return state.canvas === true;
      }, slug + ' live preview (restarted canvas)', 25000);
    } else {
      await waitFor(async () => {
        const state = await evaluate(CANVAS_STATE(id));
        return state.ready === 'true' && state.nonBlack > 0 && !state.overlay;
      }, slug + ' live preview', 25000);
    }
    if (slug === 'git-diff') {
      await clickSelector('#live-demo-tea_git_diff canvas');
      const before = await evaluate(CANVAS_STATE(id));
      await dispatchKey('v', 'KeyV', 86, {text: 'v'});
      await waitFor(async () => (await evaluate(CANVAS_STATE(id))).hash !== before.hash, 'switch diff mode');
    }
  }
  summary.checks.push({name: 'ten TEA examples launch and Git Diff switches views', ok: true});

  const reportPage = fs.readFileSync(path.join(webRoot, 'docs/components/uv/index.html'), 'utf8');
  assert(/id="html-report-output"[^>]*>\s*<div class="uv-grid"[\s\S]*?Tests passed/.test(reportPage),
    'build report missing from static HTML');
  await navigate('/docs/components/uv');
  const reportRoot = '#html-report-output';
  const reportButton = '.html-report button';
  await waitFor(async () => await evaluate("!!document.querySelector('.html-report button')"), 'report control');
  await clickSelector(reportButton);
  await waitFor(async () => await evaluate("document.querySelector('#html-report-output').innerText.includes('Tests failed')"), 'live report update');
  await evaluate(`(() => {
    const row = document.querySelector('#html-report-output .uv-row');
    const range = document.createRange();
    range.selectNodeContents(row);
    getSelection().removeAllRanges();
    getSelection().addRange(range);
  })()`);
  assert((await evaluate('getSelection().toString()')).trim() === 'Build report', 'report text selection');
  await clickSelector(reportButton);
  await waitFor(async () => await evaluate("document.querySelector('#html-report-output').innerText.includes('Tests passed')"), 'restore passing tests');
  for (const mode of ['Source', 'Preview', 'Split']) {
    const state = await evaluate(`(() => {
      const root = document.querySelector('${reportRoot}');
      const frame = root.closest('.demo-window');
      frame.querySelector('[data-view="${mode}"]').click();
      return {
        source: frame.querySelector('.demo-source').offsetWidth > 0,
        report: getComputedStyle(root).visibility === 'visible',
        rows: root.querySelectorAll('.uv-row').length,
        canvases: frame.querySelectorAll('canvas').length,
      };
    })()`);
    assert(state.source === (mode !== 'Preview') && state.report === (mode !== 'Source')
      && state.rows === 4 && !state.canvases, 'HTML report ' + mode + JSON.stringify(state));
  }
  summary.checks.push({name: 'selectable HTML report renders statically, updates and switches views', ok:true});

  await navigate('/docs/behaviors/input');
  await waitFor(async () => (await evaluate(CANVAS_STATE('bindings'))).ready === 'true', 'bindings ready for backend switch', 30000);
  const initialBackend = await evaluate("document.querySelector('[data-live-demo=\"bindings\"]').dataset.liveDemoBackend");
  if (initialBackend !== 'dom') {
    await clickSelector('[data-live-demo="bindings"] .live-demo-backend');
  }
  await waitFor(async () => await evaluate(`(() => {
    const fig = document.querySelector('[data-live-demo="bindings"]');
    const grid = fig?.querySelector('.uv-grid');
    const canvas = fig?.querySelector('canvas');
    return fig?.dataset.liveDemoState === 'ready' && fig?.dataset.liveDemoBackend === 'dom' && !!grid
      && getComputedStyle(canvas).opacity === '0' && grid.innerText.includes('Count:');
  })()`), 'DOM backend paints the counter', 25000);
  await clickSelector('#live-demo-bindings canvas');
  await dispatchKey('k', 'KeyK', 75, {text: 'k'});
  await waitFor(async () => await evaluate("document.querySelector('[data-live-demo=\"bindings\"] .uv-grid')?.innerText.includes('Count: 1')"), 'DOM backend responds to keys', 15000);
  await clickSelector('[data-live-demo="bindings"] .live-demo-backend');
  await waitFor(async () => await evaluate("document.querySelector('[data-live-demo=\"bindings\"]').dataset.liveDemoBackend === 'canvas'"), 'canvas backend restored', 15000);
  await waitFor(async () => (await evaluate(CANVAS_STATE('bindings'))).ready === 'true', 'canvas backend restored', 60000);
  summary.checks.push({name: 'live demo backend switch renders interactively in DOM and restores canvas', ok:true});

  await navigate('/docs/examples/tui/fluid');
  await waitFor(async () => (await evaluate(CANVAS_STATE('fluid'))).nonBlack > 10000, 'Fluid dye');
  const dye = await evaluate(CANVAS_STATE('fluid'));
  await waitFor(async () => {
    const next = await evaluate(CANVAS_STATE('fluid'));
    return next.nonBlack > 10000 && next.hash !== dye.hash;
  }, 'Fluid animation');
  await navigate('/docs/behaviors/input');
  assert(await evaluate("!document.querySelector('.content-header p') && document.querySelector('[data-live-demo=bindings] .live-demo-stage').offsetHeight < 200"), 'duplicated lead or oversized counter');
  for (const id of ['bindings', 'uv_input']) {
    await evaluate(`document.querySelector('[data-live-demo="${id}"]')?.scrollIntoView({ block: 'center' })`);
    await waitFor(async () => (await evaluate(CANVAS_STATE(id))).nonBlack > 0, id + ' input demo');
    await clickSelector('#live-demo-' + id + ' canvas');
    const before = await evaluate(CANVAS_STATE(id));
    await dispatchKey('k', 'KeyK', 75, {text: 'k'});
    await waitFor(async () => (await evaluate(CANVAS_STATE(id))).hash !== before.hash, id + ' key response');
  }
  summary.checks.push({name: 'Fluid animates and both input examples respond to k', ok: true});

  await navigate('/docs/examples/tui/glamour');
  assert(await evaluate(`document.querySelector('.content-header p').innerText.startsWith('Scroll through a Markdown menu')`), 'raw Markdown in Glamour description');
  await waitFor(async () => {
    const state = await evaluate(CANVAS_STATE('glamour'));
    return state.ready === 'true' && state.nonBlack > 0 && !state.overlay;
  }, 'Glamour menu', 25000);
  await clickSelector('#live-demo-glamour canvas');
  const menu = await evaluate(CANVAS_STATE('glamour'));
  await dispatchKey('ArrowDown', 'ArrowDown', 40);
  await waitFor(async () => (await evaluate(CANVAS_STATE('glamour'))).hash !== menu.hash, 'scroll Glamour menu');
  summary.checks.push({name: 'Glamour menu scrolls and description is plain text', ok:true});

  await navigate('/docs/components/style');
  for (const [id, needle] of [['snippet_components_style_0', 'Hello World'], ['snippet_components_style_1', 'Welcome!']]) {
    await evaluate(`document.querySelector('[data-live-demo="${id}"]').scrollIntoView({block:'center'})`);
    await waitFor(async () => (await evaluate(CANVAS_STATE(id))).output.includes(needle), id + ' output', 25000);
  }
  summary.checks.push({name: 'live style examples', ok: true});

  for (const id of ['charting', 'code_editor', 'layout']) {
    const entry = registry.entries.find(e => e.browser?.entryId === id);
    await navigate(routeForEntry(entry));
    await waitFor(async () => {
      const state = await evaluate(CANVAS_STATE(id));
      return state.ready === 'true' && state.nonBlack > 0;
    }, id + ' rendered', 30000);
    const scrollable = await evaluate(`(() => {
      const stage = document.querySelector('[data-live-demo="${id}"] .live-demo-stage');
      stage.style.width = '340px';
      stage.scrollLeft = 100;
      return stage.scrollLeft > 0 && stage.scrollHeight >= 800;
    })()`);
    assert(scrollable, id + ' stage cannot scroll');
  }
  summary.checks.push({name: 'chart, editor and layout scroll within the preview', ok:true});

  await navigate('/docs/examples/widgets/debug_console');
  await waitFor(async () => {
    const state = await evaluate(CANVAS_STATE('debug_console'));
    return state.canvas && state.ready === 'true' && state.nonBlack > 0 && !state.output.includes('Build failed');
  }, 'debug console startup', 25000);
  await evaluate(`window.firstDemoCanvas = document.querySelector('#live-demo-debug_console canvas')`);
  await clickSelector('[data-live-demo="debug_console"] .live-demo-restart');
  await waitFor(() => evaluate(`(() => {
    const canvas = document.querySelector('#live-demo-debug_console canvas');
    return canvas && canvas !== window.firstDemoCanvas && canvas.dataset.artisanalReady === 'true' &&
      document.querySelectorAll('#live-demo-debug_console canvas').length === 1;
  })()`), 'restart fresh console');
  summary.checks.push({name: 'debug console shell and restart', ok: true});

  await navigate('/docs/examples/widgets/artisanal_app');
  await waitFor(async () => {
    const state = await evaluate(CANVAS_STATE('artisanal_app'));
    return state.canvas && state.ready === 'true' && state.nonBlack > 0;
  }, 'ArtisanalApp shell ready', 25000);
  await clickSelector('#live-demo-artisanal_app canvas');
  const shell = await evaluate(CANVAS_STATE('artisanal_app'));
  await dispatchKey('Enter', 'Enter', 13);
  await waitFor(async () => (await evaluate(CANVAS_STATE('artisanal_app'))).hash !== shell.hash, 'open details');
  await dispatchKey('Escape', 'Escape', 27);
  await waitFor(async () => (await evaluate(CANVAS_STATE('artisanal_app'))).hash === shell.hash, 'return home');
  summary.checks.push({name: 'ArtisanalApp push and pop navigation', ok: true});

  // ---- Widgets implicitly_animated example: native WidgetApp + tween ticker ----
  await navigate('/docs/examples/widgets/implicitly_animated');
  await waitFor(async () => {
    const s = await evaluate(CANVAS_STATE('implicitly_animated'));
    return s.canvas && s.state === 'ready' && s.ready === 'true' && s.nonBlack > 0 && !s.overlay;
  }, 'implicitly_animated widget live demo ready', 25000);
  const animatedReady = await evaluate(CANVAS_STATE('implicitly_animated'));
  const animatedResources = await currentResources();
  const animatedWasm = filterResources(animatedResources, liveDemoWasmRegex);
  const animatedLiveDemoResources = filterResources(animatedResources, liveDemoResourcesRegex);
  const animatedNativeParts = filterResources(animatedResources, nativePartRegex);
  assert(animatedWasm.length === 0, `implicitly_animated must not fetch live-demos wasm, got ${animatedWasm.join(', ')}`);
  assert(
    animatedLiveDemoResources.length === 0,
    `native implicitly_animated page must make zero /live-demos/ requests, got ${animatedLiveDemoResources.join(', ')}`,
  );
  assert(animatedNativeParts.length > 0, 'implicitly_animated did not fetch a native deferred JS part');
  assert(animatedReady.canvasCount === 1, `implicitly_animated: expected 1 canvas, got ${animatedReady.canvasCount}`);
  assert(Math.abs(animatedReady.stageHeight - 480) <= 4, `expected ~480px implicitly_animated stage, got ${animatedReady.stageHeight}`);

  // Idle observation (no input): the stock demo has no mount-time tween.
  await sleep(1500);
  const animatedIdle = await evaluate(CANVAS_STATE('implicitly_animated'));

  await clickSelector('#live-demo-implicitly_animated canvas');
  await waitFor(async () => {
    const s = await evaluate(CANVAS_STATE('implicitly_animated'));
    return s.active && s.focusedAttr === 'true' ? s : null;
  }, 'implicitly_animated focus after click', 8000);
  const beforeAnim = await evaluate(CANVAS_STATE('implicitly_animated'));
  await dispatchKey('+', 'Equal', 187, { modifiers: 8, text: '+' });
  const animSamples = [];
  const animStart = Date.now();
  while (Date.now() - animStart < 1500) {
    animSamples.push((await evaluate(CANVAS_STATE('implicitly_animated'))).hash);
    await sleep(150);
  }
  animSamples.push((await evaluate(CANVAS_STATE('implicitly_animated'))).hash);
  const distinctAnimHashes = new Set(animSamples).size;
  assert(beforeAnim.active && beforeAnim.focusedAttr === 'true', 'animated canvas lost focus before key trigger');
  assert(
    distinctAnimHashes >= 3,
    `implicitly_animated did not animate across frames after '+' trigger (distinct hashes=${distinctAnimHashes})`,
  );
  assert(animSamples[animSamples.length - 1] !== beforeAnim.hash, 'implicitly_animated canvas did not change after + animation');
  const afterAnim = await evaluate(CANVAS_STATE('implicitly_animated'));
  summary.checks.push({
    name: "widgets implicitly_animated example: native WidgetApp (zero /live-demos/ requests), '+' tween self-schedules Cmd.tick frames",
    ok: true,
    detail: {
      state: afterAnim.state,
      nonBlack: animatedReady.nonBlack,
      nativePartsCount: animatedNativeParts.length,
      nativePartsBytes: resourceBytes(animatedNativeParts),
      idleChanged: animatedIdle.hash !== animatedReady.hash,
      hashBefore: beforeAnim.hash,
      distinctHashes: distinctAnimHashes,
      hashAfter: afterAnim.hash,
      samples: animSamples,
    },
  });

  // ---- Widgets dataviz example: native WidgetApp, zero /live-demos/ assets ----
  const datavizEntry = entryForDemo(registry, 'dataviz');
  await navigate(routeForEntry(datavizEntry));
  await waitFor(async () => {
    const s = await evaluate(CANVAS_STATE('dataviz'));
    return s.canvas && s.state === 'ready' && s.ready === 'true' && s.nonBlack > 0 && !s.overlay;
  }, 'dataviz native live demo ready', 30000);
  const datavizState = await evaluate(CANVAS_STATE('dataviz'));
  const datavizResources = await currentResources();
  const datavizWasm = filterResources(datavizResources, liveDemoWasmRegex);
  const datavizLiveDemoResources = filterResources(datavizResources, liveDemoResourcesRegex);
  const datavizNativeParts = filterResources(datavizResources, nativePartRegex);
  assert(datavizWasm.length === 0, `dataviz must not fetch live-demos wasm, got ${datavizWasm.join(', ')}`);
  assert(
    datavizLiveDemoResources.length === 0,
    `native dataviz page must make zero /live-demos/ requests, got ${datavizLiveDemoResources.join(', ')}`,
  );
  assert(datavizNativeParts.length > 0, 'dataviz native demo did not fetch a native deferred JS part');
  summary.checks.push({
    name: 'widgets dataviz example: native WidgetApp (zero /live-demos/ requests, deferred native part), ready',
    ok: true,
    detail: {
      route: routeForEntry(datavizEntry),
      state: datavizState.state,
      nonBlack: datavizState.nonBlack,
      nativePartsCount: datavizNativeParts.length,
      nativePartsBytes: resourceBytes(datavizNativeParts),
      wasmLiveDemoRequests: basenames(datavizWasm),
    },
  });

  await navigate('/docs/examples');
  const gallery = await evaluate(`Array.from(document.querySelectorAll('#showcase .showpiece [data-live-demo]'), el => el.dataset.liveDemo)`);
  const ports = registry.entries.filter(e => e.browser?.port);
  const expectedPorts = 'agent agent-chat assistant chat components dashboard deploy desktop disk driven earth ember events finder fireworks fluid glide globe graph hello image ink keys koi layout logs markdown maze million motion picker prompt prompts radar regions rendering ridgeline rollout runner selection shader shooter table trace unicode';
  assert(ports.map(e => e.browser.port).sort().join(' ') === expectedPorts, 'TUI port inventory mismatch');
  assert(new Set(gallery).size === 17, 'incomplete TUI gallery');
  const links = await evaluate(`Array.from(document.querySelectorAll('.port-links a'), a => a.pathname)`);
  assert(links.length === ports.length && ports.every(e => links.includes(routeForEntry(e))), 'missing port links');
  const guides = await evaluate(`Array.from(document.querySelectorAll('.guide-links a'), a => a.pathname)`);
  assert(new Set(guides).size === 9, 'missing guide links');
  const routes = new Set([...ports.map(routeForEntry), ...guides]);
  const ids = [...gallery];
  for (const route of routes) {
    const entry = registry.entries.find(e => routeForEntry(e) === route);
    assert(entry?.browser?.supported, 'missing live demo for ' + route);
    if (!gallery.includes(entry.browser.entryId)) ids.push(entry.browser.entryId);
  }
  for (const id of ids) {
    if (!gallery.includes(id)) await navigate(routeForEntry(entryForDemo(registry, id)));
    await evaluate(`document.querySelector('[data-live-demo="${id}"]').scrollIntoView({block:'center',behavior:'instant'})`);
    await waitFor(async () => {
      const s = await evaluate(CANVAS_STATE(id));
      return s.canvas && s.state === 'ready' && s.ready === 'true' && s.nonBlack > 0 && !s.overlay;
    }, 'TUI example ' + id, 12000);
    if (gallery.includes(id)) {
      await waitFor(() => evaluate(`document.querySelectorAll('#showcase [data-live-demo-state="ready"]').length <= 4`), 'release offscreen gallery demos');
    }
    await checkWindow(id);
  }
  summary.checks.push({name:'17 gallery previews, 9 guides and all 45 TUI examples', ok:true});

  // ---- Search: header dropdown + /search page ----
  await navigate('/docs/docs_index');
  await evaluate(`(() => {
    const el = document.querySelector('#site-search-input');
    if (!el) return false;
    el.focus();
    const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
    setter.call(el, 'widgets');
    el.dispatchEvent(new Event('input', { bubbles: true }));
    return true;
  })()`);
  await waitFor(async () => await evaluate(`!!document.querySelector('.search-results a[href="/docs/guides/widgets"]')`), 'header search dropdown result', 8000);
  const dropdown = await evaluate(`(() => ({
    count: document.querySelectorAll('.search-results .search-result').length,
    titles: [...document.querySelectorAll('.search-results .search-result-title')].map((e) => e.innerText.trim()),
    hasWidgets: [...document.querySelectorAll('.search-results a')].some((a) => a.getAttribute('href') === '/docs/guides/widgets'),
  }))()`);
  assert(dropdown.hasWidgets && dropdown.count > 0, 'header search dropdown did not return widgets guide');

  await navigate('/search?q=widgets');
  await waitFor(async () => await evaluate(`!!document.querySelector('.search-page-list a[href="/docs/guides/widgets"]')`), 'search page results', 8000);
  const searchPage = await evaluate(`(() => ({
    query: document.querySelector('#search-page-input')?.value ?? '',
    count: document.querySelectorAll('.search-page-list .search-result').length,
    titles: [...document.querySelectorAll('.search-page-list .search-result-title')].map((e) => e.innerText.trim()),
  }))()`);
  assert(searchPage.count > 0, 'search page returned no results');
  assert(searchPage.titles.some((title) => /widget/i.test(title)), `search results not relevant: ${searchPage.titles.slice(0, 3)}`);
  summary.checks.push({
    name: 'search returns widgets result in header dropdown and /search page',
    ok: true,
    detail: { dropdownCount: dropdown.count, searchPageCount: searchPage.count, query: searchPage.query },
  });

  // ---- Assets referenced by pages + direct URLs ----
  await navigate('/');
  const assetUrls = await evaluate(`[...document.querySelectorAll('script[src], link[rel="stylesheet"][href], img[src]')].map((el) => el.src ?? el.href)`);
  for (const url of assetUrls) {
    const res = await fetch(url);
    assert(res.ok, `asset not 200: ${url} -> ${res.status}`);
  }
  const directUrls = [
    '/',
    '/docs/docs_index',
    '/docs/concepts/architecture',
    '/docs/examples',
    '/docs/examples/tui/logs',
    '/docs/examples/widgets/buttons',
    '/llms.txt',
    '/_redirects',
    '/404.html',
    '/search-index.json',
    '/sitemap.xml',
    '/main.client.dart.js',
    '/favicon.svg',
  ];
  for (const url of directUrls) {
    const res = await fetch(origin + url);
    assert(res.ok, `URL not 200: ${url} -> ${res.status}`);
  }
  assert(!fs.existsSync(path.join(webRoot, 'live-demos')), 'retired live-demos output directory remained');
  assert(
    !fs.existsSync(path.join(websiteDir, 'static', 'live-demos')),
    'SSR-only static/live-demos staging directory remained after build',
  );
  summary.checks.push({
    name: 'static assets + key URLs return 200 (no /live-demos/ output; dispatcher retired)',
    ok: true,
    detail: { liveDemosOutput: false, staticLiveDemos: false },
  });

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
