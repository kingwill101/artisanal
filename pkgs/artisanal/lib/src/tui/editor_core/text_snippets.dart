library;

import 'package:characters/characters.dart';

/// Snippet parsing (`${1:default}`, `$1`, `$0`) with tabstop sessions.
///
/// Covers the reusable core: parsing, placeholder expansion, ordered
/// tabstop navigation. Live mirror-sync while typing stays with the host
/// (mirrors resolve to the placeholder value at expand time — documented
/// below); the parser and session are what every snippet consumer shares.

/// One tabstop in expanded snippet text.
final class SnippetTabstop {
  const SnippetTabstop({
    required this.index,
    required this.startOffset,
    required this.endOffset,
    this.placeholder,
    this.choices,
    this.isMirror = false,
  });

  /// Tabstop number (`0` is the final stop).
  final int index;
  final int startOffset;
  final int endOffset;
  final String? placeholder;

  /// Choice alternatives for `${n|a,b}` tabstops, or null for
  /// free-text tabstops. The first choice is the initial text.
  final List<String>? choices;

  /// Repeat occurrence echoing the first occurrence's placeholder value.
  final bool isMirror;

  bool get isFinal => index == 0;
}

/// A parsed snippet: expanded text plus tabstops in document coordinates.
final class ParsedSnippet {
  const ParsedSnippet({required this.text, required this.tabstops});

  final String text;
  final List<SnippetTabstop> tabstops;
}

/// Scans a `${.../regex/format/flags}` transform starting at the
/// first `/` (index [slash]). The format part may contain nested
/// `${n}` / `${n:/modifier}` groups. Returns null when malformed.
({String regex, String format, String flags, int end})? _scanSnippetTransform(
  String source,
  int slash,
) {
  final regexBuffer = StringBuffer();
  var i = slash + 1;
  var closedRegex = false;
  while (i < source.length) {
    final ch = source[i];
    if (ch == r'\' && i + 1 < source.length) {
      final next = source[i + 1];
      if (next == '/') {
        regexBuffer.write('/');
        i += 2;
        continue;
      }
      if (next == r'\') {
        regexBuffer.write(r'\\');
        i += 2;
        continue;
      }
      regexBuffer.write(ch);
      i++;
      continue;
    }
    if (ch == '/') {
      closedRegex = true;
      i++;
      break;
    }
    if (ch == '}') return null;
    regexBuffer.write(ch);
    i++;
  }
  if (!closedRegex) return null;

  final formatBuffer = StringBuffer();
  var depth = 0;
  var closedFormat = false;
  while (i < source.length) {
    final ch = source[i];
    if (ch == r'\' && i + 1 < source.length && source[i + 1] == '/') {
      formatBuffer.write('/');
      i += 2;
      continue;
    }
    if (ch == r'$' && i + 1 < source.length && source[i + 1] == '{') {
      depth++;
      formatBuffer.write(r'${');
      i += 2;
      continue;
    }
    if (ch == '}' && depth > 0) {
      depth--;
      formatBuffer.write(ch);
      i++;
      continue;
    }
    if (ch == '/' && depth == 0) {
      closedFormat = true;
      i++;
      break;
    }
    formatBuffer.write(ch);
    i++;
  }
  if (!closedFormat) return null;

  final flagsBuffer = StringBuffer();
  while (i < source.length && source[i] != '}') {
    flagsBuffer.write(source[i]);
    i++;
  }
  if (i >= source.length) return null;
  return (
    regex: regexBuffer.toString(),
    format: formatBuffer.toString(),
    flags: flagsBufToString(flagsBuffer),
    end: i,
  );
}

String flagsBufToString(StringBuffer buffer) => buffer.toString();

String _applySnippetCaseModifier(String value, String? modifier) {
  switch (modifier) {
    case 'upcase':
      return value.toUpperCase();
    case 'downcase':
      return value.toLowerCase();
    case 'capitalize':
      if (value.isEmpty) return value;
      return value[0].toUpperCase() + value.substring(1);
    case 'pascalcase':
      return _pascalOrCamelSnippet(value, upperFirst: true);
    case 'camelcase':
      return _pascalOrCamelSnippet(value, upperFirst: false);
    default:
      return value;
  }
}

