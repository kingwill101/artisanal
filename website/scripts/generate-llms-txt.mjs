// Generates website/static/llms.txt from the published documentation pages
// and the examples registry.
//
// Format (https://llmstxt.org): an H1 title, a blockquote summary, then H2
// sections of markdown links with a title and short description per entry.
//
// Content sources
// ---------------
// - Docs: docs/**/*.md (excluding generated docs/examples/ and files listed in
//   the Docusaurus `exclude` option). Titles/descriptions come from YAML
//   frontmatter when present, otherwise from the first H1 and first paragraph.
// - Ordering: explicit sidebar doc ids are parsed from sidebars.ts in source
//   order; published docs not listed in the sidebar follow alphabetically by
//   doc id. If sidebars.ts cannot be parsed, all docs are alphabetical.
// - Examples: website/scripts/examples.json, grouped by category (categories
//   sorted alphabetically, entries by `order` then `slug`).
// - Absolute URLs: site `url`, `baseUrl`, `title`, `tagline`, docs
//   `routeBasePath` and `exclude` are read from docusaurus.config.ts with
//   regexes. The config is TypeScript and cannot be imported from plain Node,
//   so this extraction is intentionally small and fragile to config syntax
//   changes -- keep those values as simple string literals in the config.
//
// Output is deterministic: sorted inputs, no timestamps, stable line endings.
import {
  existsSync,
  mkdirSync,
  readdirSync,
  readFileSync,
  writeFileSync,
} from 'node:fs';
import { dirname, join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';

const scriptDir = dirname(fileURLToPath(import.meta.url));
const websiteDir = join(scriptDir, '..');
const repoRoot = join(websiteDir, '..');
const docsDir = join(repoRoot, 'docs');
const configPath = join(websiteDir, 'docusaurus.config.ts');
const sidebarsPath = join(websiteDir, 'sidebars.ts');
const registryPath = join(scriptDir, 'examples.json');
const outputPath = join(websiteDir, 'static', 'llms.txt');

function configString(config, key, fallback = null) {
  const match = config.match(
    new RegExp(`^\\s*${key}:\\s*['"]([^'"]+)['"]`, 'm'),
  );
  if (match) return match[1];
  if (fallback !== null) return fallback;
  throw new Error(
    `Could not read \`${key}\` from docusaurus.config.ts (expected a plain string literal)`,
  );
}

function configExcludeList(config) {
  const match = config.match(/exclude:\s*\[([^\]]*)\]/);
  if (!match) return [];
  return [...match[1].matchAll(/['"]([^'"]+)['"]/g)].map((m) => m[1]);
}

function parseConfig() {
  const config = readFileSync(configPath, 'utf8');
  return {
    title: configString(config, 'title', 'Artisanal'),
    tagline: configString(config, 'tagline', ''),
    url: configString(config, 'url'),
    baseUrl: configString(config, 'baseUrl'),
    routeBasePath: configString(config, 'routeBasePath', 'docs'),
    exclude: configExcludeList(config),
  };
}

function normalizePath(value) {
  return value.replace(/^\/+|\/+$/g, '');
}

function makeAbsoluteUrl(config, route) {
  const origin = config.url.replace(/\/+$/, '');
  const baseUrl = config.baseUrl.startsWith('/')
    ? config.baseUrl
    : `/${config.baseUrl}`;
  const prefix = `${origin}${baseUrl.replace(/\/+$/, '')}`;
  return `${prefix}/${normalizePath(route)}`;
}

function walkMarkdown(dir) {
  const entries = readdirSync(dir, { withFileTypes: true });
  const files = [];
  for (const entry of entries) {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) {
      if (dir === docsDir && entry.name === 'examples') continue;
      files.push(...walkMarkdown(path));
    } else if (entry.name.endsWith('.md')) {
      files.push(path);
    }
  }
  return files.sort();
}

