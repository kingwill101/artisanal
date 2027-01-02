import 'package:artisanal/bubbles.dart' as bubbles;
import 'package:artisanal/terminal.dart' show KeyType;
import 'package:artisanal/terminal.dart' as terminal_keys;
import 'package:artisanal/tui.dart' show Cmd, KeyMsg;
import 'package:artisanal_widgets/testing.dart';
import 'package:artisanal_widgets/src/widgets/components/dialog_confirm.dart';
import 'package:artisanal_widgets/widgets.dart';
import 'package:test/test.dart';

/// Wraps [child] in a focusable ancestor that records every key it
/// receives and consumes it. A handled key must never reach it.
Widget _guardedByAncestor({
  required void Function() onAncestorKey,
  required Widget child,
}) {
  return FocusScope(
    child: Focusable(
      focusId: 'ancestor',
      onKey: (msg) {
        // Tab must fall through to default traversal so tests can move
        // focus into the wrapped subtree.
        if (msg.key.type == KeyType.tab) return null;
        onAncestorKey();
        return Cmd.none();
      },
      child: child,
    ),
  );
}

void main() {
  group('callback consumption', () {
    test('Button Enter fires once and does not reach the ancestor', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      var presses = 0;
      var ancestorKeys = 0;

      await tester.pumpWidget(
        _guardedByAncestor(
          onAncestorKey: () => ancestorKeys++,
          child: Button(
            label: 'Go',
            autofocus: true,
            onPressed: () {
              presses++;
              return null;
            },
          ),
        ),
      );

      tester.sendSpecialKey(KeyType.enter);
      expect(presses, 1);
      expect(ancestorKeys, 0);

      // Keys the button does not handle still bubble.
      tester.sendKey('x');
      expect(presses, 1);
      expect(ancestorKeys, 1);
    });

    test('Checkbox Enter toggles once and is consumed', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      bool? changedTo;
      var ancestorKeys = 0;

      await tester.pumpWidget(
        _guardedByAncestor(
          onAncestorKey: () => ancestorKeys++,
          child: Checkbox(
            value: false,
            autofocus: true,
            onChanged: (value) {
              changedTo = value;
              return null;
            },
          ),
        ),
      );

      tester.sendSpecialKey(KeyType.enter);
      expect(changedTo, isTrue);
      expect(ancestorKeys, 0);
    });

    test('Radio Enter selects once and is consumed', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      String? selected;
      var ancestorKeys = 0;

      await tester.pumpWidget(
        _guardedByAncestor(
          onAncestorKey: () => ancestorKeys++,
          child: Radio<String>(
            value: 'a',
            groupValue: 'b',
            autofocus: true,
            onChanged: (value) {
              selected = value;
              return null;
            },
          ),
        ),
      );

      tester.sendSpecialKey(KeyType.enter);
      expect(selected, 'a');
      expect(ancestorKeys, 0);
    });

    test('Switch Enter toggles once and is consumed', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      bool? changedTo;
      var ancestorKeys = 0;

      await tester.pumpWidget(
        _guardedByAncestor(
          onAncestorKey: () => ancestorKeys++,
          child: Switch(
            value: true,
            autofocus: true,
            onChanged: (value) {
              changedTo = value;
              return null;
            },
          ),
        ),
      );

      tester.sendSpecialKey(KeyType.enter);
      expect(changedTo, isFalse);
      expect(ancestorKeys, 0);
    });

    test('ListTile Enter activates once and is consumed', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      var taps = 0;
      var ancestorKeys = 0;

      await tester.pumpWidget(
        _guardedByAncestor(
          onAncestorKey: () => ancestorKeys++,
          child: ListTile(
            title: 'Row',
            autofocus: true,
            onTap: () {
              taps++;
              return null;
            },
          ),
        ),
      );

      tester.sendSpecialKey(KeyType.enter);
      expect(taps, 1);
      expect(ancestorKeys, 0);
    });

    test('Expandable Enter toggles once and is consumed', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      final expansions = <bool>[];
      var ancestorKeys = 0;

      await tester.pumpWidget(
        _guardedByAncestor(
          onAncestorKey: () => ancestorKeys++,
          child: Expandable(
            title: 'Section',
            autofocus: true,
            onChanged: (expanded) {
              expansions.add(expanded);
              return null;
            },
            child: Text('body'),
          ),
        ),
      );

      tester.sendSpecialKey(KeyType.enter);
      expect(expansions, [true]);
      expect(ancestorKeys, 0);
    });

    test(
      'Disclosure header does not steal Enter from a focused nested control',
      () async {
        final tester = WidgetTester();
        addTearDown(() => tester.dispose());
        final expansions = <bool>[];
        var ancestorKeys = 0;

        await tester.pumpWidget(
          _guardedByAncestor(
            onAncestorKey: () => ancestorKeys++,
            child: Expandable(
              title: 'Section',
              onChanged: (expanded) {
                expansions.add(expanded);
                return null;
              },
              leading: Focusable(
                autofocus: true,
                onKey: (_) => null,
                child: Text('lead'),
              ),
              child: Text('body'),
            ),
          ),
        );

        tester.sendSpecialKey(KeyType.enter);
        expect(expansions, isEmpty);
        expect(ancestorKeys, 1);
      },
    );

    test('ExpansionTile Enter is consumed once the tile holds focus', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      final expansions = <bool>[];
      var ancestorKeys = 0;

      await tester.pumpWidget(
        _guardedByAncestor(
          onAncestorKey: () => ancestorKeys++,
          child: ExpansionTile(
            title: 'Section',
            onExpansionChanged: (expanded) {
              expansions.add(expanded);
              return null;
            },
            children: [Text('kid')],
          ),
        ),
      );

      // Tab: scope recovery focuses the ancestor, second Tab traverses
      // into the tile.
      tester.sendSpecialKey(KeyType.tab);
      tester.sendSpecialKey(KeyType.tab);
      tester.sendSpecialKey(KeyType.enter);
      expect(expansions, [true]);
      expect(tester.find.text('kid'), isTrue);
      expect(ancestorKeys, 0);
    });

    test('DialogConfirm Enter fires the selected callback once, not the '
        'focused child button', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      var confirms = 0;
      var cancels = 0;

      final controller = FocusController();
      await tester.pumpWidget(
        FocusScope(
          controller: controller,
          child: DialogConfirm(
            title: 'Delete?',
            onConfirm: () {
              confirms++;
              return null;
            },
            onCancel: () {
              cancels++;
              return null;
            },
          ),
        ),
      );

      // Focus the first button (Cancel), as the navigator trap would.
      controller.next();
      expect(controller.focusedId, isNotNull);

      // Default selection is Confirm; the intercept must consume Enter
      // instead of letting the focused Cancel button fire too.
      tester.sendSpecialKey(KeyType.enter);
      expect(confirms, 1);
      expect(cancels, 0);
    });

    test('DialogConfirm Space fires the selected callback once, not the '
        'focused child button', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      var confirms = 0;
      var cancels = 0;

      final controller = FocusController();
      await tester.pumpWidget(
        FocusScope(
          controller: controller,
          child: DialogConfirm(
            title: 'Delete?',
            onConfirm: () {
              confirms++;
              return null;
            },
            onCancel: () {
              cancels++;
              return null;
            },
          ),
        ),
      );

      // Focus the first button (Cancel), as the navigator trap would.
      controller.next();
      expect(controller.focusedId, isNotNull);

      // Default selection is Confirm; Space must take the same path as
      // Enter instead of activating the focused Cancel button.
      tester.sendSpecialKey(KeyType.space);
      expect(confirms, 1);
      expect(cancels, 0);
    });

    test('DialogConfirm Space after left arrow fires cancel once', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      var confirms = 0;
      var cancels = 0;

      final controller = FocusController();
      await tester.pumpWidget(
        FocusScope(
          controller: controller,
          child: DialogConfirm(
            title: 'Delete?',
            onConfirm: () {
              confirms++;
              return null;
            },
            onCancel: () {
              cancels++;
              return null;
            },
          ),
        ),
      );

      // Focus through both buttons so the Confirm button holds focus;
      // arrow-left then moves the visual selection to Cancel.
      controller.next();
      controller.next();
      tester.sendSpecialKey(KeyType.left);

      tester.sendSpecialKey(KeyType.space);
      expect(confirms, 0);
      expect(cancels, 1);
    });

    test('DialogConfirm Escape cancels', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      var confirms = 0;
      var cancels = 0;

      final controller = FocusController();
      await tester.pumpWidget(
        FocusScope(
          controller: controller,
          child: DialogConfirm(
            title: 'Delete?',
            onConfirm: () {
              confirms++;
              return null;
            },
            onCancel: () {
              cancels++;
              return null;
            },
          ),
        ),
      );

      controller.next();
      tester.sendSpecialKey(KeyType.escape);
      expect(confirms, 0);
      expect(cancels, 1);
    });

    test('Chip Enter is the main action, Delete deletes', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      var mainActions = 0;
      var deletes = 0;
      var ancestorKeys = 0;

      await tester.pumpWidget(
        _guardedByAncestor(
          onAncestorKey: () => ancestorKeys++,
          child: Chip(
            label: Text('tag'),
            autofocus: true,
            onTap: () {
              mainActions++;
              return null;
            },
            onDeleted: () {
              deletes++;
              return null;
            },
          ),
        ),
      );

      tester.sendSpecialKey(KeyType.enter);
      expect(mainActions, 1);
      expect(deletes, 0);
      expect(ancestorKeys, 0);

      tester.sendSpecialKey(KeyType.delete);
      expect(mainActions, 1);
      expect(deletes, 1);
      expect(ancestorKeys, 0);

      // Body tap is the main action; the delete icon only deletes.
      final label = tester.locateText('tag');
      expect(label, isNotNull);
      tester.tapAt(label!.x, label.y);
      expect(mainActions, 2);
      expect(deletes, 1);

      final icon = tester.locateText('x');
      expect(icon, isNotNull);
      tester.tapAt(icon!.x, icon.y);
      expect(mainActions, 2);
      expect(deletes, 2);
    });

    test('Chip Enter bubbles when there is no main action', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      var deletes = 0;
      var ancestorKeys = 0;

      await tester.pumpWidget(
        _guardedByAncestor(
          onAncestorKey: () => ancestorKeys++,
          child: Chip(
            label: Text('tag'),
            autofocus: true,
            onDeleted: () {
              deletes++;
              return null;
            },
          ),
        ),
      );

      tester.sendSpecialKey(KeyType.enter);
      expect(deletes, 0);
      expect(ancestorKeys, 1);

      tester.sendSpecialKey(KeyType.backspace);
      expect(deletes, 1);
      expect(ancestorKeys, 1);
    });

    test('disabled Chip delete icon tap is inert', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      var deletes = 0;

      await tester.pumpWidget(
        Chip(
          label: Text('tag'),
          enabled: false,
          onDeleted: () {
            deletes++;
            return null;
          },
        ),
      );

      final icon = tester.locateText('x');
      expect(icon, isNotNull);
      tester.tapAt(icon!.x, icon.y);
      expect(deletes, 0);
    });

    test('InputChip Enter is main, Delete deletes, both consumed', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      var presses = 0;
      var deletes = 0;
      var ancestorKeys = 0;

      await tester.pumpWidget(
        _guardedByAncestor(
          onAncestorKey: () => ancestorKeys++,
          child: InputChip(
            label: Text('tag'),
            autofocus: true,
            onPressed: () {
              presses++;
              return null;
            },
            onDeleted: () {
              deletes++;
              return null;
            },
          ),
        ),
      );

      tester.sendSpecialKey(KeyType.enter);
      expect(presses, 1);
      expect(deletes, 0);
      expect(ancestorKeys, 0);

      tester.sendSpecialKey(KeyType.delete);
      expect(presses, 1);
      expect(deletes, 1);
      expect(ancestorKeys, 0);
    });

    test(
      'Ctrl+Enter never activates; it bubbles like an unhandled key',
      () async {
        final tester = WidgetTester();
        addTearDown(() => tester.dispose());
        var fired = 0;
        var ancestorKeys = 0;

        Future<void> check(Widget child) async {
          fired = 0;
          ancestorKeys = 0;
          await tester.pumpWidget(
            _guardedByAncestor(
              onAncestorKey: () => ancestorKeys++,
              child: child,
            ),
          );
          tester.sendMsg(
            const KeyMsg(terminal_keys.Key(KeyType.enter, ctrl: true)),
          );
          expect(fired, 0, reason: 'Ctrl+Enter must not activate');
          expect(ancestorKeys, 1, reason: 'Ctrl+Enter must bubble');
          tester.sendSpecialKey(KeyType.enter);
          expect(fired, 1, reason: 'plain Enter still activates');
          expect(ancestorKeys, 1);
        }

        await check(
          Button(
            label: 'Go',
            autofocus: true,
            onPressed: () {
              fired++;
              return null;
            },
          ),
        );
        await check(
          Checkbox(
            value: false,
            autofocus: true,
            onChanged: (value) {
              fired++;
              return null;
            },
          ),
        );
        await check(
          Switch(
            value: false,
            autofocus: true,
            onChanged: (value) {
              fired++;
              return null;
            },
          ),
        );
        await check(
          Radio<String>(
            value: 'a',
            groupValue: 'b',
            autofocus: true,
            onChanged: (value) {
              fired++;
              return null;
            },
          ),
        );
        await check(
          Chip(
            label: Text('tag'),
            autofocus: true,
            onTap: () {
              fired++;
              return null;
            },
          ),
        );
        await check(
          InputChip(
            label: Text('tag'),
            autofocus: true,
            onPressed: () {
              fired++;
              return null;
            },
          ),
        );
        await check(
          ListTile(
            title: 'Row',
            autofocus: true,
            onTap: () {
              fired++;
              return null;
            },
          ),
        );
        // DisclosureHeader activation, via Expandable.
        await check(
          Expandable(
            title: 'Section',
            autofocus: true,
            onChanged: (expanded) {
              fired++;
              return null;
            },
            child: Text('body'),
          ),
        );
      },
    );

    test('TreeView navigation is consumed only when selection moves', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      var ancestorKeys = 0;
      final model = bubbles.TreeModel<String>(
        items: [
          bubbles.TreeItem(id: 'one', label: 'one', value: 'one'),
          bubbles.TreeItem(id: 'two', label: 'two', value: 'two'),
        ],
      );

      await tester.pumpWidget(
        _guardedByAncestor(
          onAncestorKey: () => ancestorKeys++,
          child: TreeView<String>.model(
            model: model,
            autofocus: true,
            onSelected: (_) => null,
          ),
        ),
      );

      tester.sendSpecialKey(KeyType.down);
      expect(model.selectedItem?.id, 'two');
      expect(ancestorKeys, 0);

      tester.sendSpecialKey(KeyType.up);
      expect(model.selectedItem?.id, 'one');
      expect(ancestorKeys, 0);

      // Already at the first row: nothing moves, so the key bubbles.
      tester.sendSpecialKey(KeyType.up);
      expect(model.selectedItem?.id, 'one');
      expect(ancestorKeys, 1);
    });
  });
}
