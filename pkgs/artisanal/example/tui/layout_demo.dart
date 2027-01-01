import 'dart:math' as math;

import 'package:artisanal/style.dart';
import 'package:artisanal/tui.dart';

/// An interactive [FrameLayout] split, nesting, and resize demo.
///
/// Run with:
///
/// ```sh
/// dart run example/tui/layout_demo.dart
/// ```
///
/// Every rectangle on screen is allocated by [FrameLayout]: the root splits
/// horizontally into a sidebar and main pane, the sidebar splits vertically
/// into a header and body, the main pane splits vertically into content and a
/// detail pane, and the detail pane splits horizontally into two sub-panes.
/// Arrow keys adjust the active split proportion, `tab` switches the active
/// splitter, `g` toggles the gap, `i` toggles the outer insets, `r` resets the
/// defaults, and `q` (or `ctrl+c`) quits. The headless [LayoutSplitModel] owns
/// the split state; tests call [LayoutSplitModel.computeLayoutFor] to verify the
/// resulting rectangles against direct [FrameLayout] calls.
Future<void> main() async {
  await runProgram(
    LayoutDemoModel(),
    legacyOptions: const ProgramOptions(altScreen: true),
  );
}

/// Which adjustable split the arrow keys move.
enum LayoutSplitTarget {
  /// Root horizontal split: sidebar width percentage.
  sidebarWidth,

  /// Nested vertical split: detail pane height percentage.
  detailHeight,
}

/// All rectangles computed for one viewport by [FrameLayout].
final class LayoutSnapshot {
  /// Creates a layout snapshot.
  const LayoutSnapshot({
    required this.bounds,
    required this.sidebarPercent,
    required this.lowerPercent,
    required this.gap,
    required this.insets,
    required this.sidebar,
    required this.main,
    required this.sidebarHeader,
    required this.sidebarBody,
    required this.mainContent,
    required this.mainDetail,
    required this.detailLeft,
    required this.detailRight,
  });

  /// Root viewport supplied by the caller.
  final FrameArea bounds;

  /// Sidebar width percentage used for the root split.
  final int sidebarPercent;

  /// Detail height percentage used for the nested vertical split.
  final int lowerPercent;

  /// Gap in cells passed to every split.
  final int gap;

  /// Whether the outer one-cell insets are enabled.
  final bool insets;

  /// Root left column (sidebar).
  final FrameArea sidebar;

  /// Root right column (main).
  final FrameArea main;

  /// Sidebar top area.
  final FrameArea sidebarHeader;

  /// Sidebar fill area.
  final FrameArea sidebarBody;

  /// Main top fill area.
  final FrameArea mainContent;

  /// Main lower detail area.
  final FrameArea mainDetail;

  /// First nested detail column.
  final FrameArea detailLeft;

  /// Second nested detail column.
  final FrameArea detailRight;
}

/// Headless split/ratio state for the layout demo.
final class LayoutSplitModel {
  /// Creates the split state, clamping initial values into the allowed range.
  LayoutSplitModel({
    int sidebarPercent = defaultSidebarPercent,
    int lowerPercent = defaultLowerPercent,
    int gap = defaultGap,
    bool insets = defaultInsets,
  }) : _sidebarPercent = _clampPercent(
         sidebarPercent,
         minSidebarPercent,
         maxSidebarPercent,
       ),
       _lowerPercent = _clampPercent(
         lowerPercent,
         minLowerPercent,
         maxLowerPercent,
       ),
       _gap = gap.clamp(0, 2) {
    _insets = insets;
  }

  /// Default sidebar width percentage.
  static const int defaultSidebarPercent = 30;

  /// Default detail height percentage.
  static const int defaultLowerPercent = 40;

  /// Default inter-pane gap in cells.
  static const int defaultGap = 1;

  /// Default outer inset state.
  static const bool defaultInsets = true;

