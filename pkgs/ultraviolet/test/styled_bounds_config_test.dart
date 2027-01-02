import 'package:ultraviolet/src/uv/uv.dart';
import 'package:ultraviolet/src/unicode/width.dart';
import 'package:test/test.dart';

// The styled-width cache in buffer.dart keys on the styled line only,
// so it must drop cached widths when a width config that stringWidth
// follows changes. emojiPresentationWidth always invalidated; shaping
// and ambiguous width now do too. Each test populates the cache under
// one config, toggles, and expects the re-measured width.
void main() {
  group('styledStringBounds width config invalidation', () {
    tearDown(() {
      setEmojiClusterShaping(true);
      setAmbiguousWidth(1);
      setEmojiPresentationWidth(2);
    });

    test('emojiClusterShaping toggle re-measures cached styled lines', () {
      const line = '\x1b[31m👨\u200d👩\u200d👧\x1b[0m';
      setEmojiClusterShaping(true);
      expect(styledStringBounds(line, WidthMethod.grapheme).width, 2);
      setEmojiClusterShaping(false);
      expect(styledStringBounds(line, WidthMethod.grapheme).width, 6);
      setEmojiClusterShaping(true);
      expect(styledStringBounds(line, WidthMethod.grapheme).width, 2);
    });

    test('ambiguousWidth toggle re-measures cached styled lines', () {
      const line = '\x1b[31mαα\x1b[0m';
      setAmbiguousWidth(1);
      expect(styledStringBounds(line, WidthMethod.grapheme).width, 2);
      setAmbiguousWidth(2);
      expect(styledStringBounds(line, WidthMethod.grapheme).width, 4);
      setAmbiguousWidth(1);
      expect(styledStringBounds(line, WidthMethod.grapheme).width, 2);
    });
  });
}
