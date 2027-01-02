import 'dart:typed_data' show Int32List;

import 'package:artisanal/editor_core.dart'
    show FoldKind, FoldRange, TextDocument, TextUtf8CoordinateIndex;
import 'package:artisanal/style.dart' show EllipsisChars;
import 'package:tree_sitter_language_pack/tree_sitter_language_pack.dart'
    as language_pack;

import 'tree_sitter_highlighter.dart';

/// Structural navigation operations over the syntax tree.
enum TreeSitterNav {
  expand,
  shrink,
  parent,
  child,
  nextSibling,
  previousSibling,
}

/// A selected syntax node range in grapheme offsets.
final class TreeSitterNodeRange {
  const TreeSitterNodeRange({
    required this.startOffset,
    required this.endOffset,
    required this.kind,
  });

  final int startOffset;
  final int endOffset;
  final String kind;

  @override
  String toString() => 'TreeSitterNodeRange($kind, $startOffset, $endOffset)';
}

typedef _NodeInfo = ({
  language_pack.Node node,
  String kind,
  int startByte,
  int endByte,
  int parentIndex,
  int childIndex,
  bool isNamed,
  String? fieldName,
});

typedef _ParsedTree = ({
  List<_NodeInfo> nodes,
  TextUtf8CoordinateIndex coordinates,
});

/// Selects syntax-tree nodes around [selectionStart]..[selectionEnd]
/// (grapheme offsets) by navigating parent/child/sibling relations,
/// Helix-style (`Alt+h` expand, `Alt+l` shrink, arrows for siblings).
/// One parsed top-level folds-query pattern: a node pattern plus
/// its attached predicates.
final class _FoldPattern {
  const _FoldPattern(this.node, this.predicates);

  final _FoldNode node;
  final List<_FoldPredicate> predicates;
}

final class _FoldPredicate {
  const _FoldPredicate(this.name, this.args);

  /// E.g. `#eq?`, `#match?`, `#any-of?` (leading `#` included).
  final String name;

  /// Raw argument tokens: `@capture`, `S:<string>`, or bare words.
  final List<String> args;
}

abstract class _FoldNode {
  final List<String> captures = [];
  final List<_FoldPredicate> predicates = [];
  String quantifier = '';
}

/// `(kind child…)` node pattern; `kind == '_'` is the wildcard
/// (`namedWildcard` restricts it to named nodes, i.e. `(_)`).
final class _FoldKindNode extends _FoldNode {
  _FoldKindNode(this.kind, {required this.namedWildcard});

  final String kind;
  final bool namedWildcard;
  final List<_FoldChild> children = [];
}

final class _FoldAltNode extends _FoldNode {
  _FoldAltNode(this.options);

  final List<_FoldNode> options;
}

/// Grouping parentheses around a single inner pattern.
final class _FoldGroupNode extends _FoldNode {
  _FoldGroupNode(this.inner);

  final _FoldNode inner;
}

final class _FoldChild {
  _FoldChild(this.node, {this.field, this.anchorBefore = false});

  final _FoldNode node;
  final String? field;
  final bool anchorBefore;

  /// Set when a `.` follows this child pattern before `)`:
  /// the match must be the last named child.
  bool anchorAfter = false;
}

/// Tokenizer + recursive-descent parser for the folds.scm subset
/// used by bundled/pack queries: node patterns with child
/// patterns, fields, anchors, quantifiers, alternations,
/// grouping, captures, and `(#…)` predicates. Strings tokenize
/// as `S:<content>`; predicate names keep their `?`/`!` suffixes.
final class _FoldQueryParser {
  _FoldQueryParser(this._tokens);

  factory _FoldQueryParser.parse(String query) =>
      _FoldQueryParser(_tokenize(query));

  final List<String> _tokens;
  var _pos = 0;

  static List<_FoldPattern> parseAll(String query) =>
      _FoldQueryParser.parse(query)._parseAll();

  static List<String> _tokenize(String query) {
    final tokens = <String>[];
    var i = 0;
    while (i < query.length) {
      final ch = query[i];
      if (ch == ';') {
        while (i < query.length && query[i] != '\n') {
          i++;
        }
        continue;
      }
      if (ch == '"') {
        final buf = StringBuffer();
        var j = i + 1;
        while (j < query.length && query[j] != '"') {
          if (query[j] == '\\' && j + 1 < query.length) {
            final escaped = query[j + 1];
            buf.write(switch (escaped) {
              'n' => '\n',
              't' => '\t',
              'r' => '\r',
              _ => escaped,
            });
            j += 2;
          } else {
            buf.write(query[j]);
            j++;
          }
        }
        tokens.add('S:${buf.toString()}');
        i = j + 1;
        continue;
      }
      if ('()[]:?*+.'.contains(ch)) {
        tokens.add(ch);
        i++;
        continue;
      }
      if (ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r') {
        i++;
        continue;
      }
      if (ch == '#') {
        var j = i;
        while (j < query.length && !' \t\n\r()[]'.contains(query[j])) {
          j++;
        }
        tokens.add(query.substring(i, j));
        i = j;
        continue;
      }
      var j = i;
      while (j < query.length && !' \t\n\r()[]:;"?*+.'.contains(query[j])) {
        j++;
      }
      if (j == i) {
        i++;
        continue;
      }
      tokens.add(query.substring(i, j));
      i = j;
    }
    return tokens;
  }

  String? get _peek => _pos < _tokens.length ? _tokens[_pos] : null;
  String? _peekAt(int n) =>
      _pos + n < _tokens.length ? _tokens[_pos + n] : null;
  String? _next() => _pos < _tokens.length ? _tokens[_pos++] : null;

  List<_FoldPattern> _parseAll() {
    final patterns = <_FoldPattern>[];
    while (_pos < _tokens.length) {
      final node = _parseNode();
      if (node == null) break;
      patterns.add(
        _FoldPattern(node, [...node.predicates, ..._parsePredicates()]),
      );
    }
    return patterns;
  }

  List<_FoldPredicate> _parsePredicates() {
    final out = <_FoldPredicate>[];
    while (_peek == '(' && (_peekAt(1)?.startsWith('#') ?? false)) {
      _next(); // (
      final name = _next() ?? '';
      final args = <String>[];
      while (_peek != null && _peek != ')') {
        args.add(_next()!);
      }
      _next(); // )
      out.add(_FoldPredicate(name, args));
    }
    return out;
  }

