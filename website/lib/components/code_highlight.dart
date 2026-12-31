import 'dart:convert';

import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

/// Server-rendered Dart syntax highlighting.
///
/// The tokenizer is intentionally small and dependency-free: the docs site
/// only needs to color Dart fences and registry source files, so this walks
/// the source once and emits `<span class="tok-*">` fragments. All source
/// text is HTML-escaped before it is placed in a span, so `<`, `>` and `&`
/// inside strings, comments, or generic type arguments render literally.
///
/// Token classes:
/// * `tok-kw` — Dart keywords and built-in primitive types
/// * `tok-str` — single/double/triple/raw strings, including interpolation
///   delimiters (`${...}` expressions are tokenized recursively)
/// * `tok-com` — `//` and nested `/* ... */` comments
/// * `tok-num` — decimal/hex/binary numbers and floats
/// * `tok-type` — capitalized identifiers (type names)
/// * `tok-ann` — annotations such as `@override`
const String dartTokenClassKeyword = 'tok-kw';
const String dartTokenClassString = 'tok-str';
const String dartTokenClassComment = 'tok-com';
const String dartTokenClassNumber = 'tok-num';
const String dartTokenClassType = 'tok-type';
const String dartTokenClassAnnotation = 'tok-ann';

/// A single lexical token emitted by [tokenizeDart].
class DartToken {
  const DartToken(this.kind, this.text);

  /// One of `plain`, `kw`, `str`, `com`, `num`, `type`, or `ann`.
  final String kind;

  /// The exact source slice for this token.
  final String text;

  @override
  String toString() => '$kind($text)';
}

/// Tokenizes Dart [source] into ordered lexical tokens.
List<DartToken> tokenizeDart(String source) {
  final scanner = _DartScanner(source);
  scanner.scanCode();
  return scanner.tokens;
}

/// Returns the highlighted HTML for Dart [source].
String highlightDartHtml(String source) {
  final buffer = StringBuffer();
  for (final token in tokenizeDart(source)) {
    final escaped = _escapeHtml(token.text);
    final cssClass = _classForKind(token.kind);
    if (cssClass == null) {
      buffer.write(escaped);
    } else {
      buffer.write('<span class="$cssClass">$escaped</span>');
    }
  }
  return buffer.toString();
}

/// Builds the `<code class="language-dart">` element for [source].
Component highlightedDartCode(String source, {String classes = 'language-dart'}) {
  return code(classes: classes, [RawText(highlightDartHtml(source))]);
}

/// Decodes the base64url `data-source` attribute emitted by fence syntaxes
/// and registry components.
String decodeDartFenceSource(String? encoded) {
  if (encoded == null || encoded.isEmpty) return '';
  return utf8.decode(base64Url.decode(base64Url.normalize(encoded)));
}

/// Server component emitted for non-`full` ```dart fences.
///
/// Renders highlighted Dart inside a scroll-capped code block so long source
/// never stretches the docs page horizontally or vertically.
class CodeBlock extends StatelessComponent {
  const CodeBlock({required this.source, super.key});

  final String source;

  @override
  Component build(BuildContext context) {
    return div(classes: 'code-block', [
      pre(classes: 'snippet-code code-block-pre snippet-scroll', [
        highlightedDartCode(source),
      ]),
    ]);
  }
}

String? _classForKind(String kind) {
  return switch (kind) {
    'kw' => dartTokenClassKeyword,
    'str' => dartTokenClassString,
    'com' => dartTokenClassComment,
    'num' => dartTokenClassNumber,
    'type' => dartTokenClassType,
    'ann' => dartTokenClassAnnotation,
    _ => null,
  };
}

String _escapeHtml(String value) => value
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;');

