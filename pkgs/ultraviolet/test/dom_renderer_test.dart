@TestOn('browser')
library;

import 'package:test/test.dart';
import 'package:ultraviolet/rendering.dart';
import 'package:ultraviolet/web.dart';
import 'package:web/web.dart' as web;

void main() {
  test(
    'updates changed runs, keeps selectable text and removes stale rows',
    () {
      final parent = web.HTMLDivElement();
      web.document.body!.appendChild(parent);
      addTearDown(() => parent.remove());
      final renderer = DomTerminalRenderer(parent);
      final buffer = Buffer.create(4, 2);
      addTearDown(buffer.dispose);
      buffer.setCell(0, 0, Cell(content: '<'));
      renderer.render(buffer);
      final first = parent.querySelector('span')!;
      expect(first.textContent, '<   ');
      expect(first.childElementCount, 0);
      buffer.setCell(
        0,
        1,
        Cell(
          content: 'b',
          style: const UvStyle(attrs: Attr.bold),
        ),
      );
      renderer.render(buffer);
      expect(parent.querySelector('span'), same(first));
      expect(parent.querySelectorAll('span').length, 3);
      expect(parent.innerText, contains('b'));
      buffer.resize(2, 1);
      renderer.render(buffer);
      expect(parent.querySelectorAll('.uv-row').length, 1);
      expect(parent.textContent, '< ');
      renderer.dispose();
      expect(parent.childElementCount, 0);
    },
  );
}
