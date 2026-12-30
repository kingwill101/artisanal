import 'package:test/test.dart';
import 'package:ultraviolet/core.dart';

void main() {
  group('splitRect', () {
    test('splits columns with exact cells, a grow share, and gaps', () {
      final area = rect(10, 20, 30, 10);
      final parts = area.split(SplitDirection.columns, const [
        SplitSize.cells(5),
        SplitSize.cells(10),
        SplitSize.grow(1),
      ], gap: 2);

      expect(parts, [
        rect(10, 20, 5, 10),
        rect(17, 20, 10, 10),
        rect(29, 20, 11, 10),
      ]);
    });

    test('splits rows with exact cells and a grow share', () {
      final area = rect(10, 20, 30, 10);
      final parts = splitRect(area, SplitDirection.rows, const [
        SplitSize.cells(2),
        SplitSize.cells(3),
        SplitSize.grow(1),
      ], gap: 1);

      expect(parts, [
        rect(10, 20, 30, 2),
        rect(10, 23, 30, 3),
        rect(10, 27, 30, 3),
      ]);
    });

    test('mixes cells, percentages, and weighted grow shares', () {
      final area = rect(0, 0, 37, 5);
      final parts = splitRect(area, SplitDirection.columns, const [
        SplitSize.cells(9),
        SplitSize.percent(40),
        SplitSize.grow(1),
        SplitSize.grow(2),
      ]);

      expect(parts, [
        rect(0, 0, 9, 5),
        rect(9, 0, 14, 5),
        rect(23, 0, 5, 5),
        rect(28, 0, 9, 5),
      ]);
    });

    test('cells take precedence over percent and grow adds to the base', () {
      final area = rect(0, 0, 20, 1);
      final parts = splitRect(area, SplitDirection.columns, const [
        SplitSize(cells: 4, percent: 50, grow: 1),
        SplitSize.grow(1),
      ]);

      expect(parts.map((part) => part.width), [12, 8]);
    });

    test('grow adds a share on top of a percentage', () {
      final area = rect(0, 0, 20, 1);
      final parts = splitRect(area, SplitDirection.columns, const [
        SplitSize.percent(25, grow: 1),
        SplitSize.grow(1),
      ]);

      expect(parts.map((part) => part.width), [13, 7]);
    });

    test('numeric shorthand treats negative values as grow shares', () {
      final area = rect(0, 0, 10, 1);
      final parts = splitRect(area, SplitDirection.columns, [
        SplitSize.number(2),
        SplitSize.number(-1),
      ]);

      expect(parts.map((part) => part.width), [2, 8]);
    });

    test('removes gaps before resolving percentages and grows', () {
      final area = rect(0, 0, 20, 1);
      final parts = splitRect(area, SplitDirection.columns, const [
        SplitSize.cells(2),
        SplitSize.percent(50),
        SplitSize.grow(1),
      ], gap: 2);

      expect(parts, [rect(0, 0, 2, 1), rect(4, 0, 8, 1), rect(14, 0, 6, 1)]);
    });

    test('clamps gap positions in undersized rects', () {
      final area = rect(0, 0, 4, 1);
      final parts = splitRect(area, SplitDirection.columns, const [
        SplitSize.cells(0),
        SplitSize.cells(0),
        SplitSize.cells(0),
        SplitSize.cells(0),
      ], gap: 2);

      expect(parts, [
        rect(0, 0, 0, 1),
        rect(2, 0, 0, 1),
        rect(4, 0, 0, 1),
        rect(4, 0, 0, 1),
      ]);
    });

    test('preserves partial gaps in tiny rects', () {
      final area = rect(0, 0, 1, 1);
      final parts = splitRect(area, SplitDirection.columns, const [
        SplitSize.grow(1),
        SplitSize.grow(1),
        SplitSize.grow(1),
      ], gap: 1);

      expect(parts, [rect(0, 0, 0, 1), rect(1, 0, 0, 1), rect(1, 0, 0, 1)]);
    });

    test('clamps percentage sizes with min and max bounds', () {
      final wide = splitRect(rect(0, 0, 60, 1), SplitDirection.columns, const [
        SplitSize.percent(30, min: 18, max: 32),
        SplitSize.grow(1),
      ]);
      expect(wide.map((part) => part.width), [18, 42]);

      final narrow = splitRect(
        rect(0, 0, 40, 1),
        SplitDirection.columns,
        const [SplitSize.percent(30, min: 18, max: 32), SplitSize.grow(1)],
      );
      expect(narrow.map((part) => part.width), [18, 22]);
    });

    test('clamps cells sizes and frees leftover for grow parts', () {
      final limited = splitRect(
        rect(0, 0, 20, 1),
        SplitDirection.columns,
        const [
          SplitSize.cells(20, max: 8),
          SplitSize.cells(1, min: 5),
          SplitSize.grow(1),
        ],
      );
      expect(limited.map((part) => part.width), [8, 5, 7]);

      final percentMax = splitRect(
        rect(0, 0, 20, 1),
        SplitDirection.columns,
        const [SplitSize.percent(50, max: 4), SplitSize.grow(1)],
      );
      expect(percentMax.map((part) => part.width), [4, 16]);
    });

    test('grow min clamps the share and overflow shrinks from the end', () {
      final shares = splitRect(
        rect(0, 0, 10, 1),
        SplitDirection.columns,
        const [SplitSize.grow(1, min: 4), SplitSize.grow(1)],
      );
      expect(shares.map((part) => part.width), [5, 5]);

      final shrunk = splitRect(rect(0, 0, 8, 1), SplitDirection.columns, const [
        SplitSize.grow(1, min: 5),
        SplitSize.grow(1),
      ]);
      expect(shrunk.map((part) => part.width), [5, 3]);
    });

    test('grow max caps and redistributes capped shares', () {
      final redistributed = splitRect(
        rect(0, 0, 10, 1),
        SplitDirection.columns,
        const [SplitSize.grow(1, max: 3), SplitSize.grow(1)],
      );
      expect(redistributed.map((part) => part.width), [3, 7]);

      final allCapped = splitRect(
        rect(0, 0, 10, 1),
        SplitDirection.columns,
        const [SplitSize.grow(1, max: 3), SplitSize.grow(1, max: 3)],
      );
      expect(allCapped.map((part) => part.width), [3, 3]);
      expect(allCapped.last.maxX, 6);
    });

    test('shrinks overflowing parts from the end', () {
      final area = rect(0, 0, 10, 1);
      final parts = splitRect(area, SplitDirection.columns, const [
        SplitSize.cells(8),
        SplitSize.cells(8),
        SplitSize.cells(8),
      ]);

      expect(parts, [rect(0, 0, 8, 1), rect(8, 0, 2, 1), rect(10, 0, 0, 1)]);
    });

    test('shrinking respects minimum sizes but still clips to the rect', () {
      final bounded = splitRect(
        rect(0, 0, 10, 1),
        SplitDirection.columns,
        const [SplitSize.cells(8, min: 5), SplitSize.cells(8, min: 5)],
      );
      expect(bounded, [rect(0, 0, 5, 1), rect(5, 0, 5, 1)]);

      final impossible = splitRect(
        rect(0, 0, 5, 1),
        SplitDirection.columns,
        const [SplitSize.cells(4, min: 4), SplitSize.cells(4, min: 4)],
      );
      expect(impossible, [rect(0, 0, 4, 1), rect(4, 0, 1, 1)]);
    });

    test('returns empty parts for zero-size rects', () {
      final zero = splitRect(rect(5, 7, 0, 0), SplitDirection.rows, const [
        SplitSize.cells(5),
        SplitSize.grow(1),
      ]);
      expect(zero, [rect(5, 7, 0, 0), rect(5, 7, 0, 0)]);

      final zeroWidth = splitRect(
        rect(2, 3, 0, 5),
        SplitDirection.columns,
        const [SplitSize.percent(50), SplitSize.grow(1)],
      );
      expect(zeroWidth, [rect(2, 3, 0, 5), rect(2, 3, 0, 5)]);
    });

    test('handles a single part', () {
      final area = rect(1, 2, 10, 4);

      expect(
        splitRect(area, SplitDirection.columns, const [SplitSize.cells(100)]),
        [rect(1, 2, 10, 4)],
      );
      expect(
        splitRect(area, SplitDirection.columns, const [SplitSize.percent(50)]),
        [rect(1, 2, 5, 4)],
      );
      expect(splitRect(area, SplitDirection.rows, const [SplitSize.grow(1)]), [
        rect(1, 2, 10, 4),
      ]);
    });

    test('returns an empty list for no sizes', () {
      expect(
        splitRect(rect(0, 0, 10, 5), SplitDirection.rows, const <SplitSize>[]),
        isEmpty,
      );
    });

    test('redistributes percentage rounding floors from the end', () {
      final parts = splitRect(rect(0, 0, 10, 1), SplitDirection.columns, const [
        SplitSize.percent(33),
        SplitSize.percent(33),
        SplitSize.percent(34),
      ]);

      expect(parts.map((part) => part.width), [3, 3, 4]);
    });

    test('rejects negative gaps', () {
      expect(
        () => splitRect(rect(0, 0, 10, 1), SplitDirection.columns, const [
          SplitSize.grow(1),
        ], gap: -1),
        throwsArgumentError,
      );
      expect(
        () => splitRect(
          rect(0, 0, 10, 1),
          SplitDirection.columns,
          const <SplitSize>[],
          gap: -1,
        ),
        throwsArgumentError,
      );
    });
  });
}