  /// Smallest sidebar width percentage.
  static const int minSidebarPercent = 20;

  /// Largest sidebar width percentage.
  static const int maxSidebarPercent = 60;

  /// Smallest detail height percentage.
  static const int minLowerPercent = 25;

  /// Largest detail height percentage.
  static const int maxLowerPercent = 75;

  /// Percentage step applied by one adjustment key.
  static const int step = 5;

  static const FrameInsets _insetValue = FrameInsets.all(1);

  int _sidebarPercent;
  int _lowerPercent;
  int _gap;
  bool _insets = defaultInsets;
  LayoutSplitTarget _target = LayoutSplitTarget.sidebarWidth;

  /// Sidebar width percentage (clamped to 20-60).
  int get sidebarPercent => _sidebarPercent;

  /// Detail height percentage (clamped to 25-75).
  int get lowerPercent => _lowerPercent;

  /// Inter-pane gap in cells.
  int get gap => _gap;

  /// Whether outer one-cell insets are enabled.
  bool get insets => _insets;

  /// Active split moved by arrow keys.
  LayoutSplitTarget get target => _target;

  /// Selects which split arrow keys adjust.
  void setTarget(LayoutSplitTarget target) {
    _target = target;
  }

  /// Sets the sidebar width percentage, clamped to its bounds.
  void setSidebarPercent(int value) {
    _sidebarPercent = _clampPercent(
      value,
      minSidebarPercent,
      maxSidebarPercent,
    );
  }

  /// Sets the detail height percentage, clamped to its bounds.
  void setLowerPercent(int value) {
    _lowerPercent = _clampPercent(value, minLowerPercent, maxLowerPercent);
  }

  /// Sets the inter-pane gap, clamped to 0-2 cells.
  void setGap(int value) {
    _gap = value.clamp(0, 2);
  }

  /// Enables or disables outer one-cell insets.
  void setInsets(bool value) {
    _insets = value;
  }

  /// Moves the active split proportion by [delta] percentage points.
  void adjust(int delta) {
    switch (_target) {
      case LayoutSplitTarget.sidebarWidth:
        setSidebarPercent(_sidebarPercent + delta);
      case LayoutSplitTarget.detailHeight:
        setLowerPercent(_lowerPercent + delta);
    }
  }

  /// Restores defaults and selects the root split.
  void reset() {
    _sidebarPercent = defaultSidebarPercent;
    _lowerPercent = defaultLowerPercent;
    _gap = defaultGap;
    _insets = defaultInsets;
    _target = LayoutSplitTarget.sidebarWidth;
  }

  /// Handles one key event; returns `true` when the app should quit.
  bool handleKey(KeyMsg msg) {
    final key = msg.key;
    if (key.isRelease) return false;
    if (_isCtrlC(key)) return true;
    if (_isPlainRune(key, 0x71)) return true; // q
    if (key.type == KeyType.tab) {
      _target = _target == LayoutSplitTarget.sidebarWidth
          ? LayoutSplitTarget.detailHeight
          : LayoutSplitTarget.sidebarWidth;
      return false;
    }
    if (_isPlainRune(key, 0x31)) {
      _target = LayoutSplitTarget.sidebarWidth;
      return false;
    }
    if (_isPlainRune(key, 0x32)) {
      _target = LayoutSplitTarget.detailHeight;
      return false;
    }
    if (_isPlainRune(key, 0x67)) {
      _gap = _gap == 0 ? defaultGap : 0;
      return false;
    }
    if (_isPlainRune(key, 0x69)) {
      _insets = !_insets;
      return false;
    }
    if (_isPlainRune(key, 0x72)) {
      reset();
      return false;
    }
    if (key.type == KeyType.left ||
        key.type == KeyType.up ||
        _isPlainRune(key, 0x68) ||
        _isPlainRune(key, 0x6b)) {
      adjust(-step);
      return false;
    }
    if (key.type == KeyType.right ||
        key.type == KeyType.down ||
        _isPlainRune(key, 0x6c) ||
        _isPlainRune(key, 0x6a)) {
      adjust(step);
      return false;
    }
    return false;
  }

