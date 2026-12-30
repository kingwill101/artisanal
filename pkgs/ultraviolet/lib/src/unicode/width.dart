/// `ansi.WcWidth` compatible terminal display-width calculations.
///
/// Width is measured in terminal columns: ASCII is 1, CJK/emoji are 2,
/// combining marks and zero-width controls are 0, and East Asian Ambiguous
/// characters use [ambiguousWidth] (1 by default, configurable to 2).
///
/// The width tables are curated in-source. A full generated Unicode 17 table
/// is tracked as follow-up; the cluster rules (ZWJ sequences, flags, combining
/// marks, skin-tone modifiers and variation selectors) are handled here.
library;

import 'grapheme.dart' as uni;
import 'bounded_string_int_cache.dart';

/// Runtime configuration for width calculations that depend on terminal
/// behavior.
///
/// Some terminals render emoji as 1 cell wide, others as 2. Our cell-buffer
/// renderer needs to match the terminal’s behavior to avoid overwriting
/// graphemes during incremental updates.
///
/// Default is 2 (Unicode wide emoji behavior).
int get emojiPresentationWidth => _emojiPresentationWidth;

set emojiPresentationWidth(int width) => setEmojiPresentationWidth(width);

int _emojiPresentationWidth = 2;

/// Sets the display width used for emoji presentation characters.
///
/// Values outside {1,2} are ignored.
void setEmojiPresentationWidth(int width) {
  if (width != 1 && width != 2) return;
  if (_emojiPresentationWidth == width) return;
  _emojiPresentationWidth = width;
  _unicodeStringWidthCache.clear();
}

/// Display width used for East Asian Ambiguous characters.
///
/// Defaults to 1 (ordinary terminal behavior). Terminals configured for CJK
/// ambiguous-width rendering should set this to 2.
int get ambiguousWidth => _ambiguousWidth;

set ambiguousWidth(int width) => setAmbiguousWidth(width);

int _ambiguousWidth = 1;

/// Sets the display width used for East Asian Ambiguous characters.
///
/// Values outside {1,2} are ignored. Changing this clears the string width
/// cache so cached measurements follow the new mode.
void setAmbiguousWidth(int width) {
  if (width != 1 && width != 2) return;
  if (_ambiguousWidth == width) return;
  _ambiguousWidth = width;
  _unicodeStringWidthCache.clear();
}

/// Maximum number of entries in [_unicodeStringWidthCache].
const _unicodeStringWidthCacheLimit = 2048;
const _unicodeStringWidthCacheMaxLength = 4096;
const _unicodeStringWidthCacheMaxBytes = 256 * 1024;

final _unicodeStringWidthCache = BoundedStringIntCache(
  maxEntries: _unicodeStringWidthCacheLimit,
  maxKeyLength: _unicodeStringWidthCacheMaxLength,
  maxKeyBytes: _unicodeStringWidthCacheMaxBytes,
);

int? _cachedStringWidth(String s) => _unicodeStringWidthCache[s];

void _cacheStringWidth(String s, int width) {
  _unicodeStringWidthCache[s] = width;
}

/// Specifies the method used to calculate character display width.
enum WidthMethod { grapheme, wcwidth }

/// Extension on [WidthMethod] providing string width calculation.
extension WidthMethodX on WidthMethod {
  /// Calculates the display width of [s] using grapheme cluster iteration.
  ///
  /// Each grapheme cluster is measured individually. Clusters containing
  /// U+FE0F (emoji presentation selector) are widened to
  /// [emojiPresentationWidth] when the base rune would otherwise be narrow.
  int stringWidth(String s) {
    final asciiWidth = _asciiStringWidth(s);
    if (asciiWidth != null) return asciiWidth;

    final cachedWidth = _cachedStringWidth(s);
    if (cachedWidth != null) return cachedWidth;

    final simpleUnicodeWidth = _simpleUnicodeStringWidth(s);
    if (simpleUnicodeWidth != null) {
      _cacheStringWidth(s, simpleUnicodeWidth);
      return simpleUnicodeWidth;
    }

    var width = 0;
    // Count display width per grapheme cluster to avoid double-counting
    // multi-codepoint clusters (e.g. ZWJ emoji sequences, flags, modifiers).
    // Regional-indicator pairs form one flag glyph even when the grapheme
    // iterator yields each RI separately, so pair single-RI clusters here
    // with one-cluster lookahead (no allocation beyond the iterator).
    final iter = uni.graphemes(s).iterator;
    String? nextCluster() => iter.moveNext() ? iter.current : null;
    var current = nextCluster();
    while (current != null) {
      if (_isSingleRegionalIndicator(current)) {
        final next = nextCluster();
        if (next != null && _isSingleRegionalIndicator(next)) {
          width += emojiPresentationWidth;
          current = nextCluster();
          continue;
        }
        width += _graphemeWidth(current);
        current = next;
        continue;
      }
      width += _graphemeWidth(current);
      current = nextCluster();
    }
    _cacheStringWidth(s, width);
    return width;
  }
}

