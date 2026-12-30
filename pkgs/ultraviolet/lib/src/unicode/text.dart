/// Grapheme-aware, width-aware plain-text wrapping and truncation.
///
/// This complements the low-level [graphemes] / [stringWidth] helpers and the
/// ANSI-preserving wrapper in `uv/wrap.dart`. Line breaks never split a
/// grapheme cluster or a wide character, never break adjacent to a
/// no-break space (U+00A0), narrow no-break space (U+202F), word joiner
/// (U+2060) or byte-order mark (U+FEFF), and prefer break opportunities at
/// spaces/tabs and between Chinese/Japanese characters. Korean and Latin
/// words break internally only when they are wider than the line.
///
/// All indices are Dart `String` UTF-16 code-unit offsets (see
/// `readGraphemeAt`).
library;

import 'grapheme.dart';
import 'width.dart';

const int _tab = 0x09;
const int _space = 0x20;
const int _zwj = 0x200D;
const int _nbsp = 0x00A0;
const int _narrowNbsp = 0x202F;
const int _wordJoiner = 0x2060;
const int _bom = 0xFEFF;

/// Whether [rune] is a line-breaking space for wrapping (ASCII space or tab).
///
/// A tab is treated as a single-column space, matching terminal wrapping.
/// No-break spaces and word joiners are intentionally excluded.
bool isWrapBreakingSpace(int rune) => rune == _space || rune == _tab;

/// Whether [rune] glues adjacent text together (no line break allowed beside it).
bool isWrapNoBreakGlue(int rune) =>
    rune == _nbsp || rune == _narrowNbsp || rune == _wordJoiner || rune == _bom;

/// Whether a grapheme cluster contains a no-break glue character.
bool isWrapGlueCluster(String cluster) {
  for (final r in cluster.runes) {
    if (isWrapNoBreakGlue(r)) return true;
  }
  return false;
}

/// Whether a line may break between two grapheme clusters.
///
/// Breaks are allowed beside Chinese/Japanese characters (kana, Han
/// ideographs and their blocks), except before closing punctuation or after
/// opening brackets. No-break spaces, word joiners and ZWJ keep both sides
/// attached. Korean and Latin sequences return false here and break only when
/// they are longer than a line.
bool breaksBetweenClusters(String before, String after) {
  if (before.isEmpty || after.isEmpty) return false;
  final first = firstCodePoint(before);
  final last = before.codeUnitAt(before.length - 1);
  final next = firstCodePoint(after);
  return breaksBetweenCodes(first, last, next);
}

/// Code-point form of [breaksBetweenClusters].
///
/// [first] is the first code point of the cluster before the boundary, [last]
/// its final UTF-16 code unit, and [next] the first code point after it.
bool breaksBetweenCodes(int first, int last, int next) {
  // ASCII fast path; no ASCII code point is glue/CJK/bracket.
  if (first < 0x80 && last < 0x80 && next < 0x80) return false;
  if (isWrapNoBreakGlue(first) ||
      isWrapNoBreakGlue(last) ||
      isWrapNoBreakGlue(next) ||
      last == _zwj ||
      next == _zwj) {
    return false;
  }
  if (!_isCjkLetter(first) && !_isCjkLetter(next)) return false;
  return !_isClosing(next) && !_isOpening(first);
}

/// Whether an overlong line must not fall back to breaking between [before]
/// and [after] (glue and ZWJ attachment).
bool noHardBreakBetweenClusters(String before, String after) {
  if (before.isEmpty || after.isEmpty) return false;
  if (isWrapGlueCluster(before) || isWrapGlueCluster(after)) return true;
  if (before.codeUnitAt(before.length - 1) == _zwj) return true;
  if (firstCodePoint(after) == _zwj) return true;
  return false;
}