  _FoldNode? _parseNode() {
    final tok = _peek;
    if (tok == null) return null;
    final _FoldNode node;
    if (tok == '(') {
      final after = _peekAt(1);
      if (after == '(' || after == '[') {
        _next(); // (
        final inner = _parseNode();
        if (inner == null) return null;
        node = _FoldGroupNode(inner);
        // Predicates may appear inside the group parens, e.g.
        // `([ (block) ] @fold (#trim! @fold))`.
        node.predicates.addAll(_parsePredicates());
        if (_peek == ')') _next();
      } else {
        _next(); // (
        final kindTok = _next() ?? '';
        final kind = kindTok.startsWith('S:') ? kindTok.substring(2) : kindTok;
        final kindNode = _FoldKindNode(kind, namedWildcard: kind == '_');
        while (_peek != null && _peek != ')') {
          if (_peek == '(' && (_peekAt(1)?.startsWith('#') ?? false)) {
            kindNode.predicates.addAll(_parsePredicates());
          } else {
            final child = _parseChild();
            if (child != null) {
              kindNode.children.add(child);
              // Trailing anchor: `.` before the closing paren
              // requires this child to match the last named child.
              if (_peek == '.' && _peekAt(1) == ')') {
                _next();
                child.anchorAfter = true;
              }
            }
          }
        }
        _next(); // )
        node = kindNode;
      }
    } else if (tok == '[') {
      _next();
      final alt = _FoldAltNode([]);
      while (_peek != null && _peek != ']') {
        final option = _parseNode();
        if (option != null) alt.options.add(option);
      }
      _next(); // ]
      node = alt;
    } else if (tok == '_') {
      _next();
      node = _FoldKindNode('_', namedWildcard: false);
    } else if (tok.startsWith('S:')) {
      _next();
      node = _FoldKindNode(tok.substring(2), namedWildcard: false);
    } else {
      _next();
      return null;
    }
    // Captures and quantifier, in either order.
    var scanning = true;
    while (scanning) {
      final t = _peek;
      if (t != null && t.startsWith('@')) {
        node.captures.add(t.substring(1));
        _next();
      } else if (t == '?' || t == '*' || t == '+') {
        node.quantifier = t!;
        _next();
      } else {
        scanning = false;
      }
    }
    return node;
  }

  _FoldChild? _parseChild() {
    var anchorBefore = false;
    if (_peek == '.') {
      _next();
      anchorBefore = true;
    }
    String? field;
    final ahead = _peekAt(1);
    final head = _peek;
    if (ahead == ':' &&
        head != null &&
        head != '(' &&
        head != '[' &&
        head != ')' &&
        head != ']' &&
        !head.startsWith('@')) {
      field = _next();
      _next(); // :
    }
    final node = _parseNode();
    if (node == null) return null;
    return _FoldChild(node, field: field, anchorBefore: anchorBefore);
  }
}

/// Matches parsed fold patterns against one parse tree. Child
/// patterns match as an ordered subsequence (anchors restrict to
/// the next named sibling); `?`/`*` quantifiers backtrack, `+`
/// is treated as a single required match. Predicates support
/// eq/match/any-of families; unknown ones (`#set!`, `#strip!`,
/// `#is?`, …) are ignored.
final class _FoldMatcher {
  _FoldMatcher(this._parsed, this._document) {
    final count = _parsed.nodes.length;
    _firstChild = Int32List(count)..fillRange(0, count, -1);
    _nextSibling = Int32List(count)..fillRange(0, count, -1);
    // Reverse head-insertion keeps children in document order.
    for (var i = count - 1; i >= 0; i--) {
      final parent = _parsed.nodes[i].parentIndex;
      if (parent >= 0) {
        _nextSibling[i] = _firstChild[parent];
        _firstChild[parent] = i;
      }
    }
  }

  final _ParsedTree _parsed;
  final TextDocument _document;

  /// Flat sibling linked lists (`-1` when absent): first child
  /// per node and next sibling per node. Two allocations total,
  /// replacing a map with one growable list per parent.
  late final Int32List _firstChild;
  late final Int32List _nextSibling;

  List<_NodeInfo> get _nodes => _parsed.nodes;

  String _textOf(int idx) {
    final info = _nodes[idx];
    final coordinates = _parsed.coordinates;
    return _document.text.substring(
      coordinates.offsetForByteOffset(info.startByte),
      coordinates.offsetForByteOffset(info.endByte),
    );
  }

  String _argText(String arg, Map<String, List<int>> bindings) {
    if (arg.startsWith('@')) {
      final list = bindings[arg.substring(1)];
      return list == null || list.isEmpty ? '' : _textOf(list.first);
    }
    return arg.startsWith('S:') ? arg.substring(2) : arg;
  }