/// Returns the terminal display width of [s], counting per grapheme cluster.
///
/// This is a convenience wrapper around [WidthMethodX.stringWidth] using the
/// default grapheme-based method.
int stringWidth(String s) => WidthMethod.grapheme.stringWidth(s);

/// Returns the maximum display width across all lines in [s].
///
/// The input is treated as newline-separated rows; width resets after each
/// newline. This matches how layout code interprets terminal cell widths.
int maxLineWidth(String s) {
  if (s.isEmpty) return 0;
  if (!s.contains('\n') && !s.contains('\r')) {
    return stringWidth(s);
  }

  final normalized = s.replaceAll('\r\n', '\n');
  var maxWidth = 0;
  for (final line in normalized.split('\n')) {
    final w = stringWidth(line);
    if (w > maxWidth) maxWidth = w;
  }
  return maxWidth;
}

/// 128-byte lookup table for ASCII character widths.
///
/// - 0x00–0x1F and 0x7F → 0 (control characters)
/// - 0x20–0x7E          → 1 (printable ASCII)
///
/// Fits in a single cache line on modern CPUs.
int? _asciiStringWidth(String s) {
  var width = 0;
  for (var i = 0; i < s.length; i++) {
    final unit = s.codeUnitAt(i);
    if (unit >= 0x80) return null;
    if (unit >= 0x20 && unit != 0x7F) {
      width++;
    }
  }
  return width;
}

int? _simpleUnicodeStringWidth(String s) {
  var width = 0;
  for (var i = 0; i < s.length; i++) {
    final unit = s.codeUnitAt(i);
    if (_requiresGraphemeFallback(unit)) return null;
    width += runeWidth(unit);
  }
  return width;
}

bool _requiresGraphemeFallback(int unit) {
  if (unit >= 0xD800 && unit <= 0xDFFF) return true;
  if (unit == 0x200C || unit == 0x200D) return true;
  if (unit >= 0xFE00 && unit <= 0xFE0F) return true;
  if (unit == 0x20E3) return true; // combining enclosing keycap
  return false;
}

/// Returns the display width of a grapheme cluster.
///
/// Cluster width follows terminal shaping rules: control/zero-width code
/// points are 0, east Asian wide characters and emoji are 2, and combining
/// marks, variation selectors, skin-tone modifiers and joiners stay attached
/// to their base instead of adding columns. Regional-indicator pairs form one
/// two-column flag cluster. Text/emoji variation selectors switch a
/// pictographic base between 1 and [emojiPresentationWidth].
int _graphemeWidth(String g) {
  final cps = g.runes.toList(growable: false);
  if (cps.isEmpty) return 0;
  final first = cps.first;

  if (_isRegionalIndicator(first)) {
    if (cps.length > 1 && _isRegionalIndicator(cps[1])) {
      return emojiPresentationWidth;
    }
    return runeWidth(first);
  }

  var width = runeWidth(first);
  final pictographic = _isPictographic(first);
  var i = 1;
  while (i < cps.length) {
    final cp = cps[i];
    if (cp == 0xFE0F) {
      // VS16 upgrades bases carrying the Unicode Emoji property (e.g.
      // U+2713 CHECK MARK: Emoji=yes, Emoji_Presentation=no) to wide;
      // ordinary letters (e + VS16) stay narrow. Zero-width bases stay 0.
      if (width > 0 && (pictographic || _isEmojiBase(first))) {
        width = emojiPresentationWidth;
      }
    } else if (cp == 0xFE0E) {
      if (pictographic) width = 1;
    } else if (cp == 0x20E3) {
      if (_isKeycapBase(first)) width = emojiPresentationWidth;
    } else if (cp == 0x200D) {
      final joined = i + 1 < cps.length ? cps[i + 1] : 0;
      if (pictographic && _isPictographic(joined)) {
        // A joined pictographic sequence is one glyph, even when neither
        // BMP partner is emoji-presentation by itself.
        width = emojiPresentationWidth;
        i += 2;
        continue;
      }
    } else if (_isSkinToneModifier(cp)) {
      if (pictographic) width = emojiPresentationWidth;
    }
    i++;
  }
  return width;
}

