import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:artisanal/style.dart' show EllipsisChars;
import 'package:path/path.dart' as p;

import 'package:artisanal_docs/server/examples_registry.dart';
import 'package:artisanal_docs/server/repo_docs.dart';
import 'package:artisanal_docs/server/repo_files.dart';

/// Local documentation MCP server (stdio) for the Artisanal docs.
///
/// Scope: local development tool. It reads the repository's `docs/**/*.md`
/// files and the shared example registry (`website/scripts/examples.json`)
/// through the same Dart loaders that render the Jaspr site and `/llms.txt`.
/// The hosted HTTP endpoint on Cloudflare is deferred; this prototype is
/// intentionally stdio-only.
///
/// Transport: MCP stdio framing is newline-delimited JSON-RPC 2.0 — one JSON
/// object per line on stdin, one response per request line on stdout. Any
/// diagnostics must go to stderr, never stdout.
///
/// Methods: initialize, ping, tools/list, tools/call, resources/list,
/// resources/read.
/// Tools:
///   search_docs(query, limit?) - rank docs and example metadata from the
///     shared catalog; searches raw markdown content plus catalog metadata.
///   read_doc(id) - return a doc's markdown (or an example page when generated,
///     falling back to a metadata summary).
///   list_docs() - list indexed doc pages and example entries.
/// Resources:
///   `artisanal-docs://docs/<id>` - raw markdown for each published doc page.
///
/// Usage: dart run tool/docs_mcp_server.dart (from `website/` or the repo root)
/// Smoke test: npm run check:mcp
const String _serverName = 'artisanal-docs-mcp';
const String _serverVersion = '0.1.0';
const List<String> _supportedProtocolVersions = [
  '2025-11-25',
  _defaultProtocolVersion,
  '2025-03-26',
  '2024-11-05',
];
const String _defaultProtocolVersion = '2025-06-18';
const String _resourcePrefix = 'artisanal-docs://docs/';
const String _siteOrigin = 'https://artisanal.dev';

const List<Map<String, Object?>> _tools = [
  {
    'name': 'search_docs',
    'description':
        'Search Artisanal documentation pages and example metadata using the shared llms.txt catalog. Returns ranked results with ids for read_doc.',
    'inputSchema': {
      'type': 'object',
      'properties': {
        'query': {
          'type': 'string',
          'description': 'Search query (words or phrase).',
        },
        'limit': {
          'type': 'integer',
          'description': 'Maximum number of results (1-50, default 8).',
          'minimum': 1,
          'maximum': 50,
          'default': 8,
        },
      },
      'required': ['query'],
      'additionalProperties': false,
    },
  },
  {
    'name': 'read_doc',
    'description':
        'Read a documentation page by id (for example "guides/tui" or "components/editors/presentation") or an example entry by id (for example "examples/widgets/buttons").',
    'inputSchema': {
      'type': 'object',
      'properties': {
        'id': {
          'type': 'string',
          'description': 'Document or example id from list_docs or search_docs.',
        },
      },
      'required': ['id'],
      'additionalProperties': false,
    },
  },
  {
    'name': 'list_docs',
    'description':
        'List all indexed documentation pages and example entries from the shared llms.txt catalog.',
    'inputSchema': {
      'type': 'object',
      'properties': <String, Object?>{},
      'additionalProperties': false,
    },
  },
];

final Set<String> _toolNames = {
  for (final tool in _tools) tool['name']! as String,
};

final RegExp _frontmatterRe = RegExp(
  r'^\uFEFF?---\r?\n[\s\S]*?\r?\n---(?:\r?\n|$)',
);
final RegExp _fenceLineRe = RegExp(
  r'^ {0,3}(```+|~~~+)[^\n]*$',
  multiLine: true,
);
final RegExp _imageRe = RegExp(r'!\[([^\]]*)\]\([^)]*\)');
final RegExp _linkRe = RegExp(r'\[([^\]]+)\]\([^)]*\)');
final RegExp _codeSpanRe = RegExp(r'`([^`]+)`');
final RegExp _headingPrefixRe = RegExp(r'^ {0,3}#{1,6}\s+', multiLine: true);
final RegExp _blockquotePrefixRe = RegExp(r'^ {0,3}>\s?', multiLine: true);
final RegExp _tokenRe = RegExp(r'[\p{L}\p{N}_]+', unicode: true);
const JsonEncoder _prettyJson = JsonEncoder.withIndent('  ');

