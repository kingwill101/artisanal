import 'package:artisanal/artisanal.dart';
import 'package:artisanal_widgets/testing.dart' show WidgetTester;
import 'package:artisanal_widgets/widgets.dart';
import 'package:test/test.dart';

void main() {
  group('ProgramStatusBar', () {
    test('renders nothing when the store is empty', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: ProgramStatusBar(store: ProgramStatusStore()),
        ),
      );

      expect(tester.view.trim(), isEmpty);
    });

    test(
      'renders primary blocked child with effective state and message',
      () async {
        final tester = WidgetTester();
        addTearDown(() => tester.dispose());
        final store = ProgramStatusStore();
        store.applyOsc(
          ProgramStatus(
            state: ProgramStatusState.working,
            app: 'deploy',
            title: 'Deploy',
          ).toOsc(),
        );
        store.applyOsc(
          ProgramStatus(
            state: ProgramStatusState.blocked,
            id: 'eu-west',
            kind: ProgramStatusKind.permission,
            title: 'EU West',
            msg: 'Approve deploy?',
          ).toOsc(),
        );

        await tester.pumpWidget(
          ThemeScope(
            theme: Theme.dark(),
            child: ProgramStatusBar(store: store),
          ),
        );

        expect(
          tester.locateText('blocked · EU West · +1 · Approve deploy?'),
          isNotNull,
        );
      },
    );

    test('renders a precomputed presentation with progress', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      final store = ProgramStatusStore();
      store.applyOsc(
        ProgramStatus(
          state: ProgramStatusState.working,
          id: 'us-east',
          progress: 40,
          title: 'US East',
        ).toOsc(),
      );

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: ProgramStatusBar(presentation: store.presentation),
        ),
      );

      expect(tester.locateText('working · US East · 40%'), isNotNull);
    });

    test('keeps progress intact in a narrow pane and restores detail on resize', () async {
      final tester = WidgetTester(
        screenWidth: 32,
        screenHeight: 3,
        enableRenderer: true,
        enableNativeFrameCapture: true,
        altScreen: true,
      );
      addTearDown(tester.dispose);
      final store = ProgramStatusStore()..applyOsc(
        ProgramStatus(
          state: ProgramStatusState.working,
          progress: 62,
          title: 'Release packages',
          msg: 'Publishing changes',
        ).toOsc(),
      );
      await tester.pumpWidget(
        Column(children: [ProgramStatusBar(store: store), Text('Next row')]),
      );
      final frame = tester.latestNativeFrame!.plainText.split('\n');
      expect(frame.first, contains('working'));
      expect(frame.first, contains('62%'));
      expect(frame[1], contains('Next row'));
      tester.resize(80, 3);
      expect(tester.latestNativeFrame!.plainText,
        contains('working · Release packages · 62% · Publishing changes'),
      );
    });

    test('budgets cells for wide labels, padding and the full percentage', () async {
      final tester = WidgetTester(
        enableRenderer: true,
        enableNativeFrameCapture: true,
        altScreen: true,
      );
      addTearDown(tester.dispose);
      final store = ProgramStatusStore()..applyOsc(
        ProgramStatus(
          state: ProgramStatusState.working,
          progress: 100,
          title: '中文版本发布',
        ).toOsc(),
      );
      await tester.pumpWidget(
        Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 25,
            child: ProgramStatusBar(
              store: store,
              padding: const EdgeInsets.symmetric(horizontal: 2),
            ),
          ),
        ),
      );
      expect(tester.latestNativeFrame!.plainText, contains('working · 中… · 100%'));
    });

    test('accepts appearance overrides', () {
      final store = ProgramStatusStore();
      final bar = ProgramStatusBar(
        store: store,
        background: const BasicColor('#112233'),
        foreground: const BasicColor('#aabbcc'),
        padding: const EdgeInsets.all(1),
      );
      expect(bar.background, isNotNull);
      expect(bar.foreground, isNotNull);
      expect(bar.padding, isNotNull);
    });
  });
}
