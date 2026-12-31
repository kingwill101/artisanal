// Generates the native Jaspr client registries for TEA and widgets live demos.
//
// Every browser-supported live demo renders in-process through
// `startBrowserProgram` instead of the retired deferred-wasm dispatcher. This
// tool reads `website/scripts/examples.json` and the ```dart full
// documentation-fence classifier, then generates:
//
//   * `.native-demos/src/demo_<id>.dart` wrappers for class-mode TEA registry
//     entries (`Model createBrowserModel() => root.<ModelClass>();`);
//   * `.native-demos/src/snippet_<docslug>_<idx>.dart` sources extracted from
//     docs fences (factory-mode registry entries import their source directly);
//   * `lib/components/native_demos.g.dart` with deferred imports per demo, the
//     `nativeDemoIds` set, the per-demo flags map, and
//     `Future<Model?> createNativeDemoModel(String id)`;
//   * `.native-demos/widgets_src/demo_<id>.dart` wrappers for widgets registry
//     entries (`WidgetApp createBrowserWidgetApp() => WidgetApp(root.X());`, or
//     `root.X()` directly when the entry symbol is a `WidgetApp` subclass);
//   * `lib/components/native_widgets.g.dart` with deferred imports per widget
//     demo, the `nativeWidgetDemoIds` set, the per-demo flags map, and
//     `Future<WidgetApp?> createNativeWidgetApp(String id)`;
//   * `.native-demos/native_ids.json` and
//     `.native-demos/native_widget_ids.json` (`{native: [...], excluded: {...}}`)
//     recording the native ids and any committed exclusions with reasons;
//   * `static/live-demos/manifest.json`, the metadata-only manifest server-side
//     renderers consume (no wasm assets remain once the dispatcher is retired).
//
// All generated paths are gitignored build outputs; `tool/build.dart` runs this
// generator before `jaspr build`. The snippet fence/classifier probe below is a
// faithful Dart port of the old `scripts/build-live-demos.mjs` scanner so
// snippet ids and runnable classification stay stable.

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Committed exclusion list: TEA demo/snippet ids that fail to compile in the
/// native Jaspr/dart2js client build. Each excluded id falls back to the hybrid
/// wasm dispatcher; `native_ids.json` shares the reason with the build script.
///
/// Values are human-readable reasons (compiler diagnostics, missing symbols).
const Map<String, String> excludedNativeDemos = <String, String>{
  // Keep entries sorted by id. Example:
  // 'some_demo': 'dart2js: ...',
};

/// Committed exclusion list for widgets demos that fail to compile in the
/// native Jaspr/dart2js client build. Excluded ids stay on the wasm dispatcher
/// fallback; `native_widget_ids.json` records the reason.
const Map<String, String> excludedNativeWidgetDemos = <String, String>{};

const String _generatorPath = 'website/tool/generate_native_demos.dart';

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
  throw StateError(
    'Could not locate website/pubspec.yaml (name: artisanal_docs) from ${Directory.current.path}',
  );
}

String _posixRelative(String fromDir, String toPath) {
  var rel = p.relative(toPath, from: fromDir).replaceAll('\\', '/');
  if (!rel.startsWith('.')) rel = './$rel';
  return rel;
}

String _dartString(String value) {
  final text = jsonEncode(value);
  return text;
}

String _escapeRegExp(String value) => RegExp.escape(value);

// ---------------------------------------------------------------------------
// dart-full fence extraction (mirrors build-live-demos.mjs)
// ---------------------------------------------------------------------------

final RegExp _dartFullOpening = RegExp(r'^ {0,3}(`{3,})(.*)$');
final RegExp _dartFullClosing = RegExp(r'^ {0,3}(`{3,})\s*$');

List<String> _walkDocsMarkdown(String dir, String docsRoot, [List<String>? files]) {
  final out = files ?? <String>[];
  final entries = Directory(dir).listSync()..sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));
  for (final entity in entries) {
    final absolute = entity.path;
    if (entity is Directory) {
      // docs/examples/ is generated from examples.json, not hand-written docs.
      if (p.equals(absolute, p.join(docsRoot, 'examples'))) continue;
      _walkDocsMarkdown(absolute, docsRoot, out);
    } else if (entity is File && entity.path.endsWith('.md')) {
      out.add(absolute);
    }
  }
  return out..sort();
}

class _ExtractedSnippet {
  _ExtractedSnippet({
    required this.id,
    required this.docPath,
    required this.docRelativePath,
    required this.fenceIndex,
    required this.fenceLine,
    required this.source,
  });

  final String id;
  final String docPath;
  final String docRelativePath;
  final int fenceIndex;
  final int fenceLine;
  final String source;
}

class _SnippetClassification {
  _SnippetClassification({
    required this.runnable,
    required this.staticSnippets,
    required this.staticByReason,
    required this.errors,
  });

  final List<_RunnableSnippet> runnable;
  final List<_ExtractedSnippet> staticSnippets;
  final Map<String, int> staticByReason;
  final List<String> errors;
}

class _RunnableSnippet {
  _RunnableSnippet({
    required this.snippet,
    required this.className,
    required this.modelFactory,
    required this.frameTick,
  });

  final _ExtractedSnippet snippet;
  final String className;
  final String? modelFactory;
  final bool frameTick;
}

List<_ExtractedSnippet> _extractDartFullFences(String filePath, String docRelativePath) {
  final lines = File(filePath).readAsStringSync().split(RegExp(r'\r?\n'));
  final snippets = <_ExtractedSnippet>[];
  var fenceIndex = 0;
  var i = 0;
  while (i < lines.length) {
    final opening = _dartFullOpening.firstMatch(lines[i]);
    if (opening == null) {
      i += 1;
      continue;
    }
    final marker = opening.group(1)!;
    var close = i + 1;
    while (close < lines.length) {
      final closing = _dartFullClosing.firstMatch(lines[close]);
      if (closing != null && closing.group(1)!.length >= marker.length) break;
      close += 1;
    }
    if (close >= lines.length) {
      throw FormatException('docs/$docRelativePath:${i + 1}: unterminated code fence');
    }
    final tokens = opening.group(2)!.trim().split(RegExp(r'\s+')).where((token) => token.isNotEmpty).toList();
    final isDart = tokens.isNotEmpty && tokens.first == 'dart';
    if (isDart && tokens.skip(1).contains('full')) {
      final docSlug = docRelativePath
          .replaceFirst(RegExp(r'\.mdx?$'), '')
          .toLowerCase()
          .replaceAll(RegExp(r'[/-]'), '_');
      final id = 'snippet_${docSlug}_$fenceIndex';
      snippets.add(
        _ExtractedSnippet(
          id: id,
          docPath: 'docs/$docRelativePath',
          docRelativePath: docRelativePath,
          fenceIndex: fenceIndex,
          fenceLine: i + 1,
          source: lines.sublist(i + 1, close).join('\n'),
        ),
      );
      fenceIndex += 1;
    }
    i = close + 1;
  }
  return snippets;
}