void main() async {
  final server = _DocsMcpServer(_ServerIndex.load());
  await server.serve();
}

/// JSON-RPC error raised by dispatch handlers; mirrors Node's `rpcCode`.
class _RpcError implements Exception {
  const _RpcError(this.code, this.message);

  final int code;
  final String message;

  @override
  String toString() => 'RpcError($code): $message';
}

class _ReadDoc {
  const _ReadDoc(this.entry, this.content);

  final _IndexEntry entry;
  final String content;
}

/// One searchable catalog entry: a published doc page or an example entry.
class _IndexEntry {
  _IndexEntry({
    required this.kind,
    required this.id,
    required this.title,
    required this.description,
    required this.url,
    required this.plain,
    required this.lowerTitle,
    required this.lowerDescription,
    required this.lowerPlain,
    this.content,
    this.category,
    this.categoryLabel,
    this.slug,
    this.source,
    this.run,
  });

  final String kind;
  final String id;
  final String title;
  final String description;
  final String url;
  final String plain;
  final String lowerTitle;
  final String lowerDescription;
  final String lowerPlain;

  /// Raw markdown for doc entries; null for examples.
  final String? content;

  // Example-only fields.
  final String? category;
  final String? categoryLabel;
  final String? slug;
  final String? source;
  final String? run;

  Map<String, Object?> summary() {
    if (kind == 'doc') {
      return {
        'id': id,
        'kind': 'doc',
        'title': title,
        'description': description,
        'url': url,
      };
    }
    return {
      'id': id,
      'kind': 'example',
      'category': category,
      'slug': slug,
      'title': title,
      'description': description,
      'url': url,
      'source': source,
      'run': run,
    };
  }
}

/// Searchable corpus built once from the shared Dart catalog loaders.
class _ServerIndex {
  _ServerIndex._(
    this.docEntries,
    this.exampleEntries,
    this.allEntries,
    this.entriesById,
    this.resources,
  );

  factory _ServerIndex.load() {
    final docs = loadRepoDocs();
    final registry = ExamplesRegistry.load();

    final docEntries = <_IndexEntry>[];
    for (final doc in docs) {
      final plain = _toPlainText(doc.rawContent);
      docEntries.add(
        _IndexEntry(
          kind: 'doc',
          id: doc.id,
          title: doc.title,
          description: doc.description,
          url: doc.absoluteUrl,
          plain: plain,
          lowerTitle: doc.title.toLowerCase(),
          lowerDescription: doc.description.toLowerCase(),
          lowerPlain: plain.toLowerCase(),
          content: doc.rawContent,
        ),
      );
    }

    final exampleEntries = <_IndexEntry>[];
    final byCategory = <String, List<ExampleEntry>>{};
    for (final entry in registry.entries) {
      byCategory.putIfAbsent(entry.category, () => []).add(entry);
    }
    final categories = byCategory.keys.toList()..sort();
    for (final category in categories) {
      final entries = byCategory[category]!
        ..sort((a, b) {
          final byOrder = a.order.compareTo(b.order);
          return byOrder != 0 ? byOrder : a.slug.compareTo(b.slug);
        });
      final categoryLabel = registry.categoryLabel(category);
      for (final entry in entries) {
        final summaryParts = <String>[entry.tagline];
        if (entry.source.isNotEmpty) {
          summaryParts.add('Source: ${entry.source}');
        }
        if (entry.run != null && entry.run!.isNotEmpty) {
          summaryParts.add('Run: ${entry.run}');
        }
        final plain = summaryParts
            .where((part) => part.isNotEmpty)
            .join(' ');
        final source = entry.source;
        final run = entry.run;
        final url = '$_siteOrigin${registry.routeFor(entry)}';
        exampleEntries.add(
          _IndexEntry(
            kind: 'example',
            id: 'examples/$category/${entry.slug}',
            title: entry.title,
            description: entry.tagline,
            url: url,
            plain: plain,
            lowerTitle: entry.title.toLowerCase(),
            lowerDescription: entry.tagline.toLowerCase(),
            lowerPlain: plain.toLowerCase(),
            category: category,
            categoryLabel: categoryLabel,
            slug: entry.slug,
            source: source,
            run: run,
          ),
        );
      }
    }

    final allEntries = [...docEntries, ...exampleEntries];
    final entriesById = <String, _IndexEntry>{
      for (final entry in allEntries) entry.id: entry,
    };
    final resources = [
      for (final entry in docEntries)
        <String, Object?>{
          'uri': '$_resourcePrefix${entry.id}',
          'name': entry.id,
          'title': entry.title,
          'description': entry.description,
          'mimeType': 'text/markdown',
        },
    ];
    return _ServerIndex._(
      docEntries,
      exampleEntries,
      allEntries,
      entriesById,
      resources,
    );
  }

