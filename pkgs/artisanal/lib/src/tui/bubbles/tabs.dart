/// Minimal TEA tabs bubble on the shared horizontal list navigation behavior.
///
/// {@category TUI}
/// {@category Components}
library;

import 'package:artisanal/style.dart';

import '../behaviors/behaviors.dart';
import '../behaviors/model_behavior_context.dart';
import '../cmd.dart';
import '../component.dart';
import '../key.dart' show KeyType;
import '../msg.dart';

/// One tab entry rendered by [TabsModel].
final class TabItem {
  /// Creates a tab with [label]; disabled tabs keep rendering but are skipped
  /// by keyboard navigation and activation.
  const TabItem(this.label, {this.enabled = true});

  /// Tab label text.
  final String label;

  /// Whether this tab can be selected/activated.
  final bool enabled;
}

/// Proposal emitted when a [TabsModel] selection changes and no `onChanged`
/// callback was supplied.
final class TabSelectedMsg extends Msg {
  /// Creates a selection proposal for [item] at [index].
  const TabSelectedMsg(this.index, this.item);

  /// Selected tab index.
  final int index;

  /// Selected tab entry.
  final TabItem item;

  @override
  String toString() => 'TabSelectedMsg(index: $index, label: ${item.label})';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TabSelectedMsg &&
          index == other.index &&
          identical(item, other.item);

  @override
  int get hashCode => Object.hash(index, item);
}

/// Minimal tab bar model whose highlight/navigation mechanics live in
/// [ListNavigationBehavior] in [ListNavigationAxis.horizontal] mode.
///
/// The model owns immediate selection for TEA hosts (mirroring ListModel /
/// SelectModel cursor ownership) and reports changes through [onChanged], or
/// emits [TabSelectedMsg] when no callback is supplied. Disabled tabs are
/// skipped by left/right/home/end navigation and activation. The widget
/// `Tabs` component remains controlled via `index`/`onChanged` and shares the
/// same horizontal behavior.
///
/// {@category TUI}
/// {@category Components}
class TabsModel extends ViewComponent {
  /// Creates a tabs model.
  TabsModel({
    required List<TabItem> tabs,
    int selectedIndex = 0,
    this.wrap = false,
    this.onChanged,
    this.gap = 1,
    Style? itemStyle,
    Style? selectedStyle,
    Style? disabledStyle,
  }) : assert(gap >= 0),
       _tabs = List<TabItem>.of(tabs),
       itemStyle = itemStyle ?? Style(),
       selectedStyle = selectedStyle ?? (Style()..bold().underline()),
       disabledStyle = disabledStyle ?? (Style()..dim()) {
    _navigation = ListNavigationBehavior<TabItem>(
      source: _buildSource(),
      axis: ListNavigationAxis.horizontal,
      wrap: wrap,
    );
    _selectedIndex = _tabs.isEmpty
        ? 0
        : selectedIndex.clamp(0, _tabs.length - 1);
    if (_tabs.isNotEmpty) {
      _navigation.setHighlightIndex(_selectedIndex);
    }
  }

  final List<TabItem> _tabs;

  /// Whether left/right navigation wraps past the ends.
  final bool wrap;

  /// Called when selection changes; return a [Cmd] to run with the update.
  ///
  /// When `null`, changes are emitted as [TabSelectedMsg] commands instead.
  final Cmd? Function(int index)? onChanged;

  /// Gap in spaces between rendered tabs.
  final int gap;

  /// Style for unselected enabled tabs.
  final Style itemStyle;

  /// Style for the selected tab.
  final Style selectedStyle;

  /// Style for disabled tabs.
  final Style disabledStyle;

  late final ListNavigationBehavior<TabItem> _navigation;
  int _selectedIndex = 0;

  /// Current tabs.
  List<TabItem> get tabs => List<TabItem>.unmodifiable(_tabs);

  /// Current selected tab index.
  int get selectedIndex => _selectedIndex;

