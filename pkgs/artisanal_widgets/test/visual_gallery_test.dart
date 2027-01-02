/// Visual regression gallery: native-frame text snapshots of key
/// widgets at representative terminal sizes.
///
/// Goldens live in `test/goldens/visual/` and store the renderer's
/// plain-text frame (right-trimmed per line). Regenerate after
/// intentional layout changes with:
///
///   UPDATE_VISUAL_GOLDENS=1 dart test test/visual_gallery_test.dart
///
/// Text frames pin layout, clipping, ellipsizing, and scroll positions;
/// color-only differences are covered by the component test suites.
library;

import 'dart:io';
import 'package:artisanal/tui.dart'
    show CommandPaletteItem;

import 'package:artisanal/artisanal.dart';
import 'package:artisanal/uv.dart' show UvColor, UvStyle;
import 'package:artisanal_widgets/charting.dart';
import 'package:artisanal_widgets/testing.dart';
import 'package:test/test.dart';

import '../example/_app_widget.dart' show AppWidget;

Directory _goldenDir() {
  // CI runs from the repo root; local runs may be inside the package.
  final fromRoot = Directory('pkgs/artisanal_widgets/test/goldens/visual');
  if (Directory('pkgs/artisanal_widgets/test').existsSync()) {
    return fromRoot;
  }
  return Directory('test/goldens/visual');
}

String _normalize(String frame) {
  final lines = frame.split('\n').map((l) => l.trimRight()).toList();
  while (lines.isNotEmpty && lines.last.isEmpty) {
    lines.removeLast();
  }
  return '${lines.join('\n')}\n';
}

Future<void> _expectGolden(
  String name,
  WidgetTester tester,
  Future<void> Function() pump,
) async {
  await pump();
  final actual = _normalize(tester.latestNativeFrame!.plainText);
  final file = File('${_goldenDir().path}/$name.txt');
  if (Platform.environment['UPDATE_VISUAL_GOLDENS'] == '1') {
    file.parent.createSync(recursive: true);
    file.writeAsStringSync(actual);
    return;
  }
  // Normalize CRLF: Windows checkouts may convert the golden files.
  final expected = file.existsSync()
      ? file.readAsStringSync().replaceAll('\r\n', '\n')
      : '';
  expect(
    actual,
    expected,
    reason:
        'golden mismatch for $name — if intentional, regenerate with '
        'UPDATE_VISUAL_GOLDENS=1 dart test test/visual_gallery_test.dart',
  );
}

WidgetTester _tester(int w, int h) => WidgetTester(
  screenWidth: w,
  screenHeight: h,
  enableRenderer: true,
  enableNativeFrameCapture: true,
  altScreen: true,
);

