import 'package:artisanal/style.dart';
import 'package:test/test.dart';
import 'package:ultraviolet/unicode.dart' as uni;

void main() {
  tearDown(() {
    uni.setAmbiguousWidth(1);
    uni.setEmojiPresentationWidth(2);
  });

  group('Layout.truncate ANSI + cluster contract', () {
    test('passes ANSI SGR sequences through without counting widths', () {
      const input = '\x1B[31mHello World\x1B[0m';
      final out = Layout.truncate(input, 8);
      expect(out, contains('\x1B[31m'));
      expect(Layout.visibleLength(out), lessThanOrEqualTo(8));
      expect(Layout.stripAnsi(out), 'Hello W…');
    });

    test('does not split OSC 8 hyperlinks or 8-bit CSI controls', () {
      const link = '\x1b]8;;https://example.com\x1b\\hello world\x1b]8;;\x1b\\';
      final truncated = Layout.truncate(link, 7);
      expect(truncated, contains('\x1b]8;;https://example.com\x1b\\'));
      expect(Layout.visibleLength(truncated), lessThanOrEqualTo(7));
      expect(Layout.stripAnsi(truncated), 'hello …');

      const c1 = '\x9b31mHello World\x9b0m';
      final cut = Layout.truncate(c1, 8);
      expect(cut, contains('\x9b31m'));
      expect(Layout.stripAnsi(cut), 'Hello W…');
    });

    test('keeps flags, ZWJ clusters, skin tones and combining marks whole', () {
      expect(
        Layout.stripAnsi(Layout.truncate('🇺🇸🇺🇸', 2, ellipsis: '')),
        '🇺🇸',
      );
      expect(
        Layout.stripAnsi(Layout.truncate('👨‍👩‍👧‍👦x', 2, ellipsis: '')),
        '👨‍👩‍👧‍👦',
      );
      expect(
        Layout.stripAnsi(Layout.truncate('👍🏽x', 2, ellipsis: '')),
        '👍🏽',
      );
      expect(
        Layout.stripAnsi(Layout.truncate('e\u0301xy', 1, ellipsis: '')),
        'e\u0301',
      );
      expect(Layout.stripAnsi(Layout.truncate('❤️x', 2, ellipsis: '')), '❤️');
      for (final sample in [
        '🇺🇸🇺🇸',
        '👨‍👩‍👧‍👦x',
        '👍🏽x',
        'e\u0301xy',
        '❤️x',
      ]) {
        for (var width = 0; width <= 4; width++) {
          final cut = Layout.truncate(sample, width);
          expect(
            Layout.visibleLength(cut),
            lessThanOrEqualTo(width),
            reason: '$sample at $width -> $cut',
          );
        }
      }
    });

    test('follows ultraviolet ambiguous/emoji configuration', () {
      expect(Layout.visibleLength('±±'), 2);
      uni.setAmbiguousWidth(2);
      expect(Layout.visibleLength('±±'), 4);
      expect(Layout.stripAnsi(Layout.truncate('±±±', 4, ellipsis: '')), '±±');
      uni.setAmbiguousWidth(1);
      expect(Layout.visibleLength('±±'), 2);
      uni.setEmojiPresentationWidth(1);
      expect(
        Layout.stripAnsi(Layout.truncate('😀😀', 2, ellipsis: '')),
        '😀😀',
      );
    });

    test('non-positive width and oversized ellipsis return empty', () {
      expect(Layout.truncate('Hello', 0), '');
      expect(Layout.truncate('Hello', -1), '');
      expect(Layout.truncate('Hello', 1, ellipsis: '...'), '');
      expect(Layout.truncate('Hello', 1), '…');
    });
  });
}
