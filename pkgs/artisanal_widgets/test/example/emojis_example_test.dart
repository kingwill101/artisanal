import 'package:artisanal/terminal.dart' show KeyType;
import 'package:artisanal_widgets/testing.dart';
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
    expect(tester.find.text('👨‍👩‍👧‍👦'), isFalse);

    // Widen: rows rewrap wider, pulling later glyphs into view, and
    // the header tracks the new size.
    tester.resize(100, 20);
    tester.pump();
    expect(tester.view, contains('100×20'));
    expect(tester.find.text('👨‍👩‍👧‍👦'), isTrue);

    // Narrow again: the flow rewraps tighter and the glyph leaves view.
    tester.resize(40, 16);
    tester.pump();
    expect(tester.view, contains('40×16'));
    expect(tester.find.text('👨‍👩‍👧‍👦'), isFalse);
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