  bool predicatesPass(
    List<_FoldPredicate> predicates,
    Map<String, List<int>> bindings,
  ) {
    final stripped = <String>{};

    String argText(String arg) {
      if (arg.startsWith('@') && stripped.contains(arg.substring(1))) {
        return _argText(arg, bindings).trim();
      }
      return _argText(arg, bindings);
    }

    bool hasKindDescendant(int idx, String kind, {required bool directOnly}) {
      var current = _firstChild[idx];
      while (current != -1) {
        if (_nodes[current].kind == kind) return true;
        if (directOnly) {
          current = _nextSibling[current];
        } else if (_firstChild[current] != -1) {
          current = _firstChild[current];
        } else {
          // Preorder successor without a stack: climb until an
          // ancestor strictly below idx has a next sibling;
          // reaching idx ends the walk.
          var node = current;
          current = -1;
          while (node != idx) {
            final sibling = _nextSibling[node];
            if (sibling != -1) {
              current = sibling;
              break;
            }
            node = _nodes[node].parentIndex;
          }
        }
      }
      return false;
    }

    for (final predicate in predicates) {
      final args = predicate.args;
      if (args.isEmpty) continue;
      final first = args[0];
      bool anyMatch(bool Function(String text) test) {
        final bound =
            bindings[first.startsWith('@') ? first.substring(1) : first];
        if (bound == null || bound.isEmpty) {
          return !predicate.name.contains('not');
        }
        return bound.any((i) => test(_textOf(i)));
      }

      bool regexMatches(String text, String pattern) {
        try {
          return RegExp(pattern).hasMatch(text);
        } on FormatException {
          return false;
        }
      }

      // #is?/#has? accept either (kind, @capture) or
      // (@capture, kind) argument order.
      (String, String)? kindAndCapture() {
        if (args.length < 2) return null;
        String unquote(String token) =>
            token.startsWith('S:') ? token.substring(2) : token;
        return first.startsWith('@')
            ? (unquote(args[1]), first.substring(1))
            : (
                unquote(first),
                args[1].startsWith('@') ? args[1].substring(1) : args[1],
              );
      }

      final firstText = argText(first);
      switch (predicate.name) {
        case '#eq?':
          if (args.length > 1 && firstText != argText(args[1])) {
            return false;
          }
        case '#not-eq?':
          if (args.length > 1 && firstText == argText(args[1])) {
            return false;
          }
        case '#match?':
          if (args.length > 1 && !regexMatches(firstText, argText(args[1]))) {
            return false;
          }
        case '#not-match?':
          if (args.length > 1 && regexMatches(firstText, argText(args[1]))) {
            return false;
          }
        case '#any-of?':
          if (!args.skip(1).any((a) => argText(a) == firstText)) {
            return false;
          }
        case '#any-match?':
          if (args.length > 1 &&
              !anyMatch((text) => regexMatches(text, argText(args[1])))) {
            return false;
          }
        case '#not-any-match?':
          if (args.length > 1 &&
              anyMatch((text) => regexMatches(text, argText(args[1])))) {
            return false;
          }
        case '#any-eq?':
          if (!anyMatch(
            (text) => args.skip(1).any((a) => argText(a) == text),
          )) {
            return false;
          }
        case '#not-any-eq?':
          if (anyMatch((text) => args.skip(1).any((a) => argText(a) == text))) {
            return false;
          }
        case '#strip!':
          for (final arg in args) {
            if (arg.startsWith('@')) stripped.add(arg.substring(1));
          }
        case '#set!':
          break; // Metadata only; no matching effect.
        case '#is?' || '#is-not?':
          final kc = kindAndCapture();
          if (kc != null) {
            final (kind, capture) = kc;
            final bound = bindings[capture] ?? const [];
            final matches = bound.any((i) => _nodes[i].kind == kind);
            if (predicate.name == '#is?' ? !matches : matches) {
              return false;
            }
          }
        case '#has?' || '#has-child?':
          final kc = kindAndCapture();
          if (kc != null) {
            final (kind, capture) = kc;
            final bound = bindings[capture] ?? const [];
            final found = bound.any(
              (i) => hasKindDescendant(
                i,
                kind,
                directOnly: predicate.name == '#has-child?',
              ),
            );
            if (!found) return false;
          }
        default:
          break; // Unknown predicates are ignored.
      }
    }
    return true;
  }

  Map<String, List<int>> _snapshot(Map<String, List<int>> bindings) => {
    for (final entry in bindings.entries) entry.key: [...entry.value],
  };

  void _restore(
    Map<String, List<int>> bindings,
    Map<String, List<int>> snapshot,
  ) {
    bindings
      ..clear()
      ..addAll(snapshot);
  }

  void _addCaptures(
    List<String> captures,
    int idx,
    Map<String, List<int>> bindings,
  ) {
    for (final capture in captures) {
      (bindings[capture] ??= []).add(idx);
    }
  }

  bool match(_FoldNode node, int idx, Map<String, List<int>> bindings) {
    switch (node) {
      case _FoldAltNode(:final options, :final captures):
        for (final option in options) {
          final snapshot = _snapshot(bindings);
          if (match(option, idx, bindings)) {
            _addCaptures(captures, idx, bindings);
            return true;
          }
          _restore(bindings, snapshot);
        }
        return false;
      case _FoldGroupNode(:final inner, :final captures):
        if (!match(inner, idx, bindings)) return false;
        _addCaptures(captures, idx, bindings);
        return true;
      case _FoldKindNode(
        :final kind,
        :final namedWildcard,
        :final children,
        :final captures,
      ):
        final info = _nodes[idx];
        final kindMatches = kind == '_'
            ? (namedWildcard ? info.isNamed : true)
            : info.kind == kind;
        if (!kindMatches) return false;
        if (!_matchChildren(children, 0, idx, _firstChild[idx], bindings)) {
          return false;
        }
        _addCaptures(captures, idx, bindings);
        return true;
    }
    return false;
  }

  /// [startChild] is the child node index where the search
  /// resumes (`-1` for none); advancing means passing the
  /// candidate's next sibling, not a numeric position.
  bool _matchChildren(
    List<_FoldChild> patterns,
    int pi,
    int parentIndex,
    int startChild,
    Map<String, List<int>> bindings, {
    bool consumedQuantified = false,
  }) {
    if (pi >= patterns.length) return true;
    final pattern = patterns[pi];
    final quantifier = pattern.node.quantifier;

    Iterable<int> candidates() sync* {
      bool fieldOk(int child) =>
          pattern.field == null || _nodes[child].fieldName == pattern.field;
      if (pattern.anchorAfter && pi == patterns.length - 1) {
        // Trailing anchor: the last child overall (anonymous
        // patterns), then the last named child.
        if (startChild != -1) {
          var lastNamed = -1;
          var lastOverall = -1;
          for (var c = startChild; c != -1; c = _nextSibling[c]) {
            lastOverall = c;
            if (_nodes[c].isNamed) lastNamed = c;
          }
          if (fieldOk(lastOverall)) yield lastOverall;
          if (lastNamed != -1 &&
              lastNamed != lastOverall &&
              fieldOk(lastNamed)) {
            yield lastNamed;
          }
        }
        return;
      }
      if (pattern.anchorBefore) {
        // Anchor adjacency: the exact next child (for anonymous
        // token patterns), then the next named sibling.
        final exact = pi == 0 ? _firstChild[parentIndex] : startChild;
        final namedSearch = pi == 0 ? _firstChild[parentIndex] : startChild;
        if (exact != -1 && fieldOk(exact)) yield exact;
        for (var c = namedSearch; c != -1; c = _nextSibling[c]) {
          if (_nodes[c].isNamed) {
            if (c != exact && fieldOk(c)) yield c;
            return;
          }
        }
        return;
      }
      for (var c = startChild; c != -1; c = _nextSibling[c]) {
        if (pattern.field != null && _nodes[c].fieldName != pattern.field) {
          continue;
        }
        yield c;
      }
    }

    if (quantifier == '*' || quantifier == '+') {
      // Greedy with backtracking: consume one, retry the same
      // pattern (now satisfiable), and only advance once the
      // remainder also matches. `*` may advance with zero
      // consumed; `+` requires at least one.
      for (final child in candidates()) {
        final snapshot = _snapshot(bindings);
        if (match(pattern.node, child, bindings) &&
            _matchChildren(
              patterns,
              pi,
              parentIndex,
              _nextSibling[child],
              bindings,
              consumedQuantified: true,
            )) {
          return true;
        }
        _restore(bindings, snapshot);
      }
      if (quantifier == '*' || consumedQuantified) {
        return _matchChildren(
          patterns,
          pi + 1,
          parentIndex,
          startChild,
          bindings,
        );
      }
      return false;
    }

    for (final child in candidates()) {
      final snapshot = _snapshot(bindings);
      if (match(pattern.node, child, bindings) &&
          _matchChildren(
            patterns,
            pi + 1,
            parentIndex,
            _nextSibling[child],
            bindings,
          )) {
        return true;
      }
      _restore(bindings, snapshot);
    }
    if (quantifier == '?') {
      return _matchChildren(
        patterns,
        pi + 1,
        parentIndex,
        startChild,
        bindings,
      );
    }
    return false;
  }
}

