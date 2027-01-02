import 'package:test/test.dart';
import 'package:ultraviolet/unicode.dart';

void main() {
  group('emojiClusterShaping', () {
    tearDown(() {
      setEmojiClusterShaping(true);
      setEmojiPresentationWidth(2);
      setAmbiguousWidth(1);
    });

    test('shaping terminals advance clusters by the emoji width', () {
      setEmojiClusterShaping(true);
      expect(stringWidth('🍕'), 2);
      expect(stringWidth('\u2764\uFE0F'), 2); // ❤️
      expect(stringWidth('\u2600\uFE0F'), 2); // ☀️
      expect(stringWidth('#\uFE0F\u20E3'), 2); // keycap
      expect(stringWidth('\u{1F44D}\u{1F3FD}'), 2); // 👍🏽
      expect(stringWidth('\u{1F468}\u200D\u{1F469}\u200D\u{1F467}'), 2);
      expect(stringWidth('\u{1F1FA}\u{1F1F8}'), 2); // flag pair
    });

    test('non-shaping terminals (VTE) advance per codepoint', () {
      setEmojiClusterShaping(false);
      // Measured against GNOME Terminal/VTE cursor-position reports:
      // ❤️=1, ☀️=1, keycap=1, 👍🏽=4, family ZWJ=6, flag=2, 🍕=2.
      expect(stringWidth('🍕'), 2);
      expect(stringWidth('\u2764\uFE0F'), 1);
      expect(stringWidth('\u2600\uFE0F'), 1);
      expect(stringWidth('#\uFE0F\u20E3'), 1);
      expect(stringWidth('\u{1F44D}\u{1F3FD}'), 4);
      expect(stringWidth('\u{1F468}\u200D\u{1F469}\u200D\u{1F467}'), 6);
      expect(stringWidth('\u{1F1FA}\u{1F1F8}'), 2);
      expect(stringWidth('\u2764\uFE0F\u200D\u{1F525}'), 3);
      expect(stringWidth('\u2600\uFE0E'), 1);
    });

    test('toggling shaping invalidates cached widths', () {
      expect(stringWidth('\u2764\uFE0F'), 2);
      setEmojiClusterShaping(false);
      expect(stringWidth('\u2764\uFE0F'), 1);
      setEmojiClusterShaping(true);
      expect(stringWidth('\u2764\uFE0F'), 2);
    });
  });
}