/// Returns the display width of a single Unicode code point.
///
/// Control characters, combining marks, and zero-width characters return 0.
/// CJK, fullwidth, and emoji characters return 2 (or
/// [emojiPresentationWidth]). East Asian Ambiguous characters use
/// [ambiguousWidth] (1 by default, 2 for CJK-configured terminals). All others
/// return 1.
int runeWidth(int rune) {
  // Control characters and null
  if (rune < 32 || (rune >= 0x7F && rune < 0xA0)) {
    return 0;
  }

  // Zero-width format characters, selectors, and common combining blocks.
  if (_isFastZeroWidth(rune)) return 0;

  // Wide characters (CJK + fullwidth ranges).
  if ((rune >= 0x1100 && rune <= 0x115F) || // Hangul Jamo initials
      (rune >= 0x2E80 && rune <= 0x9FFF) || // CJK
      (rune >= 0xAC00 && rune <= 0xD7A3) || // Hangul Syllables
      (rune >= 0xF900 && rune <= 0xFAFF) || // CJK Compatibility
      (rune >= 0xFE10 && rune <= 0xFE1F) || // Vertical Forms
      (rune >= 0xFE30 && rune <= 0xFE6F) || // CJK Compatibility Forms
      (rune >= 0xFF00 && rune <= 0xFF60) || // Fullwidth ASCII
      (rune >= 0xFFE0 && rune <= 0xFFE6) || // Fullwidth symbols
      (rune >= 0x20000 && rune <= 0x3FFFF)) {
    return 2;
  }

  // Emoji / symbol characters that terminals render as wide (2 cells).
  // These are below U+2E80 (the CJK range start) but have emoji presentation
  // in most terminals.
  if (_isEmojiPresentation(rune)) {
    return emojiPresentationWidth;
  }

  // Emoji ranges in Supplementary Multilingual Plane (U+1Fxxx).
  // Known approximation: full Unicode 17 emoji-presentation spans still need
  // generation from a checked-in data source (see width follow-up notes).
  if ((rune >= 0x1F000 && rune <= 0x1F02F) || // Mahjong Tiles, Dominos
      (rune >= 0x1F0A0 && rune <= 0x1F0FF) || // Playing Cards
      // Enclosed Alphanumeric Supplement code points with emoji
      // presentation (🅰 🅱 🅾 🅿, 🆎, 🆑-🆚). The rest of the block
      // (🄀-🄿 etc.) is text presentation and stays narrow.
      (rune >= 0x1F170 && rune <= 0x1F171) ||
      (rune >= 0x1F17E && rune <= 0x1F17F) ||
      rune == 0x1F18E ||
      (rune >= 0x1F191 && rune <= 0x1F19A) ||
      // Regional indicators are East Asian Wide; a pair forms one flag
      // cluster of this width (see stringWidth pairing).
      (rune >= 0x1F1E6 && rune <= 0x1F1FF) ||
      (rune >= 0x1F200 && rune <= 0x1F2FF) || // Enclosed Ideographic Supplement
      (rune >= 0x1F300 &&
          rune <= 0x1F9FF) || // Misc Symbols/Pictographs, Emoticons, etc.
      (rune >= 0x1FA00 &&
          rune <= 0x1FAFF)) {
    // Symbols and Pictographs Extended-A
    return emojiPresentationWidth;
  }

  // Remaining combining marks and zero-width format characters (scripts,
  // Hangul medial/final jamo, variation controls, tags).
  if (_isOtherZeroWidth(rune)) return 0;

  if (_ambiguousWidth != 1 && _isEastAsianAmbiguous(rune)) {
    return _ambiguousWidth;
  }

  return 1;
}

bool _isFastZeroWidth(int r) {
  return (r >= 0x0300 && r <= 0x036F) ||
      (r >= 0x1AB0 && r <= 0x1AFF) ||
      (r >= 0x1DC0 && r <= 0x1DFF) ||
      (r >= 0x20D0 && r <= 0x20F0) ||
      (r >= 0xFE20 && r <= 0xFE2F) ||
      (r >= 0x200B && r <= 0x200F) ||
      (r >= 0x202A && r <= 0x202E) ||
      (r >= 0x2060 && r <= 0x206F) ||
      (r >= 0xFE00 && r <= 0xFE0F) ||
      (r >= 0xFEFF && r <= 0xFEFF) ||
      (r >= 0x302A && r <= 0x302D) ||
      (r >= 0x3099 && r <= 0x309A) ||
      (r >= 0xFFF9 && r <= 0xFFFB) ||
      (r >= 0xE0001 && r <= 0xE0001) ||
      (r >= 0xE0020 && r <= 0xE007F) ||
      (r >= 0xE0100 && r <= 0xE01EF);
}