// Blanks Dart comments and string literals (preserving newlines) so structural
// probes never match text inside comments, strings, or doc examples. Indices
// stay aligned with the original source.
String _stripDartCommentsAndStrings(String source) {
  final out = List<int>.from(source.codeUnits);
  void blank(int start, int end) {
    final limit = end < out.length ? end : out.length;
    for (var k = start; k < limit; k += 1) {
      if (out[k] != 0x0a && out[k] != 0x0d) out[k] = 0x20;
    }
  }

  bool isIdentifierPart(int unit) =>
      (unit >= 0x30 && unit <= 0x39) ||
      (unit >= 0x41 && unit <= 0x5a) ||
      (unit >= 0x61 && unit <= 0x7a) ||
      unit == 0x5f ||
      unit == 0x24;

  int unitAt(int index) => index >= 0 && index < source.length ? source.codeUnitAt(index) : -1;

  var i = 0;
  while (i < source.length) {
    final c = unitAt(i);
    final n = unitAt(i + 1);
    if (c == 0x2f && n == 0x2f) {
      var j = source.indexOf('\n', i);
      if (j == -1) j = source.length;
      blank(i, j);
      i = j;
      continue;
    }
    if (c == 0x2f && n == 0x2a) {
      var depth = 1;
      var j = i + 2;
      while (j < source.length && depth > 0) {
        if (unitAt(j) == 0x2f && unitAt(j + 1) == 0x2a) {
          depth += 1;
          j += 2;
        } else if (unitAt(j) == 0x2a && unitAt(j + 1) == 0x2f) {
          depth -= 1;
          j += 2;
        } else {
          j += 1;
        }
      }
      blank(i, j);
      i = j;
      continue;
    }
    final raw = c == 0x72 && (n == 0x27 || n == 0x22) && !isIdentifierPart(unitAt(i - 1));
    if (c == 0x27 || c == 0x22 || raw) {
      final quote = raw ? n : c;
      final quoteChar = String.fromCharCode(quote);
      final triple = raw ? source.startsWith(quoteChar * 3, i + 2) : source.startsWith(quoteChar * 3, i);
      var j = triple ? (raw ? i + 2 : i) + 3 : (raw ? i + 2 : i + 1);
      while (j < source.length) {
        if (!raw && unitAt(j) == 0x5c) {
          j += 2;
          continue;
        }
        if (triple) {
          if (source.startsWith(quoteChar * 3, j)) {
            j += 3;
            break;
          }
        } else if (unitAt(j) == quote) {
          j += 1;
          break;
        } else if (unitAt(j) == 0x0a) {
          break;
        }
        j += 1;
      }
      blank(i, j);
      i = j;
      continue;
    }
    i += 1;
  }
  return String.fromCharCodes(out);
}

String? _readBalancedParens(String text, int openIndex) {
  if (openIndex < 0 || openIndex >= text.length || text[openIndex] != '(') return null;
  var depth = 0;
  for (var i = openIndex; i < text.length; i += 1) {
    final ch = text[i];
    if (ch == '(') {
      depth += 1;
    } else if (ch == ')') {
      depth -= 1;
      if (depth == 0) return text.substring(openIndex + 1, i);
    }
  }
  return null;
}

List<String> _splitTopLevelParams(String text) {
  final segments = <String>[];
  final current = StringBuffer();
  var depth = 0;
  for (final rune in text.runes) {
    final ch = String.fromCharCode(rune);
    if ('([{<'.contains(ch)) {
      depth += 1;
      current.write(ch);
      continue;
    }
    if (')]}>'.contains(ch)) {
      depth = depth > 0 ? depth - 1 : 0;
      current.write(ch);
      continue;
    }
    if (ch == ',' && depth == 0) {
      segments.add(current.toString());
      current.clear();
      continue;
    }
    current.write(ch);
  }
  segments.add(current.toString());
  return segments.map((segment) => segment.trim()).where((segment) => segment.isNotEmpty).toList();
}

// True when calling the constructor/factory with zero arguments is invalid.
bool _paramsRequireArgs(String paramsText) {
  final trimmed = paramsText.trim();
  if (trimmed.isEmpty) return false;
  for (final segment in _splitTopLevelParams(trimmed)) {
    if (segment.startsWith('{') && segment.endsWith('}')) {
      final inner = segment.substring(1, segment.length - 1);
      for (final item in _splitTopLevelParams(inner)) {
        if (RegExp(r'^required\b').hasMatch(item)) return true;
      }
      continue;
    }
    if (segment.startsWith('[') && segment.endsWith(']')) continue;
    return true;
  }
  return false;
}

class _ClassDeclaration {
  _ClassDeclaration({required this.name, required this.header, required this.body});

  final String name;
  final String header;
  final String body;
}

List<_ClassDeclaration> _findClassDeclarations(String stripped) {
  final declarations = <_ClassDeclaration>[];
  final pattern = RegExp(r'\bclass\s+([A-Za-z_$][\w$]*)\b');
  for (final match in pattern.allMatches(stripped)) {
    final openBrace = stripped.indexOf('{', match.start);
    if (openBrace == -1) continue;
    var depth = 0;
    var closeBrace = stripped.length;
    for (var i = openBrace; i < stripped.length; i += 1) {
      if (stripped[i] == '{') {
        depth += 1;
      } else if (stripped[i] == '}') {
        depth -= 1;
        if (depth == 0) {
          closeBrace = i;
          break;
        }
      }
    }
    declarations.add(
      _ClassDeclaration(
        name: match.group(1)!,
        header: stripped.substring(match.start, openBrace),
        body: stripped.substring(openBrace + 1, closeBrace),
      ),
    );
  }
  return declarations;
}

class _ConstructorInfo {
  _ConstructorInfo({required this.constructible});

  final bool constructible;
}