  final List<_IndexEntry> docEntries;
  final List<_IndexEntry> exampleEntries;
  final List<_IndexEntry> allEntries;
  final Map<String, _IndexEntry> entriesById;
  final List<Map<String, Object?>> resources;
}

class _DocsMcpServer {
  _DocsMcpServer(this._index);

  final _ServerIndex _index;

  Future<void> serve() async {
    final lines = stdin.transform(utf8.decoder).transform(const LineSplitter());
    await for (final line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      Object? message;
      try {
        message = jsonDecode(trimmed);
      } on FormatException {
        await _writeResponse(_errorResponse(null, -32700, 'Parse error'));
        continue;
      }
      Object? response;
      try {
        response = _handleParsed(message);
      } catch (error) {
        stderr.writeln('[docs-mcp] unexpected error: $error');
        response = _errorResponse(null, -32603, 'Internal error');
      }
      if (response != null) await _writeResponse(response);
    }
  }

  Future<void> _writeResponse(Object response) async {
    stdout.writeln(jsonEncode(response));
    await stdout.flush();
  }

  Object? _handleParsed(Object? message) {
    if (message is List) {
      if (message.isEmpty) {
        return _errorResponse(null, -32600, 'Invalid Request');
      }
      final responses = <Object?>[];
      for (final item in message) {
        final response = _handleMessage(item);
        if (response != null) responses.add(response);
      }
      return responses.isEmpty ? null : responses;
    }
    return _handleMessage(message);
  }

  Object? _handleMessage(Object? message) {
    final map = _asMap(message);
    if (map == null) {
      return _errorResponse(null, -32600, 'Invalid Request');
    }
    final hasId = map.containsKey('id');
    final id = hasId ? map['id'] : null;
    if (map['jsonrpc'] != '2.0') {
      return hasId
          ? _errorResponse(id, -32600, 'Invalid Request: jsonrpc must be "2.0"')
          : null;
    }
    final method = map['method'];
    if (method is! String) {
      return hasId
          ? _errorResponse(id, -32600, 'Invalid Request: method must be a string')
          : null;
    }
    if (!hasId) {
      // Notifications (for example notifications/initialized) get no response.
      return null;
    }
    try {
      return {
        'jsonrpc': '2.0',
        'id': id,
        'result': _dispatch(method, map['params']),
      };
    } on _RpcError catch (error) {
      return _errorResponse(id, error.code, error.message);
    } catch (error) {
      return _errorResponse(id, -32603, '$error');
    }
  }

  Object? _dispatch(String method, Object? params) {
    switch (method) {
      case 'initialize':
        final map = _asMap(params);
        final requested = map != null && map['protocolVersion'] is String
            ? map['protocolVersion']! as String
            : null;
        final protocolVersion =
            requested != null && _supportedProtocolVersions.contains(requested)
                ? requested
                : _defaultProtocolVersion;
        return {
          'protocolVersion': protocolVersion,
          'capabilities': {
            'tools': {'listChanged': false},
            'resources': {'subscribe': false, 'listChanged': false},
          },
          'serverInfo': {'name': _serverName, 'version': _serverVersion},
          'instructions':
              'Local Artisanal docs search over the shared llms.txt catalog (stdio prototype; hosted HTTP endpoint on Cloudflare deferred).',
        };
      case 'ping':
        return <String, Object?>{};
      case 'tools/list':
        return {'tools': _tools};
      case 'tools/call':
        return _handleToolCall(params);
      case 'resources/list':
        return {'resources': _index.resources};
      case 'resources/read':
        return _handleResourceRead(params);
      default:
        throw _RpcError(-32601, 'Method not found: $method');
    }
  }

