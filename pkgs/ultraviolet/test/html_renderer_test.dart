import 'package:test/test.dart';
import 'package:ultraviolet/ultraviolet.dart';

void main() {
  test('groups cells, escapes markup and omits concealed content', () {
    final buffer = Buffer.create(5, 1);
    addTearDown(buffer.dispose);
    buffer.setCell(0, 0, Cell(content: '<'));
    buffer.setCell(1, 0, Cell(content: '&'));
    buffer.setCell(2, 0, Cell(content: '界', width: 2));
    buffer.setCell(
      4,
      0,
      Cell(
        content: 'X',
        style: const UvStyle(attrs: Attr.conceal),
      ),
    );
    final html = renderHtml(buffer);
    expect('<span '.allMatches(html), hasLength(2));
    expect(html, contains('width:4ch'));
    expect(html, contains('&lt;&amp;界</span>'));
    expect(html, isNot(contains('X')));
  });

  test('resolves palette, reverse and text decorations', () {
    final buffer = Buffer.create(1, 1);
    addTearDown(buffer.dispose);
    buffer.setCell(
      0,
      0,
      Cell(
        content: 'a',
        style: const UvStyle(
          fg: UvRgb(1, 2, 3),
          bg: UvIndexed256(196),
          attrs: Attr.reverse | Attr.bold | Attr.strikethrough,
          underline: UnderlineStyle.curly,
        ),
      ),
    );
    final html = renderHtml(buffer);
    expect(html, contains('color:#ff0000;background:#010203'));
    expect(html, contains('font-weight:bold'));
    expect(html, contains('underline line-through'));
    expect(html, contains('text-decoration-style:wavy'));
  });
}