const Set<String> _dartKeywords = {
  'abstract',
  'as',
  'assert',
  'async',
  'await',
  'base',
  'bool',
  'break',
  'case',
  'catch',
  'class',
  'const',
  'continue',
  'covariant',
  'default',
  'deferred',
  'do',
  'double',
  'dynamic',
  'else',
  'enum',
  'export',
  'extends',
  'extension',
  'external',
  'factory',
  'false',
  'final',
  'finally',
  'for',
  'get',
  'hide',
  'if',
  'implements',
  'import',
  'in',
  'int',
  'interface',
  'is',
  'late',
  'library',
  'mixin',
  'new',
  'null',
  'num',
  'on',
  'operator',
  'part',
  'required',
  'rethrow',
  'return',
  'sealed',
  'set',
  'show',
  'static',
  'super',
  'switch',
  'sync',
  'this',
  'throw',
  'true',
  'try',
  'type',
  'typedef',
  'var',
  'void',
  'when',
  'while',
  'with',
  'yield',
};

final RegExp _numberPattern = RegExp(
  r'0[xX][0-9a-fA-F_]+|0[bB][01_]+|(?:\d[\d_]*)(?:\.\d[\d_]*)?(?:[eE][+-]?[\d_]+)?',
);

class _DartScanner {
  _DartScanner(this.source);

  final String source;
  int pos = 0;
  final List<DartToken> tokens = [];
  final StringBuffer _plain = StringBuffer();

  /// Scans code from [pos]. When [stopAtClosingBrace] is true this scans an
  /// interpolation expression and stops before its matching `}` (tracking
  /// nested braces and ignoring braces inside strings/comments).
  void scanCode({bool stopAtClosingBrace = false}) {
    var braceDepth = stopAtClosingBrace ? 1 : 0;
    while (pos < source.length) {
      final c = source[pos];
      if (stopAtClosingBrace) {
        if (c == '{') {
          braceDepth++;
        } else if (c == '}') {
          braceDepth--;
          if (braceDepth == 0) {
            _flushPlain();
            return;
          }
        }
      }
      if (_isWhitespace(c)) {
        _plain.write(c);
        pos++;
        continue;
      }
      if (c == '/' && _peek(1) == '/') {
        _scanLineComment();
        continue;
      }
      if (c == '/' && _peek(1) == '*') {
        _scanBlockComment();
        continue;
      }
      if (_startsString(pos)) {
        _scanString();
        continue;
      }
      if (c == '@' && _isIdentifierStart(_peek(1))) {
        _scanAnnotation();
        continue;
      }
      if (_isDigit(c)) {
        _scanNumber();
        continue;
      }
      if (_isIdentifierStart(c)) {
        _scanIdentifier();
        continue;
      }
      _plain.write(c);
      pos++;
    }
    _flushPlain();
  }

  String? _peek(int offset) {
    final index = pos + offset;
    if (index < 0 || index >= source.length) return null;
    return source[index];
  }

  bool _startsString(int index) {
    if (index >= source.length) return false;
    var i = index;
    if (source[i] == 'r' || source[i] == 'R') {
      i++;
      if (i >= source.length) return false;
    }
    return source[i] == "'" || source[i] == '"';
  }

  void _scanLineComment() {
    _flushPlain();
    final start = pos;
    pos += 2;
    while (pos < source.length && source[pos] != '\n' && source[pos] != '\r') {
      pos++;
    }
    tokens.add(DartToken('com', source.substring(start, pos)));
  }

  void _scanBlockComment() {
    _flushPlain();
    final start = pos;
    pos += 2;
    var depth = 1;
    while (pos < source.length && depth > 0) {
      if (source.startsWith('/*', pos)) {
        depth++;
        pos += 2;
      } else if (source.startsWith('*/', pos)) {
        depth--;
        pos += 2;
      } else {
        pos++;
      }
    }
    tokens.add(DartToken('com', source.substring(start, pos)));
  }

