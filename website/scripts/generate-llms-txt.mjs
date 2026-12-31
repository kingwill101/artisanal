// Generates website/static/llms.txt from the shared documentation catalog in
// scripts/docs-index.mjs.
//
// Format (https://llmstxt.org): an H1 title, a blockquote summary, then H2
// sections of markdown links with a title and short description per entry.
//
// The catalog (docs, examples registry, ordering, URLs) lives in
// scripts/docs-index.mjs so that docs-mcp-server.mjs exposes exactly the same
// metadata. This script only formats that catalog as llms.txt.
//
// Output is deterministic: sorted inputs, no timestamps, stable line endings.
import { mkdirSync, writeFileSync } from 'node:fs';
import { dirname, join, relative } from 'node:path';
import { buildDocsIndex, cleanInline, repoRoot, websiteDir } from './docs-index.mjs';

const outputPath = join(websiteDir, 'static', 'llms.txt');

function escapeLinkText(text) {
  return text.replace(/\s+/g, ' ').trim().replace(/\[/g, '\\[').replace(/\]/g, '\\]');
}

function describeLine(title, url, description) {
  const cleanDescription = cleanInline(description ?? '');
  return cleanDescription
    ? `- [${escapeLinkText(title)}](${url}): ${cleanDescription}`
    : `- [${escapeLinkText(title)}](${url})`;
}

function buildOutput(config, docs, examples) {
  const lines = [`# ${config.title}`, ''];
  if (config.tagline) lines.push(`> ${config.tagline}`, '');

  lines.push('## Docs', '');
  for (const doc of docs) {
    lines.push(describeLine(doc.title, doc.url, doc.description));
  }
  lines.push('');

  lines.push('## Examples', '');
  for (const category of examples) {
    lines.push(`### ${category.label}`, '');
    for (const entry of category.entries) {
      lines.push(describeLine(entry.title, entry.url, entry.description));
    }
    lines.push('');
  }

  while (lines.length > 0 && lines[lines.length - 1] === '') lines.pop();
  return { text: `${lines.join('\n')}\n`, docs };
}

const catalog = buildDocsIndex();
const { text, docs } = buildOutput(catalog.config, catalog.docs, catalog.examples);
const exampleCount = catalog.examples.reduce(
  (count, category) => count + category.entries.length,
  0,
);
mkdirSync(dirname(outputPath), { recursive: true });
writeFileSync(outputPath, text);
console.log(
  `[llms] wrote ${relative(repoRoot, outputPath).split('\\').join('/')} (${docs.length} docs, ${exampleCount} examples)`,
);
