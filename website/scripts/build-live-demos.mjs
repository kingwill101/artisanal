// Builds browser-loaded live demos for the docs site from examples.json.
//
// The registry (website/scripts/examples.json) is the single source of truth:
// entries with `browser.supported: true` name a demo `kind` (tea | widgets),
// a stable `entryId`, and the exact entry source + symbol. This script:
//   1. validates every browser entry (duplicate ids, missing sources/symbols,
//      path traversal, unsupported runtime);
//   2. generates ONE Dart dispatcher source in the gitignored `.live-demos/`
//      directory, with deferred imports per demo and a stable id -> loader +
//      explicit start API. For tea entries `entrySymbol` can be either:
//        - the legacy top-level factory function (counter's
//          `createBrowserModel`): the demo file is deferred-imported directly;
//        - a public `Model` class declared in `entrySource`: a generated
//          wrapper (`demo_<id>.dart`) is deferred-imported and exposes
//          `Model createBrowserModel() => <ModelClass>();` (or
//          `<ModelClass>.<modelFactory>()` when the optional `modelFactory`
//          names a no-argument named constructor / static factory such as
//          `initial`).
//      Widgets demos get a generated wrapper that builds WidgetApp(root) around
//      the registry's widget factory symbol (or returns the app directly when
//      the symbol names a public WidgetApp subclass);
//   3. compiles the dispatcher with `dart compile wasm --enable-deferred-loading
//      -O4 --no-source-maps` into a staging directory, verifies the expected
//      base/support/deferred outputs, and atomically publishes them to
//      website/static/live-demos/;
//   4. writes a manifest.json describing the published demos and files.
//
// Generated source and published artifacts are gitignored build outputs (see
// website/.gitignore). Run via `npm run build:live-demos` (wired into the
// `npm run build` and `prestart` chains next to sync:examples).
import { spawnSync } from 'node:child_process';
import {
  cpSync,
  existsSync,
  mkdirSync,
  readFileSync,
  readdirSync,
  realpathSync,
  renameSync,
  rmSync,
  statSync,
  writeFileSync,
} from 'node:fs';
import { dirname, isAbsolute, join, relative, resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';

const websiteDir = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const repoRoot = resolve(websiteDir, '..');
const registryPath = join(websiteDir, 'scripts', 'examples.json');
const generatedDir = join(websiteDir, '.live-demos');
const srcDir = join(generatedDir, 'src');
const outDir = join(generatedDir, 'out');
const staticDir = join(websiteDir, 'static');
const outputDir = join(staticDir, 'live-demos');
const baseName = 'live-demos';

const errors = [];

function fail(message) {
  errors.push(message);
}

function isInside(parent, child) {
  return child === parent || child.startsWith(parent + sep);
}

function readRegistry() {
  try {
    return JSON.parse(readFileSync(registryPath, 'utf8'));
  } catch (error) {
    console.error(`failed to read ${relative(repoRoot, registryPath)}: ${error.message}`);
    process.exit(1);
  }
}

function resolveSourcePath(raw, label) {
  if (typeof raw !== 'string' || raw.length === 0) {
    fail(`${label}: entrySource must be a non-empty repo-relative path`);
    return null;
  }
  if (raw.includes('\0')) {
    fail(`${label}: entrySource contains a NUL byte`);
    return null;
  }
  const normalized = raw.replaceAll('\\', '/');
  if (isAbsolute(raw) || isAbsolute(normalized) || /^[A-Za-z]:/.test(normalized)) {
    fail(`${label}: entrySource must be relative, not absolute: ${raw}`);
    return null;
  }
  const segments = normalized.split('/');
  if (segments.some((segment) => segment === '..')) {
    fail(`${label}: entrySource must not contain '..' traversal: ${raw}`);
    return null;
  }
  const absolute = resolve(repoRoot, normalized);
  if (!isInside(repoRoot, absolute)) {
    fail(`${label}: entrySource escapes the repository: ${raw}`);
    return null;
  }
  if (!existsSync(absolute)) {
    fail(`${label}: missing entrySource file: ${raw}`);
    return null;
  }
  if (!statSync(absolute).isFile()) {
    fail(`${label}: entrySource is not a file: ${raw}`);
    return null;
  }
  const realRoot = realpathSync(repoRoot);
  const realFile = realpathSync(absolute);
  if (!isInside(realRoot, realFile)) {
    fail(`${label}: entrySource resolves outside the repository: ${raw}`);
    return null;
  }
  if (!normalized.endsWith('.dart')) {
    fail(`${label}: entrySource must be a .dart file: ${raw}`);
    return null;
  }
  return { absolute: realFile, relative: normalized };
}

function dartString(value) {
  return JSON.stringify(value);
}

function escapeRegExp(value) {
  return value.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

// Returns the header (from `class` up to the opening brace) of a Dart class
// declaration named `name`. Ignores matches inside line comments.
function findDartClassHeader(sourceText, name) {
  const pattern = new RegExp(
    `\\bclass\\s+${escapeRegExp(name)}\\b`,
    'g',
  );
  let match;
  while ((match = pattern.exec(sourceText))) {
    const lineStart = sourceText.lastIndexOf('\n', match.index) + 1;
    const prefix = sourceText.slice(lineStart, match.index);
    if (prefix.includes('//')) continue;
    const brace = sourceText.indexOf('{', match.index);
    return sourceText.slice(match.index, brace < 0 ? sourceText.length : brace);
  }
  return null;
}

function posixRelative(fromDir, toFile) {
  const rel = relative(fromDir, toFile).split(sep).join('/');
  return rel.startsWith('.') ? rel : `./${rel}`;
}

function validateRegistry(registry) {
  if (!registry || !Array.isArray(registry.entries)) {
    fail('website/scripts/examples.json: missing entries array');
    return [];
  }

  const demos = [];
  const seenEntryIds = new Map();
  const seenDocs = new Map();

  registry.entries.forEach((entry, index) => {
    const label = `entries[${index}] (${entry?.slug ?? '?'})`;
    if (typeof entry?.slug === 'string' && typeof entry?.category === 'string') {
      const docsKey = `${entry.category}/${entry.slug}`;
      if (seenDocs.has(docsKey)) {
        fail(`${label}: duplicate docs entry for ${docsKey} (also at entries[${seenDocs.get(docsKey)}])`);
      } else {
        seenDocs.set(docsKey, index);
      }
    }
    if (entry?.browser === undefined) return;
    const browser = entry.browser;
    if (browser === null || typeof browser !== 'object' || Array.isArray(browser)) {
      fail(`${label}: browser must be an object`);
      return;
    }
    if (typeof browser.supported !== 'boolean') {
      fail(`${label}: browser.supported must be a boolean`);
      return;
    }
    if (!browser.supported) return;

    if (!['tea', 'widgets'].includes(browser.kind)) {
      fail(`${label}: browser.kind must be "tea" or "widgets" (got ${JSON.stringify(browser.kind)})`);
    }
    if (browser.runtime !== undefined && browser.runtime !== 'main') {
      fail(
        `${label}: browser.runtime ${JSON.stringify(browser.runtime)} is not supported in this slice ` +
          '(the live dispatcher uses the main-thread scoped host)',
      );
    }
    const id = browser.entryId;
    if (typeof id !== 'string' || !/^[a-z][a-z0-9_]*$/.test(id)) {
      fail(`${label}: browser.entryId must match ^[a-z][a-z0-9_]*$ (got ${JSON.stringify(id)})`);
    } else if (seenEntryIds.has(id)) {
      fail(`${label}: duplicate browser.entryId "${id}" (also at entries[${seenEntryIds.get(id)}])`);
    } else {
      seenEntryIds.set(id, index);
    }

    const symbol = browser.entrySymbol;
    const symbolIsValid =
      typeof symbol === 'string' && /^[A-Za-z_][A-Za-z0-9_]*$/.test(symbol);
    if (!symbolIsValid) {
      fail(`${label}: browser.entrySymbol must be a Dart identifier (got ${JSON.stringify(symbol)})`);
    }
    const modelFactory = browser.modelFactory;
    const modelFactoryIsValid =
      modelFactory === undefined ||
      (typeof modelFactory === 'string' && /^[A-Za-z_][A-Za-z0-9_]*$/.test(modelFactory));
    if (!modelFactoryIsValid) {
      fail(`${label}: browser.modelFactory must be a Dart identifier (got ${JSON.stringify(modelFactory)})`);
    }
    if (browser.modelFactory !== undefined && browser.kind !== 'tea') {
      fail(`${label}: browser.modelFactory is only supported for kind "tea"`);
    }
    if (browser.frameTick !== undefined && typeof browser.frameTick !== 'boolean') {
      fail(`${label}: browser.frameTick must be a boolean when present`);
    }
    const sourcePath = resolveSourcePath(browser.entrySource, label);
    let entryMode = 'factory';
    let widgetRootMode = 'widget';
    if (sourcePath && symbolIsValid) {
      const sourceText = readFileSync(sourcePath.absolute, 'utf8');
      const symbolPattern = new RegExp(`\\b${escapeRegExp(symbol)}\\b`);
      if (!symbolPattern.test(sourceText)) {
        fail(`${label}: entrySymbol "${symbol}" not found in ${browser.entrySource}`);
      }
      if (browser.kind === 'tea') {
        const classHeader = findDartClassHeader(sourceText, symbol);
        if (classHeader) {
          entryMode = 'class';
          if (symbol.startsWith('_')) {
            fail(
              `${label}: entrySymbol "${symbol}" is a private Model class; ` +
                'add a public createBrowserModel factory instead',
            );
          }
          if (!/\bModel\b/.test(classHeader)) {
            fail(`${label}: entrySymbol "${symbol}" is not a Model class`);
          }
          if (modelFactoryIsValid && typeof modelFactory === 'string') {
            const escapedSymbol = escapeRegExp(symbol);
            const escapedFactory = escapeRegExp(modelFactory);
            const namedCtorPattern = new RegExp(
              `\\b${escapedSymbol}\\s*\\.\\s*${escapedFactory}\\s*\\(`,
            );
            const staticPattern = new RegExp(
              `\\bstatic\\b[^;{}]*\\b${escapedFactory}\\s*\\(`,
            );
            if (!namedCtorPattern.test(sourceText) && !staticPattern.test(sourceText)) {
              fail(
                `${label}: modelFactory "${modelFactory}" not found on ${symbol} in ${browser.entrySource}`,
              );
            }
          }
        } else {
          if (browser.modelFactory !== undefined) {
            fail(`${label}: browser.modelFactory requires entrySymbol to name a Model class`);
          }
          if (symbol.startsWith('_')) {
            fail(`${label}: entrySymbol "${symbol}" must be public`);
          }
        }
      } else if (browser.kind === 'widgets') {
        const classHeader = findDartClassHeader(sourceText, symbol);
        if (classHeader && /\bextends\s+(?:[\w.]+\.)?WidgetApp\b/.test(classHeader)) {
          widgetRootMode = 'app';
        }
      }
    }
    if (sourcePath && typeof id === 'string' && /^[a-z][a-z0-9_]*$/.test(id)) {
      demos.push({
        id,
        kind: browser.kind,
        entryMode,
        widgetRootMode,
        entrySource: sourcePath.relative,
        entrySymbol: symbol,
        modelFactory: typeof modelFactory === 'string' ? modelFactory : null,
        frameTick: browser.frameTick === true,
        sourceAbsolute: sourcePath.absolute,
        slug: entry.slug,
        title: entry.title,
      });
    }
  });

  return demos;
}

function generateSource(demos) {
  rmSync(srcDir, { recursive: true, force: true });
  mkdirSync(srcDir, { recursive: true });

  const imports = [];
  const loaderEntries = [];
  const idEntries = [];
  const cases = [];

  for (const demo of demos) {
    const alias = `demo_${demo.id}`;
    const relSource = posixRelative(srcDir, demo.sourceAbsolute);
    if (demo.kind === 'tea' && demo.entryMode === 'class') {
      const wrapperName = `demo_${demo.id}.dart`;
      const constructorCall = demo.modelFactory
        ? `${demo.entrySymbol}.${demo.modelFactory}()`
        : `${demo.entrySymbol}()`;
      const wrapper = `// GENERATED FILE — DO NOT EDIT.\n` +
        `// Regenerated by website/scripts/build-live-demos.mjs from website/scripts/examples.json.\n` +
        `// ignore_for_file: depend_on_referenced_packages\n` +
        `import 'package:artisanal/tui.dart' show Model;\n\n` +
        `import ${dartString(relSource)} as root;\n\n` +
        `// Browser-hosted TEA entry wrapper around the demo's public Model class.\n` +
        `Model createBrowserModel() => root.${constructorCall};\n`;
      writeFileSync(join(srcDir, wrapperName), wrapper);
      imports.push(`import ${dartString(`./${wrapperName}`)}\n    deferred as ${alias};`);
      cases.push(`    case ${dartString(demo.id)}:\n` +
        `      await ${alias}.loadLibrary();\n` +
        `      return _startTea(${alias}.createBrowserModel(), containerId, ${dartString(demo.id)});`);
    } else if (demo.kind === 'tea') {
      imports.push(
        `import ${dartString(relSource)}\n    deferred as ${alias};`,
      );
      cases.push(`    case ${dartString(demo.id)}:\n` +
        `      await ${alias}.loadLibrary();\n` +
        `      return _startTea(${alias}.${demo.entrySymbol}(), containerId, ${dartString(demo.id)});`);
    } else {
      const wrapperName = `demo_${demo.id}.dart`;
      const widgetExpression = demo.widgetRootMode === 'app'
        ? `root.${demo.entrySymbol}()`
        : `WidgetApp(root.${demo.entrySymbol}())`;
      const wrapper = `// GENERATED FILE — DO NOT EDIT.\n` +
        `// Regenerated by website/scripts/build-live-demos.mjs from website/scripts/examples.json.\n` +
        `// ignore_for_file: depend_on_referenced_packages\n` +
        `import 'package:artisanal_widgets/app.dart' show WidgetApp;\n\n` +
        `import ${dartString(relSource)} as root;\n\n` +
        `// Mirrors the web runtime's runWidgetApp(WidgetApp(root)) wrapping while\n` +
        `// handing WidgetApp to the shared browser host (which owns lifecycle).\n` +
        `WidgetApp createBrowserWidgetApp() => ${widgetExpression};\n`;
      writeFileSync(join(srcDir, wrapperName), wrapper);
      imports.push(`import ${dartString(`./${wrapperName}`)}\n    deferred as ${alias};`);
      cases.push(`    case ${dartString(demo.id)}:\n` +
        `      await ${alias}.loadLibrary();\n` +
        `      return _startWidgets(${alias}.createBrowserWidgetApp(), containerId, ${dartString(demo.id)});`);
    }

    loaderEntries.push(`  ${dartString(demo.id)}: () => ${alias}.loadLibrary(),`);
    idEntries.push(`  ${dartString(demo.id)},`);
  }

  const frameTickIds = demos
    .filter((demo) => demo.frameTick)
    .map((demo) => dartString(demo.id));

  const dispatcher = `// GENERATED FILE — DO NOT EDIT.\n` +
    `// Generated by website/scripts/build-live-demos.mjs from website/scripts/examples.json.\n` +
    `// ignore_for_file: depend_on_referenced_packages\n\n` +
    `import 'dart:async';\n` +
    `import 'dart:js_interop';\n` +
    `import 'dart:js_interop_unsafe';\n\n` +
    `import 'package:artisanal/tui.dart' show Model;\n` +
    `import 'package:artisanal/web.dart'\n` +
    `    show BrowserProgramHandle, BrowserRunOptions, startBrowserProgram;\n` +
    `import 'package:artisanal_widgets/app.dart' show WidgetApp;\n\n` +
    `${imports.join('\n')}\n\n` +
    `@JS('globalThis')\n` +
    `external JSObject get _globalThis;\n\n` +
    `const List<String> _demoIds = <String>[\n${idEntries.join('\n')}\n];\n\n` +
    `final Map<String, Future<void> Function()> _loaders =\n` +
    `    <String, Future<void> Function()>{\n${loaderEntries.join('\n')}\n};\n\n` +
    `final Map<String, Future<void>> _loaded = <String, Future<void>>{};\n\n` +
    `// Demos flagged browser.frameTick in the registry (tick-driven models:
` +
    `// streaming logs, animations) opt into FrameTickMsg delivery; the scoped
` +
    `// host defaults frameTick off so idle demos do not repaint at 60 Hz.
` +
    `const Set<String> _frameTickDemos = <String>{${frameTickIds.join(', ')}};\n\n` +
    `Future<void> _ensureLoaded(String id) {\n` +
    `  final loader = _loaders[id];\n` +
    `  if (loader == null) {\n` +
    `    throw ArgumentError.value(id, 'id', 'Unknown live demo');\n` +
    `  }\n` +
    `  return _loaded.putIfAbsent(id, loader);\n` +
    `}\n\n` +
    `BrowserRunOptions _runOptions(String containerId, String demoId) =>
` +
    `    BrowserRunOptions(\n` +
    `  containerId: containerId,\n` +
    `  fontSize: 14,\n` +
    `  fontFamily: 'monospace',\n` +
    `  autofocus: false,\n` +
    `  mouse: true,\n` +
    `  frameTick: _frameTickDemos.contains(demoId),\n` +
    `);\n\n` +
    `JSObject _exposeHandle(BrowserProgramHandle handle) {\n` +
    `  return JSObject()\n` +
    `    ..setProperty('ready'.toJS, (() => handle.ready.toJS).toJS)\n` +
    `    ..setProperty('isReady'.toJS, (() => handle.isReady.toJS).toJS)\n` +
    `    ..setProperty('isFocused'.toJS, (() => handle.isFocused.toJS).toJS)\n` +
    `    ..setProperty('exited'.toJS, (() => handle.exited.toJS).toJS)\n` +
    `    ..setProperty('focus'.toJS, (() {\n` +
    `      handle.focus();\n` +
    `    }).toJS)\n` +
    `    ..setProperty('blur'.toJS, (() {\n` +
    `      handle.blur();\n` +
    `    }).toJS)\n` +
    `    ..setProperty('stop'.toJS, (() {\n` +
    `      handle.stop();\n` +
    `      return true.toJS;\n` +
    `    }).toJS);\n` +
    `}\n\n` +
    `JSObject _startTea(Model model, String containerId, String demoId) {\n` +
    `  final handle = startBrowserProgram(model, options: _runOptions(containerId, demoId));\n` +
    `  return _exposeHandle(handle);\n` +
    `}\n\n` +
    `JSObject _startWidgets(WidgetApp app, String containerId, String demoId) {\n` +
    `  final handle = startBrowserProgram(app, options: _runOptions(containerId, demoId));\n` +
    `  unawaited(\n` +
    `    handle.exited.then<void>(\n` +
    `      (_) => app.dispose(),\n` +
    `      onError: (Object _) => app.dispose(),\n` +
    `    ),\n` +
    `  );\n` +
    `  return _exposeHandle(handle);\n` +
    `}\n\n` +
    `Future<JSBoolean> _jsLoad(String id) async {\n` +
    `  await _ensureLoaded(id);\n` +
    `  return true.toJS;\n` +
    `}\n\n` +
    `Future<JSObject> _jsStart(String id, String containerId) async {\n` +
    `  switch (id) {\n${cases.join('\n')}\n` +
    `    default:\n` +
    `      throw ArgumentError.value(id, 'id', 'Unknown live demo');\n` +
    `  }\n` +
    `}\n\n` +
    `void main() {\n` +
    `  final api = JSObject()\n` +
    `    ..setProperty(\n` +
    `      'ids'.toJS,\n` +
    `      _demoIds.map((id) => id.toJS).toList().toJS,\n` +
    `    )\n` +
    `    ..setProperty('load'.toJS, ((String id) => _jsLoad(id).toJS).toJS)\n` +
    `    ..setProperty(\n` +
    `      'start'.toJS,\n` +
    `      ((String id, String containerId) => _jsStart(id, containerId).toJS).toJS,\n` +
    `    );\n` +
    `  _globalThis.setProperty('artisanalLiveDemos'.toJS, api);\n` +
    `}\n`;

  writeFileSync(join(srcDir, 'live_demos.dart'), dispatcher);
  return join(srcDir, 'live_demos.dart');
}

function listFiles(dir) {
  return readdirSync(dir, { withFileTypes: true })
    .filter((entry) => entry.isFile())
    .map((entry) => entry.name)
    .sort();
}

function verifyOutputs(demos) {
  const files = listFiles(outDir);
  const expectedBase = [`${baseName}.mjs`, `${baseName}.wasm`, `${baseName}.support.js`];
  const chunks = files.filter((name) => new RegExp(`^${baseName}_module\\d+\\.wasm$`).test(name));

  for (const name of expectedBase) {
    if (!files.includes(name)) {
      fail(`missing expected compiler output: ${name}`);
    }
  }
  if (chunks.length === 0) {
    fail('no deferred chunks emitted (expected at least one live-demos_moduleN.wasm)');
  }
  const unexpectedMaps = files.filter((name) => name.endsWith('.map'));
  if (unexpectedMaps.length > 0) {
    fail(`source maps should be disabled but found: ${unexpectedMaps.join(', ')}`);
  }
  for (const name of files) {
    const stats = statSync(join(outDir, name));
    if (stats.size === 0) {
      fail(`compiler output is empty: ${name}`);
    }
  }
  const wasm = join(outDir, `${baseName}.wasm`);
  if (existsSync(wasm)) {
    const header = readFileSync(wasm).subarray(0, 4);
    if (!header.equals(Buffer.from([0x00, 0x61, 0x73, 0x6d]))) {
      fail(`${baseName}.wasm does not start with the wasm magic header`);
    }
  }
  const demoIds = new Set(demos.map((demo) => demo.id));
  if (demoIds.size === 0) {
    fail('registry has no browser.supported live demos');
  }
  return { files, chunks };
}

function publishAtomically(sourceDir, targetDir) {
  mkdirSync(staticDir, { recursive: true });
  const suffix = `${process.pid}-${Date.now()}`;
  const nextDir = join(staticDir, `.live-demos-next-${suffix}`);
  const backupDir = join(staticDir, `.live-demos-prev-${suffix}`);
  rmSync(nextDir, { recursive: true, force: true });
  cpSync(sourceDir, nextDir, { recursive: true });

  let movedPrevious = false;
  try {
    if (existsSync(targetDir)) {
      renameSync(targetDir, backupDir);
      movedPrevious = true;
    }
    renameSync(nextDir, targetDir);
  } catch (error) {
    if (movedPrevious && !existsSync(targetDir) && existsSync(backupDir)) {
      try {
        renameSync(backupDir, targetDir);
      } catch {
        // Best effort restore; the original publish error is more useful.
      }
    }
    rmSync(nextDir, { recursive: true, force: true });
    throw error;
  }
  if (movedPrevious) {
    rmSync(backupDir, { recursive: true, force: true });
  }
}

const registry = readRegistry();
const demos = validateRegistry(registry);
if (errors.length > 0) {
  for (const error of errors) console.error(`live-demos: ${error}`);
  console.error(`live-demos: ${errors.length} registry error(s); refusing to build.`);
  process.exit(1);
}

const dispatcherPath = generateSource(demos);
rmSync(outDir, { recursive: true, force: true });
mkdirSync(outDir, { recursive: true });

const compileArgs = [
  'compile',
  'wasm',
  '--enable-deferred-loading',
  '-O4',
  '--no-source-maps',
  dispatcherPath,
  '-o',
  join(outDir, `${baseName}.wasm`),
];
const dart = process.env.DART ?? 'dart';
console.log(`live-demos: compiling ${demos.map((demo) => demo.id).join(', ')}`);
const compile = spawnSync(dart, compileArgs, {
  cwd: repoRoot,
  encoding: 'utf8',
  stdio: 'pipe',
});
if (compile.error) {
  console.error(`live-demos: failed to run dart: ${compile.error.message}`);
  process.exit(1);
}
if (compile.status !== 0) {
  if (compile.stdout) process.stderr.write(compile.stdout);
  if (compile.stderr) process.stderr.write(compile.stderr);
  console.error(`live-demos: dart compile wasm failed with exit code ${compile.status}`);
  process.exit(1);
}

const { files, chunks } = verifyOutputs(demos);
if (errors.length > 0) {
  for (const error of errors) console.error(`live-demos: ${error}`);
  console.error(`live-demos: ${errors.length} output error(s); refusing to publish.`);
  process.exit(1);
}

const manifest = {
  generatedBy: 'website/scripts/build-live-demos.mjs',
  registry: 'website/scripts/examples.json',
  compiler: 'dart compile wasm --enable-deferred-loading -O4 --no-source-maps',
  base: {
    mjs: `${baseName}.mjs`,
    wasm: `${baseName}.wasm`,
    support: `${baseName}.support.js`,
  },
  demos: demos.map(({ id, kind, entryMode, entrySource, entrySymbol, modelFactory, frameTick }) => ({
    id,
    kind,
    entryMode,
    entrySource,
    entrySymbol,
    ...(modelFactory ? { modelFactory } : {}),
    frameTick,
  })),
  chunks,
  files: files.map((name) => ({
    name,
    bytes: statSync(join(outDir, name)).size,
  })),
};
writeFileSync(join(outDir, 'manifest.json'), JSON.stringify(manifest, null, 2) + '\n');

// Report stale ids that were present in the previous published manifest.
const previousManifestPath = join(outputDir, 'manifest.json');
if (existsSync(previousManifestPath)) {
  try {
    const previous = JSON.parse(readFileSync(previousManifestPath, 'utf8'));
    const previousIds = new Set((previous.demos ?? []).map((demo) => demo.id));
    const currentIds = new Set(demos.map((demo) => demo.id));
    const stale = [...previousIds].filter((id) => !currentIds.has(id));
    if (stale.length > 0) {
      console.log(`live-demos: dropping stale published demo(s): ${stale.join(', ')}`);
    }
  } catch {
    // An unreadable previous manifest is replaced by the atomic publish below.
  }
}

publishAtomically(outDir, outputDir);

console.log(`live-demos: published ${demos.length} demo(s) to ${relative(repoRoot, outputDir)}`);
for (const file of manifest.files) {
  console.log(`  ${file.name.padEnd(28)} ${String(file.bytes).padStart(9)} B`);
}
console.log('  manifest.json');
const wasmFiles = manifest.files.filter((file) => file.name.endsWith('.wasm'));
const wasmBytes = wasmFiles.reduce((sum, file) => sum + file.bytes, 0);
console.log(
  `live-demos: ${wasmFiles.length} wasm file(s), ` +
    `${(wasmBytes / (1024 * 1024)).toFixed(2)} MiB total`,
);
