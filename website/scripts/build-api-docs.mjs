// Generates Dart API documentation (dartdoc) into website/static/api/<package>.
//
// This script is NOT wired into prebuild/prestart on purpose: `dart doc` takes
// roughly 25s for ultraviolet (~2MB) and 50s for artisanal (~100MB), which would
// slow down every site build. Run it explicitly when you need the API docs:
//
//   npm run build:api-docs                       # ultraviolet (default proof)
//   npm run build:api-docs -- artisanal         # one package
//   npm run build:api-docs -- ultraviolet artisanal
//   npm run build:api-docs -- --all              # ultraviolet + artisanal
//
// Output is generated static-site content and is gitignored (website/.gitignore
// ignores static/api/). Each package is generated into a temporary sibling
// directory and swapped in only after dart doc succeeds, so a failed run keeps
// the previous output intact. If the Dart SDK is unavailable the script skips
// with a clear message (exit 0) rather than failing the caller; a timed-out
// package is also skipped with a message. Other dart doc failures exit non-zero.
import { spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, renameSync, rmSync } from 'node:fs';
import { dirname, join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';

const scriptDir = dirname(fileURLToPath(import.meta.url));
const websiteDir = join(scriptDir, '..');
const repoRoot = join(websiteDir, '..');
const apiRoot = join(websiteDir, 'static', 'api');
const TIMEOUT_MS = 180_000;

// Insertion order is the default `--all` order: smaller ultraviolet first.
const PACKAGES = {
  ultraviolet: 'pkgs/ultraviolet',
  artisanal: 'pkgs/artisanal',
};

function usage() {
  console.log(`Usage: node website/scripts/build-api-docs.mjs [packages...]
       node website/scripts/build-api-docs.mjs --all

Packages: ${Object.keys(PACKAGES).join(', ')}
Default: ultraviolet. Run from anywhere; output goes to website/static/api/<package>.
`);
}

function runPackage(name) {
  const packageDir = PACKAGES[name];
  const packagePath = join(repoRoot, packageDir);
  if (!existsSync(join(packagePath, 'pubspec.yaml'))) {
    console.error(`[api-docs] skipped ${name}: ${packageDir}/pubspec.yaml not found`);
    return { ok: true, skipped: true };
  }
  mkdirSync(apiRoot, { recursive: true });
  const targetDir = join(apiRoot, name);
  const tempDir = join(apiRoot, `.tmp-${name}`);
  rmSync(tempDir, { recursive: true, force: true });

  const startedAt = Date.now();
  try {
    const result = spawnSync(
      'dart',
      ['doc', '--output', tempDir, packageDir],
      {
        cwd: repoRoot,
        encoding: 'utf8',
        maxBuffer: 64 * 1024 * 1024,
        timeout: TIMEOUT_MS,
      },
    );
    if (result.error?.code === 'ETIMEDOUT' || result.signal === 'SIGTERM') {
      console.log(
        `[api-docs] skipped ${name}: dart doc did not finish within ${TIMEOUT_MS / 1000}s`,
      );
      return { ok: true, skipped: true };
    }
    if (result.error) {
      console.error(`[api-docs] failed ${name}: could not start dart doc: ${result.error.message}`);
      return { ok: false, skipped: false };
    }
    if (result.status !== 0) {
      const output = `${result.stdout ?? ''}\n${result.stderr ?? ''}`.trim();
      if (output) {
        const tail = output.split(/\r?\n/).slice(-15).join('\n');
        console.error(tail);
      }
      console.error(`[api-docs] failed ${name}: dart doc exited with status ${result.status}`);
      return { ok: false, skipped: false };
    }
    if (!existsSync(tempDir)) {
      console.error(`[api-docs] failed ${name}: dart doc produced no output directory`);
      return { ok: false, skipped: false };
    }

    rmSync(targetDir, { recursive: true, force: true });
    renameSync(tempDir, targetDir);

    const output = `${result.stdout ?? ''}\n${result.stderr ?? ''}`;
    const summary = output.match(/Documented .*$/m)?.[0] ?? 'docs generated';
    const warnings = output.match(/Found \d+ warnings?.*$/m)?.[0] ?? 'no warnings reported';
    const seconds = ((Date.now() - startedAt) / 1000).toFixed(1);
    console.log(
      `[api-docs] generated ${name} -> ${relative(repoRoot, targetDir).split('\\').join('/')}/ in ${seconds}s (${summary}; ${warnings})`,
    );
    return { ok: true, skipped: false };
  } finally {
    rmSync(tempDir, { recursive: true, force: true });
  }
}

const args = process.argv.slice(2);
if (args.includes('--help') || args.includes('-h')) {
  usage();
} else {
  let names;
  if (args.includes('--all')) {
    names = Object.keys(PACKAGES);
  } else {
    names = args.filter((arg) => !arg.startsWith('-'));
    if (names.length === 0) names = ['ultraviolet'];
  }
  const unknown = names.filter((name) => !(name in PACKAGES));
  if (unknown.length > 0) {
    console.error(
      `[api-docs] unknown package(s): ${unknown.join(', ')} (known: ${Object.keys(PACKAGES).join(', ')})`,
    );
    process.exitCode = 1;
  } else {
    const dart = spawnSync('dart', ['--version'], { encoding: 'utf8' });
    if (dart.error || dart.status !== 0) {
      console.log(
        '[api-docs] skipped: no working Dart SDK on PATH (run `dart --version` to check)',
      );
    } else {
      let failed = false;
      for (const name of names) {
        const result = runPackage(name);
        if (!result.ok) failed = true;
      }
      if (failed) process.exitCode = 1;
    }
  }
}
