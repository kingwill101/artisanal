// Syncs the Examples docs section from the registry in examples.json.
//
// For each registry entry this script:
//   1. reads the real example source (like dart_tui's readExampleSource),
//      so published code samples never drift from code that runs;
//   2. copies the VHS-recorded GIF into website/static/gifs/;
//   3. writes docs/examples/<category>/<slug>.md with Preview/Code tabs
//      (Docusaurus <Tabs>) plus a "Run it" block. Entries with
//      `browser.supported: true` render the live <LiveExample> component above
//      the tabs so it is visible without selecting a tab; the Preview tab is
//      kept only when a GIF exists (entries with neither a GIF nor a browser
//      demo, like live entries without a GIF, render Code-only tabs).
//   4. writes docs/examples/index.md, the gallery landing page that groups
//      every registry entry by category (alphabetical, matching llms.txt),
//      with a runtime badge and a source reference per entry.
//
// Generated output (docs/examples/, website/static/gifs/) is gitignored and
// rebuilt by `npm run sync:examples`, which also runs automatically via the
// `npm run build` and `prestart` chains. `npm run build:live-demos` compiles
// the browser demos from the same registry.
// To add an example: record its GIF (see pkgs/*/example/.vhs/README.md),
// then append one entry to examples.json (add `browser` for a live demo).
import {
  copyFileSync,
  existsSync,
  mkdirSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';

const websiteDir = join(fileURLToPath(import.meta.url), '..', '..');
const repoRoot = join(websiteDir, '..');
const docsExamplesDir = join(repoRoot, 'docs', 'examples');
const gifsDir = join(websiteDir, 'static', 'gifs');

const registry = JSON.parse(
  readFileSync(join(websiteDir, 'scripts', 'examples.json'), 'utf8'),
);

// Fence the injected source with one more backtick than its longest run,
// so Dart doc comments containing ```dart blocks can't break the page.
function fenceFor(source) {
  const runs = source.match(/`+/g) ?? [];
  const longest = runs.reduce((max, run) => Math.max(max, run.length), 0);
  return '`'.repeat(Math.max(3, longest + 1));
}

function frontmatterValue(text) {
  return JSON.stringify(text);
}

// Read GitHub repository coordinates from docusaurus.config.ts when the site
// declares them explicitly (editUrl, or a repo URL with a branch). The current
// config has neither, so gallery source references stay repo-relative text --
// never a fabricated GitHub URL.
function githubBlobBase() {
  const configPath = join(websiteDir, 'docusaurus.config.ts');
  if (!existsSync(configPath)) return null;
  const config = readFileSync(configPath, 'utf8');
  const urls = [
    ...config.matchAll(/^\s*(?:editUrl|repo):\s*['"]([^'"]+)['"]/gm),
  ].map((match) => match[1]);
  for (const url of urls) {
    const match = url.match(
      /^https:\/\/github\.com\/([^/]+)\/([^/]+)\/(?:edit|blob)\/([^/]+)\/?$/,
    );
    if (match) {
      const [, owner, repo, branch] = match;
      return `https://github.com/${owner}/${repo}/blob/${branch}/`;
    }
  }
  return null;
}

function sourceReference(source, blobBase) {
  if (blobBase) {
    const encoded = source
      .split('/')
      .map((segment) => encodeURIComponent(segment))
      .join('/');
    return `[\`${source}\`](${blobBase}${encoded})`;
  }
  return `\`${source}\``;
}

function sourceCell(entry, blobBase) {
  const parts = [];
  if (entry.source) parts.push(sourceReference(entry.source, blobBase));
  const entrySource = entry.browser?.entrySource;
  if (entrySource && entrySource !== entry.source) {
    parts.push(`browser entry: ${sourceReference(entrySource, blobBase)}`);
  }
  return parts.length > 0 ? parts.join(' · ') : '—';
}

function runtimeBadge(entry) {
  if (entry.browser?.supported === true) return 'browser-live';
  return entry.category === 'widgets' ? 'widgets' : 'TEA';
}

function runtimeBadgeMarkup(entry) {
  const badge = runtimeBadge(entry);
  const modifier = badge.toLowerCase();
  return `<span className="runtime-badge runtime-badge--${modifier}">${badge}</span>`;
}

function escapeTableCell(text) {
  return String(text)
    .replace(/\r?\n/g, ' ')
    .replace(/\|/g, '\\|')
    .trim();
}

function escapeLinkText(text) {
  return escapeTableCell(text).replace(/\[/g, '\\[').replace(/\]/g, '\\]');
}

function compareEntries(a, b) {
  const orderA = a.order ?? Number.MAX_SAFE_INTEGER;
  const orderB = b.order ?? Number.MAX_SAFE_INTEGER;
  return orderA - orderB || a.slug.localeCompare(b.slug);
}

function galleryPage(registry, blobBase) {
  const grouped = new Map();
  for (const entry of registry.entries) {
    if (!grouped.has(entry.category)) grouped.set(entry.category, []);
    grouped.get(entry.category).push(entry);
  }
  const lines = [
    '---',
    'title: "Example gallery"',
    'description: "Browse every Artisanal example by category, with runtime badges, descriptions, and source references."',
    'sidebar_position: 0',
    '---',
    '',
    'Every example registered for the Artisanal docs, grouped by category. Each example page embeds its preview and the exact Dart source it runs. Examples marked `browser-live` also run in the browser on their own page.',
    '',
  ];
  for (const categorySlug of [...grouped.keys()].sort()) {
    const category = registry.categories?.[categorySlug];
    const entries = [...grouped.get(categorySlug)].sort(compareEntries);
    lines.push(`## ${category?.label ?? categorySlug}`, '');
    if (category?.description) lines.push(category.description, '');
    lines.push('| Example | Runtime | Description | Source |');
    lines.push('| --- | --- | --- | --- |');
    for (const entry of entries) {
      const title = escapeLinkText(entry.title);
      const tagline = escapeTableCell(entry.tagline ?? '');
      lines.push(
        `| [${title}](./${categorySlug}/${entry.slug}.md) | ${runtimeBadgeMarkup(entry)} | ${tagline} | ${sourceCell(entry, blobBase)} |`,
      );
    }
    lines.push('');
  }
  return `${lines.join('\n').trimEnd()}\n`;
}

function pageFor(entry, gifFile, fence, source) {
  const live = entry.browser?.supported === true;
  const liveImport = live
    ? `import LiveExample from '@site/src/components/LiveExample';\n`
    : '';
  let body;
  if (live) {
    // The live demo sits above the tabs so it is always visible regardless of
    // which tab Docusaurus remembers from a previous visit. It mounts once.
    const liveBlock = `<LiveExample demoId={${JSON.stringify(entry.browser.entryId)}} title={${JSON.stringify(entry.title)}} />`;
    const previewTab = gifFile
      ? `<TabItem value="preview" label="Preview" default>

![${entry.title} demo](/gifs/${gifFile})

</TabItem>
`
      : '';
    const codeDefault = gifFile ? '' : ' default';
    body = `${liveBlock}

<Tabs>
${previewTab}<TabItem value="code" label="Code"${codeDefault}>

${fence}dart title="${entry.source}"
${source}
${fence}

</TabItem>
</Tabs>`;
  } else if (gifFile) {
    body = `<Tabs>
<TabItem value="preview" label="Preview" default>

![${entry.title} demo](/gifs/${gifFile})

</TabItem>
<TabItem value="code" label="Code">

${fence}dart title="${entry.source}"
${source}
${fence}

</TabItem>
</Tabs>`;
  } else {
    body = `<Tabs>
<TabItem value="code" label="Code" default>

${fence}dart title="${entry.source}"
${source}
${fence}

</TabItem>
</Tabs>`;
  }
  return `---
title: ${frontmatterValue(entry.title)}
description: ${frontmatterValue(entry.tagline)}
sidebar_position: ${entry.order ?? 999}
---
${liveImport}import Tabs from '@theme/Tabs';
import TabItem from '@theme/TabItem';

${entry.tagline}

${body}

## Run it

${fence}bash
${entry.run}
${fence}
`;
}

rmSync(docsExamplesDir, { recursive: true, force: true });
mkdirSync(docsExamplesDir, { recursive: true });
mkdirSync(gifsDir, { recursive: true });

// Category landing pages (generated so sidebar order matches the registry).
const categorySlugs = Object.keys(registry.categories);
for (const [index, slug] of categorySlugs.entries()) {
  const category = registry.categories[slug];
  const dir = join(docsExamplesDir, slug);
  mkdirSync(dir, { recursive: true });
  writeFileSync(
    join(dir, '_category_.json'),
    JSON.stringify(
      { label: category.label, position: index + 1, description: category.description },
      null,
      2,
    ) + '\n',
  );
}

let failures = 0;
for (const entry of registry.entries) {
  const sourcePath = join(repoRoot, entry.source);
  if (!existsSync(sourcePath)) {
    console.error(`missing source for ${entry.slug}: ${entry.source}`);
    failures += 1;
    continue;
  }
  const live = entry.browser?.supported === true;
  let gifFile = null;
  if (entry.gif) {
    const gifPath = join(repoRoot, entry.gif);
    if (!existsSync(gifPath)) {
      console.error(`missing GIF for ${entry.slug}: ${entry.gif}`);
      failures += 1;
      continue;
    }
    gifFile = `${entry.category}_${entry.slug}.gif`;
    copyFileSync(gifPath, join(gifsDir, gifFile));
  }
  if (live) {
    const entryId = entry.browser.entryId;
    if (typeof entryId !== 'string' || !/^[a-z][a-z0-9_]*$/.test(entryId)) {
      console.error(`invalid browser.entryId for ${entry.slug}: ${JSON.stringify(entryId)}`);
      failures += 1;
      continue;
    }
  }
  const source = readFileSync(sourcePath, 'utf8').trimEnd();
  const fence = fenceFor(source);
  writeFileSync(
    join(docsExamplesDir, entry.category, `${entry.slug}.md`),
    pageFor(entry, gifFile, fence, source),
  );
  console.log(`synced examples/${entry.category}/${entry.slug}.md`);
}

if (failures > 0) {
  console.error(`${failures} example(s) missing source or GIF`);
  process.exit(1);
}

const galleryPath = join(docsExamplesDir, 'index.md');
writeFileSync(galleryPath, galleryPage(registry, githubBlobBase()));
console.log('synced examples/index.md');
