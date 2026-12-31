#!/usr/bin/env node
// Local documentation MCP server (stdio) for the Artisanal docs.
//
// Scope: local development tool. It reads the repository's docs/**/*.md files and
// the shared metadata catalog from scripts/docs-index.mjs (the same metadata
// that feeds static/llms.txt). The hosted HTTP endpoint on Cloudflare is
// deferred; this prototype is intentionally stdio-only and dependency-free.
//
// Transport: MCP stdio framing is newline-delimited JSON-RPC 2.0 -- one JSON
// object per line on stdin, one response per request line on stdout. Any
// diagnostics must go to stderr, never stdout.
//
// Methods: initialize, ping, tools/list, tools/call, resources/list,
// resources/read.
// Tools:
//   search_docs(query, limit?) - rank docs and example metadata from the shared
//     catalog; searches raw markdown content plus llms.txt metadata.
//   read_doc(id) - return a doc's markdown (or an example page when generated,
//     falling back to a metadata summary).
//   list_docs() - list indexed doc pages and example entries.
// Resources:
//   artisanal-docs://docs/<id> - raw markdown for each published doc page.
//
// Usage: node website/scripts/docs-mcp-server.mjs
// Smoke test: npm run check:mcp
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { createInterface } from 'node:readline';
import {
  buildDocsIndex,
  docsDir as repoDocsDir,
} from './docs-index.mjs';

const SERVER_NAME = 'artisanal-docs-mcp';
const SERVER_VERSION = '0.1.0';
const SUPPORTED_PROTOCOL_VERSIONS = [
  '2025-11-25',
  '2025-06-18',
  '2025-03-26',
  '2024-11-05',
];
const DEFAULT_PROTOCOL_VERSION = '2025-06-18';
const RESOURCE_PREFIX = 'artisanal-docs://docs/';

function stripFrontmatter(markdown) {
  return markdown.replace(
    /^\uFEFF?---\r?\n[\s\S]*?\r?\n---(?:\r?\n|$)/,
    '',
  );
}