// Curated BMP combining-mark and zero-width ranges. This covers the common
// scripts and controls used by terminal text; generating the full Unicode 17
// table from checked-in data is tracked as follow-up.
const List<int> _zeroWidthRanges = <int>[
  0x0483, 0x0489,
  0x0591, 0x05BD,
  0x05BF, 0x05BF,
  0x05C1, 0x05C2,
  0x05C4, 0x05C5,
  0x05C7, 0x05C7,
  0x0600, 0x0605,
  0x0610, 0x061A,
  0x061C, 0x061C,
  0x064B, 0x065F,
  0x0670, 0x0670,
  0x06D6, 0x06DD,
  0x06DF, 0x06E4,
  0x06E7, 0x06E8,
  0x06EA, 0x06ED,
  0x070F, 0x070F,
  0x0711, 0x0711,
  0x0730, 0x074A,
  0x07A6, 0x07B0,
  0x07EB, 0x07F3,
  0x07FD, 0x07FD,
  0x0816, 0x0819,
  0x081B, 0x0823,
  0x0825, 0x0827,
  0x0829, 0x082D,
  0x0859, 0x085B,
  0x0890, 0x0891,
  0x0897, 0x089F,
  0x08CA, 0x0902,
  0x093A, 0x093A,
  0x093C, 0x093C,
  0x0941, 0x0948,
  0x094D, 0x094D,
  0x0951, 0x0957,
  0x0962, 0x0963,
  0x0981, 0x0981,
  0x09BC, 0x09BC,
  0x09C1, 0x09C4,
  0x09CD, 0x09CD,
  0x09E2, 0x09E3,
  0x09FE, 0x09FE,
  0x0A01, 0x0A02,
  0x0A3C, 0x0A3C,
  0x0A41, 0x0A42,
  0x0A47, 0x0A48,
  0x0A4B, 0x0A4D,
  0x0A51, 0x0A51,
  0x0A70, 0x0A71,
  0x0A75, 0x0A75,
  0x0A81, 0x0A82,
  0x0ABC, 0x0ABC,
  0x0AC1, 0x0AC5,
  0x0AC7, 0x0AC8,
  0x0ACD, 0x0ACD,
  0x0AE2, 0x0AE3,
  0x0AFA, 0x0AFF,
  0x0B01, 0x0B01,
  0x0B3C, 0x0B3C,
  0x0B3F, 0x0B3F,
  0x0B41, 0x0B44,
  0x0B4D, 0x0B4D,
  0x0B55, 0x0B56,
  0x0B62, 0x0B63,
  0x0B82, 0x0B82,
  0x0BC0, 0x0BC0,
  0x0BCD, 0x0BCD,
  0x0C00, 0x0C00,
  0x0C04, 0x0C04,
  0x0C3C, 0x0C3C,
  0x0C3E, 0x0C40,
  0x0C46, 0x0C48,
  0x0C4A, 0x0C4D,
  0x0C55, 0x0C56,
  0x0C62, 0x0C63,
  0x0C81, 0x0C81,
  0x0CBC, 0x0CBC,
  0x0CBF, 0x0CBF,
  0x0CC6, 0x0CC6,
  0x0CCC, 0x0CCD,
  0x0CE2, 0x0CE3,
  0x0D00, 0x0D01,
  0x0D3B, 0x0D3C,
  0x0D41, 0x0D44,
  0x0D4D, 0x0D4D,
  0x0D62, 0x0D63,
  0x0D81, 0x0D81,
  0x0DCA, 0x0DCA,
  0x0DD2, 0x0DD4,
  0x0DD6, 0x0DD6,
  0x0E31, 0x0E31,
  0x0E34, 0x0E3A,
  0x0E47, 0x0E4E,
  0x0EB1, 0x0EB1,
  0x0EB4, 0x0EBC,
  0x0EC8, 0x0ECE,
  0x0F18, 0x0F19,
  0x0F35, 0x0F35,
  0x0F37, 0x0F37,
  0x0F39, 0x0F39,
  0x0F71, 0x0F7E,
  0x0F80, 0x0F84,
  0x0F86, 0x0F87,
  0x0F8D, 0x0F97,
  0x0F99, 0x0FBC,
  0x0FC6, 0x0FC6,
  0x102D, 0x1030,
  0x1032, 0x1037,
  0x1039, 0x103A,
  0x103D, 0x103E,
  0x1058, 0x1059,
  0x105E, 0x1060,
  0x1071, 0x1074,
  0x1082, 0x1082,
  0x1085, 0x1086,
  0x108D, 0x108D,
  0x109D, 0x109D,
  0x1160, 0x11FF,
  0x135D, 0x135F,
  0x1712, 0x1714,
  0x1732, 0x1733,
  0x1752, 0x1753,
  0x1772, 0x1773,
  0x17B4, 0x17B5,
  0x17B7, 0x17BD,
  0x17C6, 0x17C6,
  0x17C9, 0x17D3,
  0x17DD, 0x17DD,
  0x180B, 0x180F,
  0x1885, 0x1886,
  0x18A9, 0x18A9,
  0x1920, 0x1922,
  0x1927, 0x1928,
  0x1932, 0x1932,
  0x1939, 0x193B,
  0x1A17, 0x1A18,
  0x1A1B, 0x1A1B,
  0x1A56, 0x1A56,
  0x1A58, 0x1A5E,
  0x1A60, 0x1A60,
  0x1A62, 0x1A62,
  0x1A65, 0x1A6C,
  0x1A73, 0x1A7C,
  0x1A7F, 0x1A7F,
  0x1AB0, 0x1ADD,
  0x1AE0, 0x1AEB,
  0x1B00, 0x1B03,
  0x1B34, 0x1B34,
  0x1B36, 0x1B3A,
  0x1B3C, 0x1B3C,
  0x1B42, 0x1B42,
  0x1B6B, 0x1B73,
  0x1B80, 0x1B81,
  0x1BA2, 0x1BA5,
  0x1BA8, 0x1BA9,
  0x1BAB, 0x1BAD,
  0x1BE6, 0x1BE6,
  0x1BE8, 0x1BE9,
  0x1BED, 0x1BED,
  0x1BEF, 0x1BF1,
  0x1C2C, 0x1C33,
  0x1C36, 0x1C37,
  0x1CD0, 0x1CD2,
  0x1CD4, 0x1CE0,
  0x1CE2, 0x1CE8,
  0x1CED, 0x1CED,
  0x1CF4, 0x1CF4,
  0x1CF8, 0x1CF9,
  0x20D0, 0x20F0,
  0x2CEF, 0x2CF1,
  0x2D7F, 0x2D7F,
  0x2DE0, 0x2DFF,
  0xA66F, 0xA672,
  0xA674, 0xA67D,
  0xA69E, 0xA69F,
  0xA6F0, 0xA6F1,
  0xA802, 0xA802,
  0xA806, 0xA806,
  0xA80B, 0xA80B,
  0xA825, 0xA826,
  0xA82C, 0xA82C,
  0xA8C4, 0xA8C5,
  0xA8E0, 0xA8F1,
  0xA8FF, 0xA8FF,
  0xA926, 0xA92D,
  0xA947, 0xA951,
  0xA980, 0xA982,
  0xA9B3, 0xA9B3,
  0xA9B6, 0xA9B9,
  0xA9BC, 0xA9BD,
  0xA9E5, 0xA9E5,
  0xAA29, 0xAA2E,
  0xAA31, 0xAA32,
  0xAA35, 0xAA36,
  0xAA43, 0xAA43,
  0xAA4C, 0xAA4C,
  0xAA7C, 0xAA7C,
  0xAAB0, 0xAAB0,
  0xAAB2, 0xAAB4,
  0xAAB7, 0xAAB8,
  0xAABE, 0xAABF,
  0xAAC1, 0xAAC1,
  0xAAEC, 0xAAED,
  0xAAF6, 0xAAF6,
  0xABE5, 0xABE5,
  0xABE8, 0xABE8,
  0xABED, 0xABED,
  0xD7B0, 0xD7FF,
  0xFB1E, 0xFB1E,
];

