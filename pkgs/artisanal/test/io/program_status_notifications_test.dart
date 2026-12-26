import 'package:artisanal/artisanal.dart';
import 'package:test/test.dart';

void _report(ProgramStatusStore store, ProgramStatus status) {
  store.applyOsc(status.toOsc());
}

void main() {
  group('ProgramStatusNotifier', () {
    late DateTime now;
    late List<({String title, String body})> sent;
    late ProgramStatusNotifier notifier;
    late ProgramStatusStore store;

    setUp(() {
      now = DateTime.utc(2026, 1, 1);
      sent = <({String title, String body})>[];
      store = ProgramStatusStore();
      notifier = ProgramStatusNotifier(
        now: () => now,
        minimumInterval: const Duration(seconds: 10),
        sender: (title, {body = ''}) async {
          sent.add((title: title, body: body));
          return true;
        },
      );
    });

    test('notifies only transitions into blocked, done, and error', () async {
      _report(store, ProgramStatus(state: ProgramStatusState.working));
      expect(await notifier.update(store), 0);

      _report(
        store,
        ProgramStatus(
          state: ProgramStatusState.blocked,
          id: 'eu-west',
          kind: ProgramStatusKind.permission,
          title: 'EU West',
          msg: 'Approve deploy?',
        ),
      );
      expect(await notifier.update(store), 1);
      expect(sent.single, (title: 'EU West', body: 'Approve deploy?'));

      now = now.add(const Duration(seconds: 10));
      _report(store, ProgramStatus(state: ProgramStatusState.done));
      expect(await notifier.update(store), 1);

      now = now.add(const Duration(seconds: 10));
      _report(store, ProgramStatus(state: ProgramStatusState.error));
      expect(await notifier.update(store), 1);

      now = now.add(const Duration(seconds: 10));
      _report(store, ProgramStatus(state: ProgramStatusState.idle));
      expect(await notifier.update(store), 0);

      now = now.add(const Duration(seconds: 10));
      _report(store, ProgramStatus.clear());
      expect(await notifier.update(store), 0);
      expect(sent.length, 3);
    });

    test('never notifies unchanged records or title-only edits', () async {
      _report(
        store,
        ProgramStatus(
          state: ProgramStatusState.done,
          id: 'job',
          title: 'Job',
          msg: 'Finished',
        ),
      );
      expect(await notifier.update(store), 1);
      expect(sent.single, (title: 'Job', body: 'Finished'));

      expect(await notifier.update(store), 0);

      _report(
        store,
        ProgramStatus(
          state: ProgramStatusState.done,
          id: 'job',
          title: 'Renamed',
          msg: 'Still finished',
        ),
      );
      expect(await notifier.update(store), 0);
      expect(sent.length, 1);
    });

    test(
      'rate-limits repeated (id, state) transitions until interval',
      () async {
        _report(store, ProgramStatus(state: ProgramStatusState.blocked));
        expect(await notifier.update(store), 1);

        _report(store, ProgramStatus(state: ProgramStatusState.working));
        expect(await notifier.update(store), 0);

        now = now.add(const Duration(seconds: 5));
        _report(store, ProgramStatus(state: ProgramStatusState.blocked));
        expect(await notifier.update(store), 0);

        _report(store, ProgramStatus(state: ProgramStatusState.working));
        expect(await notifier.update(store), 0);

        now = now.add(const Duration(seconds: 6));
        _report(store, ProgramStatus(state: ProgramStatusState.blocked));
        expect(await notifier.update(store), 1);
        expect(sent.length, 2);
      },
    );

    test('applies one shared rate-limit window across records', () async {
      _report(store, ProgramStatus(state: ProgramStatusState.error));
      expect(await notifier.update(store), 1);

      _report(
        store,
        ProgramStatus(state: ProgramStatusState.done, id: 'child'),
      );
      expect(await notifier.update(store), 0);

      now = now.add(const Duration(seconds: 10));
      _report(
        store,
        ProgramStatus(state: ProgramStatusState.working, id: 'child'),
      );
      expect(await notifier.update(store), 0);
      _report(
        store,
        ProgramStatus(state: ProgramStatusState.done, id: 'child'),
      );
      expect(await notifier.update(store), 1);
      expect(sent.length, 2);
    });

    test('uses fallback titles and progress bodies', () async {
      _report(
        store,
        ProgramStatus(
          state: ProgramStatusState.blocked,
          kind: ProgramStatusKind.auth,
          app: 'deploy',
          progress: 45,
        ),
      );
      await notifier.update(store);
      expect(sent.single, (title: 'deploy', body: 'blocked 45%'));

      now = now.add(const Duration(seconds: 10));
      _report(
        store,
        ProgramStatus(state: ProgramStatusState.done, app: 'deploy'),
      );
      await notifier.update(store);
      expect(sent.last, (title: 'deploy', body: 'done'));
    });

    test('failed senders do not throw or count as delivered', () async {
      final failing = ProgramStatusNotifier(
        now: () => now,
        minimumInterval: const Duration(seconds: 10),
        sender: (title, {body = ''}) async => false,
      );
      _report(store, ProgramStatus(state: ProgramStatusState.done));
      expect(await failing.update(store), 0);
    });

    test('reset clears remembered state and timestamps', () async {
      _report(store, ProgramStatus(state: ProgramStatusState.done));
      expect(await notifier.update(store), 1);
      expect(await notifier.update(store), 0);

      notifier.reset();
      expect(await notifier.update(store), 1);
      expect(sent.length, 2);
    });
  });
}
