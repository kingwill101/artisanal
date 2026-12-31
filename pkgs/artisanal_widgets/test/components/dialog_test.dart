import 'package:artisanal/style.dart' show BasicColor;
import 'package:artisanal/terminal.dart' show Key, KeyType;
import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/testing.dart';
import 'package:artisanal_widgets/widgets.dart' as w;
import 'package:test/test.dart';

/// Zero-duration route animation so dialog show/dismiss settles synchronously.
final _zeroAnimation = w.AnimationStyle(
  duration: Duration.zero,
  reverseDuration: Duration.zero,
);

const _barrierColor = BasicColor('#102030');

Future<w.BuildContext> _mountHome(
  WidgetTester tester, {
  List<w.Widget> children = const [],
  w.FocusController? focusController,
}) async {
  late w.BuildContext home;
  w.Widget tree = w.ThemeScope(
    theme: w.Theme.dark(),
    child: w.Navigator(
      home: w.Builder(
        builder: (context) {
          home = context;
          return w.Container(
            padding: const w.EdgeInsets.all(1),
            child: w.Column(
              crossAxisAlignment: w.CrossAxisAlignment.start,
              children: [w.Text('Home Screen'), ...children],
            ),
          );
        },
      ),
    ),
  );
  if (focusController != null) {
    tree = w.FocusScope(controller: focusController, child: tree);
  }
  await tester.pumpWidget(tree);
  return home;
}

w.Widget _title(w.BuildContext context, String text) =>
    w.Text(text, style: w.ThemeScope.of(context).titleMedium);

w.Widget _content(w.BuildContext context, String text) =>
    w.Text(text, style: w.ThemeScope.of(context).bodyMedium);

