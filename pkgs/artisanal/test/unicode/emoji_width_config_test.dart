import 'package:artisanal/style.dart' show Layout;
import 'package:ultraviolet/unicode.dart' as w;
import 'package:test/test.dart';

void main() {
  test('line and block caches follow terminal emoji width probes', () {
    final original = w.emojiPresentationWidth;
    addTearDown(() => w.setEmojiPresentationWidth(original));
    const line = '\x1b[31m🍕\x1b[0m';
    const block = 'a\n$line';
    for (final width in [2, 1, 2]) {
      w.setEmojiPresentationWidth(width);
      expect(Layout.getWidth(block), width);
      expect(Layout.visibleLength(line), width);
      expect(Layout.getWidth(line), width);
      expect(Layout.visibleLength(block), width);
    }
  });

  test('emoji width is configurable at runtime', () {
    final prev = w.emojiPresentationWidth;
    try {
      w.setEmojiPresentationWidth(1);
      expect(w.emojiPresentationWidth, 1);
      expect(w.stringWidth('🍕'), 1);

      w.setEmojiPresentationWidth(2);
      expect(w.emojiPresentationWidth, 2);
      expect(w.stringWidth('🍕'), 2);

      // Ignore invalid values.
      w.setEmojiPresentationWidth(99);
      expect(w.emojiPresentationWidth, 2);
    } finally {
      w.emojiPresentationWidth = prev;
    }
  });
}
