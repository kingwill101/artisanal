import 'package:test/test.dart';
import 'package:ultraviolet/ultraviolet.dart';
import 'package:ultraviolet/src/unicode/unicode_tables.dart';

void main() {
  tearDown(() {
    setEmojiPresentationWidth(2);
    setAmbiguousWidth(1);
  });

  group('generated Unicode 17.0.0 width tables', () {
    test('wide spans match sampled East_Asian_Width W/F code points', () {
      // Newly covered wide ranges outside the old curated approximations.
      expect(runeWidth(0xA960), 2, reason: 'Hangul Jamo Extended-A');
      expect(runeWidth(0x17000), 2, reason: 'Tangut ideograph');
      expect(runeWidth(0x1B000), 2, reason: 'Kana Extended-A');
      expect(runeWidth(0x20000), 2, reason: 'CJK Extension B');
      // Corrections for ranges the old broad table marked wide.
      expect(runeWidth(0x303F), 1, reason: 'IDEOGRAPHIC HALF FILL SPACE is N');
      expect(runeWidth(0x2E9A), 1, reason: 'unassigned UCD default is N');
      expect(runeWidth(0x3FFFE), 1, reason: 'noncharacter EAW is N');
    });

    test('zero-width spans cover supplementary marks and Cf/format', () {
      expect(runeWidth(0x1D167), 0, reason: 'supplementary combining mark');
      expect(runeWidth(0x16FE4), 0, reason: 'Khitan filler Mn EAW W');
      expect(runeWidth(0x1161), 0, reason: 'Hangul medial jamo');
      expect(runeWidth(0x0301), 0, reason: 'combining acute');
      expect(runeWidth(0x200B), 0, reason: 'ZWSP Cf');
    });

    test('ambiguous spans follow EAW=A and remain configurable', () {
      expect(runeWidth(0x00B1), 1);
      expect(runeWidth(0x1F170), 1, reason: 'EAW A, not EPres');
      setAmbiguousWidth(2);
      expect(runeWidth(0x00B1), 2);
      expect(runeWidth(0x03B1), 2);
      expect(runeWidth(0x2500), 2);
      expect(runeWidth(0x1F170), 2);
      expect(runeWidth(0x3248), 2);
      expect(stringWidth('±·α'), 6);
    });

    test('emoji presentation spans and text-default bases', () {
      final ew = emojiPresentationWidth;
      for (final cp in [
        0x1F004,
        0x1F0CF,
        0x1F18E,
        0x1F191,
        0x1F1FA,
        0x1F600,
        0x2705,
        0x2B50,
      ]) {
        expect(runeWidth(cp), ew, reason: 'U+${cp.toRadixString(16)}');
      }
      // Emoji=Yes but Emoji_Presentation=No stays text width until VS16.
      expect(runeWidth(0x1F321), 1);
      expect(stringWidth('\u{1F321}\uFE0F'), ew);
      expect(runeWidth(0x2600), 1);
      expect(stringWidth('\u2600\uFE0F'), ew);
      // Enclosed alphanumerics: only EPres code points are wide by default.
      expect(runeWidth(0x1F170), 1);
      expect(stringWidth('\u{1F170}\uFE0F'), ew);
      expect(runeWidth(0x1F18E), ew);
    });

    test('pictographic spans drive VS16/ZWJ clusters', () {
      final ew = emojiPresentationWidth;
      // U+2388 Extended_Pictographic (not Emoji) upgraded by VS16.
      expect(stringWidth('\u2388\uFE0F'), ew);
      // U+2605 is Extended_Pictographic but not Emoji in Unicode 17.
      expect(stringWidth('\u2605\uFE0F'), ew);
      expect(stringWidth('\u2605'), 1);
      // U+2713 is not Emoji in Unicode 17; width behavior is kept as the
      // compatibility base pinned by the existing width corpus.
      expect(runeWidth(0x2713), 1);
      expect(stringWidth('\u2713\uFE0F'), ew);
      // ZWJ joins generated pictographs into one emoji-width cluster.
      expect(stringWidth('\u{1F321}\u200D\u{1F321}'), ew);
    });

    test('generated tables are canonical spans', () {
      final tables = <String, List<int>>{
        'wide': wideRanges,
        'zeroWidth': zeroWidthRanges,
        'ambiguous': ambiguousRanges,
        'emoji': emojiRanges,
        'emojiPresentation': emojiPresentationRanges,
        'pictographic': pictographicRanges,
      };
      for (final entry in tables.entries) {
        final spans = entry.value;
        expect(spans.length.isEven, isTrue, reason: entry.key);
        expect(spans, isNotEmpty, reason: entry.key);
        var previousEnd = -1;
        for (var i = 0; i < spans.length; i += 2) {
          final start = spans[i];
          final end = spans[i + 1];
          expect(start, lessThanOrEqualTo(end), reason: entry.key);
          expect(end, lessThanOrEqualTo(0x10FFFF), reason: entry.key);
          expect(start, greaterThan(previousEnd + 1), reason: entry.key);
          expect(
            start <= 0xDFFF && end >= 0xD800,
            isFalse,
            reason: '${entry.key} span crosses surrogates',
          );
          previousEnd = end;
        }
      }
      // Keycap bases are excluded from the VS16 Emoji table; U+2713 is kept.
      for (final cp in [0x23, 0x2A, 0x30, 0x39]) {
        expect(_contains(emojiRanges, cp), isFalse, reason: '$cp');
      }
      expect(_contains(emojiRanges, 0x2713), isTrue);
    });
  });
}

bool _contains(List<int> spans, int cp) {
  for (var i = 0; i < spans.length; i += 2) {
    if (cp < spans[i]) return false;
    if (cp <= spans[i + 1]) return true;
  }
  return false;
}