// Parses constructor/factory declarations at class-member depth. Returns a map
// keyed by constructor name ('' for the unnamed constructor) to whether the
// constructor is no-arg constructible.
Map<String, _ConstructorInfo> _parseClassConstructors(String className, String body) {
  final depthAt = List<int>.filled(body.length + 1, 0);
  var depth = 0;
  for (var i = 0; i < body.length; i += 1) {
    depthAt[i] = depth;
    final ch = body[i];
    if ('{(['.contains(ch)) {
      depth += 1;
    } else if ('})]'.contains(ch)) {
      depth = depth > 0 ? depth - 1 : 0;
    }
  }
  depthAt[body.length] = depth;

  final constructors = <String, _ConstructorInfo>{};
  final ctorPattern = RegExp(
    '(?:^|[;{}\\n])\\s*(?:const\\s+)?(?:factory\\s+)?'
    '${_escapeRegExp(className)}\\s*(?:\\.\\s*([A-Za-z_\$][\\w\$]*))?\\s*\\(',
  );
  for (final match in ctorPattern.allMatches(body)) {
    final nameIndex = body.indexOf(className, match.start);
    if (nameIndex < 0 || depthAt[nameIndex] != 0) continue;
    final openParen = match.end - 1;
    final inner = _readBalancedParens(body, openParen);
    if (inner == null) continue;
    final named = match.group(1) ?? '';
    constructors[named] = _ConstructorInfo(constructible: !_paramsRequireArgs(inner));
  }

  final staticPattern = RegExp(
    '\\bstatic\\s+${_escapeRegExp(className)}\\s+([A-Za-z_\$][\\w\$]*)\\s*\\(',
  );
  for (final match in staticPattern.allMatches(body)) {
    if (depthAt[match.start] != 0) continue;
    final openParen = match.end - 1;
    final inner = _readBalancedParens(body, openParen);
    if (inner == null) continue;
    final name = match.group(1)!;
    constructors.putIfAbsent(name, () => _ConstructorInfo(constructible: !_paramsRequireArgs(inner)));
  }

  if (constructors.isEmpty) {
    // No explicit constructors: Dart supplies an implicit no-arg constructor.
    constructors[''] = _ConstructorInfo(constructible: true);
  }
  return constructors;
}

bool _detectFrameTick(String source) {
  return RegExp(r'\bFrameTickMsg\b|\bCmd\s*\.\s*tick\b').hasMatch(source);
}

class _RunCall {
  _RunCall({
    required this.kind,
    this.className,
    this.namedConstructor = '',
    this.constructorArgs = '',
    this.raw = '',
  });

  final String kind;
  final String? className;
  final String namedConstructor;
  final String constructorArgs;
  final String raw;
}

List<_RunCall> _findRunCalls(String stripped) {
  final calls = <_RunCall>[];
  final pattern = RegExp(r'\b(runProgram|runApp)\s*\(');
  for (final match in pattern.allMatches(stripped)) {
    final openParen = match.end - 1;
    final inner = _readBalancedParens(stripped, openParen);
    if (inner == null) continue;
    final leading = inner.trimLeft();
    final callMatch = RegExp(
      r'^(?:const\s+)?([A-Za-z_$][\w$]*)\s*(?:\.\s*([A-Za-z_$][\w$]*)\s*)?\(',
    ).firstMatch(leading);
    if (callMatch == null) {
      calls.add(
        _RunCall(
          kind: 'non-class',
          raw: leading.substring(0, leading.length < 40 ? leading.length : 40),
        ),
      );
      continue;
    }
    final leadingOffset = inner.length - leading.length;
    final ctorOpen = openParen + 1 + leadingOffset + callMatch.group(0)!.length - 1;
    final ctorArgs = _readBalancedParens(stripped, ctorOpen);
    calls.add(
      _RunCall(
        kind: 'class',
        className: callMatch.group(1),
        namedConstructor: callMatch.group(2) ?? '',
        constructorArgs: (ctorArgs ?? '').trim(),
      ),
    );
  }
  return calls;
}

_ClassifySnippetResult _classifySnippet(_ExtractedSnippet snippet) {
  if (RegExp(r'''^\s*import\s+(['"])dart:io\1''', multiLine: true).hasMatch(snippet.source)) {
    return _ClassifySnippetResult(runnable: false, reason: 'dart-io');
  }
  final stripped = _stripDartCommentsAndStrings(snippet.source);
  final calls = _findRunCalls(stripped);
  if (calls.isEmpty) {
    return _ClassifySnippetResult(runnable: false, reason: 'no-run-call');
  }
  final declarations = _findClassDeclarations(stripped);
  String? firstFailure;
  void fail(String reason) => firstFailure ??= reason;
  for (final call in calls) {
    if (call.kind != 'class') {
      fail('run-call-not-constructor');
      continue;
    }
    final declaration = declarations.where((item) => item.name == call.className).firstOrNull;
    if (declaration == null) {
      fail('class-not-declared');
      continue;
    }
    if (declaration.name.startsWith('_')) {
      fail('private-class');
      continue;
    }
    if (!RegExp(r'\bModel\b').hasMatch(declaration.header)) {
      fail('not-a-model');
      continue;
    }
    if (call.constructorArgs.isNotEmpty) {
      fail('required-args');
      continue;
    }
    final constructors = _parseClassConstructors(declaration.name, declaration.body);
    final selected = constructors[call.namedConstructor];
    if (selected == null) {
      fail('no-matching-constructor');
      continue;
    }
    if (!selected.constructible) {
      fail('required-args');
      continue;
    }
    return _ClassifySnippetResult(
      runnable: true,
      className: declaration.name,
      modelFactory: call.namedConstructor.isEmpty ? null : call.namedConstructor,
      frameTick: _detectFrameTick(snippet.source),
    );
  }
  return _ClassifySnippetResult(runnable: false, reason: firstFailure ?? 'no-run-call');
}

class _ClassifySnippetResult {
  _ClassifySnippetResult({
    required this.runnable,
    this.reason,
    this.className,
    this.modelFactory,
    this.frameTick = false,
  });

  final bool runnable;
  final String? reason;
  final String? className;
  final String? modelFactory;
  final bool frameTick;
}

_SnippetClassification _classifyDocsSnippets(String docsDir) {
  final allSnippets = <_ExtractedSnippet>[];
  final errors = <String>[];
  if (Directory(docsDir).existsSync()) {
    for (final filePath in _walkDocsMarkdown(docsDir, docsDir)) {
      final docRelativePath = p.relative(filePath, from: docsDir).replaceAll('\\', '/');
      try {
        allSnippets.addAll(_extractDartFullFences(filePath, docRelativePath));
      } on FormatException catch (error) {
        errors.add(error.message);
      }
    }
  }
  final runnable = <_RunnableSnippet>[];
  final staticSnippets = <_ExtractedSnippet>[];
  final staticByReason = <String, int>{};
  for (final snippet in allSnippets) {
    final result = _classifySnippet(snippet);
    if (result.runnable) {
      runnable.add(
        _RunnableSnippet(
          snippet: snippet,
          className: result.className!,
          modelFactory: result.modelFactory,
          frameTick: result.frameTick,
        ),
      );
    } else {
      staticSnippets.add(snippet);
      final reason = result.reason ?? 'unknown';
      staticByReason[reason] = (staticByReason[reason] ?? 0) + 1;
    }
  }
  return _SnippetClassification(
    runnable: runnable,
    staticSnippets: staticSnippets,
    staticByReason: staticByReason,
    errors: errors,
  );
}

// Returns the header (from `class` up to the opening brace) of a Dart class
// declaration named `name`. Ignores matches inside line comments.
String? _findDartClassHeader(String sourceText, String name) {
  final pattern = RegExp('\\bclass\\s+${_escapeRegExp(name)}\\b');
  for (final match in pattern.allMatches(sourceText)) {
    final lineStart = sourceText.lastIndexOf('\n', match.start) + 1;
    final prefix = sourceText.substring(lineStart, match.start);
    if (prefix.contains('//')) continue;
    final brace = sourceText.indexOf('{', match.start);
    return sourceText.substring(match.start, brace < 0 ? sourceText.length : brace);
  }
  return null;
}