  Map<String, Object?> _handleToolCall(Object? params) {
    final paramMap = _asMap(params);
    if (paramMap == null) {
      throw const _RpcError(-32602, 'Invalid params: expected an object');
    }
    final name = paramMap['name'];
    if (name is! String) {
      throw const _RpcError(
        -32602,
        'Invalid params: tool name must be a string',
      );
    }
    if (!_toolNames.contains(name)) {
      throw _RpcError(-32602, 'Unknown tool: $name');
    }
    final rawArgs = paramMap['arguments'];
    final args =
        rawArgs == null ? const <String, Object?>{} : _asMap(rawArgs);
    if (args == null) {
      return _textResult('Invalid arguments: expected an object', isError: true);
    }

    if (name == 'search_docs') {
      final query = args['query'];
      if (query is! String || query.trim().isEmpty) {
        return _textResult(
          'Invalid arguments: "query" must be a non-empty string',
          isError: true,
        );
      }
      var limit = 8;
      if (args.containsKey('limit')) {
        final rawLimit = args['limit'];
        int? parsedLimit;
        if (rawLimit is int) {
          parsedLimit = rawLimit;
        } else if (rawLimit is double &&
            rawLimit.isFinite &&
            rawLimit == rawLimit.truncateToDouble()) {
          parsedLimit = rawLimit.toInt();
        }
        if (parsedLimit == null || parsedLimit < 1 || parsedLimit > 50) {
          return _textResult(
            'Invalid arguments: "limit" must be an integer between 1 and 50',
            isError: true,
          );
        }
        limit = parsedLimit;
      }
      return _textResult(_prettyJson.convert(_searchDocs(query, limit)));
    }

    if (name == 'read_doc') {
      final id = args['id'];
      if (id is! String || id.trim().isEmpty) {
        return _textResult(
          'Invalid arguments: "id" must be a non-empty string',
          isError: true,
        );
      }
      final doc = _readDoc(id);
      if (doc == null) {
        return _textResult('Document not found: $id', isError: true);
      }
      return _textResult(doc.content);
    }

    return _textResult(_prettyJson.convert(_listDocs()));
  }

  Map<String, Object?> _handleResourceRead(Object? params) {
    final paramMap = _asMap(params);
    if (paramMap == null) {
      throw const _RpcError(-32602, 'Invalid params: expected an object');
    }
    final rawUri = paramMap['uri'];
    if (rawUri is! String) {
      throw const _RpcError(-32602, 'Invalid params: "uri" must be a string');
    }
    final uri = rawUri;
    if (!uri.startsWith(_resourcePrefix)) {
      throw _RpcError(-32002, 'Resource not found: $uri');
    }
    String rawId;
    try {
      rawId = Uri.decodeComponent(uri.substring(_resourcePrefix.length));
    } catch (_) {
      throw _RpcError(-32002, 'Resource not found: $uri');
    }
    final entry = _index.entriesById[_normalizeDocId(rawId)];
    if (entry == null || entry.kind != 'doc') {
      throw _RpcError(-32002, 'Resource not found: $uri');
    }
    return {
      'contents': [
        {
          'uri': uri,
          'mimeType': 'text/markdown',
          'text': entry.content,
        },
      ],
    };
  }

