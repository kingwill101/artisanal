import 'package:artisanal/bubbles.dart';
import 'package:artisanal/runtime.dart'
    show Key, KeyMsg, KeyType, MouseAction, MouseButton, MouseMsg;
import 'package:test/test.dart';

KeyMsg _key(KeyType type) => KeyMsg(Key(type));

void main() {
  group('SliderModel', () {
    test('arrow keys step and clamp within min/max', () {
      final values = <double>[];
      final model = SliderModel(
        value: 0,
        min: 0,
        max: 10,
        step: 4,
        onChanged: (value) {
          values.add(value);
          return null;
        },
      );

      model.update(_key(KeyType.right));
      expect(model.value, 4);
      model.update(_key(KeyType.right));
      expect(model.value, 8);
      model.update(_key(KeyType.right));
      expect(model.value, 10, reason: 'step past max clamps to max');
      model.update(_key(KeyType.end));
      expect(model.value, 10);
      model.update(_key(KeyType.right));
      expect(model.value, 10);
      model.update(_key(KeyType.home));
      expect(model.value, 0);
      model.update(_key(KeyType.left));
      expect(model.value, 0);
      expect(values, [4, 8, 10, 0]);
    });

    test('constructor snaps/clamps initial value and format renders value', () {
      final model = SliderModel(
        value: 7,
        min: 0,
        max: 10,
        step: 5,
        label: 'Volume',
        format: (value) => '${value.round()}%',
      );

      expect(model.value, 5);
      expect(model.view(), contains('Volume'));
      expect(model.view(), contains('5%'));
    });

    test('click-to-set maps track cells through step snapping', () {
      final model = SliderModel(min: 0, max: 10, step: 2, width: 6);

      model.update(
        const MouseMsg(
          action: MouseAction.press,
          button: MouseButton.left,
          x: 5,
          y: 0,
        ),
      );
      expect(model.value, 10);

      model.originX = 10;
      model.update(
        const MouseMsg(
          action: MouseAction.press,
          button: MouseButton.left,
          x: 12,
          y: 0,
        ),
      );
      expect(model.value, 4);
    });

    test('disabled slider ignores keys and clicks', () {
      var calls = 0;
      final model = SliderModel(
        value: 0.5,
        enabled: false,
        onChanged: (_) {
          calls++;
          return null;
        },
      );

      model.update(_key(KeyType.right));
      model.update(
        const MouseMsg(
          action: MouseAction.press,
          button: MouseButton.left,
          x: 20,
          y: 0,
        ),
      );
      expect(model.value, 0.5);
      expect(calls, 0);
    });

    test(
      'changes emit SliderChangedMsg when no callback is supplied',
      () async {
        final model = SliderModel(value: 0, min: 0, max: 1, step: 0.25);
        final (_, cmd) = model.update(_key(KeyType.right));
        expect(cmd, isNotNull);
        final message = await cmd!.execute();
        expect(message, isA<SliderChangedMsg>());
        expect((message as SliderChangedMsg).value, 0.25);
      },
    );
  });
}
