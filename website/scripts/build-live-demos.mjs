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
// Native demos are excluded before step 2: `tool/generate_native_demos.dart`
// writes `.native-demos/native_ids.json` (TEA registry + snippets) and
// `.native-demos/native_widget_ids.json` (widgets registry). Ids in each
// `native` list are skipped by the wasm compile and their snippet sources are
// not extracted here. Native demos still appear in manifest.json with
// `native: true` so server-side consumers (hero tab resolution, runnable
// snippet embeds) keep resolving them; only excluded fallbacks are compiled to
// wasm. The `excluded` maps record ids whose native compile failed; they are
// intentionally absent from `native` and stay in this wasm build.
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
const docsDir = join(repoRoot, 'docs');
const generatedDir = join(websiteDir, '.live-demos');
const srcDir = join(generatedDir, 'src');
const outDir = join(generatedDir, 'out');
const staticDir = join(websiteDir, 'static');
const outputDir = join(staticDir, 'live-demos');
const baseName = 'live-demos';
// Written by website/tool/generate_native_demos.dart before this script runs.
// `native` holds native TEA/widgets demo ids; `excluded` maps ids whose native
// compile failed to a reason (they stay in wasm as fallbacks).
const nativeIdsPath = join(websiteDir, '.native-demos', 'native_ids.json');
const nativeWidgetIdsPath = join(websiteDir, '.native-demos', 'native_widget_ids.json');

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

function readNativeConfig(path, label) {
  if (!existsSync(path)) {
    return { native: new Set(), excluded: {} };
  }
  try {
    const raw = JSON.parse(readFileSync(path, 'utf8'));
    const native = new Set(
      Array.isArray(raw?.native) ? raw.native.filter((id) => typeof id === 'string') : [],
    );
    const excluded =
      raw?.excluded && typeof raw.excluded === 'object' && !Array.isArray(raw.excluded)
        ? raw.excluded
        : {};
    return { native, excluded };
  } catch (error) {
    fail(`${label}: ${error.message}`);
    return { native: new Set(), excluded: {} };
  }
}

