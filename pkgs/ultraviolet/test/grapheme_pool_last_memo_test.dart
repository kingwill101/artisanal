import 'package:test/test.dart';
import 'package:ultraviolet/src/uv/uv.dart';

// Behavior pins for the _GraphemePool single-entry last-interned memo:
// sharing, width separation, and release semantics must be identical
// to the plain map path, including after the memo entry is freed.
void main() {
  group('_GraphemePool last-entry memo', () {
    test('consecutive equal complex graphemes share one pooled id', () {
      final first = Cell(content: '\u0061\u0308', width: 1);
      // Fresh but equal string object, as segmentation produces.
      final second = Cell(
        content: String.fromCharCodes('\u0061\u0308'.runes),
        width: 1,
      );
      addTearDown(first.dispose);
      addTearDown(second.dispose);

      final id = first.pooledContentId!;
      expect(second.pooledContentId, id);
      expect(debugGraphemeRefCount(id), 2);

      second.dispose();
      expect(debugGraphemeRefCount(id), 1);
      first.dispose();
      expect(debugGraphemeRefCount(id), 0);
    });

    test('same content at different widths does not share an id', () {
      final wide = Cell(content: '👩‍💻', width: 2);
      final narrow = Cell(content: '👩‍💻', width: 1);
      addTearDown(wide.dispose);
      addTearDown(narrow.dispose);

      expect(narrow.pooledContentId, isNot(wide.pooledContentId));
      expect(debugGraphemeWidth(wide.pooledContentId!), 2);
      expect(debugGraphemeWidth(narrow.pooledContentId!), 1);
      expect(wide.content, '👩‍💻');
      expect(narrow.content, '👩‍💻');
    });

    test('memo does not resurrect a fully released entry', () {
      final first = Cell(content: '\u0061\u0308', width: 1);
      final firstId = first.pooledContentId!;
      first.dispose();
      expect(debugGraphemeRefCount(firstId), 0);
      expect(debugGraphemePayload(firstId), isEmpty);

      final second = Cell(content: '\u0061\u0308', width: 1);
      addTearDown(second.dispose);
      final secondId = second.pooledContentId!;

      expect(second.content, '\u0061\u0308');
      expect(debugGraphemeRefCount(secondId), 1);
      expect(debugGraphemeRefCount(firstId), 0);
      expect(debugGraphemePayload(firstId), isEmpty);
    });

    test('alternating graphemes retain independent refcounts', () {
      final a1 = Cell(content: '\u0061\u0308', width: 1);
      final b = Cell(content: '\u0075\u0304', width: 1);
      final a2 = Cell(content: '\u0061\u0308', width: 1);
      addTearDown(a1.dispose);
      addTearDown(b.dispose);
      addTearDown(a2.dispose);

      expect(a2.pooledContentId, a1.pooledContentId);
      expect(b.pooledContentId, isNot(a1.pooledContentId));
      expect(debugGraphemeRefCount(a1.pooledContentId!), 2);
      expect(debugGraphemeRefCount(b.pooledContentId!), 1);
    });
  });
}