final class TreeSitterNavigator {
  TreeSitterNavigator._();

  static TreeSitterNavigator? _instance;
  static bool _initialized = false;

  // Single-entry folds memo, keyed like the parsed-tree cache
  // below (see [_cacheKeyMatches]). Kept beside that cache: a memo
  // hit skips the coordinate-index rebuild and the whole fold-query
  // matcher walk a parse-cache hit still pays. Only successful
  // parses are stored.
  String? _foldsMemoLanguageId;
  String? _foldsMemoText;
  int _foldsMemoTextLength = -1;
  List<FoldRange>? _foldsMemoFolds;

  // Single-entry parsed-tree cache, keyed like the folds memo.
  // Only the node list is cached: coordinates are per-document
  // (TextUtf8CoordinateIndex(document)) and rebuilt on a hit,
  // which is cheap next to a full re-traversal. Only successful
  // parses are stored; a null parse clears the entry.
  String? _treeCacheLanguageId;
  String? _treeCacheText;
  int _treeCacheTextLength = -1;
  List<_NodeInfo>? _treeCacheNodes;

  /// Whether a single-entry text cache matches [languageId]+[text].
  /// Identical instance is the fast path. Content equality is the
  /// fallback: a fresh TextDocument wrapper around a large
  /// (>8192 char) string materializes a new joined string on
  /// every call (measured: identical(wrapper.text, source) is
  /// false), so identity alone would never hit in the workspace
  /// flow. Equal content folds/parses identically, and the length
  /// check rejects most misses before the compare.
  static bool _cacheKeyMatches(
    String? cachedLanguageId,
    String? cachedText,
    int cachedLength,
    String languageId,
    String text,
  ) =>
      cachedText != null &&
      cachedLanguageId == languageId &&
      cachedLength == text.length &&
      (identical(cachedText, text) || cachedText == text);

  /// Drops both single-entry caches (parsed tree and folds memo),
  /// releasing the last buffer's text and node/fold lists.
  /// Unconditional and O(1); see the highlighter's `evictCache`.
  void evictCaches() {
    _foldsMemoLanguageId = null;
    _foldsMemoText = null;
    _foldsMemoTextLength = -1;
    _foldsMemoFolds = null;
    _clearTreeCache();
  }

  /// Evicts the shared instance's caches, if one was initialized.
  /// Lets workspace close drop the pins without holding a navigator.
  static void evictSharedCaches() => _instance?.evictCaches();

  /// Returns a navigator, initializing the native bridge once.
  static Future<TreeSitterNavigator> initialize() async {
    if (!_initialized) {
      // Initializes the shared native bridge (guarded there).
      await TreeSitterSyntaxHighlighter.initialize();
      _initialized = true;
    }
    return _instance ??= TreeSitterNavigator._();
  }

  /// Whether [kind] denotes a callable declaration node
  /// (function/method signature or declaration) across grammars.
  static bool isCallableDeclarationKind(String kind) =>
      (kind.contains('function') || kind.contains('method')) &&
      !kind.contains('body') &&
      !kind.contains('parameter') &&
      !kind.contains('formal');

  /// Whether [kind] denotes a brace block node (`block`,
  /// `switch_block`, C `compound_statement`, …) across grammars,
  /// for `]o`/`[o`-style block motions.
  static bool isBlockNodeKind(String kind) =>
      kind.contains('block') || kind == 'compound_statement';

  /// Finds the next (or previous) node whose kind satisfies
  /// [matches] relative to [fromOffset] (grapheme offset), used
  /// for `]m`/`[m`-style motions. Returns the node's full range.
  Future<TreeSitterNodeRange?> findNamed({
    required String languageId,
    required TextDocument document,
    required int fromOffset,
    required bool forward,
    required bool Function(String kind) matches,
  }) async {
    final parsed = await _parseTree(languageId, document);
    if (parsed == null) return null;
    final coordinates = parsed.coordinates;
    final found = <TreeSitterNodeRange>[
      for (final info in parsed.nodes)
        if (matches(info.kind))
          TreeSitterNodeRange(
            startOffset: coordinates.offsetForByteOffset(info.startByte),
            endOffset: coordinates.offsetForByteOffset(info.endByte),
            kind: info.kind,
          ),
    ]..sort((a, b) => a.startOffset.compareTo(b.startOffset));
    if (forward) {
      for (final range in found) {
        if (range.startOffset > fromOffset) return range;
      }
      return null;
    }
    TreeSitterNodeRange? best;
    for (final range in found) {
      if (range.startOffset < fromOffset) best = range;
    }
    return best;
  }

  /// All nodes whose kind satisfies [matches], in document order.
  /// Used by structural substitute (`:tssub <kind> <text>`).
  Future<List<TreeSitterNodeRange>> nodesOfKind({
    required String languageId,
    required TextDocument document,
    required bool Function(String kind) matches,
  }) async {
    final parsed = await _parseTree(languageId, document);
    if (parsed == null) return const [];
    final coordinates = parsed.coordinates;
    return [
      for (final info in parsed.nodes)
        if (matches(info.kind))
          TreeSitterNodeRange(
            startOffset: coordinates.offsetForByteOffset(info.startByte),
            endOffset: coordinates.offsetForByteOffset(info.endByte),
            kind: info.kind,
          ),
    ];
  }