function readNativeIds() {
  const tea = readNativeConfig(nativeIdsPath, '.native-demos/native_ids.json');
  const widgets = readNativeConfig(nativeWidgetIdsPath, '.native-demos/native_widget_ids.json');
  return {
    native: tea.native,
    excluded: tea.excluded,
    widgetNative: widgets.native,
    widgetExcluded: widgets.excluded,
  };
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

// ---------------------------------------------------------------------------
// Documentation ```dart full snippet classification
//
// The website embeds runnable guide snippets as live TEA demos. Extraction
// matches website/tool/check_snippets.dart exactly: backtick fences whose info
// string has `dart` as its first token and the whitespace-separated token
// `full`. The deterministic snippet id is shared with
// website/lib/markdown/full_dart_fence_syntax.dart:
//
//   snippet_<docslug>_<fenceIndex>
//
// where docslug is the docs-relative path without extension with `/` and `-`
// replaced by `_`, and fenceIndex is the zero-based ordinal among dart-full
// fences in that document.
// ---------------------------------------------------------------------------

const DART_FULL_OPENING = /^ {0,3}(`{3,})(.*)$/;
const DART_FULL_CLOSING = /^ {0,3}(`{3,})\s*$/;

function walkDocsMarkdown(dir, docsRoot, files = []) {
  const entries = readdirSync(dir, { withFileTypes: true }).sort((a, b) =>
    a.name.localeCompare(b.name),
  );
  for (const entry of entries) {
    const absolute = join(dir, entry.name);
    if (entry.isDirectory()) {
      // docs/examples/ is generated from examples.json, not hand-written docs.
      if (absolute === join(docsRoot, 'examples')) continue;
      walkDocsMarkdown(absolute, docsRoot, files);
    } else if (entry.isFile() && entry.name.endsWith('.md')) {
      files.push(absolute);
    }
  }
  return files.sort();
}

function extractDartFullFences(filePath, docRelativePath) {
  const lines = readFileSync(filePath, 'utf8').split(/\r?\n/);
  const snippets = [];
  const errors = [];
  let fenceIndex = 0;
  let i = 0;
  while (i < lines.length) {
    const opening = DART_FULL_OPENING.exec(lines[i]);
    if (!opening) {
      i += 1;
      continue;
    }
    const marker = opening[1];
    let close = i + 1;
    while (close < lines.length) {
      const closing = DART_FULL_CLOSING.exec(lines[close]);
      if (closing && closing[1].length >= marker.length) break;
      close += 1;
    }
    if (close >= lines.length) {
      errors.push(`docs/${docRelativePath}:${i + 1}: unterminated code fence`);
      break;
    }
    const tokens = opening[2]
      .trim()
      .split(/\s+/)
      .filter((token) => token.length > 0);
    const isDart = tokens.length > 0 && tokens[0] === 'dart';
    if (isDart && tokens.slice(1).includes('full')) {
      const docSlug = docRelativePath
        .replace(/\.mdx?$/, '')
        .toLowerCase()
        .replace(/[/-]/g, '_');
      const id = `snippet_${docSlug}_${fenceIndex}`;
      snippets.push({
        id,
        docPath: `docs/${docRelativePath}`,
        docRelativePath,
        fenceIndex,
        fenceLine: i + 1,
        source: lines.slice(i + 1, close).join('\n'),
      });
      fenceIndex += 1;
    }
    i = close + 1;
  }
  return { snippets, errors };
}

// Blanks Dart comments and string literals (preserving newlines) so structural
// probes never match text inside comments, strings, or doc examples. Indices
// stay aligned with the original source.
function stripDartCommentsAndStrings(source) {
  const out = source.split('');
  const blank = (start, end) => {
    for (let k = start; k < end; k += 1) {
      if (out[k] !== '\n' && out[k] !== '\r') out[k] = ' ';
    }
  };
  let i = 0;
  while (i < source.length) {
    const c = source[i];
    const n = source[i + 1];
    if (c === '/' && n === '/') {
      let j = source.indexOf('\n', i);
      if (j === -1) j = source.length;
      blank(i, j);
      i = j;
      continue;
    }
    if (c === '/' && n === '*') {
      let depth = 1;
      let j = i + 2;
      while (j < source.length && depth > 0) {
        if (source[j] === '/' && source[j + 1] === '*') {
          depth += 1;
          j += 2;
        } else if (source[j] === '*' && source[j + 1] === '/') {
          depth -= 1;
          j += 2;
        } else {
          j += 1;
        }
      }
      blank(i, j);
      i = j;
      continue;
    }
    const raw = c === 'r' && (n === "'" || n === '"') && !/[A-Za-z0-9_$]/.test(source[i - 1] ?? '');
    if (c === "'" || c === '"' || raw) {
      const quote = raw ? n : c;
      const triple = raw
        ? source.startsWith(quote.repeat(3), i + 2)
        : source.startsWith(quote.repeat(3), i);
      let j = triple ? (raw ? i + 2 : i) + 3 : raw ? i + 2 : i + 1;
      while (j < source.length) {
        if (!raw && source[j] === '\\') {
          j += 2;
          continue;
        }
        if (triple) {
          if (source.startsWith(quote.repeat(3), j)) {
            j += 3;
            break;
          }
        } else if (source[j] === quote) {
          j += 1;
          break;
        } else if (source[j] === '\n') {
          break;
        }
        j += 1;
      }
      blank(i, j);
      i = j;
      continue;
    }
    i += 1;
  }
  return out.join('');
}

function readBalancedParens(text, openIndex) {
  if (text[openIndex] !== '(') return null;
  let depth = 0;
  for (let i = openIndex; i < text.length; i += 1) {
    if (text[i] === '(') depth += 1;
    else if (text[i] === ')') {
      depth -= 1;
      if (depth === 0) return text.slice(openIndex + 1, i);
    }
  }
  return null;
}

function splitTopLevelParams(text) {
  const segments = [];
  let current = '';
  let depth = 0;
  for (const ch of text) {
    if ('([{<'.includes(ch)) {
      depth += 1;
      current += ch;
      continue;
    }
    if (')]}>'.includes(ch)) {
      depth = Math.max(0, depth - 1);
      current += ch;
      continue;
    }
    if (ch === ',' && depth === 0) {
      segments.push(current);
      current = '';
      continue;
    }
    current += ch;
  }
  segments.push(current);
  return segments.map((segment) => segment.trim()).filter(Boolean);
}

// True when calling the constructor/factory with zero arguments is invalid.
function paramsRequireArgs(paramsText) {
  const trimmed = paramsText.trim();
  if (!trimmed) return false;
  for (const segment of splitTopLevelParams(trimmed)) {
    if (segment.startsWith('{') && segment.endsWith('}')) {
      const inner = segment.slice(1, -1);
      for (const item of splitTopLevelParams(inner)) {
        if (/^required\b/.test(item)) return true;
      }
      continue;
    }
    if (segment.startsWith('[') && segment.endsWith(']')) continue;
    return true;
  }
  return false;
}

function findClassDeclarations(stripped) {
  const declarations = [];
  const pattern = /\bclass\s+([A-Za-z_$][\w$]*)\b/g;
  let match;
  while ((match = pattern.exec(stripped))) {
    const openBrace = stripped.indexOf('{', match.index);
    if (openBrace === -1) continue;
    let depth = 0;
    let closeBrace = stripped.length;
    for (let i = openBrace; i < stripped.length; i += 1) {
      if (stripped[i] === '{') depth += 1;
      else if (stripped[i] === '}') {
        depth -= 1;
        if (depth === 0) {
          closeBrace = i;
          break;
        }
      }
    }
    declarations.push({
      name: match[1],
      header: stripped.slice(match.index, openBrace),
      body: stripped.slice(openBrace + 1, closeBrace),
    });
  }
  return declarations;
}

// Parses constructor/factory declarations at class-member depth. Returns a map
// keyed by constructor name ('' for the unnamed constructor) to whether the
// constructor is no-arg constructible.
function parseClassConstructors(className, body) {
  const depthAt = new Array(body.length + 1).fill(0);
  let depth = 0;
  for (let i = 0; i < body.length; i += 1) {
    depthAt[i] = depth;
    if ('{(['.includes(body[i])) depth += 1;
    else if ('})]'.includes(body[i])) depth = Math.max(0, depth - 1);
  }
  depthAt[body.length] = depth;

  const constructors = new Map();
  const ctorPattern = new RegExp(
    `(?:^|[;{}\\n])\\s*(?:const\\s+)?(?:factory\\s+)?${escapeRegExp(className)}\\s*(?:\\.\\s*([A-Za-z_$][\\w$]*))?\\s*\\(`,
    'g',
  );
  let match;
  while ((match = ctorPattern.exec(body))) {
    const nameIndex = body.indexOf(className, match.index);
    if (nameIndex < 0 || depthAt[nameIndex] !== 0) continue;
    const openParen = match.index + match[0].length - 1;
    const inner = readBalancedParens(body, openParen);
    if (inner == null) continue;
    const named = match[1] ?? '';
    constructors.set(named, { constructible: !paramsRequireArgs(inner) });
  }

  const staticPattern = new RegExp(
    `\\bstatic\\s+${escapeRegExp(className)}\\s+([A-Za-z_$][\\w$]*)\\s*\\(`,
    'g',
  );
  while ((match = staticPattern.exec(body))) {
    if (depthAt[match.index] !== 0) continue;
    const openParen = match.index + match[0].length - 1;
    const inner = readBalancedParens(body, openParen);
    if (inner == null) continue;
    const name = match[1];
    if (!constructors.has(name)) {
      constructors.set(name, { constructible: !paramsRequireArgs(inner) });
    }
  }

  if (constructors.size === 0) {
    // No explicit constructors: Dart supplies an implicit no-arg constructor.
    constructors.set('', { constructible: true });
  }
  return constructors;
}

function detectFrameTick(source) {
  return /\bFrameTickMsg\b|\bCmd\s*\.\s*tick\b/.test(source);
}

function findRunCalls(stripped) {
  const calls = [];
  const pattern = /\b(runProgram|runApp)\s*\(/g;
  let match;
  while ((match = pattern.exec(stripped))) {
    const openParen = match.index + match[0].length - 1;
    const inner = readBalancedParens(stripped, openParen);
    if (inner == null) continue;
    const leading = inner.trimStart();
    const callMatch = /^(?:const\s+)?([A-Za-z_$][\w$]*)\s*(?:\.\s*([A-Za-z_$][\w$]*)\s*)?\(/.exec(leading);
    if (!callMatch) {
      calls.push({ functionName: match[1], kind: 'non-class', raw: leading.slice(0, 40) });
      continue;
    }
    const leadingOffset = inner.length - leading.length;
    const ctorOpen = openParen + 1 + leadingOffset + callMatch[0].length - 1;
    const ctorArgs = readBalancedParens(stripped, ctorOpen);
    calls.push({
      functionName: match[1],
      kind: 'class',
      className: callMatch[1],
      namedConstructor: callMatch[2] ?? '',
      constructorArgs: (ctorArgs ?? '').trim(),
    });
  }
  return calls;
}

function classifySnippet(snippet) {
  if (/^\s*import\s+(['"])dart:io\1/m.test(snippet.source)) {
    return { runnable: false, reason: 'dart-io' };
  }
  const stripped = stripDartCommentsAndStrings(snippet.source);
  const calls = findRunCalls(stripped);
  if (calls.length === 0) {
    return { runnable: false, reason: 'no-run-call' };
  }
  const declarations = findClassDeclarations(stripped);
  let firstFailure = null;
  const fail = (reason) => {
    if (!firstFailure) firstFailure = reason;
  };
  for (const call of calls) {
    if (call.kind !== 'class') {
      fail('run-call-not-constructor');
      continue;
    }
    const declaration = declarations.find((item) => item.name === call.className);
    if (!declaration) {
      fail('class-not-declared');
      continue;
    }
    if (declaration.name.startsWith('_')) {
      fail('private-class');
      continue;
    }
    if (!/\bModel\b/.test(declaration.header)) {
      fail('not-a-model');
      continue;
    }
    if (call.constructorArgs.length > 0) {
      fail('required-args');
      continue;
    }
    const constructors = parseClassConstructors(declaration.name, declaration.body);
    const selected = constructors.get(call.namedConstructor);
    if (!selected) {
      fail('no-matching-constructor');
      continue;
    }
    if (!selected.constructible) {
      fail('required-args');
      continue;
    }
    return {
      runnable: true,
      className: declaration.name,
      modelFactory: call.namedConstructor || null,
      frameTick: detectFrameTick(snippet.source),
    };
  }
  return { runnable: false, reason: firstFailure ?? 'no-run-call' };
}

function classifyDocsSnippets() {
  const snippets = [];
  const errors = [];
  if (existsSync(docsDir)) {
    for (const filePath of walkDocsMarkdown(docsDir, docsDir)) {
      const docRelativePath = relative(docsDir, filePath).split(sep).join('/');
      const extracted = extractDartFullFences(filePath, docRelativePath);
      snippets.push(...extracted.snippets);
      errors.push(...extracted.errors);
    }
  }
  const runnable = [];
  const staticSnippets = [];
  for (const snippet of snippets) {
    const classification = classifySnippet(snippet);
    if (classification.runnable) {
      runnable.push({ ...snippet, ...classification });
    } else {
      staticSnippets.push({ ...snippet, ...classification });
    }
  }
  return { total: snippets.length, runnable, static: staticSnippets, errors };
}

function countByReason(snippets) {
  const counts = {};
  for (const snippet of snippets) {
    counts[snippet.reason] = (counts[snippet.reason] ?? 0) + 1;
  }
  return counts;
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
const nativeConfig = readNativeIds();
const allRegistryDemos = validateRegistry(registry);
if (errors.length > 0) {
  for (const error of errors) console.error(`live-demos: ${error}`);
  console.error(`live-demos: ${errors.length} registry error(s); refusing to build.`);
  process.exit(1);
}
const isNativeTeaDemo = (demo) => demo.kind === 'tea' && nativeConfig.native.has(demo.id);
const isNativeWidgetDemo = (demo) => demo.kind === 'widgets' && nativeConfig.widgetNative.has(demo.id);
const isNativeDemo = (demo) => isNativeTeaDemo(demo) || isNativeWidgetDemo(demo);
const registryDemos = allRegistryDemos.filter((demo) => !isNativeDemo(demo));
const nativeRegistryDemos = allRegistryDemos.filter(isNativeDemo);
const nativeTeaRegistryDemos = allRegistryDemos.filter(isNativeTeaDemo);
const nativeWidgetRegistryDemos = allRegistryDemos.filter(isNativeWidgetDemo);
if (nativeRegistryDemos.length > 0) {
  console.log(
    `live-demos: skipping ${nativeRegistryDemos.length} native registry demo(s) ` +
      `(${nativeTeaRegistryDemos.length} TEA, ${nativeWidgetRegistryDemos.length} widgets; ` +
      'compiled by website/tool/generate_native_demos.dart)',
  );
}
if (Object.keys(nativeConfig.excluded).length > 0 || Object.keys(nativeConfig.widgetExcluded).length > 0) {
  console.log(
    `live-demos: fallback wasm demos: ${Object.keys(nativeConfig.excluded).length} excluded TEA, ` +
      `${Object.keys(nativeConfig.widgetExcluded).length} excluded widgets`,
  );
}

const classification = classifyDocsSnippets();
for (const error of classification.errors) console.error(`live-demos: ${error}`);
const staticByReason = countByReason(classification.static);
console.log(
  `live-demos: snippet classification: ${classification.total} dart-full fence(s) — ` +
    `${classification.runnable.length} runnable, ${classification.static.length} static` +
    (Object.keys(staticByReason).length > 0
      ? ` (${Object.entries(staticByReason)
          .map(([reason, count]) => `${reason}=${count}`)
          .join(', ')})`
      : ''),
);
for (const snippet of classification.runnable) {
  console.log(
    `live-demos:   runnable ${snippet.id} (${snippet.docPath}:${snippet.fenceLine}) => ` +
      `${snippet.className}${snippet.modelFactory ? `.${snippet.modelFactory}` : ''}` +
      `${snippet.frameTick ? ' [frameTick]' : ''}`,
  );
}

const registryIds = new Set(allRegistryDemos.map((demo) => demo.id));
const runnableSnippetDemos = [];
for (const snippet of classification.runnable) {
  if (!/^[a-z][a-z0-9_]*$/.test(snippet.id)) {
    fail(
      `snippet id ${JSON.stringify(snippet.id)} for ${snippet.docPath}:${snippet.fenceLine} is not a valid demo id`,
    );
    continue;
  }
  if (registryIds.has(snippet.id)) {
    fail(`snippet id ${snippet.id} collides with a registry demo id`);
    continue;
  }
  runnableSnippetDemos.push({
    id: snippet.id,
    kind: 'tea',
    entryMode: 'class',
    widgetRootMode: 'widget',
    entrySource: snippet.docPath,
    entrySymbol: snippet.className,
    modelFactory: snippet.modelFactory,
    frameTick: snippet.frameTick,
    sourceAbsolute: join(srcDir, `${snippet.id}.dart`),
    slug: snippet.id,
    title: snippet.id,
    snippetSource: snippet.source.endsWith('\n') ? snippet.source : `${snippet.source}\n`,
    docPath: snippet.docPath,
    fenceLine: snippet.fenceLine,
    fenceIndex: snippet.fenceIndex,
  });
}
if (errors.length > 0) {
  for (const error of errors) console.error(`live-demos: ${error}`);
  console.error(`live-demos: ${errors.length} snippet configuration error(s); refusing to build.`);
  process.exit(1);
}

const nativeSnippetDemos = runnableSnippetDemos.filter((demo) => nativeConfig.native.has(demo.id));
const wasmSnippetDemos = runnableSnippetDemos.filter((demo) => !nativeConfig.native.has(demo.id));
const knownDemoIds = new Set([
  ...allRegistryDemos.map((demo) => demo.id),
  ...runnableSnippetDemos.map((demo) => demo.id),
]);
const unknownNativeIds = [...nativeConfig.native].filter((id) => !knownDemoIds.has(id));
if (unknownNativeIds.length > 0) {
  console.log(
    `live-demos: warning: .native-demos/native_ids.json lists unknown native id(s): ` +
      unknownNativeIds.join(', '),
  );
}
if (nativeSnippetDemos.length > 0) {
  console.log(
    `live-demos: skipping ${nativeSnippetDemos.length} native TEA snippet demo(s) ` +
      idsSummary(nativeSnippetDemos),
  );
}

function idsSummary(demos) {
  return `(${demos.map((demo) => demo.id).join(', ')})`;
}

const dart = process.env.DART ?? 'dart';

function compileDispatcher(dispatcherPath) {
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
  return spawnSync(dart, compileArgs, {
    cwd: repoRoot,
    encoding: 'utf8',
    stdio: 'pipe',
  });
}

function buildWithSnippets(snippetDemos) {
  rmSync(srcDir, { recursive: true, force: true });
  mkdirSync(srcDir, { recursive: true });
  for (const demo of snippetDemos) {
    writeFileSync(demo.sourceAbsolute, demo.snippetSource);
  }
  const dispatcherPath = generateSource([...registryDemos, ...snippetDemos]);
  return { dispatcherPath, compile: compileDispatcher(dispatcherPath) };
}

function printCompilerFailure(compile, context) {
  if (compile.error) {
    console.error(`live-demos: failed to run dart: ${compile.error.message}`);
    return;
  }
  if (compile.stdout) process.stderr.write(compile.stdout);
  if (compile.stderr) process.stderr.write(compile.stderr);
  console.error(`live-demos: ${context} failed with exit code ${compile.status}`);
}

function compileFailureReason(compile) {
  if (compile.error) return `dart invocation failed: ${compile.error.message}`;
  const text = [compile.stderr, compile.stdout].filter(Boolean).join('\n');
  const lines = text
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter(Boolean);
  const diagnostic = lines.find((line) => /error/i.test(line)) ?? lines[0];
  return diagnostic ? diagnostic.slice(0, 240) : `dart compile wasm exited ${compile.status}`;
}

const nativeDemoCount = nativeRegistryDemos.length + nativeSnippetDemos.length;
console.log(
  `live-demos: compiling ${registryDemos.length} wasm registry + ${wasmSnippetDemos.length} wasm snippet demo(s)` +
    (nativeDemoCount > 0 ? ` (${nativeDemoCount} native demo(s) skipped)` : ''),
);
let activeSnippetDemos = [...wasmSnippetDemos];
const excludedSnippets = [];
let files = [];
let chunks = [];
const wasmDemos = [...registryDemos, ...activeSnippetDemos];
if (registryDemos.length + wasmSnippetDemos.length === 0) {
  console.log(
    'live-demos: no wasm demos to compile (all native); writing metadata-only manifest',
  );
  // Remove stale dispatcher assets from any previous compile in outDir so
  // the atomic publish cannot resurrect retired wasm files.
  mkdirSync(outDir, { recursive: true });
  for (const name of readdirSync(outDir)) {
    if (/^live-demos.*\.(wasm|mjs|js)$/.test(name)) {
      rmSync(join(outDir, name));
    }
  }
} else {
let build = buildWithSnippets(activeSnippetDemos);
if (build.compile.error) {
  console.error(`live-demos: failed to run dart: ${build.compile.error.message}`);
  process.exit(1);
}
if (build.compile.status !== 0) {
  console.log('live-demos: dispatcher compile with snippet demos failed; checking base registry demos…');
  const baseOnly = buildWithSnippets([]);
  if (baseOnly.compile.error || baseOnly.compile.status !== 0) {
    printCompilerFailure(baseOnly.compile, 'base registry dispatcher compile');
    process.exit(1);
  }
  console.log(
    `live-demos: base registry demos compile; isolating ${wasmSnippetDemos.length} snippet demo(s)…`,
  );
  activeSnippetDemos = [];
  for (const candidate of wasmSnippetDemos) {
    const attemptSnippets = [...activeSnippetDemos, candidate];
    const attempt = buildWithSnippets(attemptSnippets);
    if (attempt.compile.error || attempt.compile.status !== 0) {
      const reason = compileFailureReason(attempt.compile);
      excludedSnippets.push({
        id: candidate.id,
        doc: candidate.docPath,
        fenceLine: candidate.fenceLine,
        reason,
      });
      console.error(
        `live-demos: excluded snippet demo ${candidate.id} ` +
          `(${candidate.docPath}:${candidate.fenceLine}): ${reason}`,
      );
    } else {
      activeSnippetDemos = attemptSnippets;
    }
  }
  build = buildWithSnippets(activeSnippetDemos);
  if (build.compile.error || build.compile.status !== 0) {
    printCompilerFailure(build.compile, 'dispatcher compile after snippet isolation');
    process.exit(1);
  }
}
if (wasmDemos.length > 0) {
  const verified = verifyOutputs(wasmDemos);
  files = verified.files;
  chunks = verified.chunks;
}
}
if (errors.length > 0) {
  for (const error of errors) console.error(`live-demos: ${error}`);
  console.error(`live-demos: ${errors.length} output error(s); refusing to publish.`);
  process.exit(1);
}

const nativeDemoIds = new Set([
  ...nativeRegistryDemos.map((demo) => demo.id),
  ...nativeSnippetDemos.map((demo) => demo.id),
]);
const compiledSnippetDemos = runnableSnippetDemos.filter(
  (demo) => nativeDemoIds.has(demo.id) || activeSnippetDemos.some((item) => item.id === demo.id),
);
// Manifest demos include native TEA entries (flagged `native: true`) alongside
// the wasm-compiled demos so server-side consumers (hero browser resolution and
// runnable snippet embeds) keep resolving ids without loading wasm. The wasm
// dispatcher itself (chunks/files) only contains wasm demos.
const manifestDemos = [
  ...allRegistryDemos.map((demo) => ({ ...demo, native: isNativeDemo(demo) })),
  ...compiledSnippetDemos.map((demo) => ({ ...demo, native: nativeDemoIds.has(demo.id) })),
];

const manifest = {
  generatedBy: 'website/scripts/build-live-demos.mjs',
  registry: 'website/scripts/examples.json',
  compiler: 'dart compile wasm --enable-deferred-loading -O4 --no-source-maps',
  base: {
    mjs: `${baseName}.mjs`,
    wasm: `${baseName}.wasm`,
    support: `${baseName}.support.js`,
  },
  demos: manifestDemos.map(
    ({ id, kind, entryMode, entrySource, entrySymbol, modelFactory, frameTick, native }) => ({
      id,
      kind,
      entryMode,
      entrySource,
      entrySymbol,
      ...(modelFactory ? { modelFactory } : {}),
      frameTick,
      native,
    }),
  ),
  native: {
    count: nativeDemoCount,
    registry: nativeTeaRegistryDemos.length,
    widgets: nativeWidgetRegistryDemos.length,
    snippets: nativeSnippetDemos.length,
  },
  snippets: {
    total: classification.total,
    runnable: classification.runnable.length,
    static: classification.static.length,
    compiled: activeSnippetDemos.length + nativeSnippetDemos.length,
    native: nativeSnippetDemos.length,
    wasm: activeSnippetDemos.length,
    staticByReason,
    runnableDemos: classification.runnable.map(
      ({ id, docPath, fenceLine, fenceIndex, className, modelFactory, frameTick }) => ({
        id,
        doc: docPath,
        fenceLine,
        fenceIndex,
        entrySymbol: className,
        ...(modelFactory ? { modelFactory } : {}),
        frameTick,
      }),
    ),
    excluded: excludedSnippets,
  },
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
    const currentIds = new Set(manifestDemos.map((demo) => demo.id));
    const stale = [...previousIds].filter((id) => !currentIds.has(id));
    if (stale.length > 0) {
      console.log(`live-demos: dropping stale published demo(s): ${stale.join(', ')}`);
    }
  } catch {
    // An unreadable previous manifest is replaced by the atomic publish below.
  }
}

publishAtomically(outDir, outputDir);

console.log(
  `live-demos: published ${manifestDemos.length} demo(s) to ${relative(repoRoot, outputDir)} ` +
    `(${wasmDemos.length} wasm, ${nativeDemoCount} native)`,
);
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