bool _isOtherZeroWidth(int r) {
  for (var i = 0; i < _zeroWidthRanges.length; i += 2) {
    final start = _zeroWidthRanges[i];
    if (r < start) return false;
    if (r <= _zeroWidthRanges[i + 1]) return true;
  }
  return false;
}

bool _isRegionalIndicator(int r) => r >= 0x1F1E6 && r <= 0x1F1FF;

bool _isSkinToneModifier(int r) => r >= 0x1F3FB && r <= 0x1F3FF;

bool _isSingleRegionalIndicator(String g) {
  final runes = g.runes;
  return runes.length == 1 && _isRegionalIndicator(runes.first);
}

bool _isKeycapBase(int r) =>
    (r >= 0x30 && r <= 0x39) || r == 0x23 || r == 0x2A;

// BMP code points with the Unicode Emoji property but not necessarily
// pictographic/emoji-presentation (dingbats, misc symbols, arrows…).
// VS16 after one of these requests emoji presentation and widens.
bool _isEmojiBase(int r) => _inRanges(r, _bmpEmojiRanges);

const List<int> _bmpEmojiRanges = <int>[
  0x203C, 0x203C,
  0x2049, 0x2049,
  0x2122, 0x2122,
  0x2139, 0x2139,
  0x2194, 0x2199,
  0x21A9, 0x21AA,
  0x231A, 0x231B,
  0x2328, 0x2328,
  0x23CF, 0x23CF,
  0x23E9, 0x23FA,
  0x24C2, 0x24C2,
  0x25AA, 0x25AB,
  0x25B6, 0x25B6,
  0x25C0, 0x25C0,
  0x25FB, 0x25FE,
  0x2600, 0x2605,
  0x2607, 0x2612,
  0x2614, 0x2685,
  0x2692, 0x2705,
  0x2708, 0x27BF,
  0x2934, 0x2935,
  0x3030, 0x3030,
  0x303D, 0x303D,
  0x3297, 0x3297,
  0x3299, 0x3299,
];

