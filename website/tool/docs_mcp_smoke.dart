import 'dart:convert';
import 'dart:io';

import 'package:artisanal_docs/server/repo_docs.dart' show sidebarDocOrder;
import 'package:path/path.dart' as p;

/// Smoke test for `website/tool/docs_mcp_server.dart`.
///
/// Pipes initialize + tools/list + tools/call + resources requests as
/// newline-delimited JSON-RPC over stdin, then asserts the stdio responses.
/// No dependencies and no network.
///
/// Usage: dart run tool/docs_mcp_smoke.dart (from `website/`)
///        npm run check:mcp
Future<void> main() async {
  try {
    await _runSmoke();
  } catch (error) {
    stderr.writeln('[docs-mcp-smoke] FAIL: $error');
    exitCode = 1;
  }
}

const List<Map<String, Object?>> _requests = [
  {
    'jsonrpc': '2.0',
    'id': 1,
    'method': 'initialize',
    'params': {
      'protocolVersion': '2025-06-18',
      'capabilities': <String, Object?>{},
      'clientInfo': {'name': 'docs-mcp-smoke', 'version': '0.1.0'},
    },
  },
  {
    'jsonrpc': '2.0',
    'method': 'notifications/initialized',
  },
  {
    'jsonrpc': '2.0',
    'id': 2,
    'method': 'tools/list',
    'params': <String, Object?>{},
  },
  {
    'jsonrpc': '2.0',
    'id': 3,
    'method': 'tools/call',
    'params': {
      'name': 'search_docs',
      'arguments': {'query': 'widgets', 'limit': 3},
    },
  },
  {
    'jsonrpc': '2.0',
    'id': 4,
    'method': 'tools/call',
    'params': {'name': 'list_docs', 'arguments': <String, Object?>{}},
  },
  {
    'jsonrpc': '2.0',
    'id': 5,
    'method': 'tools/call',
    'params': {
      'name': 'read_doc',
      'arguments': {'id': 'docs_index'},
    },
  },
  {
    'jsonrpc': '2.0',
    'id': 6,
    'method': 'resources/list',
    'params': <String, Object?>{},
  },
  {
    'jsonrpc': '2.0',
    'id': 7,
    'method': 'resources/read',
    'params': {'uri': 'artisanal-docs://docs/docs_index'},
  },
  {
    'jsonrpc': '2.0',
    'id': 8,
    'method': 'tools/call',
    'params': {
      'name': 'read_doc',
      'arguments': {'id': 'examples/widgets/buttons'},
    },
  },
  {
    'jsonrpc': '2.0',
    'id': 9,
    'method': 'tools/call',
    'params': {
      'name': 'read_doc',
      'arguments': {'id': 'does_not_exist'},
    },
  },
  {
    'jsonrpc': '2.0',
    'id': 10,
    'method': 'tools/call',
    'params': {'name': 'unknown_tool', 'arguments': <String, Object?>{}},
  },
  {
    'jsonrpc': '2.0',
    'id': 11,
    'method': 'resources/read',
    'params': {'uri': 'artisanal-docs://docs/does_not_exist'},
  },
];

/// Number of published markdown docs under `docs/` (excludes
/// `workspace_architecture.md` and the generated `examples/` subtree).
final int _publishedDocCount = sidebarDocOrder.length;

