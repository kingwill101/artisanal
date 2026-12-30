import 'package:artisanal/behaviors.dart';
import 'package:artisanal/bubbles.dart';
import 'package:artisanal/runtime.dart'
    show KeyMsg, MouseAction, MouseButton, MouseMsg, WindowSizeMsg;
import 'package:artisanal/terminal.dart' show Key, KeyType;
import 'package:test/test.dart';

MouseMsg _press(int x, int y) =>
    MouseMsg(action: MouseAction.press, button: MouseButton.left, x: x, y: y);

void main() {
  group('PopupModel', () {
    test('opens with placement, layer registration, and anchored render', () {
      final model = PopupModel(
        content: const <String>['Hello', 'World'],
        anchor: const PopupRect(x: 5, y: 2, width: 4, height: 1),
        screenWidth: 40,
        screenHeight: 10,
        id: 'popup',
        scope: 'app',
        focusOwner: 'dialog',
        focusOrder: const <String>['ok', 'cancel'],
        initialFocus: 'ok',
        currentFocusId: 'editor',
      );

      expect(model.isOpen, isFalse);
      expect(model.view(), '');
      expect(model.render('base'), 'base');

      final (_, cmd) = model.update(const PopupOpenMsg());
      expect(cmd, isNull);
      expect(model.isOpen, isTrue);
      expect(model.placement, isNotNull);
      expect(
        model.placement!.rect,
        const PopupRect(x: 5, y: 3, width: 5, height: 2),
      );
      final layer = model.layerHost.topLayer!;
      expect(layer.id, 'popup');
      expect(layer.scope, 'app');
      expect(layer.focusOwner, 'dialog');
      expect(layer.bounds, model.rect);
      expect(model.focusedId, 'ok');
      expect(model.view(), 'Hello\nWorld');

      final lines = model.render('').split('\n');
      expect(lines, hasLength(10));
      expect(lines[3], '     Hello');
      expect(lines[4], '     World');

      final (_, closeCmd) = model.update(const KeyMsg(Key(KeyType.escape)));
      expect(closeCmd, isNull);
      expect(model.isOpen, isFalse);
      expect(model.layerHost.isEmpty, isTrue);
      expect(model.focusedId, 'editor');
      expect(model.render('base'), 'base');
    });

    test('outside press closes; inside press stays open', () {
      final reasons = <DismissReason>[];
      final openChanges = <bool>[];
      final model = PopupModel(
        content: const <String>['Hi'],
        anchor: const PopupRect(x: 5, y: 2, width: 4, height: 1),
        screenWidth: 30,
        screenHeight: 10,
        id: 'popup',
        focusOrder: const <String>['ok'],
        initialFocus: 'ok',
        currentFocusId: 'editor',
        onDismiss: reasons.add,
        onOpenChanged: openChanges.add,
      );
      model.open();
      expect(model.rect, const PopupRect(x: 5, y: 3, width: 2, height: 1));
      expect(model.isOpen, isTrue);

      model.update(_press(6, 3));
      expect(model.isOpen, isTrue);

      model.update(_press(0, 0));
      expect(model.isOpen, isFalse);
      expect(model.layerHost.isEmpty, isTrue);
      expect(model.focusedId, 'editor');
      expect(reasons, <DismissReason>[DismissReason.outsidePress]);
      expect(openChanges, <bool>[true, false]);
    });

    test(
      'initiallyOpen places and resize re-places and updates layer bounds',
      () {
        final model = PopupModel(
          content: const <String>['A', 'B'],
          anchor: const PopupRect(x: 5, y: 9, width: 4, height: 1),
          screenWidth: 40,
          screenHeight: 10,
          id: 'popup',
          focusOrder: const <String>['x'],
          initialFocus: 'x',
          initiallyOpen: true,
        );

        expect(model.isOpen, isTrue);
        expect(model.placement!.side, PopupSide.above);
        expect(model.rect, const PopupRect(x: 5, y: 7, width: 1, height: 2));
        expect(model.layerHost.topLayer?.bounds, model.rect);

        model.update(const WindowSizeMsg(40, 5));
        expect(model.screenHeight, 5);
        expect(model.placement!.clamped, isTrue);
        expect(model.rect, const PopupRect(x: 5, y: 3, width: 1, height: 2));
        expect(model.layerHost.topLayer?.bounds, model.rect);
      },
    );

    test('toggle, refusal, and programmatic close messages', () {
      final reasons = <DismissReason>[];
      final openChanges = <bool>[];
      final model = PopupModel(
        content: const <String>['X'],
        anchor: const PopupRect(x: 5, y: 2, width: 4, height: 1),
        screenWidth: 30,
        screenHeight: 10,
        id: 'popup',
        focusOrder: const <String>['ok'],
        initialFocus: 'ok',
        currentFocusId: 'app',
        onRefuse: (reason) => reason == DismissReason.escape,
        onDismiss: reasons.add,
        onOpenChanged: openChanges.add,
      );

      model.update(const PopupToggleMsg());
      expect(model.isOpen, isTrue);
      expect(model.focusedId, 'ok');
      expect(openChanges, <bool>[true]);

      model.update(const KeyMsg(Key(KeyType.escape)));
      expect(model.isOpen, isTrue);
      expect(reasons, isEmpty);

      model.update(const PopupCloseMsg());
      expect(model.isOpen, isFalse);
      expect(model.focusedId, 'app');
      expect(reasons, <DismissReason>[DismissReason.programmatic]);
      expect(openChanges, <bool>[true, false]);

      model.update(const PopupToggleMsg());
      expect(model.isOpen, isTrue);
      model.update(const PopupToggleMsg());
      expect(model.isOpen, isFalse);
      expect(model.layerHost.isEmpty, isTrue);
      expect(model.focusedId, 'app');
    });

    test('dispose clears layer stack and makes updates inert', () {
      final model = PopupModel(
        content: const <String>['X'],
        anchor: const PopupRect(x: 5, y: 2, width: 4, height: 1),
        screenWidth: 30,
        screenHeight: 10,
        id: 'popup',
        focusOrder: const <String>['ok'],
        initialFocus: 'ok',
        initiallyOpen: true,
      );
      expect(model.layerHost.isNotEmpty, isTrue);

      model.dispose();
      model.dispose();
      expect(model.layerHost.isEmpty, isTrue);
      expect(model.behavior.isDisposed, isTrue);

      model.update(const PopupOpenMsg());
      expect(model.isOpen, isFalse);
      expect(model.layerHost.isEmpty, isTrue);
      expect(model.render('base'), 'base');
    });
  });
}
