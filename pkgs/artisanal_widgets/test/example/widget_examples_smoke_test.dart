import 'package:artisanal/style.dart' show Layout;
import 'package:artisanal/terminal.dart' show Key, KeyType;
import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/testing.dart';
import 'package:artisanal_widgets/widgets.dart' as w;
import 'package:test/test.dart';

import '../../example/action_chip/main.dart' as action_chip;
import '../../example/animated_tint/main.dart' as animated_tint;
import '../../example/ascii_text/main.dart' as ascii_text;
import '../../example/badge_showcase/main.dart' as badge;
import '../../example/block_focus/main.dart' as block_focus;
import '../../example/builder/main.dart' as builder;
import '../../example/buttons/main.dart' as buttons;
import '../../example/card_panel_frame/main.dart' as cards;
import '../../example/charting/main.dart' as charting;
import '../../example/chip/main.dart' as chip;
import '../../example/choice_chip/main.dart' as choice;
import '../../example/circular_progress_indicator/main.dart'
    as circular_progress;
import '../../example/clip_rect/main.dart' as clip;
import '../../example/colored_box/main.dart' as colored;
import '../../example/data_table/main.dart' as table;
import '../../example/dataviz/main.dart' as dataviz;
import '../../example/debug_overlay/main.dart' as debug_overlay;
import '../../example/decorated_box/main.dart' as decorated;
import '../../example/decoration/main.dart' as decoration;
import '../../example/desktop/main.dart' as desktop;
import '../../example/drag/main.dart' as drag;
import '../../example/dropdown_button/main.dart' as dropdown;
import '../../example/error_recovery/main.dart' as error_recovery;
import '../../example/emojis/main.dart' as emojis;
import '../../example/filter_chip/main.dart' as filter_chip;
import '../../example/flex_layout/main.dart' as flex;
import '../../example/focus/main.dart' as focus;
import '../../example/gesture/main.dart' as gesture;
import '../../example/git-diff/main.dart' as git_diff;
import '../../example/history_panel/main.dart' as history;
import '../../example/hyperlink_text/main.dart' as hyperlink;
import '../../example/inherited-widget/main.dart' as inherited_widget;
import '../../example/input_chip/main.dart' as input_chip;
import '../../example/inputs/main.dart' as inputs;
import '../../example/linear_progress_indicator/main.dart' as linear_progress;
import '../../example/list_accordion/main.dart' as accordion;
import '../../example/metric_display/main.dart' as metrics;
import '../../example/modal_drawer/main.dart' as modal_drawer;
import '../../example/motions/main.dart' as motions;
import '../../example/navigation_list_custom/main.dart' as nav_list;
import '../../example/navigator/main.dart' as navigator;
import '../../example/progress_spinner/main.dart' as progress_spinner;
import '../../example/progress_styles/main.dart' as progress;
import '../../example/range_slider/main.dart' as range;
import '../../example/rich_text/main.dart' as rich;
import '../../example/row_column/main.dart' as row_column;
import '../../example/scroll/main.dart' as scroll;
import '../../example/scroll_area/main.dart' as scroll_area;
import '../../example/scrollbar/main.dart' as scrollbar;
import '../../example/slider/main.dart' as slider;
import '../../example/sparkline_enhancements/main.dart' as sparkline;
import '../../example/splitview_sidebar/main.dart' as split;
import '../../example/stack/main.dart' as stack;
import '../../example/status_line/main.dart' as status;
import '../../example/step_indicator/main.dart' as steps;
import '../../example/tabs_nav/main.dart' as tabs;
import '../../example/text/main.dart' as text;
import '../../example/text-field/main.dart' as text_field;
import '../../example/theme/main.dart' as theme;
import '../../example/tint/main.dart' as tint;
import '../../example/transform/main.dart' as transform;
import '../../example/tree_view/main.dart' as tree;
import '../../example/vertical_divider/main.dart' as vertical;
import '../../example/widget-app/main.dart' as widget_app;
import '../../example/widget_features/main.dart' as widget_features;
import '../../example/wrap_divider/main.dart' as wrap;