function isExcluded(relPath, id, excluded) {
  return excluded.some((pattern) => {
    const normalized = pattern.replace(/^\.\//, '').replace(/\/$/, '');
    if (normalized.endsWith('.md')) {
      return relPath === normalized || id === normalized.slice(0, -3);
    }
    return relPath === normalized || relPath.startsWith(`${normalized}/`);
  });
}

function parseFrontmatter(text) {
  const lines = text.split(/\r?\n/);
  if (lines[0] !== '---') return { frontmatter: {}, body: lines };
  const end = lines.indexOf('---', 1);
  if (end === -1) return { frontmatter: {}, body: lines };
  const frontmatter = {};
  for (let i = 1; i < end; i += 1) {
    const match = lines[i].match(/^([A-Za-z0-9_-]+):\s*(.*)$/);
    if (!match) continue;
    let value = match[2].trim();
    if (
      (value.startsWith('"') && value.endsWith('"')) ||
      (value.startsWith("'") && value.endsWith("'"))
    ) {
      if (value.startsWith('"')) {
        try {
          value = JSON.parse(value);
        } catch {
          value = value.slice(1, -1);
        }
      } else {
        value = value.slice(1, -1);
      }
    }
    frontmatter[match[1]] = value;
  }
  return { frontmatter, body: lines.slice(end + 1) };
}

function findHeading(body) {
  for (let i = 0; i < body.length; i += 1) {
    const match = body[i].match(/^#\s+(.+?)\s*#*\s*$/);
    if (match) return { title: match[1], index: i };
  }
  return { title: null, index: -1 };
}

function cleanInline(text) {
  return text
    .replace(/!\[([^\]]*)\]\([^)]*\)/g, '$1')
    .replace(/\[([^\]]+)\]\([^)]*\)/g, '$1')
    .replace(/`([^`]+)`/g, '$1')
    .replace(/\s+/g, ' ')
    .trim();
}

function firstParagraph(body, startIndex) {
  const paragraph = [];
  let fence = null;
  for (let i = startIndex; i < body.length; i += 1) {
    const line = body[i];
    const trimmed = line.trim();
    if (fence !== null) {
      if (new RegExp(`^ {0,3}${fence}{3,}\\s*$`).test(line)) fence = null;
      continue;
    }
    const fenceMatch = line.match(/^ {0,3}(`{3,}|~{3,})/);
    if (fenceMatch) {
      if (paragraph.length > 0) break;
      fence = fenceMatch[1][0];
      continue;
    }
    if (trimmed === '') {
      if (paragraph.length > 0) break;
      continue;
    }
    if (/^#{1,6}\s/.test(trimmed)) {
      if (paragraph.length > 0) break;
      continue;
    }
    if (/^<!--/.test(trimmed)) continue;
    if (/^---+$/.test(trimmed)) {
      if (paragraph.length > 0) break;
      continue;
    }
    if (paragraph.length === 0 && /^([-*+]\s|>|\|)/.test(trimmed)) continue;
    paragraph.push(trimmed);
  }
  return cleanInline(paragraph.join(' '));
}

function normalizeDocSlug(id) {
  const parts = id.split('/');
  if (parts.length > 0) {
    const last = parts[parts.length - 1].toLowerCase();
    const parent = parts.length > 1 ? parts[parts.length - 2].toLowerCase() : '';
    if (last === 'index' || last === 'readme' || (parent && last === parent)) {
      parts.pop();
    }
  }
  return parts.join('/');
}

