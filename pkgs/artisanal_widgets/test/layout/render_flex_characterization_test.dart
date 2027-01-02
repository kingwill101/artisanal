import 'package:artisanal/style.dart' show Layout;
import 'package:artisanal_widgets/widgets.dart';
import 'package:test/test.dart';

// Characterization tests for RenderRow/RenderColumn layout and paint.
// They pin behaviour observable through the public render-object API
// (size, child offsets, painted output) so the RenderRow/RenderColumn
// merge into RenderFlex can be verified to change nothing.
String _paintTrimmed(RenderObject flex) =>
    Layout.stripAnsi(flex.paint()).trimRight();
String _paintLinesTrimmed(RenderObject flex) =>
    Layout.stripAnsi(flex.paint())
        .split('\n')
        .map((line) => line.trimRight())
        .join('\n');

void main() {
  group('row', () {
    test('plain start with gap shrinks to content (min main size)', () {
      final ab = RenderText(text: 'AB');
      final c = RenderText(text: 'C');
      final row = RenderRow(gap: 1)
        ..attach(ab)
        ..attach(c);
      row.layout(BoxConstraints(maxWidth: 20, maxHeight: 5));

      expect(row.size, Size(4, 1));
      expect(ab.offset, Offset(0, 0));
      expect(c.offset, Offset(3, 0));
      expect(_paintTrimmed(row), 'AB C');
      expect(Layout.getWidth(row.paint()), 4);
    });

    test('mainAxisSize.max fills bounded main axis', () {
      final ab = RenderText(text: 'AB');
      final c = RenderText(text: 'C');
      final row = RenderRow(mainAxisSize: MainAxisSize.max)
        ..attach(ab)
        ..attach(c);
      row.layout(BoxConstraints(maxWidth: 10, maxHeight: 3));

      expect(row.size, Size(10, 1));
      expect(ab.offset, Offset(0, 0));
      expect(c.offset, Offset(2, 0));
      expect(_paintTrimmed(row), 'ABC');
      expect(Layout.getWidth(row.paint()), 10);
    });

    test('main center leads with half the extra space', () {
      final ab = RenderText(text: 'AB');
      final c = RenderText(text: 'C');
      final row =
          RenderRow(
              mainAxisSize: MainAxisSize.max,
              mainAxisAlignment: MainAxisAlignment.center,
            )
            ..attach(ab)
            ..attach(c);
      row.layout(BoxConstraints(maxWidth: 10, maxHeight: 3));

      expect(row.size, Size(10, 1));
      expect(ab.offset, Offset(3, 0));
      expect(c.offset, Offset(5, 0));
      expect(_paintTrimmed(row), '   ABC');
    });

    test('main end leads with all the extra space', () {
      final ab = RenderText(text: 'AB');
      final c = RenderText(text: 'C');
      final row =
          RenderRow(
              mainAxisSize: MainAxisSize.max,
              mainAxisAlignment: MainAxisAlignment.end,
            )
            ..attach(ab)
            ..attach(c);
      row.layout(BoxConstraints(maxWidth: 10, maxHeight: 3));

      expect(ab.offset, Offset(7, 0));
      expect(c.offset, Offset(9, 0));
      expect(_paintTrimmed(row), '       ABC');
    });

    test('main spaceBetween puts all extra space between children', () {
      final ab = RenderText(text: 'AB');
      final c = RenderText(text: 'C');
      final row =
          RenderRow(
              mainAxisSize: MainAxisSize.max,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
            )
            ..attach(ab)
            ..attach(c);
      row.layout(BoxConstraints(maxWidth: 10, maxHeight: 3));

      expect(ab.offset, Offset(0, 0));
      expect(c.offset, Offset(9, 0));
      expect(_paintTrimmed(row), 'AB       C');
    });

    test('main spaceEvenly splits extra space around and between', () {
      final ab = RenderText(text: 'AB');
      final c = RenderText(text: 'C');
      final row =
          RenderRow(
              mainAxisSize: MainAxisSize.max,
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            )
            ..attach(ab)
            ..attach(c);
      row.layout(BoxConstraints(maxWidth: 10, maxHeight: 3));

      expect(ab.offset, Offset(3, 0));
      expect(c.offset, Offset(7, 0));
      expect(_paintTrimmed(row), '   AB  C');
    });

    test('cross end pushes child to the bottom', () {
      final ab = RenderText(text: 'AB');
      final row = RenderRow(
        mainAxisSize: MainAxisSize.max,
        crossAxisAlignment: CrossAxisAlignment.end,
      )..attach(ab);
      row.layout(BoxConstraints(minHeight: 3, maxWidth: 10, maxHeight: 3));

      expect(row.size, Size(10, 3));
      expect(ab.offset, Offset(0, 2));
      expect(_paintLinesTrimmed(row), '\n\nAB');
      expect(Layout.getHeight(row.paint()), 3);
    });

    test('cross center centers child vertically', () {
      final ab = RenderText(text: 'AB');
      final row = RenderRow(
        mainAxisSize: MainAxisSize.max,
        crossAxisAlignment: CrossAxisAlignment.center,
      )..attach(ab);
      row.layout(BoxConstraints(minHeight: 3, maxWidth: 10, maxHeight: 3));

      expect(row.size, Size(10, 3));
      expect(ab.offset, Offset(0, 1));
      expect(_paintLinesTrimmed(row).trimRight(), '\nAB');
    });

    test('cross stretch makes every child match the tallest child', () {
      final ab = RenderText(text: 'AB');
      final tall = RenderText(text: 'X\nY\nZ');
      final row = RenderRow(crossAxisAlignment: CrossAxisAlignment.stretch)
        ..attach(ab)
        ..attach(tall);
      row.layout(BoxConstraints(maxWidth: 20, maxHeight: 5));

      expect(row.size, Size(3, 3));
      expect(ab.size.height, 3);
      expect(ab.offset, Offset(0, 0));
      expect(tall.offset, Offset(2, 0));
      expect(_paintLinesTrimmed(row), 'ABX\n  Y\n  Z');
    });

    test('tight flex splits the bounded main axis by flex factor', () {
      final a = RenderText(text: 'A')
        ..parentData = FlexParentData(flex: 1, fit: FlexFit.tight);
      final b = RenderText(text: 'B')
        ..parentData = FlexParentData(flex: 2, fit: FlexFit.tight);
      final row = RenderRow()
        ..attach(a)
        ..attach(b);
      row.layout(BoxConstraints(maxWidth: 10, maxHeight: 1));

      expect(a.size.width, 3);
      expect(b.size.width, 7);
      expect(row.size.width, 10);
      expect(b.offset, Offset(3, 0));
      expect(_paintTrimmed(row), 'A  B');
      expect(Layout.getWidth(row.paint()), 10);
    });

    test('loose flex caps at its share but keeps intrinsic size', () {
      final xy = RenderText(text: 'xy')
        ..parentData = FlexParentData(flex: 1, fit: FlexFit.loose);
      final row = RenderRow()..attach(xy);
      row.layout(BoxConstraints(maxWidth: 10, maxHeight: 1));

      expect(xy.constraints.maxWidth, 10);
      expect(xy.size.width, 2);
      expect(row.size.width, 2);
      expect(xy.offset, Offset(0, 0));
      expect(_paintTrimmed(row), 'xy');
    });

    test('explicit mainAxisExtent forces the row width', () {
      final ab = RenderText(text: 'AB');
      final c = RenderText(text: 'C');
      final row = RenderRow(mainAxisExtent: 6)
        ..attach(ab)
        ..attach(c);
      row.layout(BoxConstraints(maxWidth: 20, maxHeight: 5));

      expect(row.size, Size(6, 1));
      expect(c.offset, Offset(2, 0));
      expect(_paintTrimmed(row), 'ABC');
      expect(Layout.getWidth(row.paint()), 6);
    });

    test('explicit crossAxisExtent forces the row height', () {
      final ab = RenderText(text: 'AB');
      final row = RenderRow(crossAxisExtent: 3)..attach(ab);
      row.layout(BoxConstraints(maxWidth: 20, maxHeight: 5));

      expect(row.size, Size(2, 3));
      expect(ab.offset, Offset(0, 0));
      expect(Layout.getHeight(row.paint()), 3);
    });

    test('tight flex under unbounded width lays out (Row tolerates it), Column asserts', () {
      // Pins the historical asymmetry: RenderColumn asserted on tight
      // flex under unbounded height; RenderRow never did (StatusBar's
      // measuring pass depends on laying out tight-flex children under
      // unbounded width).
      final a = RenderText(text: 'A')
        ..parentData = FlexParentData(flex: 1, fit: FlexFit.tight);
      final row = RenderRow()..attach(a);
      row.layout(BoxConstraints(maxHeight: 1));
      expect(row.size, Size(1, 1));

      final b = RenderText(text: 'B')
        ..parentData = FlexParentData(flex: 1, fit: FlexFit.tight);
      final column = RenderColumn()..attach(b);
      expect(
        () => column.layout(BoxConstraints(maxWidth: 1)),
        throwsA(
          isA<AssertionError>().having(
            (error) => error.message,
            'message',
            contains(
              'RenderColumn has non-zero flex children with unbounded '
              'height constraints',
            ),
          ),
        ),
      );
    });

    test('empty row is zero-sized and paints nothing', () {
      final row = RenderRow();
      row.layout(BoxConstraints(maxWidth: 10, maxHeight: 5));

      expect(row.size, Size(0, 0));
      expect(row.paint(), '');
    });
  });

  group('column', () {
    test('plain start with gap shrinks to content (min main size)', () {
      final a = RenderText(text: 'A');
      final b = RenderText(text: 'B');
      final column = RenderColumn(gap: 1)
        ..attach(a)
        ..attach(b);
      column.layout(BoxConstraints(maxWidth: 5, maxHeight: 20));

      expect(column.size, Size(1, 3));
      expect(a.offset, Offset(0, 0));
      expect(b.offset, Offset(0, 2));
      expect(_paintTrimmed(column), 'A\n\nB');
      expect(Layout.getHeight(column.paint()), 3);
    });

    test('mainAxisSize.max fills bounded main axis', () {
      final a = RenderText(text: 'A');
      final b = RenderText(text: 'B');
      final column = RenderColumn(mainAxisSize: MainAxisSize.max)
        ..attach(a)
        ..attach(b);
      column.layout(BoxConstraints(maxWidth: 3, maxHeight: 10));

      expect(column.size, Size(1, 10));
      expect(a.offset, Offset(0, 0));
      expect(b.offset, Offset(0, 1));
      expect(_paintTrimmed(column), 'A\nB');
      expect(Layout.getHeight(column.paint()), 10);
    });

    test('main center leads with half the extra space', () {
      final a = RenderText(text: 'A');
      final b = RenderText(text: 'B');
      final column =
          RenderColumn(
              mainAxisSize: MainAxisSize.max,
              mainAxisAlignment: MainAxisAlignment.center,
            )
            ..attach(a)
            ..attach(b);
      column.layout(BoxConstraints(maxWidth: 3, maxHeight: 10));

      expect(column.size, Size(1, 10));
      expect(a.offset, Offset(0, 4));
      expect(b.offset, Offset(0, 5));
      expect(_paintTrimmed(column), '\n\n\n\nA\nB');
    });

    test('main end leads with all the extra space', () {
      final a = RenderText(text: 'A');
      final b = RenderText(text: 'B');
      final column =
          RenderColumn(
              mainAxisSize: MainAxisSize.max,
              mainAxisAlignment: MainAxisAlignment.end,
            )
            ..attach(a)
            ..attach(b);
      column.layout(BoxConstraints(maxWidth: 3, maxHeight: 10));

      expect(a.offset, Offset(0, 8));
      expect(b.offset, Offset(0, 9));
      expect(_paintTrimmed(column), '\n\n\n\n\n\n\n\nA\nB');
    });

    test('main spaceBetween puts all extra space between children', () {
      final a = RenderText(text: 'A');
      final b = RenderText(text: 'B');
      final column =
          RenderColumn(
              mainAxisSize: MainAxisSize.max,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
            )
            ..attach(a)
            ..attach(b);
      column.layout(BoxConstraints(maxWidth: 3, maxHeight: 10));

      expect(a.offset, Offset(0, 0));
      expect(b.offset, Offset(0, 9));
      expect(_paintTrimmed(column), 'A\n\n\n\n\n\n\n\n\nB');
    });

    test('main spaceEvenly splits extra space around and between', () {
      final a = RenderText(text: 'A');
      final b = RenderText(text: 'B');
      final column =
          RenderColumn(
              mainAxisSize: MainAxisSize.max,
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            )
            ..attach(a)
            ..attach(b);
      column.layout(BoxConstraints(maxWidth: 3, maxHeight: 10));

      expect(a.offset, Offset(0, 3));
      expect(b.offset, Offset(0, 7));
      expect(_paintTrimmed(column), '\n\n\nA\n\n\n\nB');
    });

    test('cross end pushes child to the right', () {
      final a = RenderText(text: 'A');
      final column = RenderColumn(
        mainAxisSize: MainAxisSize.max,
        crossAxisAlignment: CrossAxisAlignment.end,
      )..attach(a);
      column.layout(BoxConstraints(minWidth: 3, maxWidth: 3, maxHeight: 10));

      expect(column.size, Size(3, 10));
      expect(a.offset, Offset(2, 0));
      expect(_paintTrimmed(column), '  A');
    });

    test('cross center centers child horizontally', () {
      final a = RenderText(text: 'A');
      final column = RenderColumn(
        mainAxisSize: MainAxisSize.max,
        crossAxisAlignment: CrossAxisAlignment.center,
      )..attach(a);
      column.layout(BoxConstraints(minWidth: 3, maxWidth: 3, maxHeight: 10));

      expect(column.size, Size(3, 10));
      expect(a.offset, Offset(1, 0));
      expect(_paintTrimmed(column), ' A');
    });

    test('cross stretch makes every child match the widest child', () {
      final a = RenderText(text: 'A');
      final wide = RenderText(text: 'XYZ');
      final column =
          RenderColumn(crossAxisAlignment: CrossAxisAlignment.stretch)
            ..attach(a)
            ..attach(wide);
      column.layout(BoxConstraints(maxWidth: 5, maxHeight: 20));

      expect(column.size, Size(3, 2));
      expect(a.size.width, 3);
      expect(a.offset, Offset(0, 0));
      expect(wide.offset, Offset(0, 1));
      expect(_paintLinesTrimmed(column), 'A\nXYZ');
    });

    test('tight flex splits the bounded main axis by flex factor', () {
      final a = RenderText(text: 'A')
        ..parentData = FlexParentData(flex: 1, fit: FlexFit.tight);
      final b = RenderText(text: 'B')
        ..parentData = FlexParentData(flex: 2, fit: FlexFit.tight);
      final column = RenderColumn()
        ..attach(a)
        ..attach(b);
      column.layout(BoxConstraints(maxWidth: 1, maxHeight: 10));

      expect(a.size.height, 3);
      expect(b.size.height, 7);
      expect(column.size.height, 10);
      expect(b.offset, Offset(0, 3));
      expect(_paintLinesTrimmed(column).trimRight(), 'A\n\n\nB');
      expect(Layout.getHeight(column.paint()), 10);
    });

    test('loose flex caps at its share but keeps intrinsic size', () {
      final xy = RenderText(text: 'x\ny')
        ..parentData = FlexParentData(flex: 1, fit: FlexFit.loose);
      final column = RenderColumn()..attach(xy);
      column.layout(BoxConstraints(maxWidth: 5, maxHeight: 10));

      expect(xy.constraints.maxHeight, 10);
      expect(xy.size.height, 2);
      expect(column.size.height, 2);
      expect(xy.offset, Offset(0, 0));
      expect(_paintTrimmed(column), 'x\ny');
    });

    test('explicit mainAxisExtent forces the column height', () {
      final a = RenderText(text: 'A');
      final b = RenderText(text: 'B');
      final column = RenderColumn(mainAxisExtent: 6)
        ..attach(a)
        ..attach(b);
      column.layout(BoxConstraints(maxWidth: 5, maxHeight: 20));

      expect(column.size, Size(1, 6));
      expect(b.offset, Offset(0, 1));
      expect(_paintTrimmed(column), 'A\nB');
      expect(Layout.getHeight(column.paint()), 6);
    });

    test('explicit crossAxisExtent forces the column width', () {
      final a = RenderText(text: 'A');
      final b = RenderText(text: 'B');
      final column = RenderColumn(crossAxisExtent: 3)
        ..attach(a)
        ..attach(b);
      column.layout(BoxConstraints(maxWidth: 5, maxHeight: 20));

      expect(column.size, Size(3, 2));
      expect(a.offset, Offset(0, 0));
      expect(_paintLinesTrimmed(column), 'A\nB');
    });

    test('empty column is zero-sized and paints nothing', () {
      final column = RenderColumn();
      column.layout(BoxConstraints(maxWidth: 5, maxHeight: 10));

      expect(column.size, Size(0, 0));
      expect(column.paint(), '');
    });
  });
}