  /// Indented S-expression-ish rendering of the smallest subtree
  /// spanning the selection (Helix `:tree-sitter-subtree`).
  /// Returns null when there is no tree/selection node.
  Future<String?> describeSubtree({
    required String languageId,
    required TextDocument document,
    required int selectionStart,
    required int selectionEnd,
  }) async {
    final parsed = await _parseTree(languageId, document);
    if (parsed == null) return null;
    final coordinates = parsed.coordinates;
    final nodes = parsed.nodes;
    int startOf(_NodeInfo info) =>
        coordinates.offsetForByteOffset(info.startByte);
    int endOf(_NodeInfo info) => coordinates.offsetForByteOffset(info.endByte);

    int? anchor;
    var bestSpan = 1 << 62;
    for (var i = 0; i < nodes.length; i++) {
      final s = startOf(nodes[i]);
      final e = endOf(nodes[i]);
      if (s <= selectionStart && e >= selectionEnd) {
        final span = nodes[i].endByte - nodes[i].startByte;
        if (span < bestSpan) {
          bestSpan = span;
          anchor = i;
        }
      }
    }
    if (anchor == null) return null;

    final childrenOf = <int, List<int>>{};
    for (var i = 0; i < nodes.length; i++) {
      childrenOf.putIfAbsent(nodes[i].parentIndex, () => []).add(i);
    }

    final lines = <String>[];
    void describe(int index, int depth) {
      if (lines.length >= 14) return;
      final info = nodes[index];
      final children = childrenOf[index] ?? const <int>[];
      final text = document.text
          .substring(startOf(info), endOf(info))
          .replaceAll('\n', '\\n');
      final shown = text.length > 24
          ? '${text.substring(0, 24)}${EllipsisChars.horizontal}'
          : text;
      lines.add(
        depth == 0
            ? '${info.kind} "$shown"'
            : '${'  ' * depth}${info.kind} "$shown"',
      );
      for (final child in children) {
        describe(child, depth + 1);
      }
    }

    describe(anchor, 0);
    if (lines.length >= 14) lines.add(EllipsisChars.horizontal);
    return lines.join('\n');
  }

  /// Node kinds that fold as bodies in most grammars, plus any
  /// kind containing `block` (e.g. `switch_block`).
  static const _foldableKinds = {
    'compound_statement',
    'function_declaration',
    'function_definition',
    'function_signature',
    'method_declaration',
    'method_definition',
    'class_declaration',
    'class_definition',
    'interface_declaration',
    'enum_declaration',
    'extension_declaration',
    'mixin_declaration',
    'if_statement',
    'else_clause',
    'for_statement',
    'while_statement',
    'do_statement',
    'try_statement',
    'catch_clause',
    'switch_statement',
    'struct_specifier',
    'field_declaration_list',
    'declaration_list',
  };

  static bool isFoldableNodeKind(String kind) =>
      _foldableKinds.contains(kind) || kind.contains('block');

  /// Bundled `folds.scm` queries vendored from nvim-treesitter
  /// (`queries/<lang>/folds.scm` at master, MIT licensed), with
  /// `; inherits:` chains resolved (javascript/typescript from
  /// ecma, php from php_only, cpp from c). The language pack
  /// bundles folds queries for almost no languages (Swift is the
  /// probed exception), so these are evaluated by
  /// [_FoldQueryParser]/[_FoldMatcher] below.
  static const _bundledFoldQueries = <String, String>{
    'dart': r'''[
  (class_definition)
  (enum_declaration)
  (extension_declaration)
  (arguments)
  (function_body)
  (block)
  (switch_block)
  (list_literal)
  (set_or_map_literal)
  (string_literal)
  (import_or_export)+
] @fold''',
    'python': r'''[
  (function_definition)
  (class_definition)
  (while_statement)
  (for_statement)
  (if_statement)
  (with_statement)
  (try_statement)
  (match_statement)
  (import_from_statement)
  (parameters)
  (argument_list)
  (parenthesized_expression)
  (generator_expression)
  (list_comprehension)
  (set_comprehension)
  (dictionary_comprehension)
  (tuple)
  (list)
  (set)
  (dictionary)
  (string)
] @fold

[
  (import_statement)
  (import_from_statement)
]+ @fold''',
    'rust': r'''[
  (mod_item)
  (foreign_mod_item)
  (function_item)
  (struct_item)
  (trait_item)
  (enum_item)
  (impl_item)
  (type_item)
  (union_item)
  (const_item)
  (let_declaration)
  (loop_expression)
  (for_expression)
  (while_expression)
  (if_expression)
  (match_expression)
  (call_expression)
  (array_expression)
  (macro_definition)
  (macro_invocation)
  (attribute_item)
  (block)
  (use_declaration)+
] @fold''',
    'c': r'''[
  (for_statement)
  (if_statement)
  (while_statement)
  (do_statement)
  (switch_statement)
  (case_statement)
  (function_definition)
  (struct_specifier)
  (enum_specifier)
  (comment)
  (preproc_if)
  (preproc_elif)
  (preproc_else)
  (preproc_ifdef)
  (preproc_function_def)
  (initializer_list)
  (gnu_asm_expression)
  (preproc_include)+
] @fold

(compound_statement
  (compound_statement) @fold)''',
    'go': r'''[
  (const_declaration)
  (expression_switch_statement)
  (expression_case)
  (default_case)
  (type_switch_statement)
  (type_case)
  (for_statement)
  (func_literal)
  (function_declaration)
  (if_statement)
  (import_declaration)
  (method_declaration)
  (type_declaration)
  (var_declaration)
  (composite_literal)
  (literal_element)
  (block)
] @fold''',
    'java': r'''[
  (block)
  (class_body)
  (constructor_declaration)
  (argument_list)
  (annotation_argument_list)
  (import_declaration)+
] @fold''',
    'javascript': r'''[
  (arguments)
  (for_in_statement)
  (for_statement)
  (while_statement)
  (arrow_function)
  (function_expression)
  (function_declaration)
  (class_declaration)
  (method_definition)
  (do_statement)
  (with_statement)
  (switch_statement)
  (switch_case)
  (switch_default)
  (import_statement)+
  (if_statement)
  (try_statement)
  (catch_clause)
  (array)
  (object)
  (generator_function)
  (generator_function_declaration)
] @fold
(jsx_element) @fold''',
    'cpp': r'''[
  (for_statement)
  (if_statement)
  (while_statement)
  (do_statement)
  (switch_statement)
  (case_statement)
  (function_definition)
  (struct_specifier)
  (enum_specifier)
  (comment)
  (preproc_if)
  (preproc_elif)
  (preproc_else)
  (preproc_ifdef)
  (preproc_function_def)
  (initializer_list)
  (gnu_asm_expression)
  (preproc_include)+
] @fold

(compound_statement
  (compound_statement) @fold)
; inherits: c

[
  (for_range_loop)
  (class_specifier)
  (field_declaration
    type: (enum_specifier)
    default_value: (initializer_list))
  (template_declaration)
  (namespace_definition)
  (try_statement)
  (catch_clause)
  (lambda_expression)
] @fold''',
    'ruby': r'''[
  (method)
  (singleton_method)
  (class)
  (module)
  (if)
  (else)
  (case)
  (do_block)
  (singleton_class)
  (lambda)
] @fold''',
    'lua': r'''[
  (do_statement)
  (while_statement)
  (repeat_statement)
  (if_statement)
  (for_statement)
  (function_declaration)
  (function_definition)
  (parameters)
  (arguments)
  (table_constructor)
] @fold''',
    'kotlin': r'''[
  (import_list)
  (when_expression)
  (control_structure_body)
  (lambda_literal)
  (function_body)
  (primary_constructor)
  (secondary_constructor)
  (anonymous_initializer)
  (class_body)
  (enum_class_body)
  (interpolated_expression)
] @fold''',
    'php': r'''[
  (if_statement)
  (switch_statement)
  (while_statement)
  (do_statement)
  (for_statement)
  (foreach_statement)
  (try_statement)
  (function_definition)
  (class_declaration)
  (interface_declaration)
  (trait_declaration)
  (enum_declaration)
  (function_static_declaration)
  (method_declaration)
  (namespace_use_declaration)+
] @fold''',
    'scala': r'''(call_expression
  (block) @fold)

[
  (class_definition)
  (trait_definition)
  (object_definition)
  (function_definition)
  (val_definition)
  (import_declaration)
  (while_expression)
  (do_while_expression)
  (for_expression)
  (try_expression)
  (match_expression)
] @fold''',
    'typescript': r'''[
  (arguments)
  (for_in_statement)
  (for_statement)
  (while_statement)
  (arrow_function)
  (function_expression)
  (function_declaration)
  (class_declaration)
  (method_definition)
  (do_statement)
  (with_statement)
  (switch_statement)
  (switch_case)
  (switch_default)
  (import_statement)+
  (if_statement)
  (try_statement)
  (catch_clause)
  (array)
  (object)
  (generator_function)
  (generator_function_declaration)
] @fold
; inherits: ecma

[
  (interface_declaration)
  (internal_module)
  (type_alias_declaration)
  (enum_declaration)
] @fold''',
    'bash': r'''[
  (function_definition)
  (if_statement)
  (case_statement)
  (for_statement)
  (while_statement)
  (c_style_for_statement)
  (heredoc_redirect)
] @fold''',
    'html': r'''[
  (element)
  (style_element)
  (script_element)
] @fold''',
    'css': r'''[
  ; top-level block statements from https://github.com/tree-sitter/tree-sitter-css/blob/master/grammar.js
  ; note: (block) is not used due to unideal behavior when node before block node spans multiple lines
  (rule_set)
  (at_rule)
  (supports_statement)
  (media_statement)
  (keyframe_block)
  (import_statement)+
] @fold''',
    'json': r'''[
  (pair)
  (object)
  (array)
] @fold''',
    'yaml': r'''[
  (block_mapping_pair)
  (block_sequence_item)
] @fold''',
    'markdown': r'''([
  (fenced_code_block)
  (indented_code_block)
  (list_item
    (list))
  (section)
] @fold
  (#trim! @fold))

(section
  (list) @fold
  (#trim! @fold))''',
    'toml': r'''[
  (table)
  (array)
  (table_array_element)
] @fold''',
  };

