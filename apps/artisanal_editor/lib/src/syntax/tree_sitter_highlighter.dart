import 'dart:convert' show utf8;

import 'package:artisanal/editor_core.dart'
    show TextDecorationRange, TextDocument, TextUtf8CoordinateIndex;
import 'package:tree_sitter_language_pack/tree_sitter_language_pack.dart'
    as language_pack;

import 'editor_syntax_highlighter.dart';

// RustLib is not exported by the dependency's public barrel. Keep this
// implementation import isolated at the native runtime boundary.
// ignore: implementation_imports
import 'package:tree_sitter_language_pack/src/tree_sitter_language_pack_bridge_generated/frb_generated.dart'
    show RustLib;

/// Tree-sitter highlighting owned by the standalone editor application.
///
/// Grammars are loaded on demand by `tree_sitter_language_pack`; failures are
/// isolated per buffer so Artisanal's built-in highlighter remains a fallback.
final class TreeSitterSyntaxHighlighter implements EditorSyntaxHighlighter {
  TreeSitterSyntaxHighlighter._();

  static bool _initialized = false;

  // Single-entry decoration cache from the last successful highlight.
  // Snapshot into locals at highlight() entry and assign together at
  // exit, so concurrent calls for different buffers can only thrash
  // (miss), never pair one text with another's decorations.
  String? _cachedLanguageId;
  String? _cachedText;
  List<int>? _cachedBytes;
  List<_CachedDecoration> _cachedDecorations = const [];

  /// Initializes the package's native bridge.
  static Future<TreeSitterSyntaxHighlighter> initialize() async {
    if (!_initialized) {
      await RustLib.init();
      _initialized = true;
    }
    return TreeSitterSyntaxHighlighter._();
  }

  /// Drops the single-entry cache, releasing the last buffer's
  /// text, UTF-8 bytes, and decorations. Unconditional and O(1):
  /// the cache holds one entry, so a keyed compare would only add
  /// an O(text) check to save at most one re-highlight.
  void evictCache() {
    _cachedLanguageId = null;
    _cachedText = null;
    _cachedBytes = null;
    _cachedDecorations = const [];
  }

  /// Releases the native bridge after the editor event loop exits.
  static void disposeRuntime() {
    if (!_initialized) return;
    RustLib.dispose();
    _initialized = false;
  }

  @override
  bool supports(String languageId) => languageId != 'text';

  @override
  Future<List<TextDecorationRange>> highlight({
    required String languageId,
    required TextDocument document,
  }) async {
    // Tree-sitter parses the whole document synchronously in the
    // isolate; above ~8MB chars that stalls the UI for seconds on
    // every edit. Degrade to no external decorations (the editor
    // falls back to plain rendering) for very large files.
    // (Length is graphemes; reading .text here would join the
    // whole document just to measure it.)
    if (document.length > 8000000) return const [];
    final text = document.text;

    final cachedLanguageId = _cachedLanguageId;
    final cachedText = _cachedText;
    final cachedBytes = _cachedBytes;
    final cachedDecorations = _cachedDecorations;
    if (cachedLanguageId == languageId && cachedText == text) {
      return [
        for (final d in cachedDecorations)
          TextDecorationRange(
            startOffset: d.startOffset,
            endOffset: d.endOffset,
            styleKey: d.styleKey,
          ),
      ];
    }

    final bytes = utf8.encode(text);
    // Reuse point: first differing byte vs the cached text, backed
    // off to a line start. Line-start backoff keeps the reuse point
    // on a UTF-8 and grapheme boundary, and drops any token or
    // construct spanning the edit from reuse (it is re-walked).
    // Only the prefix is reused: text after the edit is always
    // re-walked, because an edit can change how the suffix parses
    // (an inserted /* turns it into a comment). The prefix cannot
    // change: tree-sitter parses left to right and the bytes there
    // are identical, so decorations in subtrees ending at or before
    // the reuse point are unchanged, grapheme offsets included.
    var reuseEndByte = 0;
    if (cachedLanguageId == languageId && cachedBytes != null) {
      final limit =
          bytes.length < cachedBytes.length ? bytes.length : cachedBytes.length;
      while (reuseEndByte < limit &&
          bytes[reuseEndByte] == cachedBytes[reuseEndByte]) {
        reuseEndByte++;
      }
      while (reuseEndByte > 0 && bytes[reuseEndByte - 1] != 0x0A) {
        reuseEndByte--;
      }
    }

    final parser = await language_pack.getParser(name: languageId);
    final tree = await parser.parse(source: text);
    if (tree == null) return const [];

    final coordinates = TextUtf8CoordinateIndex(document);

    // Every Node accessor is a separate async FFI round-trip, so a
    // strictly sequential walk pays one port hop per accessor per
    // node. Batch instead: fetch kind, child count, and byte range
    // together (the range decides cache reuse and pruning), fetch
    // all child handles together, and visit sibling subtrees
    // concurrently, concatenating in child order. Output order
    // (depth-first pre-order) is unchanged.
    Future<List<_CachedDecoration>> visit(
      language_pack.Node node, [
      String? parentKind,
    ]) async {
      final fetched = await Future.wait<Object?>([
        node.kind(),
        node.childCount(),
        node.byteRange(),
      ]);
      final kind = fetched[0] as String;
      final childCount = fetched[1] as int;
      final range = fetched[2] as language_pack.ByteRange;
      if (reuseEndByte > 0 && range.end <= reuseEndByte) {
        return _cachedSlice(cachedDecorations, range.start, range.end);
      }
      final own = <_CachedDecoration>[];
      final styleKey = treeSitterStyleForNodeKind(kind, parentKind: parentKind);
      if (styleKey != null) {
        own.add(
          _CachedDecoration(
            startByte: range.start,
            endByte: range.end,
            startOffset: coordinates.offsetForByteOffset(range.start),
            endOffset: coordinates.offsetForByteOffset(range.end),
            styleKey: styleKey,
          ),
        );
      }
      if (childCount == 0) return own;
      final children = await Future.wait([
        for (var index = 0; index < childCount; index++)
          node.child(index: index),
      ]);
      final subtrees = await Future.wait([
        for (final child in children)
          if (child != null) visit(child, kind),
      ]);
      for (final subtree in subtrees) {
        own.addAll(subtree);
      }
      return own;
    }

    final decorations = await visit(await tree.rootNode());
    _cachedLanguageId = languageId;
    _cachedText = text;
    _cachedBytes = bytes;
    _cachedDecorations = decorations;
    return List.unmodifiable([
      for (final d in decorations)
        TextDecorationRange(
          startOffset: d.startOffset,
          endOffset: d.endOffset,
          styleKey: d.styleKey,
        ),
    ]);
  }
}

