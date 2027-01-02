import 'package:artisanal/terminal.dart' show KeyType;
import 'package:artisanal_widgets/testing.dart';
import 'package:artisanal_widgets/widgets.dart' as w;
import 'package:test/test.dart';

import '../../example/emojis/main.dart';

void main() {
  test('emoji flow rewraps when the terminal resizes', () async {
    final tester = WidgetTester(screenWidth: 40, screenHeight: 16);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EmojiShowcase());

    // At 40 cols only the first rows are visible; a mid-list glyph is
    // far below the fold.
    expect(tester.view, contains('40×16'));
    expect(tester.find.text('🧔'), isFalse);

    // Widen: rows rewrap wider, pulling later glyphs into view, and
    // the header tracks the new size.
    tester.resize(100, 20);
    tester.pump();
    expect(tester.view, contains('100×20'));
    expect(tester.find.text('🧔'), isTrue);

    // Narrow again: the flow rewraps tighter and the glyph leaves view.
    tester.resize(40, 16);
    tester.pump();
    expect(tester.view, contains('40×16'));
    expect(tester.find.text('🧔'), isFalse);
  });

  test('glyph widgets are identical instances across rebuilds', () async {
    final tester = WidgetTester(screenWidth: 40, screenHeight: 16);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EmojiShowcase());

    List<w.Widget> glyphWidgets() => tester
        .elementsWhere(
          (e) => e.widget is w.Text && !(e.widget as w.Text).softWrap,
        )
        .map((e) => e.widget)
        .toList();

    final before = glyphWidgets();
    expect(before.length, greaterThan(1000));

    // A resize rebuilds the showcase; cached glyph widgets must be
    // reused as identical instances so element update short-circuits.
    tester.resize(100, 20);
    tester.pump();
    final after = glyphWidgets();
    expect(after.length, before.length);
    for (var i = 0; i < before.length; i++) {
      expect(
        identical(before[i], after[i]),
        isTrue,
        reason: 'glyph widget $i was recreated on rebuild',
      );
    }
  });

  test('page keys scroll through the emoji flow', () async {
    final tester = WidgetTester(screenWidth: 40, screenHeight: 16);
    addTearDown(tester.dispose);
    await tester.pumpWidget(EmojiShowcase());

    tester.sendSpecialKey(KeyType.pageDown);
    tester.pump();
    // Scrolled at least one page into the flow.
    expect(tester.find.text('😀'), isFalse);
  });
}