bool _isPictographic(int r) {
  if (r >= 0x1F000 && r <= 0x1FAFF) {
    return !_isRegionalIndicator(r);
  }
  if (r >= 0x1FC00 && r <= 0x1FFFD) return true;
  return _inRanges(r, _bmpPictographicRanges);
}

bool _isEastAsianAmbiguous(int r) => _inRanges(r, _ambiguousRanges);

bool _inRanges(int r, List<int> ranges) {
  for (var i = 0; i < ranges.length; i += 2) {
    final start = ranges[i];
    if (r < start) return false;
    if (r <= ranges[i + 1]) return true;
  }
  return false;
}

// Curated subset of East Asian Ambiguous (EAW=A) ranges needed for terminal
// width configuration. Full Unicode 17 ambiguous data generation is follow-up.
const List<int> _ambiguousRanges = <int>[
  0x00A1, 0x00A1,
  0x00A4, 0x00A4,
  0x00A7, 0x00A8,
  0x00AA, 0x00AA,
  0x00AE, 0x00AE,
  0x00B0, 0x00B4,
  0x00B6, 0x00BA,
  0x00BC, 0x00BF,
  0x00C6, 0x00C6,
  0x00D0, 0x00D0,
  0x00D7, 0x00D8,
  0x00DE, 0x00E1,
  0x00E6, 0x00E6,
  0x00E8, 0x00EA,
  0x00EC, 0x00ED,
  0x00F0, 0x00F0,
  0x00F2, 0x00F3,
  0x00F7, 0x00FA,
  0x00FC, 0x00FC,
  0x00FE, 0x00FE,
  0x0101, 0x0101,
  0x0111, 0x0111,
  0x0113, 0x0113,
  0x011B, 0x011B,
  0x0126, 0x0127,
  0x012B, 0x012B,
  0x0131, 0x0133,
  0x0138, 0x0138,
  0x013F, 0x0142,
  0x0144, 0x0144,
  0x0148, 0x014B,
  0x014D, 0x014D,
  0x0152, 0x0153,
  0x0166, 0x0167,
  0x016B, 0x016B,
  0x01CE, 0x01CE,
  0x01D0, 0x01D0,
  0x01D2, 0x01D2,
  0x01D4, 0x01D4,
  0x01D6, 0x01D6,
  0x01D8, 0x01D8,
  0x01DA, 0x01DA,
  0x01DC, 0x01DC,
  0x0251, 0x0251,
  0x0261, 0x0261,
  0x02C4, 0x02C4,
  0x02C7, 0x02C7,
  0x02C9, 0x02CB,
  0x02CD, 0x02CD,
  0x02D0, 0x02D0,
  0x02D8, 0x02DB,
  0x02DD, 0x02DD,
  0x02DF, 0x02DF,
  0x0391, 0x03A1,
  0x03A3, 0x03A9,
  0x03B1, 0x03C1,
  0x03C3, 0x03C9,
  0x0401, 0x0401,
  0x0410, 0x044F,
  0x0451, 0x0451,
  0x2010, 0x2010,
  0x2013, 0x2016,
  0x2018, 0x2019,
  0x201C, 0x201D,
  0x2020, 0x2022,
  0x2024, 0x2027,
  0x2030, 0x2030,
  0x2032, 0x2033,
  0x2035, 0x2035,
  0x203B, 0x203B,
  0x203E, 0x203E,
  0x2074, 0x2074,
  0x207F, 0x207F,
  0x2081, 0x2084,
  0x20AC, 0x20AC,
  0x2103, 0x2103,
  0x2105, 0x2105,
  0x2109, 0x2109,
  0x2113, 0x2113,
  0x2116, 0x2116,
  0x2121, 0x2122,
  0x2126, 0x2126,
  0x212B, 0x212B,
  0x2153, 0x2154,
  0x215B, 0x215E,
  0x2160, 0x216B,
  0x2170, 0x2179,
  0x2189, 0x2189,
  0x2190, 0x2199,
  0x21B8, 0x21B9,
  0x21D2, 0x21D2,
  0x21D4, 0x21D4,
  0x21E7, 0x21E7,
  0x2200, 0x2200,
  0x2202, 0x2203,
  0x2207, 0x2208,
  0x220B, 0x220B,
  0x220F, 0x220F,
  0x2211, 0x2211,
  0x2215, 0x2215,
  0x221A, 0x221A,
  0x221D, 0x2220,
  0x2223, 0x2223,
  0x2225, 0x2225,
  0x2227, 0x222C,
  0x222E, 0x222E,
  0x2234, 0x2237,
  0x223C, 0x223D,
  0x2248, 0x2248,
  0x224C, 0x224C,
  0x2252, 0x2252,
  0x2260, 0x2261,
  0x2264, 0x2267,
  0x226A, 0x226B,
  0x226E, 0x226F,
  0x2282, 0x2283,
  0x2286, 0x2287,
  0x2295, 0x2295,
  0x2299, 0x2299,
  0x22A5, 0x22A5,
  0x22BF, 0x22BF,
  0x2312, 0x2312,
  0x2460, 0x24E9,
  0x24EB, 0x254B,
  0x2550, 0x2573,
  0x2580, 0x258F,
  0x2592, 0x2595,
  0x25A0, 0x25A1,
  0x25A3, 0x25A9,
  0x25B2, 0x25B3,
  0x25B6, 0x25B7,
  0x25BC, 0x25BD,
  0x25C0, 0x25C1,
  0x25C6, 0x25C8,
  0x25CB, 0x25CB,
  0x25CE, 0x25D1,
  0x25E2, 0x25E5,
  0x25EF, 0x25EF,
  0x2605, 0x2606,
  0x2609, 0x2609,
  0x260E, 0x260F,
  0x261C, 0x261C,
  0x261E, 0x261E,
  0x2640, 0x2640,
  0x2642, 0x2642,
  0x2660, 0x2661,
  0x2663, 0x2665,
  0x2667, 0x266A,
  0x266C, 0x266D,
  0x266F, 0x266F,
  0x269E, 0x269F,
  0x26BF, 0x26BF,
  0x26C6, 0x26CD,
  0x26CF, 0x26D3,
  0x26D5, 0x26E1,
  0x26E3, 0x26E3,
  0x26E8, 0x26E9,
  0x26EB, 0x26F1,
  0x26F4, 0x26F4,
  0x26F6, 0x26F9,
  0x26FB, 0x26FC,
  0x26FE, 0x26FF,
  0x273D, 0x273D,
  0x2776, 0x277F,
  0x2B56, 0x2B59,
  0x3248, 0x324F,
  0xFFFD, 0xFFFD,
  0x1F100, 0x1F10A,
  0x1F110, 0x1F12D,
  0x1F130, 0x1F169,
  0x1F170, 0x1F18D,
  0x1F18F, 0x1F190,
  0x1F19B, 0x1F1AC,
];