  /// Current selected tab, or `null` when empty.
  TabItem? get selectedTab {
    if (_tabs.isEmpty) return null;
    final index = _selectedIndex.clamp(0, _tabs.length - 1);
    return _tabs[index];
  }

  /// Highlighted tab index owned by the navigation behavior, or `-1` when no
  /// tab is enabled.
  int get highlightIndex => _navigation.highlightIndex;

  /// Replaces tabs while keeping the selected index in range and syncing the
  /// behavior source.
  void setTabs(List<TabItem> tabs) {
    _tabs
      ..clear()
      ..addAll(tabs);
    _navigation.updateSource(_buildSource());
    if (_tabs.isEmpty) {
      _selectedIndex = 0;
    } else {
      _selectedIndex = _selectedIndex.clamp(0, _tabs.length - 1);
      _navigation.setHighlightIndex(_selectedIndex);
    }
  }

  ListSource<TabItem> _buildSource() {
    return ListSourceAdapter<TabItem>(
      _tabs,
      keyOf: (item, index) => index,
      labelOf: (item, index) => item.label,
      isEnabledOf: (item, index) => item.enabled,
    );
  }

  Cmd? _commitSelection(int index, {bool force = false}) {
    if (index < 0 || index >= _tabs.length) return null;
    final tab = _tabs[index];
    if (!tab.enabled) return null;
    final changed = index != _selectedIndex;
    _selectedIndex = index;
    if (!changed && !force) return null;
    final callback = onChanged;
    if (callback != null) return callback(index);
    return Cmd.message(TabSelectedMsg(index, tab));
  }

  @override
  Cmd? init() => null;

  @override
  (TabsModel, Cmd?) update(Msg msg) {
    if (msg is! KeyMsg) return (this, null);
    final key = msg.key;

    // Space activates like a button; horizontal behavior leaves printable
    // keys (including space) to the host so it can choose typeahead vs press.
    if (key.type == KeyType.space ||
        (key.type == KeyType.runes &&
            key.runes.length == 1 &&
            key.runes.first == 0x20)) {
      final index = _navigation.highlightIndex >= 0
          ? _navigation.highlightIndex
          : _selectedIndex;
      return (this, _commitSelection(index, force: true));
    }

    final context = ModelBehaviorContext(ownerId: 'TabsModel');
    final before = _navigation.highlightIndex;
    final result = _navigation.onKey(msg, context);
    if (result is! Handled) return (this, null);

    final cmds = <Cmd>[];
    int? activated;
    for (final effect in <BehaviorEffect>[
      ...context.effects,
      ...result.effects,
    ]) {
      switch (effect) {
        case Emit(:final message):
          if (message is ListActivatedMsg<TabItem>) {
            activated = message.index;
          } else {
            cmds.add(Cmd.message(message));
          }
        case Run(:final command):
          cmds.add(command);
      }
    }

    if (activated != null) {
      final cmd = _commitSelection(activated, force: true);
      if (cmd != null) cmds.add(cmd);
    } else {
      final after = _navigation.highlightIndex;
      if (after >= 0 && after != before) {
        final cmd = _commitSelection(after);
        if (cmd != null) cmds.add(cmd);
      }
    }

    if (cmds.isEmpty) return (this, null);
    return (this, cmds.length == 1 ? cmds.first : Cmd.batch(cmds));
  }

  @override
  String view() {
    if (_tabs.isEmpty) return '';
    final rendered = <String>[];
    for (var i = 0; i < _tabs.length; i++) {
      final tab = _tabs[i];
      final selected = i == _selectedIndex;
      final style = !tab.enabled
          ? disabledStyle
          : selected
          ? selectedStyle
          : itemStyle;
      final label = selected ? '[${tab.label}]' : ' ${tab.label} ';
      rendered.add(style.render(label));
    }
    return rendered.join(' ' * gap);
  }
}