/// Wraps [text] into lines no wider than [width] columns.
///
/// Returns the physical lines without trailing line breaks. Empty text has no
/// lines; newlines in [text] start new lines (an empty paragraph produces an
/// empty line). Trailing ASCII spaces are trimmed at wrap breaks, while
/// no-break spaces stay attached to their word; spaces at the end of the
/// text (no break) are preserved. A grapheme wider than [width]
/// is placed alone on its line instead of being split or looping forever.
///
/// [breakpoints] optionally adds extra single-code-point break characters;
/// they are dropped when a break occurs there, like a space.
///
/// The unit is terminal columns (`width <= 0` is treated as 1 column so every
/// call makes progress).
List<String> wrapTextLines(
  String text,
  int width, {
  String breakpoints = '',
}) {
  if (text.isEmpty) return const [];
  final room = width < 1 ? 1 : width;
  final extraBreaks = breakpoints.isEmpty
      ? const <int>{}
      : breakpoints.runes.toSet();
  final lines = <String>[];

  for (final paragraph in text.split('\n')) {
    var line = '';
    var used = 0;
    var breakAt = 0;
    var breakUsed = 0;
    String? previous;
    var index = 0;

    while (index < paragraph.length) {
      final (:grapheme, :nextIndex) = readGraphemeAt(paragraph, index);
      if (grapheme.isEmpty) break;
      index = nextIndex;
      final rune = firstCodePoint(grapheme);
      final isExtraBreak = extraBreaks.contains(rune);
      if (isWrapBreakingSpace(rune) || isExtraBreak) {
        final spaceText = isExtraBreak ? grapheme : ' ';
        final spaceWidth = isExtraBreak ? stringWidth(grapheme) : 1;
        if (used + spaceWidth > room) {
          lines.add(_trimTrailingAsciiSpaces(line, extraBreaks));
          line = '';
          used = 0;
          breakAt = 0;
          breakUsed = 0;
          previous = null;
          continue;
        }
        line += spaceText;
        used += spaceWidth;
        breakAt = line.length;
        breakUsed = used;
        previous = null;
        continue;
      }

      final w = stringWidth(grapheme);
      final prior = previous;
      if (used > 0 && prior != null && breaksBetweenClusters(prior, grapheme)) {
        breakAt = line.length;
        breakUsed = used;
      }
      previous = grapheme;

      if (used + w > room && breakAt > 0) {
        lines.add(
          _trimTrailingAsciiSpaces(line.substring(0, breakAt), extraBreaks),
        );
        line = line.substring(breakAt);
        used -= breakUsed;
        breakAt = 0;
        breakUsed = 0;
      }
      if (used + w > room && used > 0) {
        if (prior == null || !noHardBreakBetweenClusters(prior, grapheme)) {
          lines.add(line);
          line = '';
          used = 0;
        }
      }
      line += grapheme;
      used += w;
    }
    // Final line of the paragraph: no wrap break occurred at its end, so
    // trailing spaces are content and preserved (matching
    // wrapAnsiPreserving); trimming applies only at breaks above.
    lines.add(line);
  }
  return lines;
}

/// Wraps [text] to [width] columns and joins the resulting lines with `\n`.
///
/// This is the plain-text counterpart of `wrapAnsiPreserving`. When [width]
/// is non-positive the input is returned unchanged (matching the existing
/// ANSI wrapper contract).
String wrapText(String text, int width, {String breakpoints = ''}) {
  if (width <= 0) return text;
  if (text.isEmpty) return '';
  return wrapTextLines(text, width, breakpoints: breakpoints).join('\n');
}

/// Truncates [text] to at most [width] terminal columns, appending [ellipsis]
/// when content was cut.
///
/// Never splits a grapheme cluster or a wide character. If even [ellipsis]
/// does not fit in [width], returns the empty string. Non-positive widths
/// return the empty string. Widths follow [stringWidth] (including the active
/// [emojiPresentationWidth] and [ambiguousWidth] modes).
String truncateText(
  String text,
  int width, {
  String ellipsis = '…',
}) {
  if (width <= 0) return '';
  if (text.isEmpty) return '';
  if (stringWidth(text) <= width) return text;
  final ellipsisWidth = stringWidth(ellipsis);
  final room = width - ellipsisWidth;
  if (room < 0) return '';

  final out = StringBuffer();
  var used = 0;
  for (final grapheme in graphemes(text)) {
    final w = stringWidth(grapheme);
    if (used + w > room) break;
    out.write(grapheme);
    used += w;
  }
  out.write(ellipsis);
  return out.toString();
}