Future<void> _runSmoke() async {
  final website = _findWebsiteDir();
  final serverPath = p.join(website.path, 'tool', 'docs_mcp_server.dart');
  final process = await Process.start(
    Platform.resolvedExecutable,
    [serverPath],
    workingDirectory: website.path,
  );

  final stdoutFuture = process.stdout.transform(utf8.decoder).join();
  final stderrFuture = process.stderr.transform(utf8.decoder).join();
  process.stdin.write(
    '${_requests.map((request) => jsonEncode(request)).join('\n')}\n',
  );
  await process.stdin.close();
  final exitStatus = await process.exitCode;
  final stdoutText = await stdoutFuture;
  final stderrText = await stderrFuture;
  _assert(exitStatus == 0, 'server exited with $exitStatus; stderr: $stderrText');

  final lines = stdoutText
      .split(RegExp(r'\r?\n'))
      .where((line) => line.trim().isNotEmpty)
      .toList();
  // One response per request id; the notifications/initialized line has no id
  // and must not produce a response.
  final requestIds = [
    for (final request in _requests)
      if (request.containsKey('id')) request['id'],
  ];
  _assert(
    lines.length == requestIds.length,
    'expected ${requestIds.length} responses, got ${lines.length}',
  );

  final responses = <Map<String, Object?>>[];
  for (var i = 0; i < lines.length; i++) {
    Object? decoded;
    try {
      decoded = jsonDecode(lines[i]);
    } catch (_) {
      throw StateError('response line ${i + 1} is not JSON: ${lines[i]}');
    }
    final map = _asMap(decoded);
    if (map == null) {
      throw StateError('response line ${i + 1} is not a JSON object');
    }
    responses.add(map);
  }
  final byId = <Object?, Map<String, Object?>>{
    for (final response in responses) response['id']: response,
  };
  _assert(byId.length == requestIds.length, 'duplicate or missing ids');
  for (final id in requestIds) {
    _assert(byId.containsKey(id), 'missing response for id $id');
  }

  final init = _asMap(_result(byId[1]!))!;
  _assert(init['protocolVersion'] == '2025-06-18', 'unexpected protocol version: ${init['protocolVersion']}');
  final serverInfo = _asMap(init['serverInfo'])!;
  _assert(serverInfo['name'] == 'artisanal-docs-mcp', 'unexpected serverInfo.name: ${serverInfo['name']}');
  final capabilities = _asMap(init['capabilities'])!;
  _assert(capabilities['tools'] != null, 'missing tools capability');
  _assert(capabilities['resources'] != null, 'missing resources capability');
  _assert(
    RegExp('Cloudflare deferred').hasMatch('${init['instructions']}'),
    'unexpected instructions: ${init['instructions']}',
  );

  final tools = _asList(_asMap(_result(byId[2]!))!['tools'])!;
  final toolNames = [for (final tool in tools) _asMap(tool)!['name']];
  _assert(
    toolNames.length == 3 &&
        toolNames[0] == 'search_docs' &&
        toolNames[1] == 'read_doc' &&
        toolNames[2] == 'list_docs',
    'unexpected tools: $toolNames',
  );
  for (final rawTool in tools) {
    final tool = _asMap(rawTool)!;
    final schema = _asMap(tool['inputSchema'])!;
    _assert(schema['type'] == 'object', 'tool ${tool['name']} inputSchema is not an object');
    final description = tool['description'];
    _assert(
      description is String && description.isNotEmpty,
      'tool ${tool['name']} description missing',
    );
  }

  final search = _parseToolJson(byId[3]!);
  _assert(search['query'] == 'widgets', 'unexpected search query: ${search['query']}');
  final searchResults = _asList(search['results'])!;
  _assert(
    searchResults.isNotEmpty && searchResults.length <= 3,
    'unexpected search result count: ${searchResults.length}',
  );
  _assert(
    searchResults.any((entry) => _asMap(entry)!['id'] == 'guides/widgets'),
    'expected the widgets guide in search results',
  );
  for (final rawEntry in searchResults) {
    final entry = _asMap(rawEntry)!;
    for (final key in const ['id', 'kind', 'title', 'url', 'snippet']) {
      final value = entry[key];
      _assert(value is String && value.isNotEmpty, 'search result missing $key: $entry');
    }
  }

  final listed = _parseToolJson(byId[4]!);
  final listedDocs = _asList(listed['docs'])!;
  final listedExamples = _asList(listed['examples'])!;
  _assert(listedDocs.isNotEmpty, 'list_docs returned no docs');
  _assert(listedExamples.isNotEmpty, 'list_docs returned no examples');
  _assert(
    listedDocs.any((entry) => _asMap(entry)!['id'] == 'docs_index'),
    'list_docs missing docs_index',
  );
  _assert(
    listedExamples.any((entry) => _asMap(entry)!['id'] == 'examples/widgets/buttons'),
    'list_docs missing examples/widgets/buttons',
  );
  final resources = _asList(_asMap(_result(byId[6]!))!['resources'])!;
  _assert(
    listedDocs.length == resources.length,
    'every doc should be exposed as a resource',
  );
  _assert(
    resources.length == _publishedDocCount,
    'expected $_publishedDocCount doc resources, got ${resources.length}',
  );

  final docText = _textContent(byId[5]!);
  _assert(RegExp(r'^# Build your first terminal app').hasMatch(docText), 'unexpected docs_index markdown');
  _assert(
    docText.contains('Choose a starting point'),
    'docs_index markdown missing section heading',
  );

  Map<String, Object?>? docIndexResourceOrNull;
  for (final rawResource in resources) {
    final resource = _asMap(rawResource)!;
    if (resource['uri'] == 'artisanal-docs://docs/docs_index') {
      docIndexResourceOrNull = resource;
      break;
    }
  }
  final docIndexResource = docIndexResourceOrNull;
  if (docIndexResource == null) {
    throw StateError('docs_index resource missing');
  }
  _assert(
    docIndexResource['mimeType'] == 'text/markdown',
    'unexpected docs_index mimeType: ${docIndexResource['mimeType']}',
  );
  _assert(
    docIndexResource['title'] == 'Build your first terminal app',
    'unexpected docs_index title: ${docIndexResource['title']}',
  );

  final resourceRead = _asMap(_asList(_asMap(_result(byId[7]!))!['contents'])!.first)!;
  _assert(
    resourceRead['uri'] == 'artisanal-docs://docs/docs_index',
    'unexpected resource read uri: ${resourceRead['uri']}',
  );
  _assert(
    resourceRead['mimeType'] == 'text/markdown',
    'unexpected resource read mimeType: ${resourceRead['mimeType']}',
  );
  _assert(resourceRead['text'] == docText, 'resource read text does not match read_doc');

  final exampleText = _textContent(byId[8]!);
  _assert(RegExp('Buttons & badges').hasMatch(exampleText), 'unexpected example page text');

  final missingDoc = _asMap(_result(byId[9]!))!;
  _assert(missingDoc['isError'] == true, 'missing doc should be an error result');
  final missingDocText = _asMap(_asList(missingDoc['content'])!.first)!['text'];
  _assert(
    RegExp('Document not found').hasMatch('$missingDocText'),
    'unexpected missing doc message: $missingDocText',
  );

  final unknownToolError = _asMap(byId[10]!['error']);
  _assert(unknownToolError?['code'] == -32602, 'unexpected unknown tool error: $unknownToolError');
  final missingResourceError = _asMap(byId[11]!['error']);
  _assert(
    missingResourceError?['code'] == -32002,
    'unexpected missing resource error: $missingResourceError',
  );

  stdout.writeln(
    'MCP smoke test passed: ${responses.length} responses, '
    '${tools.length} tools, ${resources.length} doc resources',
  );
}