function toPlainText(markdown) {
  return stripFrontmatter(markdown)
    .replace(/^ {0,3}(```+|~~~+)[^\n]*$/gm, ' ')
    .replace(/!\[([^\]]*)\]\([^)]*\)/g, '$1')
    .replace(/\[([^\]]+)\]\([^)]*\)/g, '$1')
    .replace(/`([^`]+)`/g, '$1')
    .replace(/^ {0,3}#{1,6}\s+/gm, '')
    .replace(/^ {0,3}>\s?/gm, '')
    .replace(/\s+/g, ' ')
    .trim();
}

function lower(value) {
  return (value ?? '').toLowerCase();
}

// Build the searchable corpus once from the shared catalog. Docs keep their
// raw markdown for read_doc/resources; examples contribute metadata only
// (their generated pages are gitignored build output).
function buildServerIndex() {
  const catalog = buildDocsIndex();
  const docEntries = catalog.docs.map((doc) => {
    const plain = toPlainText(doc.content);
    return {
      kind: 'doc',
      id: doc.id,
      title: doc.title,
      description: doc.description,
      url: doc.url,
      source: doc.file,
      content: doc.content,
      plain,
      lowerTitle: lower(doc.title),
      lowerDescription: lower(doc.description),
      lowerPlain: lower(plain),
    };
  });

  const exampleEntries = [];
  for (const group of catalog.examples) {
    for (const entry of group.entries) {
      const summaryParts = [entry.description];
      if (entry.source) summaryParts.push(`Source: ${entry.source}`);
      if (entry.run) summaryParts.push(`Run: ${entry.run}`);
      const plain = summaryParts.filter(Boolean).join(' ');
      exampleEntries.push({
        kind: 'example',
        id: entry.id,
        category: group.category,
        categoryLabel: group.label,
        slug: entry.slug,
        title: entry.title,
        description: entry.description,
        url: entry.url,
        source: entry.source,
        run: entry.run,
        plain,
        lowerTitle: lower(entry.title),
        lowerDescription: lower(entry.description),
        lowerPlain: lower(plain),
      });
    }
  }

  const allEntries = [...docEntries, ...exampleEntries];
  return {
    docEntries,
    exampleEntries,
    allEntries,
    entriesById: new Map(allEntries.map((entry) => [entry.id, entry])),
    resources: docEntries.map((entry) => ({
      uri: `${RESOURCE_PREFIX}${entry.id}`,
      name: entry.id,
      title: entry.title,
      description: entry.description,
      mimeType: 'text/markdown',
    })),
  };
}

const index = buildServerIndex();

function normalizeDocId(raw) {
  let id = raw.trim().replace(/\\/g, '/');
  id = id.replace(/^\.?\//, '');
  if (id.startsWith('docs/')) id = id.slice('docs/'.length);
  if (id.endsWith('.md')) id = id.slice(0, -3);
  return id.replace(/\/+$/, '');
}

function entrySummary(entry) {
  if (entry.kind === 'doc') {
    return {
      id: entry.id,
      kind: 'doc',
      title: entry.title,
      description: entry.description,
      url: entry.url,
    };
  }
  return {
    id: entry.id,
    kind: 'example',
    category: entry.category,
    slug: entry.slug,
    title: entry.title,
    description: entry.description,
    url: entry.url,
    source: entry.source,
    run: entry.run,
  };
}

function tokenize(query) {
  return [
    ...new Set(
      [...query.toLowerCase().matchAll(/[\p{L}\p{N}_]+/gu)].map((m) => m[0]),
    ),
  ];
}

function makeSnippet(entry, tokens) {
  const text = entry.plain;
  if (!text) return entry.description ?? '';
  const lowerText = text.toLowerCase();
  let firstPos = -1;
  for (const token of tokens) {
    const pos = lowerText.indexOf(token);
    if (pos >= 0 && (firstPos === -1 || pos < firstPos)) firstPos = pos;
  }
  const maxLength = 200;
  if (firstPos === -1) {
    return text.length > maxLength
      ? `${text.slice(0, maxLength).trimEnd()}…`
      : text;
  }
  const start = Math.max(0, firstPos - 70);
  const end = Math.min(text.length, start + maxLength);
  let snippet = text.slice(start, end).trim();
  if (start > 0) snippet = `…${snippet}`;
  if (end < text.length) snippet = `${snippet}…`;
  return snippet;
}

function searchDocs(query, limit) {
  const normalizedQuery = query.trim().toLowerCase();
  const tokens = tokenize(normalizedQuery);
  if (tokens.length === 0) return { query, results: [] };

  const scored = [];
  for (const entry of index.allEntries) {
    let score = 0;
    let matchedTokens = 0;
    if (entry.lowerTitle.includes(normalizedQuery)) score += 40;
    if (entry.lowerDescription.includes(normalizedQuery)) score += 12;
    for (const token of tokens) {
      const inTitle = entry.lowerTitle.includes(token);
      const inDescription = entry.lowerDescription.includes(token);
      const inBody = entry.lowerPlain.includes(token);
      if (!inTitle && !inDescription && !inBody) continue;
      matchedTokens += 1;
      if (inTitle) score += 14;
      if (inDescription) score += 5;
      if (inBody) {
        let cursor = 0;
        let count = 0;
        while (count < 3) {
          const pos = entry.lowerPlain.indexOf(token, cursor);
          if (pos === -1) break;
          count += 1;
          cursor = pos + token.length;
        }
        score += count;
      }
    }
    if (matchedTokens === 0) continue;
    if (matchedTokens === tokens.length) score += 20;
    scored.push({ entry, score });
  }

  scored.sort(
    (a, b) =>
      b.score - a.score ||
      a.entry.title.localeCompare(b.entry.title) ||
      a.entry.id.localeCompare(b.entry.id),
  );

  const results = scored.slice(0, limit).map(({ entry, score }) => ({
    ...entrySummary(entry),
    snippet: makeSnippet(entry, tokens),
    score,
  }));
  return { query, count: results.length, results };
}

function readDoc(id) {
  const entry = index.entriesById.get(normalizeDocId(id));
  if (!entry) return null;
  if (entry.kind === 'doc') {
    return { entry, content: entry.content };
  }
  const filePath = join(
    repoDocsDir,
    'examples',
    entry.category,
    `${entry.slug}.md`,
  );
  if (existsSync(filePath)) {
    return { entry, content: readFileSync(filePath, 'utf8') };
  }
  const lines = [`# ${entry.title}`, '', entry.description, ''];
  if (entry.categoryLabel) lines.push(`- Category: ${entry.categoryLabel}`);
  if (entry.source) lines.push(`- Source: \`${entry.source}\``);
  if (entry.run) lines.push(`- Run: \`${entry.run}\``);
  lines.push(`- URL: ${entry.url}`, '');
  lines.push(
    'Generated example page is not built yet; run `npm run sync:examples` in website/ to materialize it.',
  );
  return { entry, content: `${lines.join('\n')}\n` };
}

function listDocs() {
  return {
    docs: index.docEntries.map(entrySummary),
    examples: index.exampleEntries.map(entrySummary),
  };
}

const TOOLS = [
  {
    name: 'search_docs',
    description:
      'Search Artisanal documentation pages and example metadata using the shared llms.txt catalog. Returns ranked results with ids for read_doc.',
    inputSchema: {
      type: 'object',
      properties: {
        query: {
          type: 'string',
          description: 'Search query (words or phrase).',
        },
        limit: {
          type: 'integer',
          description: 'Maximum number of results (1-50, default 8).',
          minimum: 1,
          maximum: 50,
          default: 8,
        },
      },
      required: ['query'],
      additionalProperties: false,
    },
  },
  {
    name: 'read_doc',
    description:
      'Read a documentation page by id (for example "guides/tui" or "components/editors/presentation") or an example entry by id (for example "examples/widgets/buttons").',
    inputSchema: {
      type: 'object',
      properties: {
        id: {
          type: 'string',
          description: 'Document or example id from list_docs or search_docs.',
        },
      },
      required: ['id'],
      additionalProperties: false,
    },
  },
  {
    name: 'list_docs',
    description:
      'List all indexed documentation pages and example entries from the shared llms.txt catalog.',
    inputSchema: {
      type: 'object',
      properties: {},
      additionalProperties: false,
    },
  },
];
const TOOL_NAMES = new Set(TOOLS.map((tool) => tool.name));

function rpcError(code, message) {
  const error = new Error(message);
  error.rpcCode = code;
  return error;
}

function errorResponse(id, code, message) {
  return { jsonrpc: '2.0', id: id ?? null, error: { code, message } };
}

function textResult(text, isError = false) {
  const result = { content: [{ type: 'text', text }] };
  if (isError) result.isError = true;
  return result;
}

function handleToolCall(params) {
  if (!params || typeof params !== 'object' || Array.isArray(params)) {
    throw rpcError(-32602, 'Invalid params: expected an object');
  }
  const name = params.name;
  if (typeof name !== 'string') {
    throw rpcError(-32602, 'Invalid params: tool name must be a string');
  }
  if (!TOOL_NAMES.has(name)) {
    throw rpcError(-32602, `Unknown tool: ${name}`);
  }
  const args = params.arguments ?? {};
  if (args === null || typeof args !== 'object' || Array.isArray(args)) {
    return textResult('Invalid arguments: expected an object', true);
  }

  if (name === 'search_docs') {
    if (typeof args.query !== 'string' || args.query.trim() === '') {
      return textResult(
        'Invalid arguments: "query" must be a non-empty string',
        true,
      );
    }
    let limit = 8;
    if (args.limit !== undefined) {
      if (
        !Number.isInteger(args.limit) ||
        args.limit < 1 ||
        args.limit > 50
      ) {
        return textResult(
          'Invalid arguments: "limit" must be an integer between 1 and 50',
          true,
        );
      }
      limit = args.limit;
    }
    return textResult(JSON.stringify(searchDocs(args.query, limit), null, 2));
  }

  if (name === 'read_doc') {
    if (typeof args.id !== 'string' || args.id.trim() === '') {
      return textResult(
        'Invalid arguments: "id" must be a non-empty string',
        true,
      );
    }
    const doc = readDoc(args.id);
    if (!doc) {
      return textResult(`Document not found: ${args.id}`, true);
    }
    return textResult(doc.content);
  }

  return textResult(JSON.stringify(listDocs(), null, 2));
}

function handleResourceRead(params) {
  if (!params || typeof params !== 'object' || Array.isArray(params)) {
    throw rpcError(-32602, 'Invalid params: expected an object');
  }
  if (typeof params.uri !== 'string') {
    throw rpcError(-32602, 'Invalid params: "uri" must be a string');
  }
  const uri = params.uri;
  if (!uri.startsWith(RESOURCE_PREFIX)) {
    throw rpcError(-32002, `Resource not found: ${uri}`);
  }
  let rawId;
  try {
    rawId = decodeURIComponent(uri.slice(RESOURCE_PREFIX.length));
  } catch {
    throw rpcError(-32002, `Resource not found: ${uri}`);
  }
  const entry = index.entriesById.get(normalizeDocId(rawId));
  if (!entry || entry.kind !== 'doc') {
    throw rpcError(-32002, `Resource not found: ${uri}`);
  }
  return {
    contents: [
      { uri, mimeType: 'text/markdown', text: entry.content },
    ],
  };
}

function dispatch(method, params) {
  switch (method) {
    case 'initialize': {
      const requested =
        params &&
        typeof params === 'object' &&
        typeof params.protocolVersion === 'string'
          ? params.protocolVersion
          : null;
      const protocolVersion =
        requested && SUPPORTED_PROTOCOL_VERSIONS.includes(requested)
          ? requested
          : DEFAULT_PROTOCOL_VERSION;
      return {
        protocolVersion,
        capabilities: {
          tools: { listChanged: false },
          resources: { subscribe: false, listChanged: false },
        },
        serverInfo: { name: SERVER_NAME, version: SERVER_VERSION },
        instructions:
          'Local Artisanal docs search over the shared llms.txt catalog (stdio prototype; hosted HTTP endpoint on Cloudflare deferred).',
      };
    }
    case 'ping':
      return {};
    case 'tools/list':
      return { tools: TOOLS };
    case 'tools/call':
      return handleToolCall(params);
    case 'resources/list':
      return { resources: index.resources };
    case 'resources/read':
      return handleResourceRead(params);
    default:
      throw rpcError(-32601, `Method not found: ${method}`);
  }
}

function handleMessage(message) {
  if (!message || typeof message !== 'object' || Array.isArray(message)) {
    return errorResponse(null, -32600, 'Invalid Request');
  }
  const hasId = Object.prototype.hasOwnProperty.call(message, 'id');
  const id = hasId ? message.id : null;
  if (message.jsonrpc !== '2.0') {
    return hasId
      ? errorResponse(id, -32600, 'Invalid Request: jsonrpc must be "2.0"')
      : null;
  }
  if (typeof message.method !== 'string') {
    return hasId
      ? errorResponse(id, -32600, 'Invalid Request: method must be a string')
      : null;
  }
  if (!hasId) {
    // Notifications (for example notifications/initialized) get no response.
    return null;
  }
  try {
    return {
      jsonrpc: '2.0',
      id,
      result: dispatch(message.method, message.params),
    };
  } catch (error) {
    const code = Number.isInteger(error?.rpcCode) ? error.rpcCode : -32603;
    const messageText =
      error instanceof Error ? error.message : 'Internal error';
    return errorResponse(id, code, messageText);
  }
}

function handleParsed(message) {
  if (Array.isArray(message)) {
    if (message.length === 0) {
      return errorResponse(null, -32600, 'Invalid Request');
    }
    const responses = message.map(handleMessage).filter(Boolean);
    return responses.length > 0 ? responses : null;
  }
  return handleMessage(message);
}

function writeResponse(response) {
  process.stdout.write(`${JSON.stringify(response)}\n`);
}

const rl = createInterface({ input: process.stdin, crlfDelay: Infinity });
rl.on('line', (line) => {
  const trimmed = line.trim();
  if (!trimmed) return;
  let message;
  try {
    message = JSON.parse(trimmed);
  } catch {
    writeResponse(errorResponse(null, -32700, 'Parse error'));
    return;
  }
  let response;
  try {
    response = handleParsed(message);
  } catch (error) {
    console.error('[docs-mcp] unexpected error:', error);
    response = errorResponse(null, -32603, 'Internal error');
  }
  if (response) writeResponse(response);
});