  void _scanAnnotation() {
    _flushPlain();
    final start = pos;
    pos++; // '@'
    pos += _identifierLength(pos);
    while (pos < source.length && source[pos] == '.' && _isIdentifierStart(_peek(1))) {
      pos++; // '.'
      pos += _identifierLength(pos);
    }
    tokens.add(DartToken('ann', source.substring(start, pos)));
  }

  void _scanNumber() {
    final match = _numberPattern.matchAsPrefix(source, pos);
    if (match == null || match.end <= pos) {
      _plain.write(source[pos]);
      pos++;
      return;
    }
    _flushPlain();
    tokens.add(DartToken('num', match.group(0)!));
    pos = match.end;
  }

  void _scanIdentifier() {
    final start = pos;
    pos += _identifierLength(pos);
    final text = source.substring(start, pos);
    final kind = _dartKeywords.contains(text)
        ? 'kw'
        : (_isUpper(text.codeUnitAt(0)) ? 'type' : 'plain');
    if (kind == 'plain') {
      _plain.write(text);
    } else {
      _flushPlain();
      tokens.add(DartToken(kind, text));
    }
  }

  int _identifierLength(int start) {
    if (start >= source.length || !_isIdentifierStart(source[start])) return 0;
    var i = start + 1;
    while (i < source.length && _isIdentifierPart(source[i])) {
      i++;
    }
    return i - start;
  }

  void _scanString() {
    _flushPlain();
    final stringStart = pos;
    var i = pos;
    var raw = false;
    if (source[i] == 'r' || source[i] == 'R') {
      raw = true;
      i++;
    }
    final quote = source[i];
    final triple = i + 2 < source.length && source[i + 1] == quote && source[i + 2] == quote;
    final quoteLength = triple ? 3 : 1;
    var chunkStart = stringStart;
    var scan = i + quoteLength;

    while (scan < source.length) {
      final c = source[scan];
      if (!raw && c == '\\') {
        scan += 2;
        if (scan > source.length) scan = source.length;
        continue;
      }
      if (!triple && (c == '\n' || c == '\r')) {
        break;
      }
      final closes = c == quote &&
          (!triple ||
              (scan + 2 < source.length &&
                  source[scan + 1] == quote &&
                  source[scan + 2] == quote));
      if (closes) {
        scan += quoteLength;
        tokens.add(DartToken('str', source.substring(chunkStart, scan)));
        pos = scan;
        return;
      }
      if (!raw && c == r'$' && scan + 1 < source.length && source[scan + 1] == '{') {
        if (scan > chunkStart) {
          tokens.add(DartToken('str', source.substring(chunkStart, scan)));
        }
        tokens.add(const DartToken('str', r'${'));
        pos = scan + 2;
        scanCode(stopAtClosingBrace: true);
        if (pos < source.length && source[pos] == '}') {
          tokens.add(const DartToken('str', '}'));
          pos++;
        }
        scan = pos;
        chunkStart = scan;
        continue;
      }
      scan++;
    }

    if (scan > chunkStart) {
      tokens.add(DartToken('str', source.substring(chunkStart, scan)));
    }
    pos = scan;
  }

  void _flushPlain() {
    if (_plain.isEmpty) return;
    tokens.add(DartToken('plain', _plain.toString()));
    _plain.clear();
  }
}

bool _isWhitespace(String c) {
  final unit = c.codeUnitAt(0);
  return unit == 0x20 || unit == 0x09 || unit == 0x0A || unit == 0x0D;
}

bool _isDigit(String c) {
  final unit = c.codeUnitAt(0);
  return unit >= 0x30 && unit <= 0x39;
}

bool _isUpper(int unit) => unit >= 0x41 && unit <= 0x5A;

bool _isIdentifierStart(String? c) {
  if (c == null) return false;
  final unit = c.codeUnitAt(0);
  return _isUpper(unit) ||
      (unit >= 0x61 && unit <= 0x7A) ||
      unit == 0x5F || // _
      unit == 0x24; // $
}

bool _isIdentifierPart(String c) => _isIdentifierStart(c) || _isDigit(c);
