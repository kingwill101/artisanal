import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

import '../../example/tui/create_model_demo.dart' as demo;

void main() {
  group('create_model_demo', () {
    test('init starts both tickers toward 1', () {
      final state = demo.MotionDemoState();
      final model = demo.createMotionDemoModel(state: state);

      expect(model.init(), isNotNull);
      expect(state.spring.motion.moving, isTrue);
      expect(state.fade.motion.moving, isTrue);
      expect(model.view(), contains('spring'));
    });

    test('routed MotionTickMsgs advance both motions', () {
      final state = demo.MotionDemoState();
      final model = demo.createMotionDemoModel(state: state);
      model.init();

      final t0 = DateTime(2026, 1, 1, 12);
      for (var i = 0; i <= 10; i++) {
        final at = t0.add(Duration(milliseconds: 50 * i));
        model.update(MotionTickMsg(state.spring.id, at));
        model.update(MotionTickMsg(state.fade.id, at));
      }

      expect(state.spring.motion.value, greaterThan(0.1));
      expect(state.fade.motion.value, greaterThan(0.3));
      expect(model.view(), contains('createModel + motions'));
    });

    test('space toggles target back to 0 and returns tick commands', () {
      final state = demo.MotionDemoState();
      final model = demo.createMotionDemoModel(state: state);
      model.init();
      expect(state.up, isFalse);

      final (_, cmd) = model.update(
        const KeyMsg(Key(KeyType.runes, runes: [0x20])),
      );

      // First toggle heads back to 0 from the init target of 1... but the
      // motions were just retargeted at init and have not advanced, so the
      // spring is already moving to 1; toggling flips direction state and
      // still returns commands while anything is moving.
      expect(state.up, isTrue);
      expect(cmd, isNotNull);
    });

    test('q quits', () {
      final model = demo.createMotionDemoModel();
      final (_, cmd) = model.update(
        const KeyMsg(Key(KeyType.runes, runes: [0x71])),
      );
      expect(cmd, isNotNull);
    });
  });
}