// Exercise real widget roots without starting their interactive main() entry
// points. These checks cover startup, safe navigation keys, and resizing;
// feature-specific example tests cover deeper interactions.
//
// Skipped (no no-arg Widget root fits this harness):
// - artisanal_app: buildDemo() returns an ArtisanalApp WidgetApp model and
//   the home screen widget is private.
// - inline_status_dashboard: root is a WidgetApp model whose view is
//   private and needs tick/progress/running arguments.
// - error_widget: intentionally embeds TUIErrorWidget, which the healthy
//   assertion in this harness forbids.
final _examples = <({String name, w.Widget Function() create})>[
  (name: 'action_chip', create: action_chip.ActionChipShowcase.new),
  (name: 'animated_tint', create: animated_tint.AnimatedTintDemo.new),
  (name: 'ascii_text', create: ascii_text.AsciiTextDemo.new),
  (name: 'badge_showcase', create: badge.BadgeShowcase.new),
  (name: 'block_focus', create: block_focus.BlockFocusDemo.new),
  (name: 'builder', create: builder.BuilderExample.new),
  (name: 'buttons', create: buttons.ButtonShowcase.new),
  (name: 'card_panel_frame', create: cards.CardPanelShowcase.new),
  (name: 'charting', create: charting.ChartShowcase.new),
  (name: 'chip', create: chip.ChipShowcase.new),
  (name: 'choice_chip', create: choice.ChoiceChipShowcase.new),
  (
    name: 'circular_progress_indicator',
    create: circular_progress.CircularProgressIndicatorShowcase.new,
  ),
  (name: 'clip_rect', create: clip.ClipRectExample.new),
  (name: 'colored_box', create: colored.ColoredBoxExample.new),
  (name: 'data_table', create: table.DataTableShowcase.new),
  (name: 'dataviz', create: dataviz.DataVizDemo.new),
  (name: 'debug_overlay', create: debug_overlay.DebugOverlayDemo.new),
  (name: 'decorated_box', create: decorated.DecoratedBoxExample.new),
  (name: 'decoration', create: decoration.DecorationShowcase.new),
  (name: 'desktop', create: desktop.DesktopDemo.new),
  (name: 'drag', create: drag.DragDemo.new),
  (name: 'dropdown_button', create: dropdown.DropdownButtonShowcase.new),
  (name: 'error_recovery', create: error_recovery.ErrorRecoveryDemo.new),
  (name: 'emojis', create: emojis.EmojiShowcase.new),
  (name: 'filter_chip', create: filter_chip.FilterChipShowcase.new),
  (name: 'flex_layout', create: flex.FlexShowcase.new),
  (name: 'focus', create: focus.FocusDemo.new),
  (name: 'gesture', create: gesture.GestureShowcase.new),
  (name: 'git-diff', create: git_diff.DiffShowcase.new),
  (name: 'history_panel', create: history.HistoryPanelShowcase.new),
  (name: 'hyperlink_text', create: hyperlink.HyperlinkTextShowcase.new),
  (name: 'inherited-widget', create: inherited_widget.ThemeHost.new),
  (name: 'input_chip', create: input_chip.InputChipShowcase.new),
  (name: 'inputs', create: inputs.InputShowcase.new),
  (
    name: 'linear_progress_indicator',
    create: linear_progress.LinearProgressIndicatorShowcase.new,
  ),
  (name: 'list_accordion', create: accordion.ListAccordionShowcase.new),
  (name: 'metric_display', create: metrics.MetricDisplayShowcase.new),
  (name: 'modal_drawer', create: modal_drawer.ModalDrawerShowcase.new),
  (name: 'motions', create: motions.MotionsDemo.new),
  (
    name: 'navigation_list_custom',
    create: nav_list.NavigationListCustomShowcase.new,
  ),
  (name: 'navigator', create: navigator.NavigatorDemo.new),
  (
    name: 'progress_spinner',
    create: progress_spinner.ProgressSpinnerShowcase.new,
  ),
  (name: 'progress_styles', create: progress.ProgressStylesExample.new),
  (name: 'range_slider', create: range.RangeSliderShowcase.new),
  (name: 'rich_text', create: rich.RichTextDemo.new),
  (name: 'row_column', create: row_column.RowColumnShowcase.new),
  (name: 'scroll', create: scroll.ScrollDemo.new),
  (name: 'scroll_area', create: scroll_area.ScrollAreaShowcase.new),
  (name: 'scrollbar', create: scrollbar.ScrollbarDemo.new),
  (name: 'slider', create: slider.SliderShowcase.new),
  (
    name: 'sparkline_enhancements',
    create: sparkline.SparklineEnhancementsShowcase.new,
  ),
  (name: 'splitview_sidebar', create: split.SplitViewShowcase.new),
  (name: 'stack', create: stack.StackShowcase.new),
  (name: 'status_line', create: status.StatusLineShowcase.new),
  (name: 'step_indicator', create: steps.StepIndicatorShowcase.new),
  (name: 'tabs_nav', create: tabs.TabsNavShowcase.new),
  (name: 'text', create: text.TextShowcase.new),
  (name: 'text-field', create: text_field.TextFieldDemo.new),
  (name: 'theme', create: theme.ThemeShowcase.new),
  (name: 'tint', create: tint.TintDemo.new),
  (name: 'transform', create: transform.TransformDemo.new),
  (name: 'tree_view', create: tree.TreeViewShowcase.new),
  (name: 'vertical_divider', create: vertical.VerticalDividerExample.new),
  (name: 'widget-app', create: widget_app.CounterApp.new),
  (name: 'widget_features', create: widget_features.FeatureShowcase.new),
  (name: 'wrap_divider', create: wrap.WrapDividerShowcase.new),
];

