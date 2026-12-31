#!/usr/bin/env node
// Smoke test for website/scripts/docs-mcp-server.mjs.
//
// Pipes initialize + tools/list + tools/call + resources requests as
// newline-delimited JSON-RPC over stdin, then asserts the stdio responses.
// No dependencies and no network.
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const scriptDir = dirname(fileURLToPath(import.meta.url));
const serverPath = join(scriptDir, 'docs-mcp-server.mjs');

const requests = [
  {
    jsonrpc: '2.0',
    id: 1,
    method: 'initialize',
    params: {
      protocolVersion: '2025-06-18',
      capabilities: {},
      clientInfo: { name: 'docs-mcp-smoke', version: '0.1.0' },
    },
  },
  { jsonrpc: '2.0', method: 'notifications/initialized' },
  {
    jsonrpc: '2.0',
    id: 2,
    method: 'tools/list',
    params: {},
  },
  {
    jsonrpc: '2.0',
    id: 3,
    method: 'tools/call',
    params: {
      name: 'search_docs',
      arguments: { query: 'widgets', limit: 3 },
    },
  },
  {
    jsonrpc: '2.0',
    id: 4,
    method: 'tools/call',
    params: { name: 'list_docs', arguments: {} },
  },
  {
    jsonrpc: '2.0',
    id: 5,
    method: 'tools/call',
    params: { name: 'read_doc', arguments: { id: 'docs_index' } },
  },
  {
    jsonrpc: '2.0',
    id: 6,
    method: 'resources/list',
    params: {},
  },
  {
    jsonrpc: '2.0',
    id: 7,
    method: 'resources/read',
    params: { uri: 'artisanal-docs://docs/docs_index' },
  },
  {
    jsonrpc: '2.0',
    id: 8,
    method: 'tools/call',
    params: { name: 'read_doc', arguments: { id: 'examples/widgets/buttons' } },
  },
  {
    jsonrpc: '2.0',
    id: 9,
    method: 'tools/call',
    params: { name: 'read_doc', arguments: { id: 'does_not_exist' } },
  },
  {
    jsonrpc: '2.0',
    id: 10,
    method: 'tools/call',
    params: { name: 'unknown_tool', arguments: {} },
  },
  {
    jsonrpc: '2.0',
    id: 11,
    method: 'resources/read',
    params: { uri: 'artisanal-docs://docs/does_not_exist' },
  },
];

function parseToolJson(response) {
  assert.equal(response.result?.isError, undefined, 'tool call failed');
  assert.equal(response.result?.content?.[0]?.type, 'text');
  return JSON.parse(response.result.content[0].text);
}

function main() {
  const result = spawnSync(process.execPath, [serverPath], {
    input: `${requests.map((request) => JSON.stringify(request)).join('\n')}\n`,
    encoding: 'utf8',
    maxBuffer: 16 * 1024 * 1024,
  });
  if (result.error) throw result.error;
  assert.equal(
    result.status,
    0,
    `server exited with ${result.status}; stderr: ${result.stderr}`,
  );

  const lines = result.stdout
    .split(/\r?\n/)
    .filter((line) => line.trim() !== '');
  // One response per request id; the notifications/initialized line has no id
  // and must not produce a response.
  const requestIds = requests
    .filter((request) => Object.hasOwn(request, 'id'))
    .map((request) => request.id);
  assert.equal(
    lines.length,
    requestIds.length,
    `expected ${requestIds.length} responses, got ${lines.length}`,
  );

  const responses = lines.map((line, index) => {
    try {
      return JSON.parse(line);
    } catch (error) {
      throw new Error(`response line ${index + 1} is not JSON: ${line}`);
    }
  });
  const byId = new Map(responses.map((response) => [response.id, response]));
  assert.equal(byId.size, requestIds.length, 'duplicate or missing ids');
  for (const id of requestIds) {
    assert.ok(byId.has(id), `missing response for id ${id}`);
  }

  const init = byId.get(1).result;
  assert.equal(init.protocolVersion, '2025-06-18');
  assert.equal(init.serverInfo.name, 'artisanal-docs-mcp');
  assert.ok(init.capabilities.tools);
  assert.ok(init.capabilities.resources);
  assert.match(init.instructions, /Cloudflare deferred/);

  const tools = byId.get(2).result.tools;
  assert.deepEqual(
    tools.map((tool) => tool.name),
    ['search_docs', 'read_doc', 'list_docs'],
  );
  for (const tool of tools) {
    assert.equal(tool.inputSchema.type, 'object');
    assert.ok(tool.description.length > 0);
  }

  const search = parseToolJson(byId.get(3));
  assert.equal(search.query, 'widgets');
  assert.ok(search.results.length > 0 && search.results.length <= 3);
  assert.ok(
    search.results.some((entry) => entry.id === 'guides/widgets'),
    'expected the widgets guide in search results',
  );
  for (const entry of search.results) {
    assert.ok(entry.id && entry.kind && entry.title && entry.url && entry.snippet);
  }

  const listed = parseToolJson(byId.get(4));
  assert.ok(listed.docs.length > 0);
  assert.ok(listed.examples.length > 0);
  assert.ok(listed.docs.some((entry) => entry.id === 'docs_index'));
  assert.ok(
    listed.examples.some((entry) => entry.id === 'examples/widgets/buttons'),
  );
  assert.equal(
    listed.docs.length,
    byId.get(6).result.resources.length,
    'every doc should be exposed as a resource',
  );

  const docText = byId.get(5).result.content[0].text;
  assert.match(docText, /^# Artisanal docs/);
  assert.ok(docText.includes('What do you want to build?'));

  const resources = byId.get(6).result.resources;
  const docIndexResource = resources.find(
    (resource) => resource.uri === 'artisanal-docs://docs/docs_index',
  );
  assert.ok(docIndexResource);
  assert.equal(docIndexResource.mimeType, 'text/markdown');
  assert.equal(docIndexResource.title, 'Artisanal docs');

  const resourceRead = byId.get(7).result.contents[0];
  assert.equal(resourceRead.uri, 'artisanal-docs://docs/docs_index');
  assert.equal(resourceRead.mimeType, 'text/markdown');
  assert.equal(resourceRead.text, docText);

  const exampleText = byId.get(8).result.content[0].text;
  assert.match(exampleText, /Buttons & badges/);

  const missingDoc = byId.get(9).result;
  assert.equal(missingDoc.isError, true);
  assert.match(missingDoc.content[0].text, /Document not found/);

  assert.equal(byId.get(10).error?.code, -32602);
  assert.equal(byId.get(11).error?.code, -32002);

  console.log(
    `MCP smoke test passed: ${responses.length} responses, ` +
      `${tools.length} tools, ${resources.length} doc resources`,
  );
}

try {
  main();
} catch (error) {
  console.error(`[docs-mcp-smoke] FAIL: ${error.message}`);
  process.exit(1);
}