// ---------------------------------------------------------------------------
// Registry + native demo model
// ---------------------------------------------------------------------------

class _NativeDemoEntry {
  _NativeDemoEntry({
    required this.id,
    required this.kind,
    required this.entryMode,
    required this.entrySource,
    required this.sourceAbsolute,
    required this.entrySymbol,
    this.modelFactory,
    required this.frameTick,
    this.height,
    this.snippetSource,
    this.widgetRootMode = 'widget',
    this.docPath,
    this.fenceLine,
    this.fenceIndex,
  });

  final String id;

  /// `tea` or `widgets`.
  final String kind;
  final String entryMode;
  final String entrySource;
  final String sourceAbsolute;
  final String entrySymbol;
  final String? modelFactory;
  final bool frameTick;
  final int? height;
  final String? snippetSource;

  /// Widgets entries: `app` when [entrySymbol] names a `WidgetApp` subclass,
  /// otherwise `widget` (wrapped in `WidgetApp(...)`).
  final String widgetRootMode;

  /// Snippet-only provenance from the docs fence classifier.
  final String? docPath;
  final int? fenceLine;
  final int? fenceIndex;

  bool get isSnippet => snippetSource != null;
}

String _resolveRegistrySource(String repoRoot, String raw, String label) {
  if (raw.isEmpty) {
    throw StateError('$label: entrySource must be a non-empty repo-relative path');
  }
  if (raw.contains('\u0000')) {
    throw StateError('$label: entrySource contains a NUL byte');
  }
  final normalized = raw.replaceAll('\\', '/');
  if (p.isAbsolute(raw) || p.isAbsolute(normalized) || RegExp(r'^[A-Za-z]:').hasMatch(normalized)) {
    throw StateError('$label: entrySource must be relative, not absolute: $raw');
  }
  if (normalized.split('/').contains('..')) {
    throw StateError("$label: entrySource must not contain '..' traversal: $raw");
  }
  final root = p.normalize(p.absolute(repoRoot));
  final absolute = p.normalize(p.join(root, normalized));
  if (!(absolute == root || p.isWithin(root, absolute))) {
    throw StateError('$label: entrySource escapes the repository: $raw');
  }
  final file = File(absolute);
  if (!file.existsSync() || FileSystemEntity.typeSync(absolute) != FileSystemEntityType.file) {
    throw StateError('$label: missing entrySource file: $raw');
  }
  if (!normalized.endsWith('.dart')) {
    throw StateError('$label: entrySource must be a .dart file: $raw');
  }
  final realRoot = Directory(root).resolveSymbolicLinksSync();
  final realFile = file.resolveSymbolicLinksSync();
  if (!(realFile == realRoot || p.isWithin(realRoot, realFile))) {
    throw StateError('$label: entrySource resolves outside the repository: $raw');
  }
  return realFile;
}

List<_NativeDemoEntry> _collectRegistryTeaDemos(String repoRoot, String registryPath) {
  final raw = jsonDecode(File(registryPath).readAsStringSync()) as Map<String, Object?>;
  final entries = raw['entries'] as List<Object?>? ?? const [];
  final result = <_NativeDemoEntry>[];
  final seenIds = <String>{};
  for (var index = 0; index < entries.length; index += 1) {
    final entry = entries[index] as Map<String, Object?>;
    final browser = entry['browser'] as Map<String, Object?>?;
    if (browser == null || browser['supported'] != true || browser['kind'] != 'tea') continue;
    final label = 'entries[$index] (${entry['slug'] ?? '?'})';
    final id = browser['entryId'];
    if (id is! String) {
      throw StateError('$label: browser.entryId must be a string');
    }
    if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(id)) {
      throw StateError('$label: browser.entryId must match ^[a-z][a-z0-9_]*\$ (got ${jsonEncode(id)})');
    }
    if (!seenIds.add(id)) {
      throw StateError('$label: duplicate browser.entryId "$id"');
    }
    final symbol = browser['entrySymbol'];
    if (symbol is! String || !RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(symbol)) {
      throw StateError('$label: browser.entrySymbol must be a Dart identifier (got ${jsonEncode(symbol)})');
    }
    final modelFactory = browser['modelFactory'];
    if (modelFactory != null &&
        (modelFactory is! String || !RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(modelFactory))) {
      throw StateError('$label: browser.modelFactory must be a Dart identifier (got ${jsonEncode(modelFactory)})');
    }
    final rawSource = browser['entrySource'];
    if (rawSource is! String) {
      throw StateError('$label: browser.entrySource must be a string');
    }
    final sourceAbsolute = _resolveRegistrySource(repoRoot, rawSource, label);
    final sourceText = File(sourceAbsolute).readAsStringSync();
    if (!RegExp('\\b${_escapeRegExp(symbol)}\\b').hasMatch(sourceText)) {
      throw StateError('$label: entrySymbol "$symbol" not found in $rawSource');
    }
    final classHeader = _findDartClassHeader(sourceText, symbol);
    String entryMode;
    if (classHeader != null) {
      entryMode = 'class';
      if (symbol.startsWith('_')) {
        throw StateError(
          '$label: entrySymbol "$symbol" is a private Model class; add a public createBrowserModel factory instead',
        );
      }
      if (!RegExp(r'\bModel\b').hasMatch(classHeader)) {
        throw StateError('$label: entrySymbol "$symbol" is not a Model class');
      }
      if (modelFactory is String) {
        final escapedSymbol = _escapeRegExp(symbol);
        final escapedFactory = _escapeRegExp(modelFactory);
        final namedCtorPattern = RegExp('\\b$escapedSymbol\\s*\\.\\s*$escapedFactory\\s*\\(');
        final staticPattern = RegExp('\\bstatic\\b[^;{}]*\\b$escapedFactory\\s*\\(');
        if (!namedCtorPattern.hasMatch(sourceText) && !staticPattern.hasMatch(sourceText)) {
          throw StateError('$label: modelFactory "$modelFactory" not found on $symbol in $rawSource');
        }
      }
    } else {
      entryMode = 'factory';
      if (modelFactory != null) {
        throw StateError('$label: browser.modelFactory requires entrySymbol to name a Model class');
      }
      if (symbol.startsWith('_')) {
        throw StateError('$label: entrySymbol "$symbol" must be public');
      }
    }
    final rawHeight = browser['height'];
    final height = rawHeight is num ? rawHeight.toInt() : null;
    result.add(
      _NativeDemoEntry(
        id: id,
        kind: 'tea',
        entryMode: entryMode,
        entrySource: rawSource,
        sourceAbsolute: sourceAbsolute,
        entrySymbol: symbol,
        modelFactory: modelFactory is String ? modelFactory : null,
        frameTick: browser['frameTick'] == true,
        height: height,
      ),
    );
  }
  return result;
}

