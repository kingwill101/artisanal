import 'package:artisanal/artisanal.dart';
import 'package:artisanal/src/style/properties.dart' show HorizontalAlign;
import 'package:artisanal/src/style/properties.dart' show VerticalAlign;
import 'package:test/test.dart';

void main() {
  group('Layout.place single split/measure', () {
    test('wide first line: vertical width comes from later wider line', () {
      // First line fills the width (5 >= 5), so horizontal placement
      // leaves the block unchanged; the widest line overall is the
      // third (15), which sizes the vertical filler lines. Lines
      // after the wide one must still be measured for that max.
      final result = Layout.place(
        width: 5,
        height: 6,
        horizontal: HorizontalAlign.left,
        vertical: VerticalAlign.center,
        content: '12345\nxy\nlongerthirdline\nz',
      );
      expect(result, '${' ' * 15}\n12345\nxy\nlongerthirdline\nz\n${' ' * 15}');
    });

    test('wide first line with height <= lines returns content unchanged', () {
      const content = '12345\nxy\nlongerthirdline\nz';
      final result = Layout.place(
        width: 5,
        height: 4,
        horizontal: HorizontalAlign.center,
        vertical: VerticalAlign.bottom,
        content: content,
      );
      expect(result, content);
    });

    test(
      'tab content with non-plain whitespace sizes filler by Ansi measure',
      () {
        // The placed lines measure 9 (tab counts 0 on the Ansi path the
        // non-ASCII padding forces), not the container width 10.
        final result = Layout.place(
          width: 10,
          height: 3,
          horizontal: HorizontalAlign.left,
          vertical: VerticalAlign.top,
          content: 'tab\there\nnext\tline',
          whitespace: const WhitespaceOptions(chars: '·'),
        );
        expect(result, 'tab\there··\nnext\tline·\n${'·' * 9}');
      },
    );
  });
}