void main() {
  group('visual gallery', () {
    test('buttons with keyboard focus', () async {
      final tester = _tester(60, 6);
      addTearDown(tester.dispose);
      final focus = FocusController();
      await _expectGolden('buttons_focused', tester, () async {
        await tester.pumpWidget(
          FocusScope(
            controller: focus,
            child: Row(
              gap: 1,
              children: [
                FilledButton(
                  focusId: 'save',
                  onPressed: () => null,
                  child: Text('Save'),
                ),
                OutlinedButton(
                  focusId: 'cancel',
                  onPressed: () => null,
                  child: Text('Cancel'),
                ),
                TextButton(
                  focusId: 'more',
                  onPressed: () => null,
                  child: Text('More'),
                ),
              ],
            ),
          ),
        );
        focus.requestFocus('cancel');
        tester.pump();
      });
    });

    test('dialog select at 32x12', () async {
      final tester = _tester(32, 12);
      addTearDown(tester.dispose);
      await _expectGolden('dialog_select_32x12', tester, () async {
        await tester.pumpWidget(
          DialogSelect<String>(
            title: 'Choose region',
            items: [
              for (var i = 0; i < 10; i++)
                DialogSelectItem(label: 'Region $i', value: 'v$i'),
            ],
            onSelect: (_) {},
          ),
        );
      });
    });

    test('settings list at 40x12', () async {
      final tester = _tester(40, 12);
      addTearDown(tester.dispose);
      await _expectGolden('settings_list_40x12', tester, () async {
        await tester.pumpWidget(
          ThemeScope(
            theme: Theme.dark(),
            child: SettingsList<String>(
              items: const [
                SettingsListItem(id: 'mode', label: 'Color mode'),
                SettingsListItem(id: 'animations', label: 'Animations'),
                SettingsListItem(id: 'scroll', label: 'Scroll speed'),
                SettingsListItem(id: 'sound', label: 'Sound'),
                SettingsListItem(id: 'cursor', label: 'Cursor style'),
                SettingsListItem(id: 'theme', label: 'Theme'),
              ],
            ),
          ),
        );
      });
    });

    test('popup menu scrolled near the bottom', () async {
      // Short terminal so the menu is height-capped and must scroll:
      // a taller screen would fit every row and prove nothing.
      final tester = _tester(80, 12);
      addTearDown(tester.dispose);
      await _expectGolden('popup_menu_scrolled', tester, () async {
        await tester.pumpWidget(
          Overlay(
            initialEntries: [
              OverlayEntry(
                builder: (_) => PopupMenuButton<String>(
                  items: [
                    for (var i = 0; i < 15; i++)
                      PopupMenuItem(value: 'v$i', child: Text('Item $i')),
                  ],
                  onSelected: (_) => null,
                ),
              ),
            ],
          ),
        );
        tester.tap(tester.find.textLocation('Menu'));
        for (var i = 0; i < 14; i++) {
          tester.sendSpecialKey(KeyType.down);
        }
        final frame = tester.latestNativeFrame!.plainText;
        expect(frame, contains('Item 14'));
        expect(frame, isNot(contains('Item 0')));
      });
    });

    test('data table at 32 cols', () async {
      final tester = _tester(32, 12);
      addTearDown(tester.dispose);
      await _expectGolden('data_table_32', tester, () async {
        await tester.pumpWidget(
          DataTable(
            columns: const ['Name', 'Description', 'Status'],
            rows: const [
              ['alpha-service', 'Primary backend deployment', 'healthy'],
              ['beta-worker', 'Background job processor', 'degraded'],
            ],
          ),
        );
      });
    });

    test('command palette open at 80x24', () async {
      final tester = _tester(80, 24);
      addTearDown(tester.dispose);
      await _expectGolden('command_palette_open', tester, () async {
        await tester.pumpWidget(
          ThemeScope(
            theme: Theme.dark(),
            child: CommandPalette(
              open: true,
              title: 'Commands',
              hint: 'Type to search...',
              items: const [
                CommandPaletteItem(
                  label: 'Open File',
                  shortcut: 'ctrl+o',
                  group: 'File',
                ),
                CommandPaletteItem(
                  label: 'Save File',
                  shortcut: 'ctrl+s',
                  group: 'File',
                ),
                CommandPaletteItem(label: 'Go Dashboard', group: 'Navigate'),
                CommandPaletteItem(
                  label: 'Settings',
                  shortcut: 'ctrl+,',
                  group: 'Preferences',
                ),
              ],
              onDismiss: () => null,
              onSelect: (_) => null,
              child: Text('background'),
            ),
          ),
        );
      });
    });

    test('tabs ellipsized at 32 cols', () async {
      final tester = _tester(32, 8);
      addTearDown(tester.dispose);
      await _expectGolden('tabs_32', tester, () async {
        await tester.pumpWidget(
          Tabs(
            tabs: const [
              TabItem('Layout'),
              TabItem('Theme'),
              TabItem('Stack'),
              TabItem('Components'),
              TabItem('Settings'),
            ],
            index: 3,
            onChanged: (_) => null,
          ),
        );
      });
    });

    test('sparkline with legend at 32 cols', () async {
      final tester = _tester(32, 12);
      addTearDown(tester.dispose);
      await _expectGolden('sparkline_legend_32', tester, () async {
        await tester.pumpWidget(
          SparklineChart(
            values: [1, 2, 3, 2, 4, 3, 5],
            legendEntries: [
              ChartLegendEntry(
                label: 'Throughput (requests/second)',
                style: UvStyle(fg: UvColor.rgb(255, 0, 0)),
              ),
              ChartLegendEntry(
                label: 'Errors (count)',
                style: UvStyle(fg: UvColor.rgb(80, 180, 255)),
              ),
            ],
          ),
        );
      });
    });

    test('git diff viewer scrolled at 80x24', () async {
      final tester = _tester(80, 24);
      addTearDown(tester.dispose);
      await _expectGolden('gitdiff_scrolled_80x24', tester, () async {
        final diff = [
          'diff --git a/lib/main.dart b/lib/main.dart',
          '--- a/lib/main.dart',
          '+++ b/lib/main.dart',
          '@@ -1,30 +1,30 @@',
          for (var i = 0; i < 30; i++) '+added line $i',
        ].join('\n');
        await tester.pumpWidget(GitDiffViewer(diff: diff, height: 12));
        for (var i = 0; i < 18; i++) {
          tester.sendSpecialKey(KeyType.down);
        }
      });
    });

    test('buttons with keyboard focus (light theme)', () async {
      final tester = _tester(60, 6);
      addTearDown(tester.dispose);
      final focus = FocusController();
      await _expectGolden('buttons_focused_light', tester, () async {
        await tester.pumpWidget(
          ThemeScope(
            theme: Theme.light(),
            child: FocusScope(
              controller: focus,
              child: Row(
                gap: 1,
                children: [
                  FilledButton(
                    focusId: 'save',
                    onPressed: () => null,
                    child: Text('Save'),
                  ),
                  OutlinedButton(
                    focusId: 'cancel',
                    onPressed: () => null,
                    child: Text('Cancel'),
                  ),
                  TextButton(
                    focusId: 'more',
                    onPressed: () => null,
                    child: Text('More'),
                  ),
                ],
              ),
            ),
          ),
        );
        focus.requestFocus('cancel');
        tester.pump();
      });
    });

    test('gallery main at 120x40', () async {
      final tester = _tester(120, 40);
      addTearDown(tester.dispose);
      await _expectGolden('gallery_main_120x40', tester, () async {
        await tester.pumpWidget(
          Overlay(initialEntries: [OverlayEntry(builder: (_) => AppWidget())]),
        );
      });
    });

    test('gallery main at 80x24', () async {
      final tester = _tester(80, 24);
      addTearDown(tester.dispose);
      await _expectGolden('gallery_main_80x24', tester, () async {
        await tester.pumpWidget(
          Overlay(initialEntries: [OverlayEntry(builder: (_) => AppWidget())]),
        );
      });
    });
  });
}