List<_NativeDemoEntry> _collectRegistryWidgetDemos(String repoRoot, String registryPath) {
  final raw = jsonDecode(File(registryPath).readAsStringSync()) as Map<String, Object?>;
  final entries = raw['entries'] as List<Object?>? ?? const [];
  final result = <_NativeDemoEntry>[];
  final seenIds = <String>{};
  for (var index = 0; index < entries.length; index += 1) {
    final entry = entries[index] as Map<String, Object?>;
    final browser = entry['browser'] as Map<String, Object?>?;
    if (browser == null || browser['supported'] != true || browser['kind'] != 'widgets') continue;
    final label = 'entries[$index] (${entry['slug'] ?? '?'})';
    final id = browser['entryId'];
    if (id is! String) {
      throw StateError('$label: browser.entryId must be a string');
    }
    if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(id)) {
      throw StateError('$label: browser.entryId must match ^[a-z][a-z0-9_]*\$ (got ${jsonEncode(id)})');
    }
    if (!seenIds.add(id)) {
      throw StateError('$label: duplicate browser.entryId "$id"');
    }
    final symbol = browser['entrySymbol'];
    if (symbol is! String || !RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$').hasMatch(symbol)) {
      throw StateError('$label: browser.entrySymbol must be a Dart identifier (got ${jsonEncode(symbol)})');
    }
    if (browser['modelFactory'] != null) {
      throw StateError('$label: browser.modelFactory is only supported for kind "tea"');
    }
    final rawSource = browser['entrySource'];
    if (rawSource is! String) {
      throw StateError('$label: browser.entrySource must be a string');
    }
    final sourceAbsolute = _resolveRegistrySource(repoRoot, rawSource, label);
    final sourceText = File(sourceAbsolute).readAsStringSync();
    if (!RegExp('\\b${_escapeRegExp(symbol)}\\b').hasMatch(sourceText)) {
      throw StateError('$label: entrySymbol "$symbol" not found in $rawSource');
    }
    if (symbol.startsWith('_')) {
      throw StateError('$label: entrySymbol "$symbol" must be public');
    }
    final classHeader = _findDartClassHeader(sourceText, symbol);
    final widgetRootMode = classHeader != null && RegExp(r'\bextends\s+(?:[\w.]+\.)?WidgetApp\b').hasMatch(classHeader)
        ? 'app'
        : 'widget';
    final rawHeight = browser['height'];
    final height = rawHeight is num ? rawHeight.toInt() : null;
    result.add(
      _NativeDemoEntry(
        id: id,
        kind: 'widgets',
        entryMode: 'factory',
        entrySource: rawSource,
        sourceAbsolute: sourceAbsolute,
        entrySymbol: symbol,
        frameTick: browser['frameTick'] == true,
        height: height,
        widgetRootMode: widgetRootMode,
      ),
    );
  }
  return result;
}

List<_NativeDemoEntry> _collectSnippetDemos(String srcDir, _SnippetClassification classification) {
  final result = <_NativeDemoEntry>[];
  for (final snippet in classification.runnable) {
    final id = snippet.snippet.id;
    if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(id)) {
      throw StateError(
        'snippet id ${jsonEncode(id)} for ${snippet.snippet.docPath}:${snippet.snippet.fenceLine} is not a valid demo id',
      );
    }
    final source = snippet.snippet.source;
    result.add(
      _NativeDemoEntry(
        id: id,
        kind: 'tea',
        entryMode: 'class',
        entrySource: snippet.snippet.docPath,
        sourceAbsolute: p.join(srcDir, '$id.dart'),
        entrySymbol: snippet.className,
        modelFactory: snippet.modelFactory,
        frameTick: snippet.frameTick,
        snippetSource: source.endsWith('\n') ? source : '$source\n',
        docPath: snippet.snippet.docPath,
        fenceLine: snippet.snippet.fenceLine,
        fenceIndex: snippet.snippet.fenceIndex,
      ),
    );
  }
  return result;
}

String _wrapperSource({
  required String relativeImport,
  required String constructorCall,
}) {
  return '// GENERATED FILE — DO NOT EDIT.\n'
      '// Regenerated by $_generatorPath from website/scripts/examples.json\n'
      '// and docs/**/*.md dart-full fences.\n'
      '// ignore_for_file: depend_on_referenced_packages, type=lint\n'
      "import 'package:artisanal/tui.dart' show Model;\n\n"
      'import ${_dartString(relativeImport)} as root;\n\n'
      "// Browser-hosted TEA entry wrapper around the demo's public Model class.\n"
      'Model createBrowserModel() => root.$constructorCall;\n';
}

final RegExp _relativeSourceImport = RegExp(
  r'''^\s*(?:import|export|part)\s+(['"])([^'"]+)\1''',
  multiLine: true,
);

/// Returns every repo-relative source file in [entryAbsolute]'s closure of
/// relative imports/exports/parts (package and dart: imports are skipped).
Map<String, String> _collectRelativeSourceClosure(String entryAbsolute, String repoRoot) {
  final result = <String, String>{};
  final visited = <String>{};
  void visit(String absolute) {
    final normalized = p.normalize(p.absolute(absolute));
    if (!visited.add(normalized)) return;
    final relative = p.relative(normalized, from: repoRoot).replaceAll('\\', '/');
    result[relative] = normalized;
    final directory = p.dirname(normalized);
    final source = File(normalized).readAsStringSync();
    for (final match in _relativeSourceImport.allMatches(source)) {
      final uri = match.group(2)!;
      if (uri.startsWith('dart:') || uri.startsWith('package:')) continue;
      if (uri.contains('://') || p.isAbsolute(uri)) continue;
      final target = p.normalize(p.join(directory, uri));
      if (FileSystemEntity.typeSync(target) == FileSystemEntityType.file) {
        visit(target);
      }
    }
  }

  visit(entryAbsolute);
  return result;
}

void _createSourceLink(String linkPath, String targetAbsolutePath, String label) {
  Directory(p.dirname(linkPath)).createSync(recursive: true);
  final target = _posixRelative(p.dirname(linkPath), targetAbsolutePath);
  try {
    Link(linkPath).createSync(target);
  } on FileSystemException catch (error) {
    throw StateError(
      '$label: could not create $linkPath -> $target (${error.message}). '
      'Symlink support is required to expose generated demo sources to lib/.',
    );
  }
}

/// Mirrors a registry demo's relative source closure under
/// `.native-demos/{src,widgets_src}/entry_<id>/<repo-relative path>` so relative
/// imports resolve inside the generated tree.
String _mirrorSourceClosure(
  String srcDir,
  String repoRoot,
  _NativeDemoEntry demo,
) {
  final closure = _collectRelativeSourceClosure(demo.sourceAbsolute, repoRoot);
  final entryDir = p.join(srcDir, 'entry_${demo.id}');
  for (final MapEntry(:key, :value) in closure.entries) {
    final linkPath = p.joinAll(<String>[entryDir, ...key.split('/')]);
    _createSourceLink(linkPath, value, 'native-demos (${demo.id})');
  }
  final entryRel = p.relative(demo.sourceAbsolute, from: repoRoot).replaceAll('\\', '/');
  return 'entry_${demo.id}/$entryRel';
}