function readSidebarOrder() {
  if (!existsSync(sidebarsPath)) return null;
  const text = readFileSync(sidebarsPath, 'utf8');
  const ids = [];
  const pattern =
    /\{\s*type:\s*['"]doc['"]\s*,\s*id:\s*['"]([^'"]+)['"]/g;
  for (const match of text.matchAll(pattern)) {
    if (!ids.includes(match[1])) ids.push(match[1]);
  }
  return ids.length > 0 ? ids : null;
}

function buildDocs(config) {
  const excluded = config.exclude;
  const docsById = new Map();
  for (const file of walkMarkdown(docsDir)) {
    const relPath = relative(docsDir, file).split('\\').join('/');
    const id = relPath.replace(/\.md$/, '');
    if (isExcluded(relPath, id, excluded)) continue;
    const text = readFileSync(file, 'utf8');
    const { frontmatter, body } = parseFrontmatter(text);
    const heading = findHeading(body);
    const title =
      frontmatter.title ??
      heading.title ??
      id.split('/').pop() ??
      '(untitled)';
    const description =
      frontmatter.description ??
      (firstParagraph(body, heading.index >= 0 ? heading.index + 1 : 0) ||
        '');
    const slug = frontmatter.slug
      ? normalizePath(frontmatter.slug)
      : normalizeDocSlug(id);
    const route = slug
      ? `${normalizePath(config.routeBasePath)}/${slug}`
      : normalizePath(config.routeBasePath);
    docsById.set(id, {
      id,
      title: String(title),
      description: String(description),
      url: makeAbsoluteUrl(config, route),
    });
  }
  return docsById;
}

function orderDocs(docsById) {
  const alphabetical = [...docsById.values()].sort((a, b) =>
    a.id.localeCompare(b.id),
  );
  const sidebarOrder = readSidebarOrder();
  if (!sidebarOrder) return alphabetical;
  const listed = [];
  const seen = new Set();
  for (const id of sidebarOrder) {
    const doc = docsById.get(id);
    if (!doc || seen.has(id)) continue;
    listed.push(doc);
    seen.add(id);
  }
  return [...listed, ...alphabetical.filter((doc) => !seen.has(doc.id))];
}

function buildExamples(config) {
  const registry = JSON.parse(readFileSync(registryPath, 'utf8'));
  const grouped = new Map();
  for (const entry of registry.entries) {
    if (!grouped.has(entry.category)) grouped.set(entry.category, []);
    grouped.get(entry.category).push(entry);
  }
  return [...grouped.keys()].sort().map((category) => {
    const entries = [...grouped.get(category)].sort((a, b) => {
      const orderA = a.order ?? Number.MAX_SAFE_INTEGER;
      const orderB = b.order ?? Number.MAX_SAFE_INTEGER;
      return orderA - orderB || a.slug.localeCompare(b.slug);
    });
    return {
      label: registry.categories?.[category]?.label ?? category,
      entries: entries.map((entry) => ({
        title: String(entry.title),
        description: String(entry.tagline ?? ''),
        url: makeAbsoluteUrl(config, `${config.routeBasePath}/examples/${category}/${entry.slug}`),
      })),
    };
  });
}

function escapeLinkText(text) {
  return text.replace(/\s+/g, ' ').trim().replace(/\[/g, '\\[').replace(/\]/g, '\\]');
}

function describeLine(title, url, description) {
  const cleanDescription = cleanInline(description ?? '');
  return cleanDescription
    ? `- [${escapeLinkText(title)}](${url}): ${cleanDescription}`
    : `- [${escapeLinkText(title)}](${url})`;
}

function buildOutput(config) {
  const lines = [`# ${config.title}`, ''];
  if (config.tagline) lines.push(`> ${config.tagline}`, '');

  const docs = orderDocs(buildDocs(config));
  lines.push('## Docs', '');
  for (const doc of docs) {
    lines.push(describeLine(doc.title, doc.url, doc.description));
  }
  lines.push('');

  lines.push('## Examples', '');
  for (const category of buildExamples(config)) {
    lines.push(`### ${category.label}`, '');
    for (const entry of category.entries) {
      lines.push(describeLine(entry.title, entry.url, entry.description));
    }
    lines.push('');
  }

  while (lines.length > 0 && lines[lines.length - 1] === '') lines.pop();
  return { text: `${lines.join('\n')}\n`, docs };
}

const config = parseConfig();
const { text, docs } = buildOutput(config);
const registry = JSON.parse(readFileSync(registryPath, 'utf8'));
mkdirSync(dirname(outputPath), { recursive: true });
writeFileSync(outputPath, text);
console.log(
  `[llms] wrote ${relative(repoRoot, outputPath).split('\\').join('/')} (${docs.length} docs, ${registry.entries.length} examples)`,
);
