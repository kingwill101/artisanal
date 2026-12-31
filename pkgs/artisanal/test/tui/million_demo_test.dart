import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

import '../../example/tui/million_demo.dart' as example;

void main() {
  group('million demo', () {
    test('lazy source derives deterministic rows on demand', () {
      final source = example.MillionListSource(seed: 17);
      expect(source.length, 1000000);
      expect(source.generated, 0);

      // Metadata and keys are index math and never materialize rows.
      expect(source.keyAt(123456), 123457);
      expect(source.isEnabled(123456), isTrue);
      expect(source.keywordsAt(123456), isEmpty);
      expect(source.indexOfKey(123457), 123456);
      expect(source.indexOfKey(0), -1);
      expect(source.indexOfKey(1000001), -1);
      expect(source.generated, 0);

      final first = source.itemAt(123456);
      final second = source.itemAt(123456);
      expect(source.generated, 2);
      expect(first.id, 123457);
      expect(first.index, 123456);
      expect(first.category, isNotEmpty);
      expect(
        first.categoryBucket,
        inInclusiveRange(0, example.millionCategories.length - 1),
      );
      expect(first.checksum, matches(RegExp(r'^[0-9a-f]{16}$')));
      expect(first.clock, matches(RegExp(r'^\d\d:\d\d:\d\d\.\d{3}$')));
      expect(first.isoTimestamp, startsWith('2024-'));
      expect(first.line, contains(first.category));
      expect(first.line, contains(first.checksum));
      expect(second.line, first.line);
      expect(second.checksum, first.checksum);
      expect(second.category, first.category);
      expect(second.timestampMs, first.timestampMs);

      // A fresh source with the same seed reproduces the same row; another
      // seed changes the derived fields.
      final sameSeed = example.MillionListSource(seed: 17);
      expect(sameSeed.itemAt(123456).line, first.line);
      final otherSeed = example.MillionListSource(seed: 18);
      expect(otherSeed.itemAt(123456).checksum, isNot(first.checksum));

      // Boundary indices are valid; out-of-range indices are rejected.
      expect(source.itemAt(0).id, 1);
      expect(source.itemAt(999999).id, 1000000);
      expect(() => source.itemAt(1000000), throwsRangeError);
      expect(() => source.itemAt(-1), throwsRangeError);
    });

    test('goto jumps anywhere in 1M with O(visible) generations', () {
      final model = example.MillionModel(seed: 23, viewportRows: 10);
      expect(model.totalRows, 1000000);
      expect(model.source.generated, 0);
      expect(model.selectedIndex, 0);
      expect(model.scrollTop, 0);

      // g -> 1000000 -> enter is an instant goto: no ticks and no rows
      // generated until the next window paint.
      _typeKey(model, 0x67);
      expect(model.gotoEditing, isTrue);
      _typeText(model, '1000000');
      expect(model.handleKey(const KeyMsg(Key(KeyType.enter))), isFalse);
      expect(model.gotoEditing, isFalse);
      expect(model.selectedIndex, 999999);
      expect(model.scrollTop, 999990);
      expect(
        model.source.generated,
        0,
        reason: 'navigation only touches key math, never row content',
      );

      var window = model.buildWindow();
      expect(window.rows, hasLength(10));
      expect(window.rows.first.index, 999990);
      expect(window.rows.last.id, 1000000);
      expect(window.generatedThisFrame, 10);
      expect(window.selectedRow!.id, 1000000);
      expect(model.source.generated, 10);
      expect(model.lastFrameGenerated, 10);

      // Scrolling inside the current window regenerates only the window.
      for (var i = 0; i < 5; i++) {
        model.handleKey(const KeyMsg(Key(KeyType.up)));
      }
      expect(model.selectedIndex, 999994);
      expect(model.scrollTop, 999990);
      expect(model.source.generated, 10);
      window = model.buildWindow();
      expect(window.rows.last.id, 1000000);
      expect(window.generatedThisFrame, 10);
      expect(model.source.generated, 20);

      // Goto the middle, then scroll across windows: every frame stays O(10).
      _typeKey(model, 0x67);
      _typeText(model, '500000');
      model.handleKey(const KeyMsg(Key(KeyType.enter)));
      expect(model.selectedIndex, 499999);
      expect(model.scrollTop, 499999);
      expect(model.source.generated, 20);
      for (var page = 0; page < 20; page++) {
        model.handleKey(const KeyMsg(Key(KeyType.pageDown)));
      }
      expect(model.selectedIndex, 500199);
      expect(model.scrollTop, 500190);
      expect(model.source.generated, 20);
      window = model.buildWindow();
      expect(window.rows.first.index, 500190);
      expect(window.rows.last.index, 500199);
      expect(window.generatedThisFrame, 10);
      expect(model.source.generated, 30);

      // Home jumps to the first edge window without extra generation.
      model.handleKey(const KeyMsg(Key(KeyType.home)));
      expect(model.selectedIndex, 0);
      expect(model.scrollTop, 0);
      expect(model.source.generated, 30);
      window = model.buildWindow();
      expect(window.rows.first.id, 1);
      expect(window.rows.last.id, 10);
      expect(window.generatedThisFrame, 10);
      expect(model.source.generated, 40);

      // Wheel scrolling across a large delta is also instant.
      model.scrollBy(5000);
      expect(model.selectedIndex, 5000);
      expect(model.scrollTop, 4991);
      expect(model.source.generated, 40);
      window = model.buildWindow();
      expect(window.rows.first.index, 4991);
      expect(window.generatedThisFrame, 10);
      expect(model.source.generated, 50);
    });

    test('deterministic rebuilds match across models and frames', () {
      final first = example.MillionModel(seed: 31, viewportRows: 8);
      final second = example.MillionModel(seed: 31, viewportRows: 8);
      for (final model in [first, second]) {
        _typeKey(model, 0x67);
        _typeText(model, '777777');
        model.handleKey(const KeyMsg(Key(KeyType.enter)));
      }
      final firstWindow = first.buildWindow();
      final secondWindow = second.buildWindow();
      expect(firstWindow.rows, hasLength(8));
      expect(secondWindow.rows, hasLength(8));
      for (var i = 0; i < firstWindow.rows.length; i++) {
        expect(firstWindow.rows[i].line, secondWindow.rows[i].line);
        expect(firstWindow.rows[i].checksum, secondWindow.rows[i].checksum);
        expect(firstWindow.rows[i].category, secondWindow.rows[i].category);
        expect(
          firstWindow.rows[i].timestampMs,
          secondWindow.rows[i].timestampMs,
        );
      }
      // Rebuilding the same window yields identical content on later frames.
      final rebuilt = first.buildWindow();
      for (var i = 0; i < firstWindow.rows.length; i++) {
        expect(rebuilt.rows[i].line, firstWindow.rows[i].line);
      }
      expect(first.source.generated, 16);
      expect(second.source.generated, 8);
    });

    test('edge windows handle first/last and partial row counts', () {
      final model = example.MillionModel(seed: 3, count: 7, viewportRows: 4);
      var window = model.buildWindow();
      expect(window.scrollTop, 0);
      expect(window.rows.map((row) => row.id), [1, 2, 3, 4]);
      expect(window.generatedThisFrame, 4);

      model.handleKey(const KeyMsg(Key(KeyType.end)));
      expect(model.selectedIndex, 6);
      expect(model.scrollTop, 3);
      window = model.buildWindow();
      expect(window.rows.map((row) => row.id), [4, 5, 6, 7]);
      expect(window.selectedRow!.id, 7);
      expect(window.generatedThisFrame, 4);

      model.handleKey(const KeyMsg(Key(KeyType.home)));
      expect(model.scrollTop, 0);
      window = model.buildWindow();
      expect(window.rows.first.id, 1);
      expect(window.rows.length, 4);

      // Fewer rows than viewport rows yields a partial window at both edges.
      final partial = example.MillionModel(seed: 3, count: 3, viewportRows: 5);
      window = partial.buildWindow();
      expect(window.rows.length, 3);
      expect(window.rows.map((row) => row.id), [1, 2, 3]);
      expect(window.selectedRow!.id, 1);
      expect(window.generatedThisFrame, 3);
      partial.handleKey(const KeyMsg(Key(KeyType.end)));
      expect(partial.selectedIndex, 2);
      expect(partial.scrollTop, 0);
      window = partial.buildWindow();
      expect(window.rows.length, 3);
      expect(window.selectedRow!.id, 3);
      expect(window.generatedThisFrame, 3);

      // Growing the viewport at the end relocates the window and clamps top.
      final resized = example.MillionModel(seed: 3, count: 12, viewportRows: 4);
      resized.handleKey(const KeyMsg(Key(KeyType.end)));
      expect(resized.selectedIndex, 11);
      expect(resized.scrollTop, 8);
      resized.setViewportRows(8);
      expect(resized.scrollTop, 4);
      expect(resized.selectedIndex, 11);
      window = resized.buildWindow();
      expect(window.rows.map((row) => row.id), [5, 6, 7, 8, 9, 10, 11, 12]);
      expect(window.generatedThisFrame, 8);
    });

    test('goto parses numbers, clamps, and reports garbage', () {
      expect(example.parseGotoRow('42'), 42);
      expect(example.parseGotoRow(' 42 '), 42);
      expect(example.parseGotoRow('+7'), 7);
      expect(example.parseGotoRow('-3'), -3);
      expect(example.parseGotoRow('0'), 0);
      expect(
        example.parseGotoRow('123456789012345678901234567890'),
        greaterThan(1000000),
      );
      expect(example.parseGotoRow(''), isNull);
      expect(example.parseGotoRow('   '), isNull);
      expect(example.parseGotoRow('abc'), isNull);
      expect(example.parseGotoRow('12x'), isNull);
      expect(example.parseGotoRow('1 2'), isNull);
      expect(example.parseGotoRow('1.5'), isNull);

      final model = example.MillionModel(seed: 5, viewportRows: 6);
      _typeKey(model, 0x67);
      expect(model.gotoEditing, isTrue);
      _typeText(model, 'abc');
      expect(model.gotoText, 'abc');
      model.handleKey(const KeyMsg(Key(KeyType.enter)));
      expect(model.gotoEditing, isTrue);
      expect(model.gotoError, contains('not a row number'));
      expect(model.selectedIndex, 0);
      expect(model.scrollTop, 0);
      expect(model.source.generated, 0);

      model.handleKey(const KeyMsg(Key(KeyType.backspace)));
      expect(model.gotoText, 'ab');
      expect(model.gotoError, isNull);
      model.handleKey(const KeyMsg(Key(KeyType.escape)));
      expect(model.gotoEditing, isFalse);
      expect(model.gotoText, '');
      expect(model.selectedIndex, 0);

      // Valid 1-based jump exits editing and reports the row.
      _typeKey(model, 0x67);
      _typeText(model, '400');
      model.handleKey(const KeyMsg(Key(KeyType.enter)));
      expect(model.gotoEditing, isFalse);
      expect(model.selectedIndex, 399);
      expect(model.scrollTop, 394);
      expect(model.gotoError, isNull);
      expect(model.gotoNotice, 'row 400');

      // High values clamp to the last row.
      _typeKey(model, 0x67);
      _typeText(model, '2000000');
      model.handleKey(const KeyMsg(Key(KeyType.enter)));
      expect(model.selectedIndex, 999999);
      expect(model.scrollTop, 999994);
      expect(model.gotoNotice, 'row 2000000 clamped to 1000000');

      // Zero and negative values clamp to the first row.
      _typeKey(model, 0x67);
      _typeText(model, '-5');
      model.handleKey(const KeyMsg(Key(KeyType.enter)));
      expect(model.selectedIndex, 0);
      expect(model.scrollTop, 0);
      expect(model.gotoNotice, 'row -5 clamped to 1');

      // Empty input errors and stays editing; q is text, not quit.
      _typeKey(model, 0x67);
      expect(
        model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x71]))),
        isFalse,
      );
      expect(model.gotoText, 'q');
      model.handleKey(const KeyMsg(Key(KeyType.enter)));
      expect(model.gotoEditing, isTrue);
      expect(model.gotoError, contains('not a row number'));
      model.handleKey(
        const KeyMsg(Key(KeyType.runes, runes: [0x75], ctrl: true)),
      );
      expect(model.gotoText, '');
      model.handleKey(const KeyMsg(Key(KeyType.enter)));
      expect(model.gotoEditing, isTrue);
      expect(model.gotoError, 'row number required');
      expect(model.selectedIndex, 0);
      model.handleKey(const KeyMsg(Key(KeyType.escape)));
      expect(model.gotoEditing, isFalse);
      expect(model.source.generated, 0);
    });

    test('navigation page, home/end, and wrap semantics at boundaries', () {
      final model = example.MillionModel(seed: 19, count: 7, viewportRows: 3);
      expect(model.selectedIndex, 0);
      expect(model.source.generated, 0);

      model.handleKey(const KeyMsg(Key(KeyType.up)));
      expect(model.selectedIndex, 0, reason: 'no wrap at top');
      model.handleKey(const KeyMsg(Key(KeyType.pageDown)));
      expect(model.selectedIndex, 3);
      expect(model.scrollTop, 1);
      model.handleKey(const KeyMsg(Key(KeyType.pageDown)));
      expect(model.selectedIndex, 6);
      expect(model.scrollTop, 4);
      model.handleKey(const KeyMsg(Key(KeyType.pageDown)));
      expect(model.selectedIndex, 6, reason: 'page clamps at last row');
      model.handleKey(const KeyMsg(Key(KeyType.down)));
      expect(model.selectedIndex, 6);
      model.handleKey(const KeyMsg(Key(KeyType.pageUp)));
      expect(model.selectedIndex, 3);
      expect(model.scrollTop, 3);
      model.handleKey(const KeyMsg(Key(KeyType.pageUp)));
      expect(model.selectedIndex, 0);
      expect(model.scrollTop, 0);
      model.handleKey(const KeyMsg(Key(KeyType.pageUp)));
      expect(model.selectedIndex, 0);
      model.handleKey(const KeyMsg(Key(KeyType.end)));
      expect(model.selectedIndex, 6);
      expect(model.scrollTop, 4);
      model.handleKey(const KeyMsg(Key(KeyType.home)));
      expect(model.selectedIndex, 0);
      expect(model.scrollTop, 0);
      expect(model.source.generated, 0);

      // j/k are direct vim-style moves and also stay lazy.
      _typeKey(model, 0x6a);
      expect(model.selectedIndex, 1);
      _typeKey(model, 0x6b);
      expect(model.selectedIndex, 0);
      expect(model.source.generated, 0);

      final wrapped = example.MillionModel(
        seed: 19,
        count: 7,
        viewportRows: 3,
        wrap: true,
      );
      wrapped.handleKey(const KeyMsg(Key(KeyType.up)));
      expect(wrapped.selectedIndex, 6);
      expect(wrapped.scrollTop, 4);
      wrapped.handleKey(const KeyMsg(Key(KeyType.down)));
      expect(wrapped.selectedIndex, 0);
      expect(wrapped.scrollTop, 0);
      expect(wrapped.source.generated, 0);
    });

    test('printable keys forward through behavior and bubble lazily', () {
      final model = example.MillionModel(seed: 19, viewportRows: 4);
      expect(model.selectedIndex, 0);
      expect(model.source.generated, 0);

      // Printable input reaches the navigation behavior first (typeahead is
      // disabled there) and bubbles back to the host without reading labels,
      // so no row is generated.
      expect(
        model.handleKey(const KeyMsg(Key(KeyType.runes, runes: <int>[0x62]))),
        isFalse,
        reason: 'plain b bubbles',
      );
      expect(
        model.handleKey(const KeyMsg(Key(KeyType.space))),
        isFalse,
        reason: 'space bubbles',
      );
      expect(
        model.handleKey(const KeyMsg(Key(KeyType.runes, runes: <int>[0x7a]))),
        isFalse,
        reason: 'plain z bubbles',
      );
      expect(model.selectedIndex, 0);
      expect(model.gotoEditing, isFalse);
      expect(model.source.generated, 0);

      // Navigation keys and j/k host bindings share the forwarding path and
      // still stay generation-free.
      model.handleKey(const KeyMsg(Key(KeyType.down)));
      expect(model.selectedIndex, 1);
      _typeKey(model, 0x6a);
      expect(model.selectedIndex, 2);
      _typeKey(model, 0x6b);
      expect(model.selectedIndex, 1);
      expect(model.source.generated, 0);
    });

    test('layout updates viewport rows and behavior page size', () {
      final model = example.MillionModel(seed: 19, count: 100, viewportRows: 4);
      expect(example.millionTableRows(80, 20), 13);
      model.updateLayout(80, 20);
      expect(model.viewportRows, 13);
      model.handleKey(const KeyMsg(Key(KeyType.pageDown)));
      expect(model.selectedIndex, 13);
      expect(model.scrollTop, 1);
      expect(model.source.generated, 0);
    });

    test('renders table, status, detail, and goto error', () async {
      final model = example.MillionModel(seed: 13, viewportRows: 8);
      final demo = example.MillionDemoModel(model: model);
      final expectedSource = example.MillionListSource(seed: 13);
      final firstRow = expectedSource.itemAt(0);
      final lastRow = expectedSource.itemAt(999999);
      final rows = example.millionTableRows(96, 24);
      expect(rows, 17);

      final renderer = await _render(demo.view(), width: 96, height: 24);
      final screen = _screenText(renderer);
      expect(screen, contains('MILLION ROWS'));
      expect(screen, contains('1,000,000 rows generated on demand'));
      expect(screen, contains('row 1/1,000,000'));
      expect(screen, contains('window 17/17'));
      expect(screen, contains('generated 17'));
      expect(screen, contains('CHECKSUM'));
      expect(screen, contains('DETAIL'));
      expect(screen, contains('id: ${firstRow.id}'));
      expect(screen, contains('index: 0'));
      expect(screen, contains('category: ${firstRow.category}'));
      expect(screen, contains('checksum: ${firstRow.checksum}'));
      expect(screen, contains('g: goto'));
      expect(model.source.generated, rows);
      renderer.dispose();

      model.handleKey(const KeyMsg(Key(KeyType.end)));
      final lastRenderer = await _render(demo.view(), width: 96, height: 24);
      final lastScreen = _screenText(lastRenderer);
      expect(lastScreen, contains('row 1,000,000/1,000,000'));
      expect(lastScreen, contains('window 17/17'));
      expect(lastScreen, contains('generated 17'));
      expect(lastScreen, contains('id: 1000000'));
      expect(lastScreen, contains('index: 999999'));
      expect(lastScreen, contains('checksum: ${lastRow.checksum}'));
      expect(model.source.generated, rows * 2);
      lastRenderer.dispose();

      _typeKey(model, 0x67);
      _typeText(model, 'oops');
      model.handleKey(const KeyMsg(Key(KeyType.enter)));
      final errorRenderer = await _render(demo.view(), width: 96, height: 24);
      final errorScreen = _screenText(errorRenderer);
      expect(errorScreen, contains('goto row: oops'));
      expect(errorScreen, contains('not a row number'));
      expect(errorScreen, contains('row 1,000,000/1,000,000'));
      expect(errorScreen, contains('generated 17'));
      errorRenderer.dispose();

      final (_, quitCmd) = demo.update(
        const KeyMsg(Key(KeyType.runes, runes: [0x71])),
      );
      // 'oops' left edit mode open, so clear it before testing quit.
      expect(quitCmd, isNull);
      model.handleKey(const KeyMsg(Key(KeyType.escape)));
      final (_, afterQuit) = demo.update(
        const KeyMsg(Key(KeyType.runes, runes: [0x71])),
      );
      expect(afterQuit, isNotNull);
    });
  });
}

void _typeKey(example.MillionModel model, int rune) {
  model.handleKey(KeyMsg(Key(KeyType.runes, runes: [rune])));
}

void _typeText(example.MillionModel model, String text) {
  for (final rune in text.runes) {
    _typeKey(model, rune);
  }
}

Future<UltravioletTuiRenderer> _render(
  Object view, {
  required int width,
  required int height,
}) async {
  final terminal = StringTerminal(terminalWidth: width, terminalHeight: height);
  final renderer = UltravioletTuiRenderer(
    terminal: terminal,
    options: const TuiRendererOptions(altScreen: false),
  );
  renderer.render(view);
  await renderer.flush();
  return renderer;
}

String _screenText(UltravioletTuiRenderer renderer) {
  final screen = renderer.screenBuffer!;
  final lines = <String>[];
  for (var y = 0; y < screen.height(); y++) {
    final line = StringBuffer();
    for (var x = 0; x < screen.width(); x++) {
      line.write(screen.cellAt(x, y)?.content ?? ' ');
    }
    lines.add(line.toString());
  }
  return lines.join('\n');
}
