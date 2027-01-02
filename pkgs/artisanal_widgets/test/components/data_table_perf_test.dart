import 'package:artisanal/style.dart' show Style;
import 'package:artisanal_widgets/testing.dart';
import 'package:artisanal_widgets/widgets.dart';
import 'package:test/test.dart';

// Width measurement has no counter hook, so these pin the observable
// contract of the memoized path: identical output across rebuilds, and
// correct re-measurement when cells or constraints actually change.
void main() {
  group('DataTable width memoization', () {
    test('rebuilding the same instance renders identical output', () async {
      final tester = WidgetTester(screenWidth: 40);
      addTearDown(tester.dispose);
      final table = DataTable(
        columns: ['Name', 'City'],
        rows: [
          ['Alice', 'NYC'],
          ['Bob', 'London'],
        ],
      );

      await tester.pumpWidget(table);
      final first = tester.view;
      await tester.pumpWidget(table);
      expect(tester.view, first);
    });

    test('changed cell content re-measures column widths', () async {
      final tester = WidgetTester(screenWidth: 60);
      addTearDown(tester.dispose);

      await tester.pumpWidget(
        DataTable(
          columns: ['Name'],
          rows: [
            ['Al'],
          ],
        ),
      );
      final narrow = Style.stripAnsi(tester.view);

      await tester.pumpWidget(
        DataTable(
          columns: ['Name'],
          rows: [
            ['Alexander'],
          ],
        ),
      );
      final wide = Style.stripAnsi(tester.view);

      expect(wide, contains('Alexander'));
      int separatorLength(String view) => view
          .split('\n')
          .firstWhere((line) => line.contains('─'))
          .trimRight()
          .length;
      expect(separatorLength(wide), greaterThan(separatorLength(narrow)));
    });

    test('alternating tables do not share memoized widths', () async {
      final tester = WidgetTester(screenWidth: 60);
      addTearDown(tester.dispose);
      final a = DataTable(
        columns: ['A'],
        rows: [
          ['x'],
        ],
      );
      final b = DataTable(
        columns: ['A'],
        rows: [
          ['muchlonger'],
        ],
        borderStyle: DataTableBorderStyle.rounded,
      );

      await tester.pumpWidget(a);
      final aFirst = tester.view;
      await tester.pumpWidget(b);
      expect(tester.view, contains('muchlonger'));
      await tester.pumpWidget(a);
      expect(tester.view, aFirst);
    });

    test('span deficit still expands widths after memoization', () async {
      final tester = WidgetTester(screenWidth: 60);
      addTearDown(tester.dispose);
      final table = DataTable.cells(
        columns: const [DataTableCell('A'), DataTableCell('B')],
        rows: const [
          [DataTableCell('a-very-wide-summary', columnSpan: 2)],
          [DataTableCell('x'), DataTableCell('y')],
        ],
        borderStyle: DataTableBorderStyle.rounded,
      );

      await tester.pumpWidget(table);
      final lines = Style.stripAnsi(tester.view)
          .split('\n')
          .where((line) => line.trim().isNotEmpty)
          .map((line) => line.trimRight())
          .toList();
      expect(lines.map((line) => line.length).toSet(), hasLength(1));
      expect(lines.any((line) => line.contains('a-very-wide-summary')), isTrue);

      // Second build of the same instance hits the memo and must match.
      final first = tester.view;
      await tester.pumpWidget(table);
      expect(tester.view, first);
    });

    test('widening regains natural widths after a narrow fit', () async {
      final tester = WidgetTester(screenWidth: 24, screenHeight: 12);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        DataTable(
          columns: ['Name', 'City'],
          rows: [
            ['Alexander', 'Constantinople'],
          ],
        ),
      );
      tester.resize(80, 24);
      expect(Style.stripAnsi(tester.view), contains('Constantinople'));
    });
  });
}
