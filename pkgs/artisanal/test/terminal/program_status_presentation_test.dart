import 'package:artisanal/terminal.dart';
import 'package:test/test.dart';

void main() {
  group('ProgramStatusPresentation', () {
    test('empty store yields an empty presentation', () {
      final presentation = ProgramStatusStore().presentation;

      expect(presentation.isEmpty, isTrue);
      expect(presentation.state, isNull);
      expect(presentation.primary, isNull);
      expect(presentation.progress, isNull);
      expect(presentation.records, isEmpty);
      expect(presentation.hasActive, isFalse);
      expect(presentation.hasBlocked, isFalse);
    });

    test('children can determine the effective state', () {
      final store = ProgramStatusStore();
      store.applyOsc(
        ProgramStatus(state: ProgramStatusState.idle, app: 'deploy').toOsc(),
      );
      store.applyOsc(
        ProgramStatus(
          state: ProgramStatusState.working,
          id: 'us-east',
          progress: 40,
        ).toOsc(),
      );

      var presentation = store.presentation;
      expect(presentation.state, ProgramStatusState.working);
      expect(presentation.primary!.id, 'us-east');
      expect(presentation.primary!.effectiveApp, 'deploy');
      expect(presentation.progress, 40);
      expect(presentation.hasActive, isTrue);
      expect(presentation.hasBlocked, isFalse);
      expect(presentation.recordCount, 2);

      store.applyOsc(
        ProgramStatus(
          state: ProgramStatusState.blocked,
          id: 'eu-west',
          kind: ProgramStatusKind.permission,
        ).toOsc(),
      );
      presentation = store.presentation;
      expect(presentation.state, ProgramStatusState.blocked);
      expect(presentation.primary!.id, 'eu-west');
      expect(presentation.hasBlocked, isTrue);
      expect(presentation.records.length, 3);
    });

    test('precedence orders blocked, working, error, done, idle', () {
      final store = ProgramStatusStore();
      store.applyOsc(
        ProgramStatus(state: ProgramStatusState.done, id: 'done').toOsc(),
      );
      store.applyOsc(
        ProgramStatus(state: ProgramStatusState.error, id: 'error').toOsc(),
      );
      expect(store.presentation.state, ProgramStatusState.error);

      store.applyOsc(
        ProgramStatus(state: ProgramStatusState.working, id: 'work').toOsc(),
      );
      expect(store.presentation.state, ProgramStatusState.working);

      store.applyOsc(
        ProgramStatus(
          state: ProgramStatusState.blocked,
          id: 'blocked',
          kind: ProgramStatusKind.auth,
        ).toOsc(),
      );
      expect(store.presentation.state, ProgramStatusState.blocked);
      expect(store.presentation.primary!.id, 'blocked');
    });

    test('root wins ties and progress comes from the primary record', () {
      final store = ProgramStatusStore();
      store.applyOsc(
        ProgramStatus(state: ProgramStatusState.working, progress: 60).toOsc(),
      );
      store.applyOsc(
        ProgramStatus(
          state: ProgramStatusState.working,
          id: 'child',
          progress: 20,
        ).toOsc(),
      );

      final presentation = store.presentation;
      expect(presentation.primary!.id, isNull);
      expect(presentation.progress, 60);
      expect(presentation.records.map((record) => record.progress), [60, 20]);
    });
  });
}