  static final Map<String, Future<String?>> _foldQueryTextCache = {};

  /// The language pack's bundled `folds.scm` text for
  /// [languageId], or null when the pack bundles none. Cached.
  Future<String?> _foldQueryText(String languageId) {
    return _foldQueryTextCache.putIfAbsent(languageId, () async {
      try {
        return await language_pack.getFoldsQuery(language: languageId);
      } catch (_) {
        return null;
      }
    });
  }

  /// Extracts the node kinds captured `@fold` from a `folds.scm`
  /// query text. This is a deliberately small subset of the query
  /// language: `(kind …) @fold` captures that kind, and
  /// `[(kind…) …] @fold` captures every alternative kind inside
  /// the bracket group. Child patterns, anchors, and predicates
  /// are ignored, so kinds are applied wherever they appear.
  /// Exposed for tests.
  static Set<String> foldKindsFromQuery(String query) {
    // Tokenize: parens/brackets, @captures, words, string literals.
    final tokens = <String>[];
    var i = 0;
    while (i < query.length) {
      final ch = query[i];
      if (ch == ';') {
        while (i < query.length && query[i] != '\n') {
          i++;
        }
        continue;
      }
      if (ch == '"') {
        var j = i + 1;
        while (j < query.length && query[j] != '"') {
          if (query[j] == '\\') j++;
          j++;
        }
        tokens.add('""');
        i = j + 1;
        continue;
      }
      if (ch == '(' || ch == ')' || ch == '[' || ch == ']') {
        tokens.add(ch);
        i++;
        continue;
      }
      if (ch == ' ' || ch == '\t' || ch == '\n' || ch == '\r') {
        i++;
        continue;
      }
      var j = i;
      while (j < query.length && !' \t\n\r()[];"'.contains(query[j])) {
        j++;
      }
      tokens.add(query.substring(i, j));
      i = j;
    }

    final kinds = <String>{};
    final stack = <({bool bracket, String? kind, List<String> children})>[];
    for (var t = 0; t < tokens.length; t++) {
      final tok = tokens[t];
      final nextIsFold = t + 1 < tokens.length && tokens[t + 1] == '@fold';
      switch (tok) {
        case '(':
          stack.add((bracket: false, kind: null, children: []));
        case '[':
          stack.add((bracket: true, kind: null, children: []));
        case ')':
          if (stack.isEmpty) break;
          final frame = stack.removeLast();
          if (!frame.bracket && frame.kind != null) {
            if (nextIsFold) kinds.add(frame.kind!);
            if (stack.isNotEmpty && stack.last.bracket) {
              stack.last.children.add(frame.kind!);
            }
          }
        case ']':
          if (stack.isEmpty) break;
          final frame = stack.removeLast();
          if (frame.bracket) {
            if (nextIsFold) kinds.addAll(frame.children);
            if (stack.isNotEmpty && stack.last.bracket) {
              stack.last.children.addAll(frame.children);
            }
          }
        default:
          if (tok.startsWith('@') ||
              tok.startsWith('"') ||
              tok.startsWith('#')) {
            break;
          }
          if (stack.isNotEmpty &&
              !stack.last.bracket &&
              stack.last.kind == null) {
            if (tok != '_') {
              final top = stack.last;
              stack[stack.length - 1] = (
                bracket: false,
                kind: tok,
                children: top.children,
              );
            }
          }
      }
    }
    return kinds;
  }