  Map<String, Object?> _searchDocs(String query, int limit) {
    final normalizedQuery = query.trim().toLowerCase();
    final tokens = _tokenize(normalizedQuery);
    if (tokens.isEmpty) {
      return {
        'query': query,
        'results': <Object?>[],
      };
    }

    final scored = <({_IndexEntry entry, int score})>[];
    for (final entry in _index.allEntries) {
      var score = 0;
      var matchedTokens = 0;
      if (entry.lowerTitle.contains(normalizedQuery)) score += 40;
      if (entry.lowerDescription.contains(normalizedQuery)) score += 12;
      for (final token in tokens) {
        final inTitle = entry.lowerTitle.contains(token);
        final inDescription = entry.lowerDescription.contains(token);
        final inBody = entry.lowerPlain.contains(token);
        if (!inTitle && !inDescription && !inBody) continue;
        matchedTokens += 1;
        if (inTitle) score += 14;
        if (inDescription) score += 5;
        if (inBody) {
          var cursor = 0;
          var count = 0;
          while (count < 3) {
            final pos = entry.lowerPlain.indexOf(token, cursor);
            if (pos == -1) break;
            count += 1;
            cursor = pos + token.length;
          }
          score += count;
        }
      }
      if (matchedTokens == 0) continue;
      if (matchedTokens == tokens.length) score += 20;
      scored.add((entry: entry, score: score));
    }

    scored.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      final byTitle = a.entry.title.compareTo(b.entry.title);
      if (byTitle != 0) return byTitle;
      return a.entry.id.compareTo(b.entry.id);
    });

    final results = <Map<String, Object?>>[];
    for (final item in scored.take(limit)) {
      results.add({
        ...item.entry.summary(),
        'snippet': _makeSnippet(item.entry, tokens),
        'score': item.score,
      });
    }
    return {
      'query': query,
      'count': results.length,
      'results': results,
    };
  }

  _ReadDoc? _readDoc(String id) {
    final entry = _index.entriesById[_normalizeDocId(id)];
    if (entry == null) return null;
    if (entry.kind == 'doc') {
      return _ReadDoc(entry, entry.content ?? '');
    }
    final filePath = p.join(
      repoDocsDir().path,
      'examples',
      entry.category!,
      '${entry.slug}.md',
    );
    final file = File(filePath);
    if (file.existsSync()) {
      return _ReadDoc(entry, file.readAsStringSync());
    }
    final lines = <String>['# ${entry.title}', '', entry.description, ''];
    if (entry.categoryLabel != null && entry.categoryLabel!.isNotEmpty) {
      lines.add('- Category: ${entry.categoryLabel}');
    }
    if (entry.source != null && entry.source!.isNotEmpty) {
      lines.add('- Source: `${entry.source}`');
    }
    if (entry.run != null && entry.run!.isNotEmpty) {
      lines.add('- Run: `${entry.run}`');
    }
    lines.add('- URL: ${entry.url}');
    lines.add('');
    lines.add(
      'Generated example page is not built yet; run `npm run sync:examples` in website/ to materialize it.',
    );
    return _ReadDoc(entry, '${lines.join('\n')}\n');
  }

  Map<String, Object?> _listDocs() {
    return {
      'docs': [for (final entry in _index.docEntries) entry.summary()],
      'examples': [for (final entry in _index.exampleEntries) entry.summary()],
    };
  }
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

Map<String, Object?> _errorResponse(Object? id, int code, String message) {
  return {
    'jsonrpc': '2.0',
    'id': id,
    'error': {'code': code, 'message': message},
  };
}

Map<String, Object?> _textResult(String text, {bool isError = false}) {
  final result = <String, Object?>{
    'content': [
      {'type': 'text', 'text': text},
    ],
  };
  if (isError) result['isError'] = true;
  return result;
}

String _normalizeDocId(String raw) {
  var id = raw.trim().replaceAll(r'\', '/');
  id = id.replaceFirst(RegExp(r'^\.?/'), '');
  if (id.startsWith('docs/')) id = id.substring('docs/'.length);
  if (id.endsWith('.md')) id = id.substring(0, id.length - 3);
  return id.replaceFirst(RegExp(r'/+$'), '');
}

String _toPlainText(String markdown) {
  var text = markdown.replaceFirst(_frontmatterRe, '');
  text = text.replaceAllMapped(_fenceLineRe, (_) => ' ');
  text = text.replaceAllMapped(_imageRe, (m) => m[1] ?? '');
  text = text.replaceAllMapped(_linkRe, (m) => m[1] ?? '');
  text = text.replaceAllMapped(_codeSpanRe, (m) => m[1] ?? '');
  text = text.replaceAll(_headingPrefixRe, '');
  text = text.replaceAll(_blockquotePrefixRe, '');
  return text.replaceAll(RegExp(r'\s+'), ' ').trim();
}

List<String> _tokenize(String query) {
  final tokens = <String>{};
  for (final match in _tokenRe.allMatches(query.toLowerCase())) {
    tokens.add(match[0]!);
  }
  return tokens.toList();
}

String _makeSnippet(_IndexEntry entry, List<String> tokens) {
  final text = entry.plain;
  if (text.isEmpty) return entry.description;
  final lowerText = text.toLowerCase();
  var firstPos = -1;
  for (final token in tokens) {
    final pos = lowerText.indexOf(token);
    if (pos >= 0 && (firstPos == -1 || pos < firstPos)) firstPos = pos;
  }
  const maxLength = 200;
  if (firstPos == -1) {
    return text.length > maxLength
        ? '${text.substring(0, maxLength).trimRight()}${EllipsisChars.horizontal}'
        : text;
  }
  final start = firstPos - 70 < 0 ? 0 : firstPos - 70;
  final end = start + maxLength > text.length
      ? text.length
      : start + maxLength;
  var snippet = text.substring(start, end).trim();
  if (start > 0) snippet = '${EllipsisChars.horizontal}$snippet';
  if (end < text.length) snippet = '$snippet${EllipsisChars.horizontal}';
  return snippet;
}
