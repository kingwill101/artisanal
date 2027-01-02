import 'dart:async';

import 'package:artisanal/artisanal.dart';
import 'package:artisanal/terminal.dart' as terminal_keys;
import 'package:artisanal/tui.dart' show Cmd, KeyMsg, Msg;
import 'package:artisanal_widgets/widgets.dart';
import 'package:artisanal_widgets/testing.dart';
import 'package:test/test.dart';

class _FilterThresholdHost extends StatefulWidget {
  _FilterThresholdHost();

  @override
  State createState() => _FilterThresholdHostState();
}

class _FilterThresholdHostState extends State<_FilterThresholdHost> {
  double? _filterThreshold;

  @override
  Cmd? handleIntercept(Msg msg) {
    if (msg is KeyMsg && msg.key.char == 'f') {
      setState(() => _filterThreshold = 0.7);
      return Cmd.none();
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => ThemeScope(
    theme: Theme.dark(),
    child: SettingsList<String>(
      filterThreshold: _filterThreshold,
      items: const [
        SettingsListItem(id: 'mode', label: 'Color mode'),
        SettingsListItem(id: 'animations', label: 'Animations'),
      ],
    ),
  );
}

void main() {
  group('SettingsListItem', () {
    test('searches all terms across labels, category, reason and keywords', () {
      const item = SettingsListItem<String>(
        id: 'scroll',
        label: 'Scroll speed',
        category: 'Input',
        disabledReason: 'Needs terminal support',
        searchTerms: ['wheel', 'pointer'],
      );

      expect(item.matchesQuery('input wheel'), isTrue);
      expect(item.matchesQuery('support pointer'), isTrue);
      expect(item.matchesQuery('wheel volume'), isFalse);
    });

    test('scores fuzzy matches and ranks spelling differences', () {
      const item = SettingsListItem<String>(
        id: 'color-mode',
        label: 'Color mode',
        category: 'Appearance',
      );

      expect(item.searchScore('colr mode'), greaterThanOrEqualTo(0.7));
      expect(item.searchScore('scroll speed'), lessThan(0.7));
      expect(
        item.searchScore('color mode'),
        greaterThan(item.searchScore('color mood')),
      );
    });
  });

  group('SettingsList', () {
    test('filters using an opt-in fuzzy threshold', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: SettingsList<String>(
            filterThreshold: 0.7,
            items: const [
              SettingsListItem(
                id: 'animations',
                label: 'Animations',
                category: 'Appearance',
              ),
              SettingsListItem(
                id: 'color-mode',
                label: 'Color mode',
                category: 'Appearance',
              ),
            ],
          ),
        ),
      );

      tester.typeText('colr mode');

      expect(tester.find.text('Color mode'), isTrue);
      expect(tester.find.text('Animations'), isFalse);
    });

    test('selects the best-ranked result as a fuzzy query changes', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      String? activated;

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: SettingsList<String>(
            filterThreshold: 0.7,
            items: const [
              SettingsListItem(
                id: 'animations',
                label: 'Animations',
                category: 'Appearance',
              ),
              SettingsListItem(
                id: 'near',
                label: 'Color mood',
                category: 'Appearance',
                activation: SettingsListActivation.action,
              ),
              SettingsListItem(
                id: 'exact',
                label: 'Color mode',
                category: 'Appearance',
                activation: SettingsListActivation.action,
              ),
            ],
            onActivate: (id) {
              activated = id;
              return const SettingsListResult.accepted();
            },
          ),
        ),
      );

      tester.typeText('color mode');
      tester.sendSpecialKey(KeyType.enter);
      await Future<void>.delayed(Duration.zero);
      tester.pump();