String _generateRegistry(
  String outRegistryPath,
  String srcDir,
  String repoRoot,
  List<_NativeDemoEntry> demos,
) {
  Directory(srcDir).createSync(recursive: true);
  final imports = <String>[];
  final idEntries = <String>[];
  final flagEntries = <String>[];
  final cases = <String>[];

  for (final demo in demos) {
    final alias = 'demo_${demo.id}';
    final String importTarget;
    final String callExpression;
    if (demo.entryMode == 'class') {
      final wrapperName = 'demo_${demo.id}.dart';
      final constructorCall = demo.modelFactory != null
          ? '${demo.entrySymbol}.${demo.modelFactory}()'
          : '${demo.entrySymbol}()';
      final wrapperPath = p.join(srcDir, wrapperName);
      final String relSource;
      if (demo.isSnippet) {
        relSource = '${demo.id}.dart';
      } else {
        relSource = _mirrorSourceClosure(srcDir, repoRoot, demo);
      }
      final wrapper = _wrapperSource(relativeImport: relSource, constructorCall: constructorCall);
      File(wrapperPath).writeAsStringSync(wrapper);
      importTarget = '../native_demos_src/$wrapperName';
      callExpression = '$alias.createBrowserModel()';
    } else {
      // Factory-mode entries import the demo source directly (mirrored with
      // its relative closure), without a Model wrapper library.
      final relSource = _mirrorSourceClosure(srcDir, repoRoot, demo);
      importTarget = '../native_demos_src/$relSource';
      callExpression = '$alias.${demo.entrySymbol}()';
    }
    imports.add('import ${_dartString(importTarget)} deferred as $alias;');
    idEntries.add('  ${_dartString(demo.id)},');
    final heightArg = demo.height == null ? '' : ', height: ${demo.height}';
    flagEntries.add(
      '  ${_dartString(demo.id)}: NativeDemoFlags(frameTick: ${demo.frameTick}$heightArg),',
    );
    cases.add(
      '    case ${_dartString(demo.id)}:\n'
      '      await _ensureLoaded(id, $alias.loadLibrary);\n'
      '      return $callExpression;',
    );
  }

  final source =
      '// GENERATED FILE — DO NOT EDIT.\n'
      '// Generated by $_generatorPath from website/scripts/examples.json\n'
      '// and docs/**/*.md dart-full fences.\n'
      '// ignore_for_file: depend_on_referenced_packages, type=lint\n\n'
      "import 'package:artisanal/tui.dart' show Model;\n\n"
      '${imports.join('\n')}\n\n'
      '/// Per-demo flags mirrored from the registry / snippet probe.\n'
      'final class NativeDemoFlags {\n'
      '  const NativeDemoFlags({required this.frameTick, this.height});\n'
      '\n'
      '  final bool frameTick;\n'
      '  final int? height;\n'
      '}\n\n'
      '/// Demo ids served by the native client path instead of the wasm dispatcher.\n'
      'const Set<String> nativeDemoIds = <String>{\n${idEntries.join('\n')}\n};\n\n'
      '/// Registry/snippet flags keyed by native demo id.\n'
      'const Map<String, NativeDemoFlags> nativeDemoFlags = <String, NativeDemoFlags>{\n${flagEntries.join('\n')}\n};\n\n'
      '// Deferred-library load futures mirror `_loaded` in the wasm dispatcher:\n'
      '// cache one load per id, keep model construction fresh per host, and drop\n'
      '// failed loads so Retry can attempt the chunk fetch again.\n'
      'final Map<String, Future<void>> _loaded = <String, Future<void>>{};\n\n'
      'Future<void> _ensureLoaded(String id, Future<void> Function() loader) {\n'
      '  final pending = _loaded[id];\n'
      '  if (pending != null) return pending;\n'
      '  final future = loader();\n'
      '  _loaded[id] = future;\n'
      '  future.then<void>(\n'
      '    (_) {},\n'
      '    onError: (Object _, StackTrace __) {\n'
      '      if (identical(_loaded[id], future)) {\n'
      '        _loaded.remove(id);\n'
      '      }\n'
      '    },\n'
      '  );\n'
      '  return future;\n'
      '}\n\n'
      '/// Clears cached deferred loads (used by the live-demo Retry path).\n'
      'void clearNativeDemoLoadCache() => _loaded.clear();\n\n'
      '/// Loads the deferred library for [id] and constructs a new model instance.\n'
      '///\n'
      '/// Returns null for ids not present in [nativeDemoIds].\n'
      'Future<Model?> createNativeDemoModel(String id) async {\n'
      '  switch (id) {\n${cases.join('\n')}\n'
      '    default:\n'
      '      return null;\n'
      '  }\n'
      '}\n';

  File(outRegistryPath).writeAsStringSync(source);
  return source;
}

String _widgetWrapperSource({
  required String relativeImport,
  required String expression,
}) {
  return '// GENERATED FILE — DO NOT EDIT.\n'
      '// Regenerated by $_generatorPath from website/scripts/examples.json.\n'
      '// ignore_for_file: depend_on_referenced_packages, type=lint\n'
      "import 'package:artisanal_widgets/app.dart' show WidgetApp;\n\n"
      'import ${_dartString(relativeImport)} as root;\n\n'
      "// Browser-hosted widgets entry wrapper around the demo's root widget.\n"
      'WidgetApp createBrowserWidgetApp() => $expression;\n';
}