Map<String, Object?> _parseToolJson(Map<String, Object?> response) {
  final result = _asMap(_result(response))!;
  _assert(result['isError'] == null, 'tool call failed: ${result['content']}');
  final content = _asList(result['content']);
  _assert(content != null && content.isNotEmpty, 'tool call returned no content');
  final first = _asMap(content!.first)!;
  _assert(first['type'] == 'text', 'tool call content type: ${first['type']}');
  final text = first['text'];
  _assert(text is String, 'tool call content is not text');
  return _asMap(jsonDecode(text as String))!;
}

String _textContent(Map<String, Object?> response) {
  final result = _asMap(_result(response))!;
  _assert(result['isError'] == null, 'tool call failed: ${result['content']}');
  final content = _asList(result['content'])!;
  final first = _asMap(content.first)!;
  _assert(first['type'] == 'text', 'tool call content type: ${first['type']}');
  return first['text'] as String;
}

Object? _result(Map<String, Object?> response) {
  _assert(response.containsKey('result'), 'response missing result: $response');
  return response['result'];
}

Map<String, Object?>? _asMap(Object? value) {
  if (value is! Map) return null;
  final map = <String, Object?>{};
  for (final entry in value.entries) {
    final key = entry.key;
    if (key is! String) return null;
    map[key] = entry.value;
  }
  return map;
}

List<Object?>? _asList(Object? value) {
  if (value is! List) return null;
  return value.cast<Object?>();
}

void _assert(bool condition, String message) {
  if (!condition) throw StateError(message);
}

Directory _findWebsiteDir() {
  final candidates = <Directory>[
    Directory.current.absolute,
    Directory(p.join(Directory.current.absolute.path, 'website')),
    Directory.current.absolute.parent,
  ];
  for (final candidate in candidates) {
    final pubspec = File(p.join(candidate.path, 'pubspec.yaml'));
    if (!pubspec.existsSync()) continue;
    final text = pubspec.readAsStringSync();
    if (RegExp(r'^name:\s*artisanal_docs\s*$', multiLine: true).hasMatch(text)) {
      return candidate;
    }
  }
  throw StateError('Could not locate website/pubspec.yaml (name: artisanal_docs) from ${Directory.current.path}');
}