String _pascalOrCamelSnippet(String value, {required bool upperFirst}) {
  final words = value
      .split(RegExp(r'[^A-Za-z0-9]+'))
      .where((word) => word.isNotEmpty)
      .toList();
  if (words.isEmpty) return '';
  String titled(String word, bool upper) {
    final lower = word.toLowerCase();
    if (lower.isEmpty) return lower;
    return (upper ? lower[0].toUpperCase() : lower[0]) + lower.substring(1);
  }

  return [
    titled(words.first, upperFirst),
    for (final word in words.skip(1)) titled(word, true),
  ].join();
}

/// Applies a snippet regex transform to [source] with VS Code-style
/// format expansion (`$0`..`$9`, `${n}`, `${n:/upcase}` etc., `$$`).
/// Invalid regexes leave [source] unchanged.
String _applySnippetTransform(
  String source, {
  required String regexSource,
  required String format,
  required String flags,
}) {
  final RegExp regex;
  try {
    regex = RegExp(
      regexSource,
      caseSensitive: !flags.contains('i'),
      multiLine: flags.contains('m'),
      dotAll: flags.contains('s'),
    );
  } on FormatException {
    return source;
  }
  String groupValue(Match match, int index) {
    try {
      return match.group(index) ?? '';
    } catch (_) {
      // Out-of-range group: expand to empty.
      return '';
    }
  }

  /// Index of the `}` closing a `${` group opened before [from],
  /// accounting for nested `${...}` groups, or -1.
  int findClose(String text, int from) {
    var depth = 1;
    var k = from;
    while (k < text.length) {
      if (text[k] == r'$' && k + 1 < text.length && text[k + 1] == '{') {
        depth++;
        k += 2;
        continue;
      }
      if (text[k] == '}') {
        depth--;
        if (depth == 0) return k;
      }
      k++;
    }
    return -1;
  }

  /// Index of the first [needle] at `${}` nesting depth zero, or -1.
  int indexOfTopLevel(String text, String needle) {
    var depth = 0;
    for (var k = 0; k < text.length; k++) {
      if (text[k] == r'$' && k + 1 < text.length && text[k + 1] == '{') {
        depth++;
        k++;
        continue;
      }
      if (text[k] == '}' && depth > 0) {
        depth--;
        continue;
      }
      if (depth == 0 && text[k] == needle) return k;
    }
    return -1;
  }

  String expandFormat(String fmt, Match match) {
    // Handles one `${...}` group body (without the braces).
    String expandBraced(String inner) {
      // VS Code writes `${2:/upcase}` (colon before the slash);
      // the group index is the leading run of digits.
      final digits = RegExp(r'^\d+').firstMatch(inner);
      if (digits == null) return '';
      final value = groupValue(match, int.parse(digits.group(0)!));
      final rest = inner.substring(digits.end);
      if (rest.isEmpty) return value;

      // Conditional operators: `${n:+if}`, `${n:-else}`,
      // `${n:?if:else}`, `${n:else}` (colon optional before the
      // operator; if/else texts expand recursively).
      String op;
      String body;
      if (rest.startsWith(':')) {
        body = rest.substring(1);
        if (body.startsWith('/')) {
          return _applySnippetCaseModifier(value, body.substring(1));
        }
        if (body.startsWith('+') ||
            body.startsWith('-') ||
            body.startsWith('?')) {
          op = body[0];
          body = body.substring(1);
        } else {
          op = ':'; // else-branch: expand only when empty.
        }
      } else if (rest.startsWith('/')) {
        return _applySnippetCaseModifier(value, rest.substring(1));
      } else if (rest.startsWith('+') ||
          rest.startsWith('-') ||
          rest.startsWith('?')) {
        op = rest[0];
        body = rest.substring(1);
      } else {
        return value;
      }
      return switch (op) {
        '+' => value.isNotEmpty ? expandFormat(body, match) : '',
        '-' || ':' => value.isEmpty ? expandFormat(body, match) : '',
        '?' => () {
          final sep = indexOfTopLevel(body, ':');
          final ifText = sep < 0 ? body : body.substring(0, sep);
          final elseText = sep < 0 ? '' : body.substring(sep + 1);
          return value.isNotEmpty
              ? expandFormat(ifText, match)
              : expandFormat(elseText, match);
        }(),
        _ => value,
      };
    }

    final out = StringBuffer();
    var i = 0;
    while (i < fmt.length) {
      final ch = fmt[i];
      if (ch != r'$' || i + 1 >= fmt.length) {
        out.write(ch);
        i++;
        continue;
      }
      final next = fmt[i + 1];
      if (next == r'$') {
        out.write(r'$');
        i += 2;
        continue;
      }
      if (next == '{') {
        final close = findClose(fmt, i + 2);
        if (close < 0) {
          out.write(ch);
          i++;
          continue;
        }
        out.write(expandBraced(fmt.substring(i + 2, close)));
        i = close + 1;
        continue;
      }
      final code = next.codeUnitAt(0);
      if (code >= 0x30 && code <= 0x39) {
        var j = i + 1;
        while (j < fmt.length &&
            fmt.codeUnitAt(j) >= 0x30 &&
            fmt.codeUnitAt(j) <= 0x39) {
          j++;
        }
        out.write(groupValue(match, int.parse(fmt.substring(i + 1, j))));
        i = j;
        continue;
      }
      out.write(ch);
      i++;
    }
    return out.toString();
  }

  String expand(Match match) => expandFormat(format, match);

  return flags.contains('g')
      ? source.replaceAllMapped(regex, expand)
      : source.replaceFirstMapped(regex, expand);
}

