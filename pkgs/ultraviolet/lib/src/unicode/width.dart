/// `ansi.WcWidth` compatible terminal display-width calculations.
///
/// Width is measured in terminal columns: ASCII is 1, CJK/emoji are 2,
/// combining marks and zero-width controls are 0, and East Asian Ambiguous
/// characters use [ambiguousWidth] (1 by default, configurable to 2).
///
/// The width span tables are generated from a pinned Unicode 17.0.0 snapshot
/// by `tool/generate_unicode_tables.dart` (see `unicode_tables.dart`). The
/// cluster rules (ZWJ sequences, flags, combining marks, skin-tone modifiers
/// and variation selectors) are handled here.
library;

import 'grapheme.dart' as uni;
import 'bounded_string_int_cache.dart';
import 'unicode_tables.dart';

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

/// Whether the terminal shapes multi-codepoint emoji clusters (ZWJ
/// sequences, skin-tone modifiers, keycaps, VS16) into a single glyph.
///
/// Shaping terminals (Kitty, Ghostty, foot) advance a whole cluster by
/// [emojiPresentationWidth]. Non-shaping terminals (VTE/GNOME Terminal)
/// advance each codepoint separately: VS16 adds 0, a skin-tone modifier
/// adds its own emoji width, and ZWJ sequences add per component (a family
/// sequence advances 6 columns). Measured via cursor-position probes:
/// GNOME/VTE advances ❤️ by 1 and 👨‍👩‍👧 by 6; Kitty/Ghostty advance both by 2.
///
/// Default is true. Changing this clears the string width cache.
bool get emojiClusterShaping => _emojiClusterShaping;

set emojiClusterShaping(bool shaping) => setEmojiClusterShaping(shaping);

bool _emojiClusterShaping = true;

