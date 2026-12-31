import 'package:artisanal_widgets/testing.dart';
import 'package:test/test.dart';

import '../../example/dialog/main.dart' as example;

void main() {
  test('dialog example runs confirmation and form flows', () async {
    final tester = WidgetTester(screenWidth: 80, screenHeight: 24);
    addTearDown(tester.dispose);

    await tester.pumpWidget(example.DialogExample());
    expect(tester.find.text('Dialog Example'), isTrue);

    final confirmButton = tester.locateText('Confirmation dialog')!;
    tester.tapAt(confirmButton.x, confirmButton.y);
    tester.pump();
    expect(tester.find.text('Delete session?'), isTrue);

    final cancelButton = tester.locateText('Cancel')!;
    tester.tapAt(cancelButton.x, cancelButton.y);
    await Future<void>.delayed(Duration.zero);
    tester.pump();
    expect(tester.find.text('Delete session?'), isFalse);
    expect(tester.find.text('Last result: cancelled'), isTrue);

    tester.sendKey('f');
    tester.pump();
    expect(tester.find.text('Rename session'), isTrue);
    expect(tester.find.text('artisanal'), isTrue);

    final saveButton = tester.locateText('Save')!;
    tester.tapAt(saveButton.x, saveButton.y);
    await Future<void>.delayed(Duration.zero);
    tester.pump();
    expect(tester.find.text('Rename session'), isFalse);
    expect(tester.find.text('Last result: saved "artisanal"'), isTrue);
  });
}