  /// Computes the layered rectangles for a [width] x [height] viewport.
  LayoutSnapshot computeLayout(int width, int height) {
    return computeLayoutFor(
      FrameArea(0, 0, math.max(0, width), math.max(0, height)),
    );
  }

  /// Computes the layered rectangles for [bounds] using [FrameLayout].
  LayoutSnapshot computeLayoutFor(FrameArea bounds) {
    final outer = FrameLayout.horizontal(
      bounds,
      [FramePercentage(_sidebarPercent, min: 16, max: 48), const FrameFill()],
      gap: _gap,
      insets: _insets ? _insetValue : const FrameInsets(),
    );
    final sidebar = outer[0];
    final main = outer[1];

    final sidebarParts = FrameLayout.vertical(sidebar, const [
      FrameLength(5),
      FrameFill(),
    ], gap: _gap);
    final mainParts = FrameLayout.vertical(main, [
      const FrameFill(),
      FramePercentage(_lowerPercent, min: 3),
    ], gap: _gap);
    final detailParts = FrameLayout.horizontal(mainParts[1], const [
      FrameFill(),
      FrameFill(),
    ], gap: _gap);

    return LayoutSnapshot(
      bounds: bounds,
      sidebarPercent: _sidebarPercent,
      lowerPercent: _lowerPercent,
      gap: _gap,
      insets: _insets,
      sidebar: sidebar,
      main: main,
      sidebarHeader: sidebarParts[0],
      sidebarBody: sidebarParts[1],
      mainContent: mainParts[0],
      mainDetail: mainParts[1],
      detailLeft: detailParts[0],
      detailRight: detailParts[1],
    );
  }

  /// Plain-text fallback with labels and live sizes.
  String fallbackText(int width, int height) {
    final snapshot = computeLayout(width, height);
    final active = _target == LayoutSplitTarget.sidebarWidth
        ? 'sidebar width'
        : 'detail height';
    return [
      'LAYOUT DEMO ${snapshot.bounds.width}x${snapshot.bounds.height}',
      'active split: $active   sidebar $_sidebarPercent%   '
          'detail $_lowerPercent%   gap $_gap   insets ${_insets ? 'on' : 'off'}',
      '',
      'SIDEBAR ${_describe(snapshot.sidebar)}',
      '  header ${_describe(snapshot.sidebarHeader)}',
      '  body ${_describe(snapshot.sidebarBody)}',
      'MAIN ${_describe(snapshot.main)}',
      '  content ${_describe(snapshot.mainContent)}',
      '  detail ${_describe(snapshot.mainDetail)}',
      '    left ${_describe(snapshot.detailLeft)}',
      '    right ${_describe(snapshot.detailRight)}',
      '',
      'tab switch split   ←/→ adjust   g gap   i insets   r reset   q quit',
    ].join('\n');
  }

  String _describe(FrameArea area) =>
      '${area.width}x${area.height} @${area.x},${area.y}';
}

/// TEA wrapper around the headless [LayoutSplitModel].
final class LayoutDemoModel implements Model {
  /// Creates the demo model, optionally wrapping an existing [layout].
  LayoutDemoModel({LayoutSplitModel? layout})
    : layout = layout ?? LayoutSplitModel();

  /// Headless split state.
  final LayoutSplitModel layout;

  int _width = 80;
  int _height = 24;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case final KeyMsg keyMsg:
        if (layout.handleKey(keyMsg)) return (this, Cmd.quit());
      case WindowSizeMsg(:final width, :final height):
        _width = width;
        _height = height;
      case _:
        break;
    }
    return (this, null);
  }

  @override
  Object view() => FrameView(
    content: layout.fallbackText(_width, _height),
    windowTitle: 'Artisanal layout demo',
    paint: (frame) => frame.render(LayoutFrame(layout), frame.area),
  );
}