void setEmojiClusterShaping(bool shaping) {
  if (_emojiClusterShaping == shaping) return;
  _emojiClusterShaping = shaping;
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
  if (!_emojiClusterShaping) {
    // Non-shaping terminal: codepoints advance independently (VS16 and
    // ZWJ are zero-width runes; modifiers/joined components count fully).
    var width = 0;
    for (final rune in g.runes) {
      // VTE advances a regional indicator by 1 (a pair totals 2),
      // where runeWidth counts it wide.
      width += _isRegionalIndicator(rune) ? 1 : runeWidth(rune);
    }
    return width;
  }
  // Iterate runes in place instead of materializing a list per cluster:
  // this runs once per grapheme on every whole-string cache miss, and the
  // list (plus its growable backing) dominated that path in profiles.
  // The ZWJ branch needs one rune of lookahead, held in [cp]/[hasCp].
  final runes = g.runes.iterator;
  if (!runes.moveNext()) return 0;
  final first = runes.current;

  if (_isRegionalIndicator(first)) {
    if (runes.moveNext() && _isRegionalIndicator(runes.current)) {
      return emojiPresentationWidth;
    }
    return runeWidth(first);
  }

  var width = runeWidth(first);
  final pictographic = _isPictographic(first);
  var hasCp = runes.moveNext();
  var cp = hasCp ? runes.current : 0;
  while (hasCp) {
    if (cp == 0xFE0F) {
      // VS16 upgrades bases carrying the Unicode Emoji property (plus the
      // compatibility U+2713 CHECK MARK pinned by width tests) to wide;
      // ordinary letters (e + VS16) stay narrow. Zero-width bases stay 0.
      if (width > 0 && (pictographic || _isEmojiBase(first))) {
        width = emojiPresentationWidth;
      }
    } else if (cp == 0xFE0E) {
      if (pictographic) width = 1;
    } else if (cp == 0x20E3) {
      if (_isKeycapBase(first)) width = emojiPresentationWidth;
    } else if (cp == 0x200D) {
      final hasJoined = runes.moveNext();
      final joined = hasJoined ? runes.current : 0;
      if (pictographic && hasJoined && _isPictographic(joined)) {
        // A joined pictographic sequence is one glyph, even when neither
        // BMP partner is emoji-presentation by itself. Consume the joined
        // rune without reprocessing it, exactly as the indexed loop did.
        width = emojiPresentationWidth;
        hasCp = runes.moveNext();
        cp = hasCp ? runes.current : 0;
        continue;
      }
      // Not joined-pictographic: the joined rune (if any) is processed as
      // the next cp, matching the old i++ step onto it.
      cp = joined;
      hasCp = hasJoined;
      continue;
    } else if (_isSkinToneModifier(cp)) {
      if (pictographic) width = emojiPresentationWidth;
    }
    hasCp = runes.moveNext();
    if (hasCp) cp = runes.current;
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
  // ASCII fast path: controls/DEL are 0, printables are 1. No ASCII code
  // point appears in any width table below, so this is exact.
  if (rune < 0x80) return (rune >= 0x20 && rune != 0x7F) ? 1 : 0;

  // Control characters and null
  if (rune >= 0x7F && rune < 0xA0) {
    return 0;
  }

  // Zero-width format characters, selectors, and common combining blocks.
  if (_isFastZeroWidth(rune)) return 0;

  // Emoji-presentation code points use the configurable emoji width even
  // when East Asian Width also marks them Wide.
  if (_isEmojiPresentation(rune)) {
    return emojiPresentationWidth;
  }

  // Remaining combining marks and zero-width format characters (scripts,
  // Hangul medial/final jamo, variation controls, tags). Checked before the
  // wide table so combining marks like U+16FE4 stay zero-width.
  if (_isOtherZeroWidth(rune)) return 0;

  // Wide characters (East Asian Width W/F).
  if (_inRanges(rune, wideRanges)) return 2;

  if (_ambiguousWidth != 1 && _isEastAsianAmbiguous(rune)) {
    return _ambiguousWidth;
  }

  return 1;
}

// Fast path for the most common combining/format ranges. Full coverage lives
// in the generated zeroWidthRanges table checked by _isOtherZeroWidth.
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

bool _isOtherZeroWidth(int r) => _inRanges(r, zeroWidthRanges);

bool _isRegionalIndicator(int r) => r >= 0x1F1E6 && r <= 0x1F1FF;

bool _isSkinToneModifier(int r) => r >= 0x1F3FB && r <= 0x1F3FF;

bool _isSingleRegionalIndicator(String g) {
  // A single regional indicator is exactly one surrogate pair, so any
  // other length (multi-rune clusters, BMP runes) cannot qualify and
  // skips the rune iteration entirely.
  if (g.length != 2) return false;
  final hi = g.codeUnitAt(0);
  if (hi < 0xD800 || hi > 0xDBFF) return false;
  final lo = g.codeUnitAt(1);
  if (lo < 0xDC00 || lo > 0xDFFF) return false;
  final rune = 0x10000 + ((hi - 0xD800) << 10) + (lo - 0xDC00);
  return _isRegionalIndicator(rune);
}

bool _isKeycapBase(int r) => (r >= 0x30 && r <= 0x39) || r == 0x23 || r == 0x2A;

bool _isEmojiBase(int r) => _inRanges(r, emojiRanges);

bool _isPictographic(int r) => _inRanges(r, pictographicRanges);

bool _isEastAsianAmbiguous(int r) => _inRanges(r, ambiguousRanges);

bool _inRanges(int r, List<int> ranges) {
  // Tables are sorted, merged, non-overlapping (start, end) pairs; see
  // unicode_generated_tables_test.dart. Binary search keeps inclusive ends.
  var lo = 0;
  var hi = ranges.length ~/ 2;
  while (lo < hi) {
    final mid = (lo + hi) ~/ 2;
    final start = ranges[mid * 2];
    if (r < start) {
      hi = mid;
    } else if (r > ranges[mid * 2 + 1]) {
      lo = mid + 1;
    } else {
      return true;
    }
  }
  return false;
}

/// Returns true if [rune] has the Unicode `Emoji_Presentation=Yes` property,
/// meaning terminals render it as 2 cells wide by default (without needing
/// U+FE0F variation selector).
///
/// Characters with `Emoji_Presentation=No` are text-default and rendered at
/// width 1. They only become width 2 when followed by U+FE0F, which is
/// handled separately in [WidthMethodX.stringWidth].
///
/// Generated from the pinned Unicode 17.0.0 Emoji_Presentation property in
/// `tool/data/unicode_17.0.0_properties.txt`.
bool _isEmojiPresentation(int r) => _inRanges(r, emojiPresentationRanges);