  /// Syntax fold ranges for [document]: multi-line foldable nodes
  /// as [FoldKind.syntax] ranges, deduplicated by line span.
  ///
  /// Fold sources, in order: the app's bundled `folds.scm` for
  /// major grammars ([_bundledFoldQueries]), the language pack's
  /// bundled `folds.scm`, then the heuristic [isFoldableNodeKind]
  /// set. Falls back to empty when the language has no grammar.
  Future<List<FoldRange>> computeFolds({
    required String languageId,
    required TextDocument document,
  }) async {
    final text = document.text;
    final cached = _foldsMemoFolds;
    if (cached != null &&
        _cacheKeyMatches(
          _foldsMemoLanguageId,
          _foldsMemoText,
          _foldsMemoTextLength,
          languageId,
          text,
        )) {
      // Every compute path returns an unmodifiable list and the
      // workspace only reads it, so the cached instance is safe
      // to hand out again.
      return cached;
    }
    final parsed = await _parseTree(languageId, document);
    _foldsMemoLanguageId = languageId;
    _foldsMemoText = text;
    _foldsMemoTextLength = text.length;
    if (parsed == null) {
      _foldsMemoFolds = null;
      return const [];
    }
    final List<FoldRange> result;
    final bundled = _bundledFoldQueries[languageId];
    if (bundled != null) {
      result = _evaluateFoldQuery(bundled, parsed, document);
    } else {
      final packQuery = await _foldQueryText(languageId);
      if (packQuery != null) {
        result = _evaluateFoldQuery(packQuery, parsed, document);
      } else {
        final byRange = <(int, int), FoldRange>{};
        for (var i = 0; i < parsed.nodes.length; i++) {
          if (!isFoldableNodeKind(parsed.nodes[i].kind)) continue;
          final range = _foldRangeForNode(i, parsed, document);
          if (range != null) {
            byRange[(range.startLine, range.endLine)] = range;
          }
        }
        result = _sortedFolds(byRange.values);
      }
    }
    _foldsMemoFolds = result;
    return result;
  }

  /// Evaluates an arbitrary folds [query] against [document] and
  /// returns the resulting syntax fold ranges. Exposed for tests
  /// and diagnostics; production folds go through [computeFolds].
  Future<List<FoldRange>> evaluateFoldQuery({
    required String languageId,
    required TextDocument document,
    required String query,
  }) async {
    final parsed = await _parseTree(languageId, document);
    if (parsed == null) return const [];
    return _evaluateFoldQuery(query, parsed, document);
  }

  /// The syntax fold range for node [nodeIndex], or null when it
  /// spans fewer than two lines. A node ending exactly at column
  /// 0 of the next line (last byte is the trailing newline) folds
  /// to the prior line.
  FoldRange? _foldRangeForNode(
    int nodeIndex,
    _ParsedTree parsed,
    TextDocument document,
  ) {
    final info = parsed.nodes[nodeIndex];
    final coordinates = parsed.coordinates;
    final startOffset = coordinates.offsetForByteOffset(info.startByte);
    final endOffset = coordinates.offsetForByteOffset(info.endByte);
    final start = document.positionForOffset(startOffset);
    final end = document.positionForOffset(endOffset);
    var endLine = end.line;
    if (end.column == 0 && endOffset > startOffset) endLine--;
    if (endLine <= start.line) return null;
    return FoldRange(
      startLine: start.line,
      endLine: endLine,
      kind: FoldKind.syntax,
    );
  }

  /// Trims blank lines from both ends of [range] (`#trim!`).
  FoldRange? _trimFoldRange(FoldRange range, TextDocument document) {
    var start = range.startLine;
    var end = range.endLine;
    bool blank(int line) =>
        line < 0 ||
        line >= document.lineCount ||
        document.lineAt(line).trim().isEmpty;
    while (end > start && blank(end)) {
      end--;
    }
    while (start < end && blank(start)) {
      start++;
    }
    if (end <= start) return null;
    return FoldRange(startLine: start, endLine: end, kind: FoldKind.syntax);
  }

  List<FoldRange> _sortedFolds(Iterable<FoldRange> folds) {
    final sorted = folds.toList()
      ..sort((a, b) {
        final byStart = a.startLine.compareTo(b.startLine);
        return byStart != 0 ? byStart : b.endLine.compareTo(a.endLine);
      });
    return List.unmodifiable(sorted);
  }

  List<FoldRange> _evaluateFoldQuery(
    String query,
    _ParsedTree parsed,
    TextDocument document,
  ) {
    final patterns = _FoldQueryParser.parseAll(query);
    if (patterns.isEmpty) return const [];
    final matcher = _FoldMatcher(parsed, document);
    final byRange = <(int, int), FoldRange>{};
    for (var i = 0; i < parsed.nodes.length; i++) {
      for (final pattern in patterns) {
        final bindings = <String, List<int>>{};
        if (!matcher.match(pattern.node, i, bindings) ||
            !matcher.predicatesPass(pattern.predicates, bindings)) {
          continue;
        }
        // `#trim! @fold` trims blank lines from the captured
        // node's range (upstream markdown folds rely on it to
        // exclude trailing blank lines from sections).
        final trim = pattern.predicates.any(
          (p) => p.name == '#trim!' && p.args.contains('@fold'),
        );
        for (final idx in bindings['fold'] ?? const <int>[]) {
          var range = _foldRangeForNode(idx, parsed, document);
          if (range != null && trim) {
            range = _trimFoldRange(range, document);
          }
          if (range != null) byRange[(range.startLine, range.endLine)] = range;
        }
      }
    }
    return _sortedFolds(byRange.values);
  }

  void _clearTreeCache() {
    _treeCacheLanguageId = null;
    _treeCacheText = null;
    _treeCacheTextLength = -1;
    _treeCacheNodes = null;
  }