/// Frame renderer for [LayoutSplitModel].
final class LayoutFrame implements FrameRenderable {
  /// Creates a frame renderer for [model].
  const LayoutFrame(this.model);

  /// Model being rendered.
  final LayoutSplitModel model;

  @override
  void render(Frame frame, FrameArea area) {
    if (area.width <= 0 || area.height <= 0) return;
    final snapshot = model.computeLayoutFor(area);
    final active = model.target == LayoutSplitTarget.sidebarWidth
        ? 'sidebar width'
        : 'detail height';

    _pane(
      frame,
      snapshot.sidebarHeader,
      'FRAMELAYOUT ${_size(snapshot.sidebarHeader)}',
      [
        'active: $active',
        'sidebar ${model.sidebarPercent}%  detail ${model.lowerPercent}%',
        'gap ${model.gap}  insets ${model.insets ? 'on' : 'off'}',
      ],
      Style().foreground(Colors.cyan).bold(),
    );
    _pane(
      frame,
      snapshot.sidebarBody,
      'SIDEBAR ${_size(snapshot.sidebarBody)}',
      [
        'main ${_size(snapshot.main)}',
        'detail ${_size(snapshot.mainDetail)}',
        'tab: switch splitter',
        '←/→ or j/k: adjust 5%',
        'g: gap  i: insets  r: reset',
        'q: quit',
      ],
      Style().foreground(Colors.yellow).bold(),
    );
    _pane(
      frame,
      snapshot.mainContent,
      'MAIN CONTENT ${_size(snapshot.mainContent)}',
      [
        'sidebar ${model.sidebarPercent}%  detail ${model.lowerPercent}%',
        'detail split: ${snapshot.detailLeft.width} + '
            '${snapshot.detailRight.width}',
        'resize the terminal to recompute every area',
      ],
      Style().foreground(Colors.green).bold(),
    );
    _pane(
      frame,
      snapshot.detailLeft,
      'DETAIL A ${_size(snapshot.detailLeft)}',
      ['nested FrameLayout.horizontal'],
      Style().foreground(Colors.magenta).bold(),
    );
    _pane(
      frame,
      snapshot.detailRight,
      'DETAIL B ${_size(snapshot.detailRight)}',
      ['gap ${model.gap}  insets ${model.insets ? 'on' : 'off'}'],
      Style().foreground(Colors.magenta).bold(),
    );
  }

  void _pane(
    Frame frame,
    FrameArea area,
    String title,
    List<String> lines,
    Style titleStyle,
  ) {
    if (area.width <= 0 || area.height <= 0) return;
    final out = <String>[titleStyle.render(_clip(title, area.width))];
    if (area.height > 1) {
      out.add(Style().foreground(Colors.gray).render('─' * area.width));
    }
    for (final line in lines) {
      if (out.length >= area.height) break;
      out.add(Style().foreground(Colors.gray).render(_clip(line, area.width)));
    }
    frame.write(out.join('\n'), target: area, wrap: false);
  }

  String _size(FrameArea area) => '${area.width}x${area.height}';

  String _clip(String text, int width) {
    if (width <= 0) return '';
    final runes = text.runes.toList(growable: false);
    if (runes.length <= width) return text;
    return String.fromCharCodes(runes.take(width));
  }
}

int _clampPercent(int value, int min, int max) {
  if (value < min) return min;
  if (value > max) return max;
  return value;
}

bool _isCtrlC(Key key) =>
    key.ctrl && key.runes.length == 1 && key.runes.first == 0x63;

bool _isPlainRune(Key key, int rune) =>
    !key.ctrl &&
    !key.alt &&
    !key.meta &&
    !key.hyper &&
    !key.superKey &&
    key.runes.length == 1 &&
    key.runes.first == rune;