void main() {
  group('Dialog', () {
    test('renders title, content, and actions centered', () async {
      final tester = WidgetTester(screenWidth: 80, screenHeight: 24);
      addTearDown(tester.dispose);
      final home = await _mountHome(tester);

      w.Dialog.show<bool>(
        home,
        width: 40,
        titleBuilder: (ctx) => _title(ctx, 'Dialog Title'),
        contentBuilder: (ctx) => _content(ctx, 'Dialog Content'),
        actionsBuilder: (ctx) => [
          w.Button(
            label: 'Cancel',
            onPressed: () {
              w.Navigator.of(ctx).pop(false);
              return null;
            },
          ),
          w.Button(
            label: 'Confirm',
            onPressed: () {
              w.Navigator.of(ctx).pop(true);
              return null;
            },
          ),
        ],
        animationStyle: _zeroAnimation,
      );
      tester.pump();

      expect(tester.find.text('Dialog Title'), isTrue, reason: tester.view);
      expect(tester.find.text('Dialog Content'), isTrue, reason: tester.view);
      expect(tester.find.text('Cancel'), isTrue, reason: tester.view);
      expect(tester.find.text('Confirm'), isTrue, reason: tester.view);

      // Width 40 on an 80-column screen starts at column 20; the panel's
      // default 2-column padding puts the title at column 22.
      final titleAt = tester.locateText('Dialog Title')!;
      final contentAt = tester.locateText('Dialog Content')!;
      expect(titleAt.x, 22);
      expect(contentAt.x, 22);
      expect(titleAt.y, greaterThan(0));
      expect(titleAt.y, lessThan(24));
    });

    test('renders a custom child body', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        w.ThemeScope(
          theme: w.Theme.dark(),
          child: w.Dialog(child: w.Text('Custom Body'), width: 24),
        ),
      );
      expect(tester.find.text('Custom Body'), isTrue);
      expect(tester.find.text('Dialog Title'), isFalse);
    });

    test('escape dismisses the dialog and completes null', () async {
      final tester = WidgetTester(screenWidth: 80, screenHeight: 24);
      addTearDown(tester.dispose);
      final home = await _mountHome(tester);

      final future = w.Dialog.show<bool>(
        home,
        titleBuilder: (ctx) => _title(ctx, 'Dismiss Me'),
        contentBuilder: (ctx) => _content(ctx, 'Body'),
        actionsBuilder: (ctx) => [
          w.Button(
            label: 'Close',
            onPressed: () {
              w.Navigator.of(ctx).pop(true);
              return null;
            },
          ),
        ],
        animationStyle: _zeroAnimation,
      );
      tester.pump();
      expect(tester.find.text('Dismiss Me'), isTrue);

      tester.sendSpecialKey(KeyType.escape);
      tester.pump();

      expect(tester.find.text('Dismiss Me'), isFalse);
      expect(tester.find.text('Home Screen'), isTrue);
      expect(await future, isNull);
    });

    test('backdrop tap dismisses when barrierDismissible is true', () async {
      final tester = WidgetTester(screenWidth: 80, screenHeight: 24);
      addTearDown(tester.dispose);
      final home = await _mountHome(tester);

      final future = w.Dialog.show<bool>(
        home,
        width: 40,
        titleBuilder: (ctx) => _title(ctx, 'Backdrop Dialog'),
        contentBuilder: (ctx) => _content(ctx, 'Tap outside'),
        actionsBuilder: (ctx) => [
          w.Button(
            label: 'OK',
            onPressed: () {
              w.Navigator.of(ctx).pop(true);
              return null;
            },
          ),
        ],
        animationStyle: _zeroAnimation,
      );
      tester.pump();
      expect(tester.find.text('Backdrop Dialog'), isTrue);

      // Tapping the panel itself must not dismiss it.
      final contentAt = tester.locateText('Tap outside')!;
      tester.tapAt(contentAt.x, contentAt.y);
      expect(tester.find.text('Backdrop Dialog'), isTrue);

      // Tapping outside the centered panel hits the barrier.
      tester.tapAt(1, 1);
      tester.pump();
      expect(tester.find.text('Backdrop Dialog'), isFalse);
      expect(await future, isNull);
    });

    test('barrierDismissible=false ignores backdrop tap and escape and blocks '
        'home input', () async {
      final tester = WidgetTester(screenWidth: 80, screenHeight: 24);
      addTearDown(tester.dispose);
      var homePresses = 0;
      final home = await _mountHome(
        tester,
        children: [
          w.Button(
            label: 'Home Action',
            onPressed: () {
              homePresses++;
              return null;
            },
          ),
        ],
      );
      final homeActionAt = tester.locateText('Home Action')!;

      final future = w.Dialog.show<bool>(
        home,
        width: 40,
        barrierDismissible: false,
        titleBuilder: (ctx) => _title(ctx, 'Sticky Dialog'),
        contentBuilder: (ctx) => _content(ctx, 'Cannot dismiss'),
        actionsBuilder: (ctx) => [
          w.Button(
            label: 'OK',
            onPressed: () {
              w.Navigator.of(ctx).pop(true);
              return null;
            },
          ),
        ],
        animationStyle: _zeroAnimation,
      );
      tester.pump();
      expect(tester.find.text('Sticky Dialog'), isTrue);

      tester.tapAt(1, 1);
      expect(tester.find.text('Sticky Dialog'), isTrue);

      tester.sendSpecialKey(KeyType.escape);
      tester.pump();
      expect(tester.find.text('Sticky Dialog'), isTrue);

      // The barrier blocks pointer events from reaching the page below.
      tester.tapAt(homeActionAt.x, homeActionAt.y);
      expect(homePresses, 0);

      // The dialog can still be dismissed programmatically via its action.
      final okAt = tester.locateText('OK')!;
      tester.tapAt(okAt.x, okAt.y);
      tester.pump();
      expect(tester.find.text('Sticky Dialog'), isFalse);
      expect(await future, isTrue);
    });

    test('action button completes the dialog future with its result', () async {
      final tester = WidgetTester(screenWidth: 80, screenHeight: 24);
      addTearDown(tester.dispose);
      final home = await _mountHome(tester);

      final future = w.Dialog.show<String>(
        home,
        width: 40,
        titleBuilder: (ctx) => _title(ctx, 'Choose'),
        contentBuilder: (ctx) => _content(ctx, 'Pick a result'),
        actionsBuilder: (ctx) => [
          w.Button(
            label: 'Return A',
            onPressed: () {
              w.Navigator.of(ctx).pop('A');
              return null;
            },
          ),
          w.Button(
            label: 'Return B',
            onPressed: () {
              w.Navigator.of(ctx).pop('B');
              return null;
            },
          ),
        ],
        animationStyle: _zeroAnimation,
      );
      tester.pump();
      expect(tester.find.text('Choose'), isTrue);

      tester.tapAt(
        tester.locateText('Return B')!.x,
        tester.locateText('Return B')!.y,
      );
      tester.pump();

      expect(await future, 'B');
      expect(tester.find.text('Choose'), isFalse);
      expect(tester.find.text('Home Screen'), isTrue);
    });

    test('focus is trapped inside the dialog and tab wraps', () async {
      final tester = WidgetTester(screenWidth: 80, screenHeight: 24);
      addTearDown(tester.dispose);
      final focus = w.FocusController();
      final home = await _mountHome(
        tester,
        focusController: focus,
        children: [
          w.Button(
            label: 'Home Action',
            focusId: 'home-action',
            autofocus: true,
            onPressed: () => null,
          ),
        ],
      );
      expect(focus.focusedId, 'home-action');

      w.Dialog.show<bool>(
        home,
        width: 40,
        titleBuilder: (ctx) => _title(ctx, 'Focus Dialog'),
        actionsBuilder: (ctx) => [
          w.Button(
            label: 'Cancel',
            focusId: 'dialog-cancel',
            onPressed: () {
              w.Navigator.of(ctx).pop(false);
              return null;
            },
          ),
          w.Button(
            label: 'Confirm',
            focusId: 'dialog-confirm',
            autofocus: true,
            onPressed: () {
              w.Navigator.of(ctx).pop(true);
              return null;
            },
          ),
        ],
        animationStyle: _zeroAnimation,
      );
      tester.pump();

      expect(focus.focusedId, 'dialog-confirm');
      expect(focus.requestFocus('home-action'), isFalse);
      expect(focus.focusedId, 'dialog-confirm');

      tester.sendSpecialKey(KeyType.tab);
      expect(focus.focusedId, 'dialog-cancel');

      tester.sendSpecialKey(KeyType.tab);
      expect(focus.focusedId, 'dialog-confirm');

      tester.sendSpecialKey(KeyType.tab);
      expect(focus.focusedId, 'dialog-cancel');

      tester.sendMsg(tui.KeyMsg(const Key(KeyType.tab, shift: true)));
      expect(focus.focusedId, 'dialog-confirm');
    });

    test('closing a dialog restores focus to the previous node', () async {
      final tester = WidgetTester(screenWidth: 80, screenHeight: 24);
      addTearDown(tester.dispose);
      final focus = w.FocusController();
      final home = await _mountHome(
        tester,
        focusController: focus,
        children: [
          w.Button(
            label: 'Home Action',
            focusId: 'home-action',
            autofocus: true,
            onPressed: () => null,
          ),
        ],
      );
      expect(focus.focusedId, 'home-action');

      final future = w.Dialog.show<bool>(
        home,
        width: 40,
        titleBuilder: (ctx) => _title(ctx, 'Restore Focus'),
        actionsBuilder: (ctx) => [
          w.Button(
            label: 'Confirm',
            focusId: 'dialog-confirm',
            autofocus: true,
            onPressed: () {
              w.Navigator.of(ctx).pop(true);
              return null;
            },
          ),
        ],
        animationStyle: _zeroAnimation,
      );
      tester.pump();
      expect(focus.focusedId, 'dialog-confirm');

      tester.sendSpecialKey(KeyType.escape);
      tester.pump();

      expect(tester.find.text('Restore Focus'), isFalse);
      expect(focus.focusedId, 'home-action');
      expect(await future, isNull);
    });

    test('stacked dialogs pop top-first and restore focus in order', () async {
      final tester = WidgetTester(screenWidth: 80, screenHeight: 24);
      addTearDown(tester.dispose);
      final focus = w.FocusController();
      final home = await _mountHome(
        tester,
        focusController: focus,
        children: [
          w.Button(
            label: 'Home Action',
            focusId: 'home-action',
            autofocus: true,
            onPressed: () => null,
          ),
        ],
      );

      final firstFuture = w.Dialog.show<bool>(
        home,
        width: 40,
        titleBuilder: (ctx) => _title(ctx, 'Dialog One'),
        actionsBuilder: (ctx) => [
          w.Button(
            label: 'One',
            focusId: 'dialog-one',
            autofocus: true,
            onPressed: () {
              w.Navigator.of(ctx).pop(true);
              return null;
            },
          ),
        ],
        animationStyle: _zeroAnimation,
      );
      tester.pump();
      expect(tester.find.text('Dialog One'), isTrue);
      expect(focus.focusedId, 'dialog-one');

      final secondFuture = w.Dialog.show<bool>(
        home,
        width: 40,
        titleBuilder: (ctx) => _title(ctx, 'Dialog Two'),
        actionsBuilder: (ctx) => [
          w.Button(
            label: 'Two',
            focusId: 'dialog-two',
            autofocus: true,
            onPressed: () {
              w.Navigator.of(ctx).pop(true);
              return null;
            },
          ),
        ],
        animationStyle: _zeroAnimation,
      );
      tester.pump();
      expect(tester.find.text('Dialog Two'), isTrue);
      expect(focus.focusedId, 'dialog-two');

      // Escape pops only the topmost dialog and restores the previous one's
      // focus.
      tester.sendSpecialKey(KeyType.escape);
      tester.pump();
      expect(tester.find.text('Dialog Two'), isFalse);
      expect(tester.find.text('Dialog One'), isTrue);
      expect(focus.focusedId, 'dialog-one');
      expect(await secondFuture, isNull);

      tester.sendSpecialKey(KeyType.escape);
      tester.pump();
      expect(tester.find.text('Dialog One'), isFalse);
      expect(focus.focusedId, 'home-action');
      expect(await firstFuture, isNull);
    });

    test('barrierColor paints the backdrop behind the panel', () async {
      final tester = WidgetTester(
        screenWidth: 80,
        screenHeight: 24,
        enableRenderer: true,
        enableNativeFrameCapture: true,
        altScreen: true,
      );
      addTearDown(tester.dispose);
      final home = await _mountHome(tester);

      w.Dialog.show<void>(
        home,
        width: 30,
        barrierColor: _barrierColor,
        titleBuilder: (ctx) => _title(ctx, 'Barrier Dialog'),
        contentBuilder: (ctx) => _content(ctx, 'Backdrop'),
        actionsBuilder: (ctx) => [
          w.Button(
            label: 'OK',
            onPressed: () {
              w.Navigator.of(ctx).pop();
              return null;
            },
          ),
        ],
        animationStyle: _zeroAnimation,
      );
      tester.pump();

      final frame = tester.latestNativeFrame!;
      expect(frame.plainText, contains('Barrier Dialog'));
      expect(tester.find.text('Home Screen'), isFalse);

      final outsideCell = frame.lines[0].cells[0];
      final bg = outsideCell.style.bg;
      expect(bg, isNotNull, reason: 'barrier cell should carry a background');
      expect(bg!.kind, 'rgb');
      expect((bg.r, bg.g, bg.b), (0x10, 0x20, 0x30));

      final panelAt = tester.locateText('Barrier Dialog')!;
      final panelCell = frame.lines[panelAt.y].cells[panelAt.x];
      final panelBg = panelCell.style.bg;
      expect(
        panelBg == null ||
            panelBg.kind != 'rgb' ||
            panelBg.r != 0x10 ||
            panelBg.g != 0x20 ||
            panelBg.b != 0x30,
        isTrue,
        reason: 'panel surface should paint over the barrier',
      );
    });

    test(
      'null barrierColor leaves the page visible behind the panel',
      () async {
        final tester = WidgetTester(screenWidth: 80, screenHeight: 24);
        addTearDown(tester.dispose);
        final home = await _mountHome(tester);

        w.Dialog.show<void>(
          home,
          titleBuilder: (ctx) => _title(ctx, 'Transparent Barrier'),
          contentBuilder: (ctx) => _content(ctx, 'Body'),
          actionsBuilder: (ctx) => [
            w.Button(
              label: 'OK',
              onPressed: () {
                w.Navigator.of(ctx).pop();
                return null;
              },
            ),
          ],
          animationStyle: _zeroAnimation,
        );
        tester.pump();

        expect(tester.find.text('Transparent Barrier'), isTrue);
        expect(tester.find.text('Home Screen'), isTrue);
      },
    );
  });
}