// Variable names start with an uppercase letter or '_': lowercase
// `$sequences` (e.g. `$b`, `${x}`) are not variables and emit
// literally, while unknown uppercase variables expand to their
// default or empty.
bool _isSnippetVarStart(int codeUnit) =>
    (codeUnit >= 0x41 && codeUnit <= 0x5a) || codeUnit == 0x5f;

bool _isSnippetVarChar(int codeUnit) =>
    _isSnippetVarStart(codeUnit) || (codeUnit >= 0x30 && codeUnit <= 0x39);

/// Parses [source] into expanded text and tabstops. Never throws:
/// malformed sequences (`${x}`, unterminated `${1:`) emit literally.
///
/// Supported syntax: `$1`, `${1}`, `${1:default}`, `$0`/`${0:default}`
/// (final stop), `$VAR`, `${VAR}`, `${VAR:default}` (variables resolved
/// from [variables]; variable names start uppercase or `_`
/// (unknown names expand to the default or empty, while lowercase
/// `$sequences` are not variables and emit literally),
/// `${n|a,b}` choices, `${VAR/regex/format/flags}` transforms
/// (applied to the variable/tabstop current text; format supports
/// `$n`, `${n:/modifier}` case modifiers and the conditional
/// operators `${n:+if}`, `${n:-else}`, `${n:?if:else}`,
/// `${n:else}`), `$$` (literal `$`), plus `\$`, `\}`, `\\`
/// escapes. Repeated indexes are mirrors of the first occurrence.
/// Nesting inside `${n:...}` is not supported and emits literally.
ParsedSnippet parseSnippet(
  String source, {
  Map<String, String> variables = const {},
}) {
  final text = StringBuffer();
  final tabstops = <SnippetTabstop>[];
  final defaults = <int, String?>{};
  var i = 0;
  int textOffset() => text.toString().characters.length;

  int takeDigits(int from) {
    var j = from;
    while (j < source.length &&
        source.codeUnitAt(j) >= 0x30 &&
        source.codeUnitAt(j) <= 0x39) {
      j++;
    }
    return j;
  }

  final choicesByIndex = <int, List<String>>{};

  void addStop(
    int index,
    int start,
    int end, [
    String? placeholder,
    List<String>? choices,
  ]) {
    tabstops.add(
      SnippetTabstop(
        index: index,
        startOffset: start,
        endOffset: end,
        placeholder: placeholder,
        choices: choices,
      ),
    );
    defaults.putIfAbsent(index, () => placeholder);
    if (choices != null) choicesByIndex.putIfAbsent(index, () => choices);
  }

  /// Records a mirror: echoes the first occurrence's placeholder value.
  void addMirror(int index) {
    final echo = defaults[index];
    if (echo != null && echo.isNotEmpty) {
      final start = textOffset();
      text.write(echo);
      tabstops.add(
        SnippetTabstop(
          index: index,
          startOffset: start,
          endOffset: textOffset(),
          choices: choicesByIndex[index],
          isMirror: true,
        ),
      );
    } else {
      tabstops.add(
        SnippetTabstop(
          index: index,
          startOffset: textOffset(),
          endOffset: textOffset(),
          choices: choicesByIndex[index],
          isMirror: true,
        ),
      );
    }
  }

  while (i < source.length) {
    final char = source[i];
    if (char == '\\' && i + 1 < source.length) {
      final next = source[i + 1];
      if (next == r'$' || next == '}' || next == '\\') {
        text.write(next);
        i += 2;
        continue;
      }
      text.write(char);
      i++;
      continue;
    }
    if (char != r'$') {
      text.write(char);
      i++;
      continue;
    }
    // '$$' → literal '$'.
    if (i + 1 < source.length && source[i + 1] == r'$') {
      text.write(r'$');
      i += 2;
      continue;
    }
    // '${VAR}' / '${VAR:default}'.
    if (i + 2 < source.length &&
        source[i + 1] == '{' &&
        _isSnippetVarStart(source.codeUnitAt(i + 2))) {
      var j = i + 2;
      while (j < source.length && _isSnippetVarChar(source.codeUnitAt(j))) {
        j++;
      }
      final name = source.substring(i + 2, j);
      if (j < source.length && source[j] == '}') {
        text.write(variables[name] ?? '');
        i = j + 1;
        continue;
      }
      if (j < source.length && source[j] == '/') {
        final scan = _scanSnippetTransform(source, j);
        if (scan != null) {
          text.write(
            _applySnippetTransform(
              variables[name] ?? '',
              regexSource: scan.regex,
              format: scan.format,
              flags: scan.flags,
            ),
          );
          i = scan.end + 1;
          continue;
        }
      }
      if (j < source.length && source[j] == ':') {
        final fallback = StringBuffer();
        var k = j + 1;
        var closed = false;
        while (k < source.length) {
          final ch = source[k];
          if (ch == r'\' &&
              k + 1 < source.length &&
              [r'$', '}', r'\'].contains(source[k + 1])) {
            fallback.write(source[k + 1]);
            k += 2;
            continue;
          }
          if (ch == '}') {
            closed = true;
            break;
          }
          fallback.write(ch);
          k++;
        }
        if (closed) {
          text.write(variables[name] ?? fallback.toString());
          i = k + 1;
          continue;
        }
      }
      text.write(char);
      i++;
      continue;
    }
    // '${n}' / '${n:default}'.
    if (i + 1 < source.length && source[i + 1] == '{') {
      final digitsEnd = takeDigits(i + 2);
      if (digitsEnd > i + 2) {
        final index = int.parse(source.substring(i + 2, digitsEnd));
        if (digitsEnd < source.length && source[digitsEnd] == '}') {
          if (defaults.containsKey(index)) {
            addMirror(index);
          } else {
            addStop(index, textOffset(), textOffset());
          }
          i = digitsEnd + 1;
          continue;
        }
        if (digitsEnd < source.length && source[digitsEnd] == '|') {
          // `${n|choice1,choice2}`: parse choices until unescaped '}'.
          final choices = <String>[];
          final current = StringBuffer();
          var cursor = digitsEnd + 1;
          var closed = false;
          while (cursor < source.length) {
            final ch = source[cursor];
            if (ch == r'\' &&
                cursor + 1 < source.length &&
                [',', '|', '}', r'\', r'$'].contains(source[cursor + 1])) {
              current.write(source[cursor + 1]);
              cursor += 2;
              continue;
            }
            if (ch == ',') {
              choices.add(current.toString());
              current.clear();
              cursor++;
              continue;
            }
            if (ch == '}') {
              closed = true;
              break;
            }
            current.write(ch);
            cursor++;
          }
          if (closed) {
            choices.add(current.toString());
            if (defaults.containsKey(index)) {
              addMirror(index);
            } else {
              final start = textOffset();
              text.write(choices.first);
              addStop(index, start, textOffset(), choices.first, choices);
            }
            i = cursor + 1;
            continue;
          }
        }
        if (digitsEnd < source.length && source[digitsEnd] == '/') {
          final scan = _scanSnippetTransform(source, digitsEnd);
          if (scan != null) {
            final transformed = _applySnippetTransform(
              defaults[index] ?? '',
              regexSource: scan.regex,
              format: scan.format,
              flags: scan.flags,
            );
            final start = textOffset();
            text.write(transformed);
            if (defaults.containsKey(index)) {
              tabstops.add(
                SnippetTabstop(
                  index: index,
                  startOffset: start,
                  endOffset: textOffset(),
                  placeholder: transformed,
                  choices: choicesByIndex[index],
                  isMirror: true,
                ),
              );
            } else {
              addStop(index, start, textOffset(), transformed);
            }
            i = scan.end + 1;
            continue;
          }
        }
        if (digitsEnd < source.length && source[digitsEnd] == ':') {
          final close = source.indexOf('}', digitsEnd + 1);
          if (close >= 0) {
            final placeholder = source.substring(digitsEnd + 1, close);
            if (defaults.containsKey(index)) {
              // Repeated definition: emit literally as a mirror of the
              // first occurrence's value.
              addMirror(index);
            } else {
              final start = textOffset();
              text.write(placeholder);
              addStop(index, start, textOffset(), placeholder);
            }
            i = close + 1;
            continue;
          }
        }
      }
      text.write(char);
      i++;
      continue;
    }
    // '$VAR'.
    if (i + 1 < source.length && _isSnippetVarStart(source.codeUnitAt(i + 1))) {
      var j = i + 1;
      while (j < source.length && _isSnippetVarChar(source.codeUnitAt(j))) {
        j++;
      }
      text.write(variables[source.substring(i + 1, j)] ?? '');
      i = j;
      continue;
    }
    // '$n'.
    final digitsEnd = takeDigits(i + 1);
    if (digitsEnd > i + 1) {
      final index = int.parse(source.substring(i + 1, digitsEnd));
      if (defaults.containsKey(index)) {
        addMirror(index);
      } else {
        addStop(index, textOffset(), textOffset());
      }
      i = digitsEnd;
      continue;
    }
    text.write(char);
    i++;
  }
  return ParsedSnippet(
    text: text.toString(),
    tabstops: List<SnippetTabstop>.unmodifiable(tabstops),
  );
}

/// Ordered tabstop navigation over a [ParsedSnippet].
///
/// Stops order by index (`$0` final always last), then by offset. Mirrors
/// are skipped: each index is visited once, at its first occurrence.
final class SnippetSession {
  SnippetSession(ParsedSnippet snippet)
    : _stops = _orderedStops(snippet.tabstops);

  final List<SnippetTabstop> _stops;
  int _index = -1;

  List<SnippetTabstop> get stops => List<SnippetTabstop>.unmodifiable(_stops);
  int get index => _index;
  SnippetTabstop? get current =>
      _index >= 0 && _index < _stops.length ? _stops[_index] : null;
  bool get isDone => _index >= _stops.length;

  /// Advances to the next stop; `null` when the final stop was passed.
  SnippetTabstop? next() {
    if (_index + 1 >= _stops.length) {
      _index = _stops.length;
      return null;
    }
    _index++;
    return _stops[_index];
  }

  /// Steps back; `null` when already before the first stop.
  SnippetTabstop? previous() {
    if (_index < 0) return null;
    _index--;
    return _index >= 0 ? _stops[_index] : null;
  }

  static List<SnippetTabstop> _orderedStops(List<SnippetTabstop> tabstops) {
    final first = <int, SnippetTabstop>{};
    for (final stop in tabstops) {
      first.putIfAbsent(stop.index, () => stop);
    }
    final ordered = first.values.toList(growable: false)
      ..sort((a, b) {
        if (a.isFinal != b.isFinal) return a.isFinal ? 1 : -1;
        final byIndex = a.index.compareTo(b.index);
        if (byIndex != 0) return byIndex;
        return a.startOffset.compareTo(b.startOffset);
      });
    return List<SnippetTabstop>.unmodifiable(ordered);
  }
}