/// A decoration with its byte range, for cache reuse. Sorted by
/// [startByte] (depth-first pre-order emits non-decreasing starts).
final class _CachedDecoration {
  const _CachedDecoration({
    required this.startByte,
    required this.endByte,
    required this.startOffset,
    required this.endOffset,
    required this.styleKey,
  });

  final int startByte;
  final int endByte;
  final int startOffset;
  final int endOffset;
  final String styleKey;
}

/// Cached decorations fully inside `[startByte, endByte]`, via binary
/// search on start byte (the cache is sorted by start byte).
List<_CachedDecoration> _cachedSlice(
  List<_CachedDecoration> cache,
  int startByte,
  int endByte,
) {
  var lo = 0;
  var hi = cache.length;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (cache[mid].startByte < startByte) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return [
    for (var i = lo; i < cache.length && cache[i].endByte <= endByte; i++)
      cache[i],
  ];
}

/// Maps common Tree-sitter node names to CodeEditor's syntax style slots.
String? treeSitterStyleForNodeKind(String kind, {String? parentKind}) {
  final normalized = kind.toLowerCase();
  if (_keywords.contains(normalized)) return 'syntax.keyword';
  if (normalized.contains('number') ||
      normalized.contains('integer') ||
      normalized == 'float' ||
      normalized.contains('float_literal')) {
    return 'syntax.literal.number';
  }
  if (_types.contains(normalized) ||
      normalized.endsWith('_type') ||
      normalized == 'type_identifier') {
    return 'syntax.keyword.type';
  }
  if (normalized.contains('comment')) return 'syntax.comment';
  if (normalized.contains('string') ||
      normalized == 'template_literal' ||
      normalized == 'char_literal') {
    return 'syntax.literal.string';
  }
  if (_constants.contains(normalized)) return 'syntax.name.constant';
  if (normalized.contains('operator')) return 'syntax.operator';
  if (normalized == 'identifier' ||
      normalized == 'property_identifier' ||
      normalized == 'field_identifier') {
    final parent = parentKind?.toLowerCase() ?? '';
    if (parent.contains('class')) return 'syntax.name.class';
    if (parent.contains('function') ||
        parent.contains('method') ||
        parent.contains('constructor')) {
      return 'syntax.name.function';
    }
    if (normalized != 'identifier') return 'syntax.name.attribute';
    return 'syntax.name';
  }
  return null;
}

const _constants = {'false', 'null', 'none', 'nil', 'true', 'undefined'};

const _types = {
  'bool',
  'boolean',
  'byte',
  'char',
  'double',
  'dynamic',
  'float',
  'int',
  'integer',
  'long',
  'num',
  'object',
  'short',
  'string',
  'void',
};

const _keywords = {
  'abstract',
  'and',
  'as',
  'assert',
  'async',
  'await',
  'break',
  'case',
  'catch',
  'class',
  'const',
  'continue',
  'default',
  'def',
  'defer',
  'delete',
  'do',
  'else',
  'enum',
  'export',
  'extends',
  'extension',
  'external',
  'final',
  'finally',
  'for',
  'from',
  'func',
  'function',
  'global',
  'if',
  'implements',
  'import',
  'in',
  'interface',
  'is',
  'lambda',
  'late',
  'let',
  'match',
  'mixin',
  'namespace',
  'new',
  'nonlocal',
  'not',
  'of',
  'operator',
  'or',
  'override',
  'package',
  'pass',
  'private',
  'protected',
  'public',
  'raise',
  'required',
  'return',
  'sealed',
  'static',
  'struct',
  'super',
  'switch',
  'this',
  'throw',
  'trait',
  'try',
  'typedef',
  'typeof',
  'var',
  'while',
  'with',
  'yield',
};