// Curated BMP Extended_Pictographic ranges used for selector/ZWJ cluster
// semantics. Supplementary pictographs are checked by range above.
const List<int> _bmpPictographicRanges = <int>[
  0x00A9, 0x00A9,
  0x00AE, 0x00AE,
  0x203C, 0x203C,
  0x2049, 0x2049,
  0x2122, 0x2122,
  0x2139, 0x2139,
  0x2194, 0x2199,
  0x21A9, 0x21AA,
  0x231A, 0x231B,
  0x2328, 0x2328,
  0x23CF, 0x23CF,
  0x23E9, 0x23F3,
  0x23F8, 0x23FA,
  0x24C2, 0x24C2,
  0x25AA, 0x25AB,
  0x25B6, 0x25B6,
  0x25C0, 0x25C0,
  0x25FB, 0x25FE,
  0x2600, 0x2604,
  0x260E, 0x260E,
  0x2611, 0x2611,
  0x2614, 0x2615,
  0x2618, 0x2618,
  0x261D, 0x261D,
  0x2620, 0x2620,
  0x2622, 0x2623,
  0x2626, 0x2626,
  0x262A, 0x262A,
  0x262E, 0x262F,
  0x2638, 0x263A,
  0x2640, 0x2640,
  0x2642, 0x2642,
  0x2648, 0x2653,
  0x265F, 0x2660,
  0x2663, 0x2663,
  0x2665, 0x2666,
  0x2668, 0x2668,
  0x267B, 0x267B,
  0x267E, 0x267F,
  0x2692, 0x2697,
  0x2699, 0x2699,
  0x269B, 0x269C,
  0x26A0, 0x26A1,
  0x26A7, 0x26A7,
  0x26AA, 0x26AB,
  0x26B0, 0x26B1,
  0x26BD, 0x26BE,
  0x26C4, 0x26C5,
  0x26C8, 0x26C8,
  0x26CE, 0x26CF,
  0x26D1, 0x26D1,
  0x26D3, 0x26D4,
  0x26E9, 0x26EA,
  0x26F0, 0x26F5,
  0x26F7, 0x26FA,
  0x26FD, 0x26FD,
  0x2702, 0x2702,
  0x2705, 0x2705,
  0x2708, 0x270D,
  0x270F, 0x270F,
  0x2712, 0x2712,
  0x2714, 0x2714,
  0x2716, 0x2716,
  0x271D, 0x271D,
  0x2721, 0x2721,
  0x2728, 0x2728,
  0x2733, 0x2734,
  0x2744, 0x2744,
  0x2747, 0x2747,
  0x274C, 0x274C,
  0x274E, 0x274E,
  0x2753, 0x2755,
  0x2757, 0x2757,
  0x2763, 0x2764,
  0x2795, 0x2797,
  0x27A1, 0x27A1,
  0x27B0, 0x27B0,
  0x27BF, 0x27BF,
  0x2934, 0x2935,
  0x2B05, 0x2B07,
  0x2B1B, 0x2B1C,
  0x2B50, 0x2B50,
  0x2B55, 0x2B55,
  0x3030, 0x3030,
  0x303D, 0x303D,
  0x3297, 0x3297,
  0x3299, 0x3299,
];

