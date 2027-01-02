import 'package:artisanal/terminal.dart' show KeyType;
import 'package:artisanal_widgets/testing.dart';
import 'package:test/test.dart';

import '../../example/transform/main.dart';

void main() {
  test('arrow keys translate without scrolling the demo page', () async {
    final tester = WidgetTester(screenWidth: 80, screenHeight: 12);
    addTearDown(tester.dispose);
    await tester.pumpWidget(TransformDemo());
    expect(tester.view, contains('Translate: (0, 0)'));

    tester.sendSpecialKey(KeyType.down);
    tester.pump();
    expect(tester.view, contains('Translate: (0, 1)'));

    tester.sendSpecialKey(KeyType.right);
    tester.pump();
    expect(tester.view, contains('Translate: (1, 1)'));
    // No scroll happened: the title is still on screen.
    expect(tester.view, contains('Transform Widget Demo'));

    tester.sendSpecialKey(KeyType.up);
    tester.sendSpecialKey(KeyType.left);
    tester.pump();
    expect(tester.view, contains('Translate: (0, 0)'));
    expect(tester.view, contains('Transform Widget Demo'));
  });
}