String _generateWidgetRegistry(
  String outRegistryPath,
  String srcDir,
  String repoRoot,
  List<_NativeDemoEntry> demos,
) {
  Directory(srcDir).createSync(recursive: true);
  final imports = <String>[];
  final idEntries = <String>[];
  final flagEntries = <String>[];
  final cases = <String>[];

  for (final demo in demos) {
    final alias = 'demo_${demo.id}';
    final wrapperName = 'demo_${demo.id}.dart';
    final relSource = _mirrorSourceClosure(srcDir, repoRoot, demo);
    final expression = demo.widgetRootMode == 'app'
        ? 'root.${demo.entrySymbol}()'
        : 'WidgetApp(root.${demo.entrySymbol}())';
    final wrapperPath = p.join(srcDir, wrapperName);
    File(wrapperPath).writeAsStringSync(
      _widgetWrapperSource(relativeImport: relSource, expression: expression),
    );
    final importTarget = '../native_widgets_src/$wrapperName';
    imports.add('import ${_dartString(importTarget)} deferred as $alias;');
    idEntries.add('  ${_dartString(demo.id)},');
    flagEntries.add(
      '  ${_dartString(demo.id)}: NativeWidgetFlags(frameTick: ${demo.frameTick}),',
    );
    cases.add(
      '    case ${_dartString(demo.id)}:\n'
      '      await _ensureLoaded(id, $alias.loadLibrary);\n'
      '      return $alias.createBrowserWidgetApp();',
    );
  }

  final source =
      '// GENERATED FILE — DO NOT EDIT.\n'
      '// Generated by $_generatorPath from website/scripts/examples.json.\n'
      '// ignore_for_file: depend_on_referenced_packages, type=lint\n\n'
      "import 'package:artisanal_widgets/app.dart' show WidgetApp;\n\n"
      '${imports.join('\n')}\n\n'
      '/// Per-demo flags mirrored from the registry.\n'
      'final class NativeWidgetFlags {\n'
      '  const NativeWidgetFlags({required this.frameTick});\n'
      '\n'
      '  final bool frameTick;\n'
      '}\n\n'
      '/// Widget demo ids served by the native client path.\n'
      'const Set<String> nativeWidgetDemoIds = <String>{\n${idEntries.join('\n')}\n};\n\n'
      '/// Registry flags keyed by native widget demo id.\n'
      'const Map<String, NativeWidgetFlags> nativeWidgetFlags = <String, NativeWidgetFlags>{\n${flagEntries.join('\n')}\n};\n\n'
      '// Deferred-library load futures mirror `_loaded` in the wasm dispatcher:\n'
      '// cache one load per id, keep app construction fresh per host, and drop\n'
      '// failed loads so Retry can attempt the chunk fetch again.\n'
      'final Map<String, Future<void>> _loaded = <String, Future<void>>{};\n\n'
      'Future<void> _ensureLoaded(String id, Future<void> Function() loader) {\n'
      '  final pending = _loaded[id];\n'
      '  if (pending != null) return pending;\n'
      '  final future = loader();\n'
      '  _loaded[id] = future;\n'
      '  future.then<void>(\n'
      '    (_) {},\n'
      '    onError: (Object _, StackTrace __) {\n'
      '      if (identical(_loaded[id], future)) {\n'
      '        _loaded.remove(id);\n'
      '      }\n'
      '    },\n'
      '  );\n'
      '  return future;\n'
      '}\n\n'
      '/// Clears cached deferred loads (used by the live-demo Retry path).\n'
      'void clearNativeWidgetLoadCache() => _loaded.clear();\n\n'
      '/// Loads the deferred library for [id] and constructs a fresh [WidgetApp].\n'
      '///\n'
      '/// Returns null for ids not present in [nativeWidgetDemoIds].\n'
      'Future<WidgetApp?> createNativeWidgetApp(String id) async {\n'
      '  switch (id) {\n${cases.join('\n')}\n'
      '    default:\n'
      '      return null;\n'
      '  }\n'
      '}\n';

  File(outRegistryPath).writeAsStringSync(source);
  return source;
}

/// Mirrors [srcDir] into `lib/<bridgeDirName>/` with one file link per
/// generated or source file.
///
/// Dart libraries under `lib/` cannot relative-import files outside `lib/`, so
/// the generated registry imports through these links. Linking files (rather
/// than a directory link) keeps the analyzer/compiler resolving each link to
/// its canonical target while the generated wrappers and real `pkgs/` demo
/// sources stay the single source of truth.
void _installBridge(
  String websitePath,
  String srcDir, {
  required String bridgeDirName,
  required String label,
}) {
  final bridgePath = p.join(websitePath, 'lib', bridgeDirName);
  final bridgeEntity = FileSystemEntity.typeSync(bridgePath, followLinks: false);
  if (bridgeEntity != FileSystemEntityType.notFound) {
    if (bridgeEntity == FileSystemEntityType.link) {
      Link(bridgePath).deleteSync();
    } else {
      Directory(bridgePath).deleteSync(recursive: true);
    }
  }
  final bridge = Directory(bridgePath)..createSync(recursive: true);

  final srcRoot = Directory(srcDir);
  for (final entity in srcRoot.listSync(recursive: true, followLinks: false)) {
    final relative = p.relative(entity.path, from: srcRoot.path);
    final destination = p.join(bridge.path, relative);
    if (entity is Directory) {
      Directory(destination).createSync(recursive: true);
    } else if (entity is Link) {
      final rawTarget = entity.targetSync();
      final resolved = p.normalize(
        p.isAbsolute(rawTarget) ? rawTarget : p.join(p.dirname(entity.path), rawTarget),
      );
      _createSourceLink(destination, resolved, label);
    } else if (entity is File) {
      _createSourceLink(destination, entity.path, label);
    }
  }
}

void _writeManifest({
  required String websitePath,
  required List<_NativeDemoEntry> registryTeaDemos,
  required List<_NativeDemoEntry> registryWidgetDemos,
  required List<_NativeDemoEntry> snippetDemos,
  required _SnippetClassification classification,
  required Map<String, String> excluded,
}) {
  final allRegistryDemos = <_NativeDemoEntry>[...registryTeaDemos, ...registryWidgetDemos];
  final nativeSnippetCount = snippetDemos.where((demo) => !excluded.containsKey(demo.id)).length;
  final nativeCount = allRegistryDemos.where((demo) => !excluded.containsKey(demo.id)).length + nativeSnippetCount;
  final manifest = <String, Object?>{
    'generatedBy': _generatorPath,
    'registry': 'website/scripts/examples.json',
    'demos': [
      for (final demo in [...allRegistryDemos, ...snippetDemos])
        <String, Object?>{
          'id': demo.id,
          'kind': demo.kind,
          'entryMode': demo.entryMode,
          if (demo.kind == 'widgets') 'widgetRootMode': demo.widgetRootMode,
          'entrySource': demo.entrySource,
          'entrySymbol': demo.entrySymbol,
          if (demo.modelFactory != null) 'modelFactory': demo.modelFactory,
          'frameTick': demo.frameTick,
          'native': !excluded.containsKey(demo.id),
        },
    ],
    'native': <String, Object?>{
      'count': nativeCount,
      'tea': registryTeaDemos.where((demo) => !excluded.containsKey(demo.id)).length,
      'widgets': registryWidgetDemos.where((demo) => !excluded.containsKey(demo.id)).length,
      'snippets': nativeSnippetCount,
    },
    'snippets': <String, Object?>{
      'total': classification.runnable.length + classification.staticSnippets.length,
      'runnable': classification.runnable.length,
      'static': classification.staticSnippets.length,
      'compiled': nativeSnippetCount,
      'native': nativeSnippetCount,
      'wasm': 0,
      'staticByReason': classification.staticByReason,
      'runnableDemos': [
        for (final snippet in classification.runnable)
          <String, Object?>{
            'id': snippet.snippet.id,
            'doc': snippet.snippet.docPath,
            'fenceLine': snippet.snippet.fenceLine,
            'fenceIndex': snippet.snippet.fenceIndex,
            'entrySymbol': snippet.className,
            if (snippet.modelFactory != null) 'modelFactory': snippet.modelFactory,
            'frameTick': snippet.frameTick,
          },
      ],
      'excluded': [
        for (final demo in snippetDemos)
          if (excluded.containsKey(demo.id))
            <String, Object?>{
              'id': demo.id,
              'doc': demo.docPath,
              'fenceLine': demo.fenceLine,
              'reason': excluded[demo.id],
            },
      ],
    },
    'chunks': const <Object?>[],
    'files': const <Object?>[],
  };
  final outputDir = Directory(p.join(websitePath, 'static', 'live-demos'));
  if (outputDir.existsSync()) outputDir.deleteSync(recursive: true);
  outputDir.createSync(recursive: true);
  File(
    p.join(outputDir.path, 'manifest.json'),
  ).writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(manifest)}\n');
}

