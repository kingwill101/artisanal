// Shared documentation metadata for the website build scripts.
//
// Used by:
// - generate-llms-txt.mjs, which formats this metadata into static/llms.txt
// - docs-mcp-server.mjs, which exposes search/read/list tools over the docs
//
// Keeping extraction, ordering, and URL logic here guarantees that llms.txt and
// the MCP docs server describe the same pages with the same titles,
// descriptions, ids, URLs, and ordering.
//
// Content sources
// ---------------
// - Docs: docs/**/*.md (excluding generated docs/examples/ and files listed in
//   the frozen exclude list below). Titles/descriptions come from YAML
//   frontmatter when present, otherwise from the first H1 and first paragraph.
// - Ordering: sidebar doc ids are read from the committed
//   scripts/sidebars-data.json snapshot (frozen from the old Docusaurus
//   sidebars.ts when the Jaspr site replaced it); published docs not listed in
//   the snapshot follow alphabetically by doc id. If the snapshot cannot be
//   read, all docs are alphabetical.
// - Examples: website/scripts/examples.json, grouped by category (categories
//   sorted alphabetically, entries by `order` then `slug`).
// - Absolute URLs: site URL/title/tagline and docs route base/exclude are the
//   frozen site config below (previously read from docusaurus.config.ts, which
//   the Jaspr migration removed).
import { existsSync, readdirSync, readFileSync } from 'node:fs';
import { dirname, join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';

const scriptDir = dirname(fileURLToPath(import.meta.url));
export const websiteDir = join(scriptDir, '..');
export const repoRoot = join(websiteDir, '..');
export const docsDir = join(repoRoot, 'docs');
const sidebarsPath = join(scriptDir, 'sidebars-data.json');
const registryPath = join(scriptDir, 'examples.json');

// Frozen copy of the values docs-index.mjs used to extract from
// docusaurus.config.ts. The Jaspr site reads the equivalent values from its
// own Dart loaders; keep these in sync if the published catalog metadata
// changes.
const SITE_CONFIG = Object.freeze({
  title: 'Artisanal',
  tagline: 'Build polished command-line tools and terminal apps in Dart',
  url: 'https://artisanal.dev',
  baseUrl: '/',
  routeBasePath: 'docs',
  exclude: ['workspace_architecture.md'],
});

function parseConfig() {
  return { ...SITE_CONFIG, exclude: [...SITE_CONFIG.exclude] };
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

export function cleanInline(text) {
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
  try {
    const snapshot = JSON.parse(readFileSync(sidebarsPath, 'utf8'));
    const ids = Array.isArray(snapshot.docIds)
      ? snapshot.docIds.filter((id) => typeof id === 'string')
      : [];
    const unique = [...new Set(ids)];
    return unique.length > 0 ? unique : null;
  } catch {
    return null;
  }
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
      route,
      file: relative(repoRoot, file).split('\\').join('/'),
      content: text,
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
      category,
      label: registry.categories?.[category]?.label ?? category,
      entries: entries.map((entry) => ({
        id: `examples/${category}/${entry.slug}`,
        slug: String(entry.slug),
        title: String(entry.title),
        description: String(entry.tagline ?? ''),
        url: makeAbsoluteUrl(
          config,
          `${config.routeBasePath}/examples/${category}/${entry.slug}`,
        ),
        source: typeof entry.source === 'string' ? entry.source : null,
        run: typeof entry.run === 'string' ? entry.run : null,
      })),
    };
  });
}

// Returns the shared catalog used by llms.txt and the docs MCP server:
// { config, docs: ordered doc metadata with raw markdown, examples: grouped metadata }.
export function buildDocsIndex() {
  const config = parseConfig();
  return {
    config,
    docs: orderDocs(buildDocs(config)),
    examples: buildExamples(config),
  };
}
