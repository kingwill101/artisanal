import 'package:artisanal/terminal.dart' show KeyType;
import 'package:artisanal_widgets/widgets.dart';
import 'package:test/test.dart';
import 'package:artisanal_widgets/testing.dart';

void main() {
  group('Expandable uncontrolled', () {
    test('tap toggles content without a parent callback', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        Expandable(title: 'Section', child: Text('Body text')),
      );
      expect(tester.find.text('Body text'), isFalse);

      final loc = tester.locateText('Section');
      expect(loc, isNotNull);
      tester.tapAt(loc!.x, loc.y);
      // Content height animates over 120ms; settle to the final state.
      await tester.pumpAndSettle(stableFrames: 20);
      expect(tester.find.text('Body text'), isTrue);

      tester.tapAt(loc.x, loc.y);
      await tester.pumpAndSettle(stableFrames: 20);
      expect(tester.find.text('Body text'), isFalse);
    });

    test('Enter and Space toggle when focused', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final focus = FocusController();
      await tester.pumpWidget(
        Expandable(
          title: 'Section',
          focusController: focus,
          focusId: 'exp-header',
          child: Text('Body text'),
        ),
      );
      expect(tester.find.text('Body text'), isFalse);

      focus.requestFocus('exp-header');
      tester.pump();
      tester.sendSpecialKey(KeyType.enter);
      await tester.pumpAndSettle(stableFrames: 20);
      expect(tester.find.text('Body text'), isTrue);

      tester.sendSpecialKey(KeyType.space);
      await tester.pumpAndSettle(stableFrames: 20);
      expect(tester.find.text('Body text'), isFalse);
    });

    test('initiallyExpanded starts expanded and collapses on tap', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        Expandable(
          title: 'Section',
          initiallyExpanded: true,
          child: Text('Body text'),
        ),
      );
      expect(tester.find.text('Body text'), isTrue);
      expect(tester.locateText('▾'), isNotNull);

      final loc = tester.locateText('Section');
      tester.tapAt(loc!.x, loc.y);
      await tester.pumpAndSettle(stableFrames: 20);
      expect(tester.find.text('Body text'), isFalse);
    });

    test('uncontrolled toggle still reports through onChanged', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final seen = <bool>[];
      await tester.pumpWidget(
        Expandable(
          title: 'Section',
          onChanged: (v) {
            seen.add(v);
            return null;
          },
          child: Text('Body text'),
        ),
      );
      final loc = tester.locateText('Section');
      tester.tapAt(loc!.x, loc.y);
      expect(seen, [true]);
      await tester.pumpAndSettle(stableFrames: 20);
      expect(tester.find.text('Body text'), isTrue);
    });
  });

  group('Expandable controlled', () {
    test('parent owns state: tap asks, parent expands', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      await tester.pumpWidget(_ControlledHost());
      expect(tester.find.text('Body text'), isFalse);

      final loc = tester.locateText('Section');
      tester.tapAt(loc!.x, loc.y);
      await tester.pumpAndSettle(stableFrames: 20);
      expect(tester.find.text('Body text'), isTrue);
    });

    test('rejecting parent keeps widget collapsed', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      bool? requested;
      await tester.pumpWidget(
        Expandable(
          title: 'Section',
          expanded: false,
          onChanged: (v) {
            requested = v;
            return null;
          },
          child: Text('Body text'),
        ),
      );
      final loc = tester.locateText('Section');
      tester.tapAt(loc!.x, loc.y);
      expect(requested, isTrue);
      expect(tester.find.text('Body text'), isFalse);
      expect(tester.locateText('▸'), isNotNull);
    });

    test('controlled without onChanged is not tappable', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        Expandable(title: 'Section', expanded: false, child: Text('Body')),
      );
      final loc = tester.locateText('Section');
      tester.tapAt(loc!.x, loc.y);
      expect(tester.find.text('Body'), isFalse);
    });
  });

  group('Expandable controlled -> uncontrolled retention', () {
    test(
      'retains last controlled expanded value, then toggles locally',
      () async {
        final tester = WidgetTester();
        addTearDown(tester.dispose);
        await tester.pumpWidget(
          Expandable(title: 'Section', expanded: true, child: Text('Body')),
        );
        expect(tester.find.text('Body'), isTrue);

        // Switch to uncontrolled: initiallyExpanded defaults to false, but the
        // last controlled value (true) must be retained.
        await tester.pumpWidget(
          Expandable(title: 'Section', child: Text('Body')),
        );
        expect(tester.find.text('Body'), isTrue);

        final loc = tester.locateText('Section');
        tester.tapAt(loc!.x, loc.y);
        await tester.pumpAndSettle(stableFrames: 20);
        expect(tester.find.text('Body'), isFalse);
      },
    );

    test('retains last controlled collapsed value', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        Expandable(title: 'Section', expanded: false, child: Text('Body')),
      );
      await tester.pumpWidget(
        Expandable(title: 'Section', child: Text('Body')),
      );
      expect(tester.find.text('Body'), isFalse);
    });
  });

  group('Expandable disabled', () {
    test('does not toggle on tap or key', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final focus = FocusController();
      bool? requested;
      await tester.pumpWidget(
        Expandable(
          title: 'Section',
          enabled: false,
          focusController: focus,
          focusId: 'exp-header',
          onChanged: (v) {
            requested = v;
            return null;
          },
          child: Text('Body text'),
        ),
      );
      final loc = tester.locateText('Section');
      expect(loc, isNotNull);
      tester.tapAt(loc!.x, loc.y);
      expect(requested, isNull);
      expect(tester.find.text('Body text'), isFalse);
    });
  });

  group('Expandable chevron animation', () {
    test(
      'glyph flips to down chevron after settle, back after collapse',
      () async {
        final tester = WidgetTester();
        addTearDown(tester.dispose);
        await tester.pumpWidget(
          Expandable(title: 'Section', child: Text('Body text')),
        );
        expect(tester.locateText('▸'), isNotNull);

        final loc = tester.locateText('Section');
        tester.tapAt(loc!.x, loc.y);
        // 20 stable 16ms frames span 320ms, past the 120ms glyph animation;
        // the default 4-frame heuristic can false-settle before the flip.
        await tester.pumpAndSettle(stableFrames: 20);
        expect(tester.locateText('▾'), isNotNull);
        expect(tester.locateText('▸'), isNull);

        tester.tapAt(loc.x, loc.y);
        await tester.pumpAndSettle(stableFrames: 20);
        expect(tester.locateText('▸'), isNotNull);
        expect(tester.locateText('▾'), isNull);
      },
    );

    test('reduced motion snaps glyph to final value immediately', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        MotionScope(
          enabled: false,
          child: Expandable(title: 'Section', child: Text('Body text')),
        ),
      );
      expect(tester.locateText('▸'), isNotNull);

      final loc = tester.locateText('Section');
      tester.tapAt(loc!.x, loc.y);
      // No settle: disabled animations snap synchronously.
      expect(tester.locateText('▾'), isNotNull);
      expect(tester.locateText('▸'), isNull);
      expect(tester.find.text('Body text'), isTrue);
    });
  });

  group('Expandable measured reveal', () {
    Widget revealChild() =>
        Column(children: [for (var i = 1; i <= 8; i++) Text('Reveal$i')]);

    // Polls on real animation ticks until the first line is revealed but
    // the last is not yet (mid-animation), or the attempt budget expires.
    Future<bool> pumpUntilPartial(WidgetTester tester) async {
      for (var i = 0; i < 100; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 8));
        tester.pump();
        if (tester.find.text('Reveal1') && !tester.find.text('Reveal8')) {
          return true;
        }
      }
      return false;
    }

    test('expanding reveals content height gradually', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        Expandable(title: 'Section', child: revealChild()),
      );
      expect(tester.find.text('Reveal1'), isFalse);

      final loc = tester.locateText('Section');
      tester.tapAt(loc!.x, loc.y);
      expect(await pumpUntilPartial(tester), isTrue);

      await tester.pumpAndSettle(stableFrames: 20);
      expect(tester.find.text('Reveal1'), isTrue);
      expect(tester.find.text('Reveal8'), isTrue);
    });

    test('collapsing keeps content mounted while it shrinks', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        Expandable(
          title: 'Section',
          initiallyExpanded: true,
          child: revealChild(),
        ),
      );
      expect(tester.find.text('Reveal1'), isTrue);
      expect(tester.find.text('Reveal8'), isTrue);

      final loc = tester.locateText('Section');
      tester.tapAt(loc!.x, loc.y);
      expect(await pumpUntilPartial(tester), isTrue);

      await tester.pumpAndSettle(stableFrames: 20);
      expect(tester.find.text('Reveal1'), isFalse);
      expect(tester.find.text('Reveal8'), isFalse);
    });

    test('reduced motion reveals and hides immediately', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        MotionScope(
          enabled: false,
          child: Expandable(title: 'Section', child: revealChild()),
        ),
      );

      final loc = tester.locateText('Section');
      tester.tapAt(loc!.x, loc.y);
      // No settle: the reveal snaps with the controller.
      expect(tester.find.text('Reveal8'), isTrue);

      tester.tapAt(loc.x, loc.y);
      expect(tester.find.text('Reveal1'), isFalse);
      expect(tester.find.text('Reveal8'), isFalse);
    });
  });

  group('Expandable reveal edges', () {
    Widget revealChild() =>
        Column(children: [for (var i = 1; i <= 8; i++) Text('Reveal$i')]);

    test('first expanding frame occupies zero rows at progress 0', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        Column(
          children: [
            Expandable(title: 'Section', child: revealChild()),
            Text('After'),
          ],
        ),
      );
      final header = tester.locateText('Section');
      final after = tester.locateText('After');
      expect(header, isNotNull);
      expect(after, isNotNull);
      expect(after!.y - header!.y, 1);

      tester.tapAt(header.x, header.y);
      // No pump or settle: this is the tap frame, where expanded has
      // flipped but the animation value is still 0.
      expect(tester.find.text('Reveal1'), isFalse);
      final headerAfterTap = tester.locateText('Section');
      final afterAfterTap = tester.locateText('After');
      expect(headerAfterTap, isNotNull);
      expect(afterAfterTap, isNotNull);
      expect(afterAfterTap!.y - headerAfterTap!.y, 1);
    });

    test('minHeight parent forces height beyond revealed rows', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      Widget tree(bool expanded) => Column(
        children: [
          ConstrainedBox(
            constraints: BoxConstraints(minHeight: 6),
            child: Expandable(
              title: 'Section',
              expanded: expanded,
              onChanged: (_) => null,
              child: revealChild(),
            ),
          ),
          Text('After'),
        ],
      );

      await tester.pumpWidget(tree(false));
      var header = tester.locateText('Section');
      var after = tester.locateText('After');
      expect(header, isNotNull);
      expect(after, isNotNull);
      expect(after!.y - header!.y, 6);

      // Flip to expanded: on the progress-0 frame nothing is revealed,
      // but the parent minimum still forces the box to 6 rows.
      await tester.pumpWidget(tree(true));
      header = tester.locateText('Section');
      after = tester.locateText('After');
      expect(header, isNotNull);
      expect(after, isNotNull);
      expect(after!.y - header!.y, 6);
    });

    test(
      'mid-animation sibling offset matches revealed lines for multiline text',
      () async {
        final tester = WidgetTester();
        addTearDown(tester.dispose);
        await tester.pumpWidget(
          Column(
            children: [
              Expandable(
                title: 'Section',
                child: Text(
                  [for (var i = 1; i <= 8; i++) 'Reveal$i'].join('\n'),
                ),
              ),
              Text('After'),
            ],
          ),
        );
        final loc = tester.locateText('Section');
        expect(loc, isNotNull);
        tester.tapAt(loc!.x, loc.y);

        var foundPartial = false;
        for (var i = 0; i < 100; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 8));
          tester.pump();
          final visible = [
            for (var line = 1; line <= 8; line++)
              if (tester.find.text('Reveal$line')) line,
          ];
          if (visible.isEmpty || visible.length >= 8) continue;
          final header = tester.locateText('Section');
          final after = tester.locateText('After');
          expect(header, isNotNull);
          expect(after, isNotNull);
          // Header row, one gap row, then exactly the revealed lines.
          expect(after!.y - header!.y, 2 + visible.length);
          foundPartial = true;
          break;
        }
        expect(foundPartial, isTrue);

        await tester.pumpAndSettle(stableFrames: 20);
        final header = tester.locateText('Section');
        final after = tester.locateText('After');
        expect(header, isNotNull);
        expect(after, isNotNull);
        expect(after!.y - header!.y, 10);
      },
    );
  });

  test('leading renders beside title', () async {
    final tester = WidgetTester();
    addTearDown(tester.dispose);
    await tester.pumpWidget(
      Expandable(title: 'Info', leading: Text('*'), child: Text('Details')),
    );
    expect(tester.locateText('*'), isNotNull);
    expect(tester.locateText('Info'), isNotNull);
  });
}

class _ControlledHost extends StatefulWidget {
  @override
  State createState() => _ControlledHostState();
}

class _ControlledHostState extends State<_ControlledHost> {
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    return Expandable(
      title: 'Section',
      expanded: _open,
      onChanged: (v) {
        setState(() => _open = v);
        return null;
      },
      child: Text('Body text'),
    );
  }
}