void _expectHealthy(WidgetTester tester, String context) {
  final view = Layout.stripAnsi(tester.view);
  expect(view.trim(), isNotEmpty, reason: context);
  expect(view, isNot(contains('Build failed in ')), reason: context);
  expect(view, isNot(contains('Unhandled exception')), reason: context);
  expect(tester.find.byType<w.TUIErrorWidget>(), isEmpty, reason: context);
}

void main() {
  test(
    'split-view showcase bounds its vertical panes and scrolls to the end',
    () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      await tester.pumpWidget(split.SplitViewShowcase());
      final vertical = tester.find
          .byType<w.SplitView>()
          .singleWhere(
            (element) =>
                (element.widget as w.SplitView).axis == w.Axis.vertical,
          )
          .children
          .single
          .renderObject!;
      expect(vertical.size.height, 5);
      expect(vertical.children.map((child) => child.size.height), [2, 1, 2]);
      expect(vertical.children.map((child) => child.offset.dy), [0, 2, 3]);
      tester.sendSpecialKey(KeyType.end);
      _expectHealthy(tester, 'splitview_sidebar: scroll to end');
      expect(tester.find.text('Sidebar (right)'), isTrue);
    },
  );

  group('desktop showcase', () {
    test(
      'renders windows, taskbar, clock, and activates on click/F6',
      () async {
        final tester = WidgetTester(screenWidth: 90, screenHeight: 26);
        addTearDown(tester.dispose);
        await tester.pumpWidget(
          desktop.DesktopDemo(clock: () => DateTime(2025, 1, 2, 3, 4, 5)),
        );
        expect(tester.find.text('○ Logs'), isTrue);
        expect(tester.find.text('○ Notes'), isTrue);
        expect(tester.find.text('○ Files'), isTrue);
        expect(tester.find.text('● Settings'), isTrue);
        expect(tester.find.text('[boot] desktop surface ready'), isTrue);
        expect(tester.find.text('Ship desktop demo'), isTrue);
        expect(tester.find.text('README.md'), isTrue);
        expect(tester.find.text('03:04:05'), isTrue);
        expect(tester.find.text('Windows'), isTrue);

        // Clicking an inactive title raises and activates that window.
        tester.tap(tester.find.textLocation('○ Notes'));
        tester.pump();
        expect(tester.find.text('● Notes'), isTrue);
        expect(tester.find.text('○ Settings'), isTrue);

        // F6 cycles to the next open window.
        tester.sendSpecialKey(KeyType.f6);
        tester.pump();
        expect(tester.find.text('● Files'), isTrue);

        // The taskbar launcher cycles to the following open window.
        tester.tap(tester.find.byKeyLocation(const w.Key('task-launcher')));
        tester.pump();
        expect(tester.find.text('● Settings'), isTrue);
      },
    );

    test('closes windows via pointer button and Alt+W', () async {
      final tester = WidgetTester(screenWidth: 90, screenHeight: 26);
      addTearDown(tester.dispose);
      await tester.pumpWidget(desktop.DesktopDemo());
      expect(tester.find.text('○ Notes'), isTrue);

      tester.tap(tester.find.byKeyLocation(const w.Key('close-notes')));
      tester.pump();
      expect(tester.find.text('Notes'), isFalse);
      expect(tester.find.text('Ship desktop demo'), isFalse);
      expect(tester.find.text('● Settings'), isTrue);

      tester.sendMsg(
        tui.KeyMsg(const Key(KeyType.runes, alt: true, runes: <int>[0x77])),
      );
      tester.pump();
      expect(tester.find.text('Settings'), isFalse);
      expect(tester.find.text('Reset desktop layout?'), isFalse);
    });

    test('minimizes a window and taskbar restores and focuses it', () async {
      final tester = WidgetTester(screenWidth: 90, screenHeight: 26);
      addTearDown(tester.dispose);
      await tester.pumpWidget(desktop.DesktopDemo());
      expect(tester.find.text('○ Notes'), isTrue);

      tester.tap(tester.find.byKeyLocation(const w.Key('min-notes')));
      tester.pump();
      expect(tester.find.text('○ Notes'), isFalse);
      expect(tester.find.text('● Notes'), isFalse);
      expect(tester.find.text('Ship desktop demo'), isFalse);
      expect(tester.find.byKey(const w.Key('task-notes')), isNotEmpty);
      expect(tester.find.text('Notes'), isTrue);

      tester.tap(tester.find.byKeyLocation(const w.Key('task-notes')));
      await Future<void>.delayed(Duration.zero);
      tester.pump();
      expect(tester.find.text('● Notes'), isTrue);
      expect(tester.find.text('Ship desktop demo'), isTrue);

      // Alt+M minimizes the now-active window again (keyboard chrome path).
      tester.sendMsg(
        tui.KeyMsg(const Key(KeyType.runes, alt: true, runes: <int>[0x6d])),
      );
      tester.pump();
      expect(tester.find.text('● Notes'), isFalse);
    });

    test(
      'settings opens Dialog.show confirmation and reports result',
      () async {
        final tester = WidgetTester(screenWidth: 90, screenHeight: 26);
        addTearDown(tester.dispose);
        await tester.pumpWidget(desktop.DesktopDemo());
        expect(tester.find.text('● Settings'), isTrue);
        expect(tester.find.text('Dialog: none'), isTrue);

        tester.tap(tester.find.byKeyLocation(const w.Key('settings-reset')));
        tester.pump();
        expect(tester.find.text('Reset desktop layout?'), isTrue);
        expect(tester.find.text('Cancel'), isTrue);
        expect(tester.find.text('Confirm'), isTrue);

        tester.tap(tester.find.textLocation('Confirm'));
        await Future<void>.delayed(Duration.zero);
        tester.pump();
        expect(tester.find.text('Reset desktop layout?'), isFalse);
        expect(tester.find.text('Dialog: confirmed'), isTrue);
      },
    );

    test('title-bar drag moves a window and Alt+arrows nudge active', () async {
      final tester = WidgetTester(screenWidth: 90, screenHeight: 26);
      addTearDown(tester.dispose);
      await tester.pumpWidget(desktop.DesktopDemo());
      final before = tester.locateText('○ Notes')!;

      tester.drag(before.x, before.y, before.x + 4, before.y + 2, steps: 4);
      await Future<void>.delayed(Duration.zero);
      tester.pump();
      final dragged = tester.locateText('● Notes');
      expect(dragged, isNotNull);
      expect(dragged!.x, before.x + 4);
      expect(dragged.y, before.y + 2);

      tester.sendMsg(tui.KeyMsg(const Key(KeyType.right, alt: true)));
      await Future<void>.delayed(Duration.zero);
      tester.pump();
      final moved = tester.locateText('● Notes')!;
      expect(moved.x, dragged.x + 1);
      expect(moved.y, dragged.y);
    });
  });

  for (final example in _examples) {
    for (final size in [
      (width: 80, height: 24),
      (width: 40, height: 12),
      (width: 120, height: 40),
    ]) {
      test(
        '${example.name} renders and resizes from ${size.width}x${size.height}',
        () async {
          final tester = WidgetTester(
            screenWidth: size.width,
            screenHeight: size.height,
          );
          addTearDown(tester.dispose);
          await tester.pumpWidget(example.create());
          _expectHealthy(tester, '${example.name}: initial $size');
          tester.sendSpecialKey(KeyType.tab);
          tester.sendSpecialKey(KeyType.down);
          _expectHealthy(tester, '${example.name}: keyboard $size');
          tester.resize(48, 16);
          _expectHealthy(tester, '${example.name}: resized to 48x16');
          tester.resize(size.width, size.height);
          _expectHealthy(tester, '${example.name}: restored $size');
        },
      );
    }
  }
}