      expect(activated, 'exact');
    });

    test('recomputes filtered rows when the threshold changes', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);

      await tester.pumpWidget(_FilterThresholdHost());
      tester.typeText('colr mode');
      expect(tester.find.text('Color mode'), isFalse);

      tester.sendKey('f');

      expect(tester.find.text('Color mode'), isTrue);
    });

    test('shows grouped values and explicit unavailable reasons', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: SettingsList<String>(
            items: const [
              SettingsListItem(
                id: 'mode',
                label: 'Color mode',
                category: 'Appearance',
                value: 'dark',
              ),
              SettingsListItem(
                id: 'notifications',
                label: 'Notifications',
                category: 'Alerts',
                disabledReason: 'No notification host is available.',
              ),
            ],
          ),
        ),
      );

      expect(tester.find.text('Appearance'), isTrue);
      expect(tester.find.text('dark'), isTrue);
      expect(tester.find.text('Alerts'), isTrue);
      expect(tester.find.text('No notification host is available.'), isTrue);
    });

    test(
      'retains selection by stable ID when the host replaces rows',
      () async {
        final tester = WidgetTester();
        addTearDown(tester.dispose);
        String? activated;

        SettingsList<String> build(List<SettingsListItem<String>> items) =>
            SettingsList<String>(
              key: const ValueKey('settings'),
              items: items,
              onActivate: (id) {
                activated = id;
                return const SettingsListResult.accepted();
              },
              initialSelection: 'second',
            );

        await tester.pumpWidget(
          ThemeScope(
            theme: Theme.dark(),
            child: build(const [
              SettingsListItem(
                id: 'first',
                label: 'First',
                activation: SettingsListActivation.action,
              ),
              SettingsListItem(
                id: 'second',
                label: 'Second',
                activation: SettingsListActivation.action,
              ),
            ]),
          ),
        );
        await tester.pumpWidget(
          ThemeScope(
            theme: Theme.dark(),
            child: build(const [
              SettingsListItem(
                id: 'third',
                label: 'Third',
                activation: SettingsListActivation.action,
              ),
              SettingsListItem(
                id: 'second',
                label: 'Second',
                activation: SettingsListActivation.action,
              ),
              SettingsListItem(
                id: 'first',
                label: 'First',
                activation: SettingsListActivation.action,
              ),
            ]),
          ),
        );

        tester.sendSpecialKey(KeyType.enter);
        expect(activated, 'second');
      },
    );

    test(
      'pointer activation targets and runs the row under the pointer',
      () async {
        final tester = WidgetTester();
        addTearDown(tester.dispose);
        final adjustments = <String>[];
        String? activated;

        await tester.pumpWidget(
          ThemeScope(
            theme: Theme.dark(),
            child: SettingsList<String>(
              items: const [
                SettingsListItem(id: 'speed', label: 'Scroll speed'),
                SettingsListItem(
                  id: 'theme',
                  label: 'Theme',
                  activation: SettingsListActivation.action,
                ),
              ],
              onAdjust: (id, direction) {
                adjustments.add('$id:$direction');
                return const SettingsListResult.accepted();
              },
              onActivate: (id) {
                activated = id;
                return const SettingsListResult.accepted();
              },
            ),
          ),
        );

        tester.tap(tester.find.textLocation('Scroll speed'));
        await Future<void>.delayed(Duration.zero);
        tester.pump();
        expect(adjustments, ['speed:1']);
        expect(activated, isNull);

        tester.tap(tester.find.textLocation('Theme'));
        await Future<void>.delayed(Duration.zero);
        tester.pump();
        expect(adjustments, ['speed:1']);
        expect(activated, 'theme');
      },
    );

    test('shows an empty state when search filters every row', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: SettingsList<String>(
            items: const [
              SettingsListItem(
                id: 'color',
                label: 'Color mode',
                category: 'Appearance',
              ),
            ],
          ),
        ),
      );

      tester.typeText('no matching setting');
      expect(tester.find.text('No matches for "no matching setting"'), isTrue);
      expect(tester.find.text('Color mode'), isFalse);
      tester.sendSpecialKey(KeyType.enter);
      expect(tester.find.text('No matches for "no matching setting"'), isTrue);
    });

    test('renders controls in a compact settings viewport', () async {
      final tester = WidgetTester(screenWidth: 36, screenHeight: 12);
      addTearDown(tester.dispose);

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: SettingsList<String>(
            title: 'Settings',
            width: 32,
            height: 10,
            items: const [
              SettingsListItem(
                id: 'color',
                label: 'Color mode',
                category: 'Appearance',
                value: 'dark',
              ),
            ],
          ),
        ),
      );

      expect(tester.find.text('Settings'), isTrue);
      expect(tester.find.text('Color mode'), isTrue);
      expect(tester.find.text('dark'), isTrue);
    });

    test('reveals the initial selection in a compact viewport', () async {
      final tester = WidgetTester(screenWidth: 36, screenHeight: 12);
      addTearDown(tester.dispose);

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: SettingsList<String>(
            width: 32,
            height: 10,
            initialSelection: 'option-6',
            items: [
              for (var index = 0; index < 7; index++)
                SettingsListItem(
                  id: 'option-$index',
                  label: 'Option $index',
                  category: 'Group $index',
                ),
            ],
          ),
        ),
      );

      expect(tester.view, contains('Option 6'));
    });

    test('keeps the adjusted setting visible after wrapping and resize', () async {
      final tester = WidgetTester(
        screenWidth: 80,
        screenHeight: 24,
        enableRenderer: true,
        enableNativeFrameCapture: true,
        altScreen: true,
      );
      addTearDown(tester.dispose);
      int? adjusted;
      await tester.pumpWidget(
        SettingsList<int>(
          items: [
            for (var i = 0; i < 8; i++)
              SettingsListItem(
                id: i,
                label: 'Option $i',
                value: 'Standard',
                category: 'Display',
                description: 'Adjust the settings for your project in this terminal',
              ),
          ],
          onAdjust: (id, direction) {
            adjusted = id;
            return const SettingsListResult.accepted();
          },
        ),
      );
      for (var i = 0; i < 4; i++) {
        tester.sendSpecialKey(KeyType.down);
      }
      expect(tester.latestNativeFrame!.plainText, contains('› Option 4'));
      tester.resize(40, 12);
      expect(tester.latestNativeFrame!.plainText, contains('› Option 4'));
      tester.sendSpecialKey(KeyType.down);
      expect(tester.latestNativeFrame!.plainText, contains('› Option 5'));
      tester.sendSpecialKey(KeyType.enter);
      expect(adjusted, 5);
    });

    test(
      'filters by multiple terms and preserves selected row identity',
      () async {
        final tester = WidgetTester();
        addTearDown(tester.dispose);
        String? adjusted;

        await tester.pumpWidget(
          ThemeScope(
            theme: Theme.dark(),
            child: SettingsList<String>(
              items: const [
                SettingsListItem(
                  id: 'color',
                  label: 'Color mode',
                  category: 'Appearance',
                ),
                SettingsListItem(
                  id: 'scroll',
                  label: 'Scroll speed',
                  category: 'Input',
                  searchTerms: ['wheel', 'pointer'],
                ),
              ],
              onAdjust: (id, direction) {
                adjusted = '$id:$direction';
                return const SettingsListResult.accepted();
              },
            ),
          ),
        );

        tester.typeText('wheel pointer');
        expect(tester.find.text('Scroll speed'), isTrue);
        expect(tester.find.text('Color mode'), isFalse);
        tester.sendSpecialKey(KeyType.tab);
        tester.sendSpecialKey(KeyType.right);
        expect(adjusted, 'scroll:1');
      },
    );

    test('can route adjustments while search keeps focus', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final directions = <int>[];

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: SettingsList<String>(
            adjustWhileSearching: true,
            items: const [
              SettingsListItem(id: 'scroll', label: 'Scroll speed'),
            ],
            onAdjust: (id, direction) {
              directions.add(direction);
              return const SettingsListResult.accepted();
            },
          ),
        ),
      );

      expect(tester.find.text('←/→ change'), isTrue);
      tester.sendSpecialKey(KeyType.right);
      expect(directions, [1]);
    });

    test(
      'preserves search-caret arrows by default until rows get focus',
      () async {
        final tester = WidgetTester();
        addTearDown(tester.dispose);
        final directions = <int>[];

        await tester.pumpWidget(
          ThemeScope(
            theme: Theme.dark(),
            child: SettingsList<String>(
              items: const [
                SettingsListItem(id: 'scroll', label: 'Scroll speed'),
              ],
              onAdjust: (id, direction) {
                directions.add(direction);
                return const SettingsListResult.accepted();
              },
            ),
          ),
        );

        expect(tester.find.text('Tab to edit'), isTrue);
        expect(tester.find.text('←/→ change'), isFalse);
        tester.sendSpecialKey(KeyType.right);
        expect(directions, isEmpty);
        tester.sendSpecialKey(KeyType.tab);
        expect(tester.find.text('←/→ change'), isTrue);
        tester.sendSpecialKey(KeyType.tab);
        expect(tester.find.text('Tab to edit'), isTrue);
        tester.sendSpecialKey(KeyType.tab);
        tester.sendSpecialKey(KeyType.right);
        expect(directions, [1]);
      },
    );

    test('shift+tab moves focus backwards between search and rows', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: SettingsList<String>(
            items: const [
              SettingsListItem(id: 'scroll', label: 'Scroll speed'),
            ],
            onAdjust: (id, direction) => const SettingsListResult.accepted(),
          ),
        ),
      );

      // Search owns focus first (footer hint says Tab moves to editing).
      expect(tester.find.text('Tab to edit'), isTrue);
      // Backwards from the first stop wraps to the rows.
      tester.sendMsg(
        const KeyMsg(terminal_keys.Key(KeyType.tab, shift: true)),
      );
      expect(tester.find.text('←/→ change'), isTrue);
      // Backwards from the rows returns to the search field.
      tester.sendMsg(
        const KeyMsg(terminal_keys.Key(KeyType.tab, shift: true)),
      );
      expect(tester.find.text('Tab to edit'), isTrue);
    });

    test(
      'obeys directional bounds and keeps accepted values host-owned',
      () async {
        final tester = WidgetTester();
        addTearDown(tester.dispose);
        final directions = <int>[];

        await tester.pumpWidget(
          ThemeScope(
            theme: Theme.dark(),
            child: SettingsList<String>(
              items: const [
                SettingsListItem(
                  id: 'volume',
                  label: 'Volume',
                  value: '0%',
                  canDecrease: false,
                ),
              ],
              onAdjust: (id, direction) {
                directions.add(direction);
                return const SettingsListResult.accepted();
              },
            ),
          ),
        );

        tester.sendSpecialKey(KeyType.left);
        expect(directions, isEmpty);
        tester.sendSpecialKey(KeyType.tab);
        expect(tester.find.text('→ change'), isTrue);
        expect(tester.find.text('←/→ change'), isFalse);
        tester.sendSpecialKey(KeyType.left);
        expect(tester.find.text('0%'), isTrue);
        tester.sendSpecialKey(KeyType.right);
        await Future<void>.delayed(Duration.zero);
        tester.pump();
        expect(directions, [1]);
        expect(tester.find.text('0%'), isTrue);
      },
    );

    test('serializes async edits and reports host rejection', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final completion = Completer<SettingsListResult>();
      var calls = 0;

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: SettingsList<String>(
            items: const [
              SettingsListItem(id: 'tabs', label: 'Tabs', value: 'auto'),
            ],
            onAdjust: (id, direction) {
              calls++;
              return completion.future;
            },
          ),
        ),
      );

      tester.sendSpecialKey(KeyType.tab);
      tester.sendSpecialKey(KeyType.right);
      tester.sendSpecialKey(KeyType.right);
      expect(calls, 1);
      expect(tester.find.text('Saving…'), isTrue);
      completion.complete(
        const SettingsListResult.rejected('Settings write was rejected.'),
      );
      await Future<void>.delayed(Duration.zero);
      tester.pump();
      expect(tester.find.text('Settings write was rejected.'), isTrue);
      expect(tester.find.text('auto'), isTrue);
    });

    test(
      'keeps the saving indicator on its row while selection moves',
      () async {
        final tester = WidgetTester();
        addTearDown(tester.dispose);
        final completion = Completer<SettingsListResult>();

        await tester.pumpWidget(
          ThemeScope(
            theme: Theme.dark(),
            child: SettingsList<String>(
              items: const [
                SettingsListItem(
                  id: 'first',
                  label: 'First option',
                  value: 'old value',
                ),
                SettingsListItem(
                  id: 'second',
                  label: 'Second option',
                  value: 'accepted value',
                ),
              ],
              onAdjust: (id, direction) => completion.future,
            ),
          ),
        );

        tester.sendSpecialKey(KeyType.tab);
        tester.sendSpecialKey(KeyType.right);
        tester.sendSpecialKey(KeyType.down);
        tester.pump();

        final rendered = tester.view;
        final firstRow = rendered.indexOf('First option');
        final savingIndicator = rendered.indexOf('Saving…');
        final secondRow = rendered.indexOf('Second option');
        expect(firstRow, greaterThanOrEqualTo(0));
        expect(savingIndicator, greaterThan(firstRow));
        expect(savingIndicator, lessThan(secondRow));
        expect(rendered, contains('accepted value'));

        completion.complete(const SettingsListResult.accepted());
        await Future<void>.delayed(Duration.zero);
        tester.pump();
        expect(tester.view, isNot(contains('Saving…')));
      },
    );

    test(
      'action rows activate only with Enter and ignore adjustments',
      () async {
        final tester = WidgetTester();
        addTearDown(tester.dispose);
        var activations = 0;
        final directions = <int>[];

        await tester.pumpWidget(
          ThemeScope(
            theme: Theme.dark(),
            child: SettingsList<String>(
              items: const [
                SettingsListItem(
                  id: 'theme',
                  label: 'Theme',
                  activation: SettingsListActivation.action,
                ),
              ],
              onActivate: (id) {
                activations++;
                return const SettingsListResult.accepted();
              },
              onAdjust: (id, direction) {
                directions.add(direction);
                return const SettingsListResult.accepted();
              },
            ),
          ),
        );

        tester.sendSpecialKey(KeyType.left);
        tester.sendSpecialKey(KeyType.enter);
        await Future<void>.delayed(Duration.zero);
        tester.pump();
        expect(activations, 1);
        expect(directions, isEmpty);
      },
    );
  });
}