void main(List<String> args) {
  final website = _findWebsiteDir();
  final repoRoot = website.parent.path;
  final registryPath = p.join(website.path, 'scripts', 'examples.json');
  final docsDir = p.join(repoRoot, 'docs');
  final generatedDir = p.join(website.path, '.native-demos');
  final srcDir = p.join(generatedDir, 'src');
  final widgetSrcDir = p.join(generatedDir, 'widgets_src');
  final outRegistry = p.join(website.path, 'lib', 'components', 'native_demos.g.dart');
  final outWidgetRegistry = p.join(website.path, 'lib', 'components', 'native_widgets.g.dart');
  final idsJsonPath = p.join(generatedDir, 'native_ids.json');
  final widgetIdsJsonPath = p.join(generatedDir, 'native_widget_ids.json');

  final errors = <String>[];
  final registryTeaDemos = _collectRegistryTeaDemos(repoRoot, registryPath);
  final registryWidgetDemos = _collectRegistryWidgetDemos(repoRoot, registryPath);
  final classification = _classifyDocsSnippets(docsDir);
  for (final error in classification.errors) {
    errors.add(error);
  }

  final snippetSrcDir = srcDir;
  final snippetDemos = _collectSnippetDemos(snippetSrcDir, classification);
  final allDemos = <_NativeDemoEntry>[...registryTeaDemos, ...registryWidgetDemos, ...snippetDemos];

  // Detect collisions across TEA, widgets, and snippet ids.
  final seen = <String>{};
  for (final demo in allDemos) {
    if (!seen.add(demo.id)) {
      errors.add('duplicate native demo id "${demo.id}"');
    }
  }
  for (final id in excludedNativeDemos.keys) {
    if (!allDemos.any((demo) => demo.id == id && demo.kind != 'widgets')) {
      errors.add('excludedNativeDemos lists unknown TEA demo "$id"');
    }
  }
  for (final id in excludedNativeWidgetDemos.keys) {
    if (!registryWidgetDemos.any((demo) => demo.id == id)) {
      errors.add('excludedNativeWidgetDemos lists unknown widgets demo "$id"');
    }
  }
  if (errors.isNotEmpty) {
    for (final error in errors) {
      stderr.writeln('native-demos: $error');
    }
    stderr.writeln('native-demos: ${errors.length} configuration error(s); refusing to generate.');
    exit(1);
  }

  final nativeTeaDemos = <_NativeDemoEntry>[];
  final nativeWidgetDemos = <_NativeDemoEntry>[];
  final excludedTea = <String, String>{};
  final excludedWidgets = <String, String>{};
  for (final demo in allDemos) {
    final table = demo.kind == 'widgets' ? excludedNativeWidgetDemos : excludedNativeDemos;
    final reason = table[demo.id];
    if (reason != null) {
      if (demo.kind == 'widgets') {
        excludedWidgets[demo.id] = reason;
      } else {
        excludedTea[demo.id] = reason;
      }
      continue;
    }
    if (demo.kind == 'widgets') {
      nativeWidgetDemos.add(demo);
    } else {
      nativeTeaDemos.add(demo);
    }
  }
  final allExcluded = <String, String>{...excludedTea, ...excludedWidgets};

  // Clean generated sources so removed/excluded demos do not linger.
  final srcDirectory = Directory(srcDir);
  if (srcDirectory.existsSync()) srcDirectory.deleteSync(recursive: true);
  srcDirectory.createSync(recursive: true);
  final widgetSrcDirectory = Directory(widgetSrcDir);
  if (widgetSrcDirectory.existsSync()) widgetSrcDirectory.deleteSync(recursive: true);
  widgetSrcDirectory.createSync(recursive: true);
  Directory(p.dirname(outRegistry)).createSync(recursive: true);

  for (final demo in nativeTeaDemos) {
    if (demo.snippetSource != null) {
      File(demo.sourceAbsolute).writeAsStringSync(demo.snippetSource!);
    }
  }

  _generateRegistry(outRegistry, srcDir, repoRoot, nativeTeaDemos);
  _installBridge(
    website.path,
    srcDir,
    bridgeDirName: 'native_demos_src',
    label: 'native-demos',
  );
  _generateWidgetRegistry(outWidgetRegistry, widgetSrcDir, repoRoot, nativeWidgetDemos);
  _installBridge(
    website.path,
    widgetSrcDir,
    bridgeDirName: 'native_widgets_src',
    label: 'native-widget-demos',
  );

  void writeIdsJson(String path, List<_NativeDemoEntry> demos, Map<String, String> excludedMap) {
    final sortedExcluded = {
      for (final key in excludedMap.keys.toList()..sort()) key: excludedMap[key]!,
    };
    final idsPayload = <String, Object?>{
      'native': [for (final demo in demos) demo.id],
      'excluded': sortedExcluded,
    };
    File(path)
      ..createSync(recursive: true)
      ..writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(idsPayload)}\n');
  }

  writeIdsJson(idsJsonPath, nativeTeaDemos, excludedTea);
  writeIdsJson(widgetIdsJsonPath, nativeWidgetDemos, excludedWidgets);
  _writeManifest(
    websitePath: website.path,
    registryTeaDemos: registryTeaDemos,
    registryWidgetDemos: registryWidgetDemos,
    snippetDemos: snippetDemos,
    classification: classification,
    excluded: allExcluded,
  );

  final nativeSnippets = nativeTeaDemos.where((demo) => demo.isSnippet).length;
  final teaRegistryCount = nativeTeaDemos.length - nativeSnippets;
  stdout.writeln(
    '[native-demos] generated $teaRegistryCount native TEA registry + $nativeSnippets snippet demo(s) '
    'and ${nativeWidgetDemos.length} native widget demo(s) '
    '${allExcluded.isEmpty ? '(0 excluded)' : '— ${allExcluded.length} excluded fallback(s) '}'
    '-> ${p.relative(outRegistry, from: website.path)}, ${p.relative(outWidgetRegistry, from: website.path)}',
  );
}