String _trimTrailingAsciiSpaces(
  String line, [
  Set<int> extraBreakRunes = const <int>{},
]) {
  var end = line.length;
  while (end > 0) {
    final unit = line.codeUnitAt(end - 1);
    var codePoint = unit;
    var length = 1;
    if (unit >= 0xDC00 && unit <= 0xDFFF && end >= 2) {
      final high = line.codeUnitAt(end - 2);
      if (high >= 0xD800 && high <= 0xDBFF) {
        codePoint = 0x10000 + ((high - 0xD800) << 10) + (unit - 0xDC00);
        length = 2;
      }
    }
    if (codePoint == _space ||
        (extraBreakRunes.isNotEmpty && extraBreakRunes.contains(codePoint))) {
      end -= length;
      continue;
    }
    break;
  }
  return end == line.length ? line : line.substring(0, end);
}

/// Whether [codePoint] is a Chinese or Japanese character: kana, ideographs,
/// and their blocks. Hangul is deliberately excluded so Korean words wrap at
/// spaces like Latin words.
bool _isCjkLetter(int codePoint) {
  return (codePoint >= 0x3041 && codePoint <= 0x309F) ||
      (codePoint >= 0x30A1 && codePoint <= 0x30FF) ||
      (codePoint >= 0x31F0 && codePoint <= 0x31FF) ||
      (codePoint >= 0x3400 && codePoint <= 0x4DBF) ||
      (codePoint >= 0x4E00 && codePoint <= 0x9FFF) ||
      (codePoint >= 0xF900 && codePoint <= 0xFAFF) ||
      (codePoint >= 0xFF66 && codePoint <= 0xFF9D) ||
      (codePoint >= 0x1B000 && codePoint <= 0x1B0FF) ||
      (codePoint >= 0x20000 && codePoint <= 0x3FFFF);
}

bool _isClosing(int codePoint) => _closingCodePoints.contains(codePoint);

bool _isOpening(int codePoint) => _openingCodePoints.contains(codePoint);

const Set<int> _closingCodePoints = <int>{
  0x0021, 0x0029, 0x002C, 0x002E, 0x002F, 0x003A, 0x003B, 0x003F, 0x005D,
  0x007D, 0x3001, 0x3002, 0x3005, 0x3009, 0x300B, 0x300D, 0x300F, 0x3011,
  0x3015, 0x3017, 0x3019, 0x301B, 0x301C, 0x301E, 0x301F, 0x3030, 0x3031,
  0x3032, 0x3033, 0x3034, 0x3035, 0x303B, 0x303D, 0x3041, 0x3043, 0x3045,
  0x3047, 0x3049, 0x3063, 0x3083, 0x3085, 0x3087, 0x308E, 0x3095, 0x3096,
  0x309B, 0x309C, 0x309D, 0x309E, 0x30A0, 0x30A1, 0x30A3, 0x30A5, 0x30A7,
  0x30A9, 0x30C3, 0x30E3, 0x30E5, 0x30E7, 0x30EE, 0x30F5, 0x30F6, 0x30FB,
  0x30FC, 0x30FD, 0x30FE, 0x2019, 0x201D, 0x2025, 0x2026, 0x203C, 0x2047,
  0x2048, 0x2049, 0xFF01, 0xFF09, 0xFF0C, 0xFF0E, 0xFF1A, 0xFF1B, 0xFF1F,
  0xFF3D, 0xFF5D, 0xFF60, 0xFF61, 0xFF63, 0xFF64, 0xFF65, 0xFF67, 0xFF68,
  0xFF69, 0xFF6A, 0xFF6B, 0xFF6C, 0xFF6D, 0xFF6E, 0xFF6F, 0xFF70, 0xFF9E,
  0xFF9F,
};

const Set<int> _openingCodePoints = <int>{
  0x0028, 0x005B, 0x007B, 0x2018, 0x201C, 0x201E, 0x3008, 0x300A, 0x300C,
  0x300E, 0x3010, 0x3014, 0x3016, 0x3018, 0x301A, 0x301D, 0xFF08, 0xFF3B,
  0xFF5B, 0xFF5F, 0xFF62,
};
