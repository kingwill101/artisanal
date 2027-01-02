import 'package:artisanal_widgets/testing.dart';
import 'package:test/test.dart';

import '../../example/motions/main.dart';

void main() {
  test(
    'linear lane advances deterministically and reduced motion snaps',
    () async {
      final tester = WidgetTester(screenWidth: 80, screenHeight: 16);
      addTearDown(tester.dispose);
      await tester.pumpWidget(MotionsDemo());

      expect(tester.view, contains('Builtin Motions'));
      expect(tester.view, contains('ping-pong'));

      // Restart lane 1 (600ms linear) and step halfway with a manual clock.
      tester.sendKey('1');
      final clock = ManualClock();
      tester.sendAnimationTick(MotionsDemo.linearId, clock.now);
      tester.advanceAnimation(
        MotionsDemo.linearId,
        clock,
        delta: const Duration(milliseconds: 300),
      );
      expect(tester.view, contains('0.50'));

      // Reduced motion: replaying the lane completes immediately.
      tester.sendKey('r');
      tester.sendKey('1');
      tester.pump();
      expect(tester.view, contains('1.00'));
    },
  );

  test('sequence lane advances one step at a time', () async {
    final tester = WidgetTester(screenWidth: 80, screenHeight: 16);
    addTearDown(tester.dispose);
    await tester.pumpWidget(MotionsDemo());

    tester.sendKey('5');
    final clock = ManualClock();
    tester.sendAnimationTick(MotionsDemo.sequenceId, clock.now);
    tester.advanceAnimation(
      MotionsDemo.sequenceId,
      clock,
      delta: const Duration(milliseconds: 200),
    );
    // First 200ms step completed; the sequence view shows its mini bars.
    expect(tester.view, contains('sequence'));
    tester.advanceAnimation(
      MotionsDemo.sequenceId,
      clock,
      delta: const Duration(milliseconds: 400),
    );
    expect(tester.view, contains('ping-pong'));
  });
}