/// Returns true if [rune] has the Unicode `Emoji_Presentation=Yes` property,
/// meaning terminals render it as 2 cells wide by default (without needing
/// U+FE0F variation selector).
///
/// Characters with `Emoji_Presentation=No` are text-default and rendered at
/// width 1. They only become width 2 when followed by U+FE0F, which is
/// handled separately in [WidthMethodX.stringWidth].
///
/// Source: Unicode Emoji Data 15.1 — emoji-data.txt
bool _isEmojiPresentation(int r) {
  // Miscellaneous Technical
  if (r == 0x231A || r == 0x231B) return true; // ⌚⌛
  if (r >= 0x23E9 && r <= 0x23EC) return true; // ⏩⏪⏫⏬
  if (r == 0x23F0) return true; // ⏰
  if (r == 0x23F3) return true; // ⏳

  // Geometric Shapes
  if (r >= 0x25FD && r <= 0x25FE) return true; // ◽◾

  // Miscellaneous Symbols (U+2600..U+26FF) — ONLY Emoji_Presentation=Yes
  if (r == 0x2614 || r == 0x2615) return true; // ☔☕
  if (r >= 0x2648 && r <= 0x2653) return true; // ♈♉♊♋♌♍♎♏♐♑♒♓
  if (r == 0x267F) return true; // ♿
  if (r == 0x2693) return true; // ⚓
  if (r == 0x26A1) return true; // ⚡
  if (r == 0x26AA || r == 0x26AB) return true; // ⚪⚫
  if (r == 0x26BD || r == 0x26BE) return true; // ⚽⚾
  if (r == 0x26C4 || r == 0x26C5) return true; // ⛄⛅
  if (r == 0x26CE) return true; // ⛎
  if (r == 0x26D4) return true; // ⛔
  if (r == 0x26EA) return true; // ⛪
  if (r == 0x26F2 || r == 0x26F3) return true; // ⛲⛳
  if (r == 0x26F5) return true; // ⛵
  if (r == 0x26FA) return true; // ⛺
  if (r == 0x26FD) return true; // ⛽

  // Dingbats (U+2700..U+27BF) — ONLY Emoji_Presentation=Yes
  if (r == 0x2705) return true; // ✅
  if (r == 0x270A || r == 0x270B) return true; // ✊✋
  if (r == 0x2728) return true; // ✨
  if (r == 0x274C) return true; // ❌
  if (r == 0x274E) return true; // ❎
  if (r >= 0x2753 && r <= 0x2755) return true; // ❓❔❕
  if (r == 0x2757) return true; // ❗
  if (r >= 0x2795 && r <= 0x2797) return true; // ➕➖➗
  if (r == 0x27B0) return true; // ➰
  if (r == 0x27BF) return true; // ➿

  // Misc Symbols and Arrows
  if (r == 0x2B1B || r == 0x2B1C) return true; // ⬛⬜
  if (r == 0x2B50) return true; // ⭐
  if (r == 0x2B55) return true; // ⭕

  return false;
}
