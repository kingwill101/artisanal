// Checks that documentation snippets marked as complete programs still compile.
//
// Marker convention
// -----------------
// Append the whitespace-separated token `full` to the info string of a fenced
// ```dart block that is a complete, standalone program:
//
//     ```dart full
//     import 'package:artisanal/artisanal.dart';
//
//     void main() { ... }
//     ```
//
// Only dart fences whose info string contains the exact `full` token are
// checked; illustrative fragments stay as plain ```dart. Additional info tokens
// may follow `dart full` (for example a title). We use fence metadata instead
// of an HTML comment because Docusaurus compiles .md files as MDX by default,
// where `<!-- ... -->` comments are syntax errors; Docusaurus ignores the extra
// code-block meta, so the marker is invisible in rendered docs.
//
// Mechanics
// ---------
// 1. Walk docs/**/*.md, excluding the generated docs/examples/ tree.
// 2. Extract every marked ```dart block and remember its source line.
// 3. Write the blocks to pkgs/artisanal/example/_snippet_check/ as temporary
//    Dart files so the workspace package resolution applies (artisanal,
//    ultraviolet and artisanal_widgets imports all resolve).
// 4. Run one `dart analyze --format=machine` over that temporary directory.
// 5. Map error diagnostics back to the docs file and line, then delete the
//    temporary directory (also when analysis fails).
//
// Only analyzer errors fail the check; lint warnings/infos are reported as a
// count because snippets are extracted outside their normal package context.
import { spawnSync } from 'node:child_process';
import {
  existsSync,
  mkdirSync,
  readdirSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from 'node:fs';
import { dirname, join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';

const scriptDir = dirname(fileURLToPath(import.meta.url));
const websiteDir = join(scriptDir, '..');
const repoRoot = join(websiteDir, '..');
const docsDir = join(repoRoot, 'docs');
const tempDir = join(repoRoot, 'pkgs', 'artisanal', 'example', '_snippet_check');

function walkMarkdown(dir) {
  const entries = readdirSync(dir, { withFileTypes: true });
  const files = [];
  for (const entry of entries) {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) {
      // docs/examples/ is generated from examples.json by sync-examples.mjs and
      // mirrors real example sources; it is not hand-written user docs.
      if (dir === docsDir && entry.name === 'examples') continue;
      files.push(...walkMarkdown(path));
    } else if (entry.name.endsWith('.md')) {
      files.push(path);
    }
  }
  return files.sort();
}

function openingFence(line) {
  const match = line.match(/^ {0,3}(`{3,})(.*)$/);
  if (!match) return null;
  return { fence: match[1], info: match[2].trim() };
}

function fenceInfoTokens(line) {
  const fence = openingFence(line);
  if (!fence) return null;
  return fence.info.split(/\s+/).filter(Boolean);
}

function isClosingFence(line, fence) {
  const match = line.match(/^ {0,3}(`{3,})\s*$/);
  return match !== null && match[1].length >= fence.length;
}

function extractSnippets(file, relPath) {
  const lines = readFileSync(file, 'utf8').split(/\r?\n/);
  const snippets = [];
  const fenceErrors = [];

  let i = 0;
  while (i < lines.length) {
    const fence = openingFence(lines[i]);
    if (!fence) {
      i += 1;
      continue;
    }

    let close = i + 1;
    while (close < lines.length && !isClosingFence(lines[close], fence.fence)) {
      close += 1;
    }
    if (close >= lines.length) {
      fenceErrors.push(`${relPath}:${i + 1}: unterminated code fence`);
      break;
    }

    const tokens = fenceInfoTokens(lines[i]);
    const isDart = tokens?.[0] === 'dart';
    const marked = isDart && tokens.slice(1).includes('full');
    if (marked) {
      snippets.push({
        relPath,
        fenceLine: i + 1,
        contentStartLine: i + 2,
        source: lines.slice(i + 1, close).join('\n'),
      });
    }
    i = close + 1;
  }

  return { snippets, fenceErrors };
}

function parseAnalyzerOutput(output, snippetByFile) {
  const errors = [];
  const notes = { WARNING: 0, INFO: 0 };
  for (const rawLine of output.split(/\r?\n/)) {
    const parts = rawLine.split('|');
    if (parts.length < 8) continue;
    const severity = parts[0];
    const [type, code, file] = [parts[1], parts[2], parts[3]];
    const lineNumber = Number(parts[4]);
    const column = Number(parts[5]);
    const message = parts.slice(7).join('|');
    if (severity === 'WARNING' || severity === 'INFO') {
      notes[severity] += 1;
      continue;
    }
    if (severity !== 'ERROR') continue;
    const base = file.split(/[\\/]/).pop();
    const snippet = snippetByFile.get(base);
    if (!snippet) continue;
    const docLine = snippet.contentStartLine + lineNumber - 1;
    errors.push({
      relPath: snippet.relPath,
      line: docLine,
      column,
      code,
      type,
      message,
    });
  }
  return { errors, notes };
}

function main() {
  const allSnippets = [];
  const allFenceErrors = [];
  const docFiles = walkMarkdown(docsDir);
  for (const file of docFiles) {
    const relPath = relative(repoRoot, file).split('\\').join('/');
    const result = extractSnippets(file, relPath);
    allSnippets.push(...result.snippets);
    allFenceErrors.push(...result.fenceErrors);
  }

  rmSync(tempDir, { recursive: true, force: true });
  mkdirSync(tempDir, { recursive: true });

  const snippetByFile = new Map();
  try {
    for (const [index, snippet] of allSnippets.entries()) {
      const safeName = snippet.relPath.replace(/[^a-zA-Z0-9]+/g, '_');
      const fileName = `s${String(index + 1).padStart(3, '0')}_${safeName}_${snippet.fenceLine}.dart`;
      writeFileSync(join(tempDir, fileName), `${snippet.source}\n`);
      snippetByFile.set(fileName, { ...snippet, fileName });
    }

    if (allFenceErrors.length > 0) {
      for (const error of allFenceErrors) console.error(`[check-snippets] ${error}`);
    }

    if (allSnippets.length === 0) {
      console.log('[check-snippets] no marked snippets found');
      process.exitCode = allFenceErrors.length > 0 ? 1 : 0;
      return;
    }

    const analyzeTarget = relative(repoRoot, tempDir).split('\\').join('/');
    const result = spawnSync(
      'dart',
      ['analyze', '--format=machine', analyzeTarget],
      { cwd: repoRoot, encoding: 'utf8', maxBuffer: 16 * 1024 * 1024 },
    );
    if (result.error) {
      console.error(
        `[check-snippets] failed to run \`dart analyze\`: ${result.error.message}`,
      );
      process.exitCode = 1;
      return;
    }

    const output = `${result.stdout ?? ''}\n${result.stderr ?? ''}`;
    const { errors, notes } = parseAnalyzerOutput(output, snippetByFile);
    errors.sort((a, b) =>
      a.relPath === b.relPath
        ? a.line - b.line || a.column - b.column
        : a.relPath.localeCompare(b.relPath),
    );

    if (errors.length > 0) {
      for (const error of errors) {
        console.error(
          `${error.relPath}:${error.line}:${error.column} [${error.code}] ${error.message}`,
        );
      }
      console.error(
        `[check-snippets] ${errors.length} error(s) in marked snippets`,
      );
      process.exitCode = 1;
    } else {
      console.log(
        `[check-snippets] ${allSnippets.length} marked snippet(s) compiled`,
      );
      process.exitCode = allFenceErrors.length > 0 ? 1 : 0;
    }

    const totalNotes = notes.WARNING + notes.INFO;
    if (totalNotes > 0) {
      console.log(
        `[check-snippets] ignored ${notes.WARNING} warning(s) and ${notes.INFO} info diagnostic(s)`,
      );
    }
  } finally {
    rmSync(tempDir, { recursive: true, force: true });
  }
}

if (!existsSync(docsDir)) {
  console.error(`[check-snippets] docs directory not found: ${docsDir}`);
  process.exit(1);
}

main();
