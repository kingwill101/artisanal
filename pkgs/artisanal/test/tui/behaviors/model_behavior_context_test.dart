import 'package:artisanal/behaviors.dart';
import 'package:artisanal/runtime.dart' show Cmd, Msg;
import 'package:test/test.dart';

final class _PingMsg extends Msg {
  const _PingMsg();
}

void main() {
  group('ModelBehaviorContext', () {
    test('exposes identity, focus, and layout defaults', () {
      final context = ModelBehaviorContext(ownerId: 'demo');

      expect(context.ownerId, 'demo');
      expect(context.isFocused, isTrue);
      expect(context.layout, isNull);
      expect(context.effects, isEmpty);
      expect(context.repaintRequested, isFalse);
    });

    test('supports configured focus and layout metrics', () {
      const layout = BehaviorLayout(width: 80, height: 24, pageSize: 10);
      final context = ModelBehaviorContext(
        ownerId: 'demo',
        isFocused: false,
        layout: layout,
      );

      expect(context.isFocused, isFalse);
      expect(context.layout, layout);
    });

    test('tracks rebuild/repaint requests', () {
      final context = ModelBehaviorContext(ownerId: 'demo');

      context.requestRebuild();
      expect(context.repaintRequested, isFalse);

      context.requestRepaint();
      expect(context.repaintRequested, isTrue);
    });

    test('records emit and run effects for the host', () {
      final context = ModelBehaviorContext(ownerId: 'demo');
      final command = Cmd.none();

      context.emit(const _PingMsg());
      context.run(command);

      expect(context.effects, hasLength(2));
      expect(context.effects[0], isA<Emit>());
      expect((context.effects[0] as Emit).message, isA<_PingMsg>());
      expect(context.effects[1], isA<Run>());
      expect((context.effects[1] as Run).command, same(command));
    });

    test('reports unsupported host capabilities explicitly', () {
      final context = ModelBehaviorContext(ownerId: 'demo');

      expect(context.layerHost, isNull);
      expect(context.capturePointer, throwsUnsupportedError);
      expect(context.releasePointer, throwsUnsupportedError);
      expect(() => context.pushLayer(Object()), throwsUnsupportedError);
      expect(() => context.popLayer(Object()), throwsUnsupportedError);
      expect(() => context.currentFocus, throwsUnsupportedError);
      expect(() => context.requestFocus('a'), throwsUnsupportedError);
      expect(() => context.restoreFocus(null), throwsUnsupportedError);
    });
  });
}
