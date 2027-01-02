import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/testing.dart';
import 'package:artisanal_widgets/widgets.dart';
import 'package:test/test.dart';

// Behavioral pins ported from the deleted chords facade tests,
// driven through KeymapHub + KeymapHubScope instead.
void main() {
  group('KeymapHub chord behavior', () {
    Future<({tui.KeymapHub hub, List<String> actions, WidgetTester tester})>
    pumpHub() async {
      final hub = tui.KeymapHub();
      final actions = <String>[];
      final tester = WidgetTester();
      addTearDown(tester.dispose);

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: KeymapHubScope(
            hub: hub,
            onAction: (id, surfaceId) => actions.add('$surfaceId:$id'),
            child: ShortcutSurfaceScope(
              surfaceId: 'session',
              bindings: [
                tui.ShortcutBinding.chord(
                  id: 'sidebar',
                  leader: 'ctrl+x',
                  key: 'b',
                  description: 'toggle sidebar',
                  group: 'session',
                ),
                tui.ShortcutBinding.chord(
                  id: 'models',
                  leader: 'ctrl+x',
                  key: 'm',
                  description: 'models',
                  group: 'session',
                ),
              ],
              child: Column(
                children: [
                  Expanded(child: Text('body')),
                  WhichKeySlot(),
                ],
              ),
            ),
          ),
        ),
        width: 80,
        height: 24,
      );
      return (hub: hub, actions: actions, tester: tester);
    }

    tui.Msg prefixMsg(tui.KeymapHub hub) {
      final msg = hub.onSend(tui.KeyMsg(tui.Keys.ctrl('x')));
      expect(msg, isA<tui.KeymapSequencePrefixMsg>());
      return msg!;
    }

    test('idle is empty', () async {
      final r = await pumpHub();
      expect(r.hub.isSequencePending, isFalse);
      expect(r.hub.pendingPrefixLabel, isEmpty);
      expect(r.hub.activeContinuations, isEmpty);
      expect(r.tester.find.text('which-key'), isFalse);
    });

    test('prefix shows entries', () async {
      final r = await pumpHub();
      r.tester.sendMsg(prefixMsg(r.hub));

      expect(r.hub.isSequencePending, isTrue);
      expect(r.hub.pendingPrefixLabel, 'ctrl+x');
      expect(
        r.hub.activeContinuations.map((c) => c.keyLabel),
        containsAll(['b', 'm']),
      );
      expect(
        whichKeyEntriesFromContinuations(r.hub.activeContinuations)
            .map((e) => e.keyLabel),
        containsAll(['b', 'm']),
      );
      expect(r.tester.find.text('which-key'), isTrue, reason: r.tester.view);
      expect(r.tester.find.text('toggle sidebar'), isTrue);
      expect(r.tester.find.text('models'), isTrue);
    });

    test('resolve dispatches action and clears', () async {
      final r = await pumpHub();
      r.tester.sendMsg(prefixMsg(r.hub));

      final action = r.hub.onSend(tui.KeyMsg(tui.Key.char('b')));
      expect(action, isA<tui.KeymapActionMsg>());
      r.tester.sendMsg(action!);

      expect(r.actions, ['session:sidebar']);
      expect(r.hub.isSequencePending, isFalse);
      expect(r.hub.activeContinuations, isEmpty);
      expect(r.tester.find.text('which-key'), isFalse);
    });

    test('cancel clears pending state', () async {
      final r = await pumpHub();
      r.tester.sendMsg(prefixMsg(r.hub));
      expect(r.tester.find.text('which-key'), isTrue, reason: r.tester.view);

      // An unmatched continuation cancels the sequence at the hub.
      final cancel = r.hub.onSend(tui.KeyMsg(tui.Key.char('z')));
      expect(cancel, isA<tui.BatchMsg>());
      expect(
        (cancel! as tui.BatchMsg).messages,
        contains(isA<tui.KeymapSequenceCancelledMsg>()),
      );
      r.tester.sendMsg(cancel);

      expect(r.actions, isEmpty);
      expect(r.hub.isSequencePending, isFalse);
      expect(r.hub.activeContinuations, isEmpty);
      expect(r.tester.find.text('which-key'), isFalse);
    });

    test('which-key visibility follows pending state', () async {
      final r = await pumpHub();
      expect(r.tester.find.text('which-key'), isFalse);

      r.tester.sendMsg(prefixMsg(r.hub));
      expect(r.tester.find.text('which-key'), isTrue, reason: r.tester.view);
      expect(r.tester.find.text('toggle sidebar'), isTrue);

      // Direct cancel injection (scope resets pending) hides the slot.
      r.tester.sendMsg(tui.KeymapSequenceCancelledMsg(surfaceId: 'session'));
      expect(r.hub.isSequencePending, isFalse);
      expect(r.tester.find.text('which-key'), isFalse);
    });
  });
}
