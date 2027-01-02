import 'package:test/test.dart';
import 'package:ultraviolet/ultraviolet.dart';

// Pins _graphemeWidth cluster semantics (ZWJ lookahead, regional
// indicators, variation selectors, keycaps, skin tones) after the
// list-free rune iteration rewrite. Expected values were recorded from
// the pre-rewrite implementation for both emoji presentation widths.
void main() {
  tearDown(() {
    setEmojiPresentationWidth(2);
    setAmbiguousWidth(1);
  });

  const cases = <String, String>{
    'singleRI': '\u{1F1E6}',
    'pairRI': '\u{1F1E6}\u{1F1E7}',
    'pairRIx': '\u{1F1E6}\u{1F1E7}x',
    'aRI': 'a\u{1F1E6}',
    'riOdd3': '\u{1F1E6}\u{1F1E7}\u{1F1E8}',
    'zwjPair': '\u{1F468}\u200D\u{1F469}',
    'zwjTrail': '\u{1F600}\u200D',
    'zwjLetter': '\u{1F600}\u200Da',
    'zwjLetterComb': '\u{1F600}\u200Da\u0301',
    'zwjNonPicComb': '\u{1F600}\u200D\u0301',
    'heartVS15': '\u2764\uFE0E',
    'heartVS16': '\u2764\uFE0F',
    'letterVS16': 'a\uFE0F',
    'keycap1': '1\uFE0F\u20E3',
    'keycapHash': '#\uFE0F\u20E3',
    'letterSkin': 'a\u{1F3FD}',
    'thumbSkin': '\u{1F44D}\u{1F3FD}',
    'eComb': 'e\u0301',
    'zwjAlone': '\u200D',
    'aZwj': 'a\u200D',
    'aZwjB': 'a\u200Db',
    'riComb': '\u{1F1E6}\u0301',
    'riPairComb': '\u{1F1E6}\u{1F1E7}\u0301',
    'sunVS16': '\u2600\uFE0F',
    'checkVS16': '\u2713\uFE0F',
    'family': '\u{1F468}\u200D\u{1F469}\u200D\u{1F467}\u200D\u{1F466}',
    'flagRainbow': '\u{1F3F3}\uFE0F\u200D\u{1F308}',
    'vsAfterZwjJoined': '\u2764\u200D\u{1F525}',
    'heartFire': '\u2764\uFE0F\u200D\u{1F525}',
    'empty': '',
    'space': ' ',
    'ascii': 'hello',
    'cjk': '\u4E2D\u6587',
    'mixedLine': 'a \u{1F600} \u{1F1E6}\u{1F1E7} z',
    'unpairedHi': '\uD800x',
    'unpairedLo': 'x\uDC00',
    'twoHi': '\uD800\uD800',
  };

  const expectedWide = <String, int>{
    'singleRI': 2,
    'pairRI': 2,
    'pairRIx': 3,
    'aRI': 3,
    'riOdd3': 4,
    'zwjPair': 2,
    'zwjTrail': 2,
    'zwjLetter': 3,
    'zwjLetterComb': 3,
    'zwjNonPicComb': 2,
    'heartVS15': 1,
    'heartVS16': 2,
    'letterVS16': 1,
    'keycap1': 2,
    'keycapHash': 2,
    'letterSkin': 1,
    'thumbSkin': 2,
    'eComb': 1,
    'zwjAlone': 0,
    'aZwj': 1,
    'aZwjB': 2,
    'riComb': 2,
    'riPairComb': 2,
    'sunVS16': 2,
    'checkVS16': 2,
    'family': 2,
    'flagRainbow': 2,
    'vsAfterZwjJoined': 2,
    'heartFire': 2,
    'empty': 0,
    'space': 1,
    'ascii': 5,
    'cjk': 4,
    'mixedLine': 9,
    'unpairedHi': 2,
    'unpairedLo': 2,
    'twoHi': 2,
  };

  const expectedNarrow = <String, int>{
    'singleRI': 1,
    'pairRI': 1,
    'pairRIx': 2,
    'aRI': 2,
    'riOdd3': 2,
    'zwjPair': 1,
    'zwjTrail': 1,
    'zwjLetter': 2,
    'zwjLetterComb': 2,
    'zwjNonPicComb': 1,
    'heartVS15': 1,
    'heartVS16': 1,
    'letterVS16': 1,
    'keycap1': 1,
    'keycapHash': 1,
    'letterSkin': 1,
    'thumbSkin': 1,
    'eComb': 1,
    'zwjAlone': 0,
    'aZwj': 1,
    'aZwjB': 2,
    'riComb': 1,
    'riPairComb': 1,
    'sunVS16': 1,
    'checkVS16': 1,
    'family': 1,
    'flagRainbow': 1,
    'vsAfterZwjJoined': 1,
    'heartFire': 1,
    'empty': 0,
    'space': 1,
    'ascii': 5,
    'cjk': 4,
    'mixedLine': 7,
    'unpairedHi': 2,
    'unpairedLo': 2,
    'twoHi': 2,
  };

  test('cluster widths at emojiPresentationWidth 2', () {
    setEmojiPresentationWidth(2);
    for (final entry in cases.entries) {
      expect(
        stringWidth(entry.value),
        expectedWide[entry.key],
        reason: entry.key,
      );
    }
  });

  test('cluster widths at emojiPresentationWidth 1', () {
    setEmojiPresentationWidth(1);
    for (final entry in cases.entries) {
      expect(
        stringWidth(entry.value),
        expectedNarrow[entry.key],
        reason: entry.key,
      );
    }
  });

  test('ambiguous width toggle applies to cached strings', () {
    setAmbiguousWidth(1);
    expect(stringWidth('\u03B1'), 1);
    setAmbiguousWidth(2);
    expect(stringWidth('\u03B1'), 2);
    setAmbiguousWidth(1);
    expect(stringWidth('\u03B1'), 1);
  });
}