  Future<_ParsedTree?> _parseTree(
    String languageId,
    TextDocument document,
  ) async {
    if (languageId == 'text') {
      _clearTreeCache();
      return null;
    }
    final text = document.text;
    // Snapshot the cache fields together so concurrent parses for
    // other buffers can only thrash (miss), never pair one text
    // with another's nodes.
    final cachedLanguageId = _treeCacheLanguageId;
    final cachedText = _treeCacheText;
    final cachedTextLength = _treeCacheTextLength;
    final cachedNodes = _treeCacheNodes;
    if (cachedNodes != null &&
        _cacheKeyMatches(
          cachedLanguageId,
          cachedText,
          cachedTextLength,
          languageId,
          text,
        )) {
      return (
        nodes: cachedNodes,
        coordinates: TextUtf8CoordinateIndex(document),
      );
    }
    final parser = await language_pack.getParser(name: languageId);
    final tree = await parser.parse(source: text);
    if (tree == null) {
      _clearTreeCache();
      return null;
    }

    final coordinates = TextUtf8CoordinateIndex(document);
    final nodes = <_NodeInfo>[];
    // Cursor traversal (rather than child indices) because field
    // names are exposed on TreeCursor, not Node.
    Future<void> visit(
      language_pack.TreeCursor cursor,
      int parentIndex,
      int childIndex,
    ) async {
      final node = await cursor.node();
      final index = nodes.length;
      // The node getters and fieldName are independent reads of
      // the same node/cursor position (each is one FRB round-trip
      // and none mutates cursor state), so fetch them together
      // instead of five sequential awaits per node. Cursor
      // movement below stays sequential. Mirrors the batched
      // fetch in TreeSitterSyntaxHighlighter.highlight.
      final fetched = await Future.wait<Object?>([
        node.kind(),
        node.startByte(),
        node.endByte(),
        node.isNamed(),
        cursor.fieldName(),
      ]);
      nodes.add((
        node: node,
        kind: fetched[0] as String,
        startByte: fetched[1] as int,
        endByte: fetched[2] as int,
        parentIndex: parentIndex,
        childIndex: childIndex,
        isNamed: fetched[3] as bool,
        fieldName: fetched[4] as String?,
      ));
      if (await cursor.gotoFirstChild()) {
        var childIdx = 0;
        do {
          await visit(cursor, index, childIdx++);
        } while (await cursor.gotoNextSibling());
        await cursor.gotoParent();
      }
    }

    await visit(await tree.walk(), -1, 0);
    if (nodes.isEmpty) {
      _clearTreeCache();
      return null;
    }
    _treeCacheLanguageId = languageId;
    _treeCacheText = text;
    _treeCacheTextLength = text.length;
    _treeCacheNodes = nodes;
    return (nodes: nodes, coordinates: coordinates);
  }

  /// Navigates from the node covering the given selection.
  /// Returns null when no suitable node exists (parse failure or
  /// boundary of the tree).
  Future<TreeSitterNodeRange?> navigate({
    required String languageId,
    required TextDocument document,
    required int selectionStart,
    required int selectionEnd,
    required TreeSitterNav operation,
  }) async {
    final parsed = await _parseTree(languageId, document);
    if (parsed == null) return null;
    final coordinates = parsed.coordinates;
    final nodes = parsed.nodes;

    int startOf(_NodeInfo info) =>
        coordinates.offsetForByteOffset(info.startByte);
    int endOf(_NodeInfo info) => coordinates.offsetForByteOffset(info.endByte);
    int span(_NodeInfo info) => info.endByte - info.startByte;

    int? smallestContaining(int start, int end, {bool strict = false}) {
      int? best;
      for (var i = 0; i < nodes.length; i++) {
        final info = nodes[i];
        final s = startOf(info);
        final e = endOf(info);
        if (s <= start && e >= end && !(strict && s == start && e == end)) {
          if (best == null || span(info) < span(nodes[best])) best = i;
        }
      }
      return best;
    }

    int? anchorIndex() {
      // Prefer an exact node match for a non-empty selection.
      if (selectionStart < selectionEnd) {
        for (var i = 0; i < nodes.length; i++) {
          if (startOf(nodes[i]) == selectionStart &&
              endOf(nodes[i]) == selectionEnd) {
            return i;
          }
        }
      }
      return smallestContaining(selectionStart, selectionEnd);
    }

    int? siblingOf(int index, int delta) {
      final parent = nodes[index].parentIndex;
      if (parent < 0) return null;
      // Siblings are consecutive entries after the parent until the
      // next node at the parent's depth; collect via child indices.
      final siblings = [
        for (var i = 0; i < nodes.length; i++)
          if (nodes[i].parentIndex == parent) i,
      ];
      final position = siblings.indexOf(index);
      final target = position + delta;
      if (position < 0 || target < 0 || target >= siblings.length) {
        return null;
      }
      return siblings[target];
    }

    int? resultIndex;
    switch (operation) {
      case TreeSitterNav.expand:
        resultIndex = smallestContaining(
          selectionStart,
          selectionEnd,
          strict: true,
        );
        if (selectionStart == selectionEnd && resultIndex != null) {
          // Collapsed cursor: smallest node containing it is the
          // expansion (strictness only excludes exact matches).
          resultIndex = smallestContaining(selectionStart, selectionEnd);
        }
      case TreeSitterNav.shrink:
        final anchor = anchorIndex();
        if (anchor != null) {
          // Largest proper descendant containing the cursor/selection.
          int? best;
          for (var i = 0; i < nodes.length; i++) {
            if (i == anchor) continue;
            final info = nodes[i];
            final s = startOf(info);
            final e = endOf(info);
            if (s >= startOf(nodes[anchor]) &&
                e <= endOf(nodes[anchor]) &&
                s <= selectionStart &&
                selectionStart <= e &&
                span(info) < span(nodes[anchor])) {
              if (best == null || span(info) > span(nodes[best])) best = i;
            }
          }
          resultIndex = best;
        }
      case TreeSitterNav.parent:
        final anchor = anchorIndex();
        if (anchor != null && nodes[anchor].parentIndex >= 0) {
          resultIndex = nodes[anchor].parentIndex;
        }
      case TreeSitterNav.child:
        final anchor = anchorIndex();
        if (anchor != null) {
          for (var i = 0; i < nodes.length; i++) {
            if (nodes[i].parentIndex == anchor && span(nodes[i]) > 0) {
              resultIndex = i;
              break;
            }
          }
        }
      case TreeSitterNav.nextSibling:
        final anchor = anchorIndex();
        if (anchor != null) resultIndex = siblingOf(anchor, 1);
      case TreeSitterNav.previousSibling:
        final anchor = anchorIndex();
        if (anchor != null) resultIndex = siblingOf(anchor, -1);
    }
    if (resultIndex == null) return null;
    final info = nodes[resultIndex];
    return TreeSitterNodeRange(
      startOffset: startOf(info),
      endOffset: endOf(info),
      kind: info.kind,
    );
  }
}
