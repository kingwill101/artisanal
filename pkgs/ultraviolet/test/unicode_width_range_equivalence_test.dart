import 'dart:math';

import 'package:test/test.dart';
import 'package:ultraviolet/ultraviolet.dart';
import 'package:ultraviolet/src/unicode/unicode_tables.dart';

// Reference oracle: verbatim copy of the pre-optimization linear-scan
// _inRanges and runeWidth precedence. The binary-search implementation must
// agree with it on every table boundary.
bool _inRangesOld(int r, List<int> ranges) {
  for (var i = 0; i < ranges.length; i += 2) {
    final start = ranges[i];
    if (r < start) return false;
    if (r <= ranges[i + 1]) return true;
  }
  return false;
}

bool _isFastZeroWidthOld(int r) {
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

int _runeWidthOld(int rune) {
  if (rune < 32 || (rune >= 0x7F && rune < 0xA0)) return 0;
  if (_isFastZeroWidthOld(rune)) return 0;
  if (_inRangesOld(rune, emojiPresentationRanges)) {
    return emojiPresentationWidth;
  }
  if (_inRangesOld(rune, zeroWidthRanges)) return 0;
  if (_inRangesOld(rune, wideRanges)) return 2;
  if (ambiguousWidth != 1 && _inRangesOld(rune, ambiguousRanges)) {
    return ambiguousWidth;
  }
  return 1;
}

Set<int> _boundaries(List<int> spans) {
  final values = <int>{0, 0x1F, 0x20, 0x7E, 0x7F, 0x9F, 0xA0, 0x10FFFF};
  for (var i = 0; i < spans.length; i += 2) {
    values.addAll([spans[i] - 1, spans[i], spans[i + 1], spans[i + 1] + 1]);
  }
  return values;
}

void main() {
  tearDown(() {
    setEmojiPresentationWidth(2);
    setAmbiguousWidth(1);
  });

  group('range tables satisfy the binary-search precondition', () {
    test('all tables sorted, non-overlapping, start <= end', () {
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
        var previousEnd = -1;
        for (var i = 0; i < spans.length; i += 2) {
          expect(spans[i], greaterThan(previousEnd), reason: entry.key);
          expect(spans[i], lessThanOrEqualTo(spans[i + 1]), reason: entry.key);
          previousEnd = spans[i + 1];
        }
      }
    });
  });

  group('binary search agrees with the linear oracle at every boundary', () {
    for (final (amb, ew) in [(1, 2), (2, 2), (1, 1), (2, 1)]) {
      test('amb=$amb emoji=$ew', () {
        setAmbiguousWidth(amb);
        setEmojiPresentationWidth(ew);
        final all = <int>{
          ..._boundaries(wideRanges),
          ..._boundaries(zeroWidthRanges),
          ..._boundaries(ambiguousRanges),
          ..._boundaries(emojiPresentationRanges),
          ..._boundaries(emojiRanges),
          ..._boundaries(pictographicRanges),
        };
        for (final cp in all) {
          expect(
            runeWidth(cp),
            _runeWidthOld(cp),
            reason: 'U+${cp.toRadixString(16)}',
          );
        }
      });
    }

    test('emoji/pictographic boundaries via VS16 grapheme width', () {
      final ew = emojiPresentationWidth;
      final cps = <int>{
        ..._boundaries(emojiRanges),
        ..._boundaries(pictographicRanges),
      };
      for (final cp in cps) {
        if (cp < 0x20 || cp > 0x10FFFF || (cp >= 0xD800 && cp <= 0xDFFF)) {
          continue;
        }
        final isRi = cp >= 0x1F1E6 && cp <= 0x1F1FF;
        var expected = _runeWidthOld(cp);
        if (!isRi &&
            expected > 0 &&
            (_inRangesOld(cp, pictographicRanges) ||
                _inRangesOld(cp, emojiRanges))) {
          expected = ew;
        }
        final cluster = '${String.fromCharCode(cp)}\uFE0F';
        final actual = stringWidth(cluster);
        // A base that does not grapheme-join VS16 measures as the bare rune.
        final splitExpected = _runeWidthOld(cp);
        expect(
          actual,
          anyOf(expected, splitExpected),
          reason: 'U+${cp.toRadixString(16)}+FE0F',
        );
        if (_inRangesOld(cp, pictographicRanges) ||
            _inRangesOld(cp, emojiRanges)) {
          // Membership must drive the upgrade whenever the cluster joins.
          expect(
            actual,
            anyOf(ew, splitExpected),
            reason: 'membership U+${cp.toRadixString(16)}',
          );
        }
      }
    });
  });

  group('ASCII fast path battery', () {
    int printable(int u) => (u >= 0x20 && u != 0x7F) ? 1 : 0;

    test('runeWidth matches the ASCII formula in all width configs', () {
      for (final amb in [1, 2]) {
        for (final ew in [1, 2]) {
          setAmbiguousWidth(amb);
          setEmojiPresentationWidth(ew);
          for (var r = 0; r < 0x80; r++) {
            expect(runeWidth(r), printable(r), reason: 'r=$r amb=$amb ew=$ew');
          }
        }
      }
    });

    test('stringWidth counts printable ASCII only, controls are 0', () {
      expect(stringWidth('\t'), 0);
      expect(stringWidth('\x7F'), 0);
      expect(stringWidth('\x00\x1B'), 0);
      expect(stringWidth('a\tb'), 2);
      expect(stringWidth(' ~'), 2);
      // stringWidth does not strip ANSI; ESC is a zero-width control and
      // the following bytes are ordinary printable ASCII.
      expect(stringWidth('\x1B[31m'), 4);
      expect(stringWidth('a\nb'), 2);

      final rng = Random(7);
      for (var t = 0; t < 2000; t++) {
        final units = List.generate(rng.nextInt(40), (_) => rng.nextInt(0x80));
        final expected = units.fold<int>(0, (acc, u) => acc + printable(u));
        expect(stringWidth(String.fromCharCodes(units)), expected);
      }
    });
  });
}
