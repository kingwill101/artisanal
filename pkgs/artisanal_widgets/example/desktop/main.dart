// Desktop Demo (L6)
//
// A small windowed desktop built entirely from artisanal_widgets primitives:
//   - gradient/shade wallpaper surface and a persistent bottom taskbar
//   - 4 windows: Logs, Notes (TextField), Files (NavigationList), Settings
//   - window chrome: active/inactive title bar, minimize/close buttons,
//     title-bar drag (GestureDetector pan), active-window border
//   - focus: clicking/focusing a window raises it to the top and marks it
//     active; F6 cycles open windows and restores minimized ones
//
// Controls:
//   Click a window / taskbar button  raise + focus that window
//   F6 or taskbar "Windows" button  cycle focus across open windows
//   Alt+arrows                      move the active window by one cell
//   Alt+W / Alt+M                   close / minimize the active window
//   Title bar " _ " / " × "         minimize / close (click or Tab+Enter)
//   Taskbar window buttons          focus/restore a window
//   Settings "Reset layout"         Dialog.show confirmation flow
//   F10                             quit (Ctrl+C also exits)
//
// Tab is left to in-window focus traversal (fields, lists, buttons), so
// window cycling uses F6 instead of Alt+Tab/Tab.
//
// Deferred on purpose: minimize animation, snapping/tiling, resize handles,
// maximize, and persistence.
//
// Run with: dart run example/desktop/main.dart

import 'dart:async';
import 'dart:math' as math;

import 'package:artisanal/style.dart' show Border, Color, Style;
import 'package:artisanal/terminal.dart' show KeyType;
import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/widgets.dart' as w;

Future<void> main() async {
  final app = w.WidgetApp(DesktopDemo());
  await tui.runProgram(
    app,
    legacyOptions: const tui.ProgramOptions(
      altScreen: true,
      mouse: true,
      mouseMode: tui.MouseMode.allMotion,
    ),
  );
}

/// Root desktop widget. Owns the shared [FocusController] so window focus and
/// the modal dialog route share one focus tree; the Navigator hosts the
/// DialogRoute used by the Settings window.
class DesktopDemo extends w.StatefulWidget {
  DesktopDemo({
    super.key,
    this.clock,
    this.tickInterval = const Duration(seconds: 1),
  });

  /// Optional clock source (defaults to [DateTime.now]); useful for tests.
  final DateTime Function()? clock;

  /// How often the taskbar clock/log window ticks.
  final Duration tickInterval;

  @override
  w.State<DesktopDemo> createState() => _DesktopDemoState();
}

class _DesktopDemoState extends w.State<DesktopDemo> {
  final w.FocusController _focus = w.FocusController();

  @override
  w.Widget build(w.BuildContext context) {
    return w.FocusScope(
      key: const w.Key('desktop-focus-scope'),
      controller: _focus,
      child: w.Navigator(
        home: _DesktopShell(
          focusController: _focus,
          clock: widget.clock,
          tickInterval: widget.tickInterval,
        ),
      ),
    );
  }
}

typedef _WinRect = ({int x, int y, int w, int h});

class _DesktopShell extends w.StatefulWidget {
  _DesktopShell({
    required this.focusController,
    required this.clock,
    required this.tickInterval,
  });

  final w.FocusController focusController;
  final DateTime Function()? clock;
  final Duration tickInterval;

  @override
  w.State<_DesktopShell> createState() => _DesktopShellState();
}

class _DesktopShellState extends w.State<_DesktopShell> {
  static const List<String> _files = <String>[
    'README.md',
    'pubspec.yaml',
    'lib/main.dart',
    'test/desktop.dart',
  ];

  static const List<(String, String)> _windowDefs = <(String, String)>[
    ('logs', 'Logs'),
    ('notes', 'Notes'),
    ('files', 'Files'),
    ('settings', 'Settings'),
  ];

  late final w.TextEditingController _notesController = w.TextEditingController(
    text: 'Ship desktop demo',
  );

  final List<_WindowModel> _windows = <_WindowModel>[];
  final List<String> _zOrder = <String>[];
  final List<String> _logs = <String>[
    '[boot] desktop surface ready',
    '[log] window manager: 4 windows',
    '[log] taskbar clock online',
    '[log] drag title bars to move',
    '[log] F6 cycles open windows',
  ];

  w.FocusController get _focus => widget.focusController;

  String? _activeId;
  String? _selectedFile = _files.first;
  String _dialogResult = 'none';
  bool _dialogOpen = false;
  int _cols = 80;
  int _desktopRows = 23;
  late DateTime _now;
  int _logTick = 0;

  @override
  void initState() {
    super.initState();
    _now = _clockNow();
    _focus.addListener(_handleFocusChanged);
  }

  @override
  void dispose() {
    _focus.removeListener(_handleFocusChanged);
    _notesController.dispose();
    super.dispose();
  }

  @override
  tui.Cmd? handleInit() {
    if (widget.tickInterval <= Duration.zero) return null;
    return tui.every(widget.tickInterval, (_) => _ClockTick(_clockNow()));
  }

  DateTime _clockNow() => (widget.clock ?? DateTime.now)();

  String _formatClock(DateTime time) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
  }

  // ---------------------------------------------------------------------------
  // Input handling
  // ---------------------------------------------------------------------------

  @override
  tui.Cmd? handleIntercept(tui.Msg msg) {
    if (msg is! tui.KeyMsg) return null;
    final key = msg.key;
    if (key.isRelease) return null;
    if (key.type == KeyType.f10) return tui.Cmd.quit();
    if (_dialogOpen) return null;

    if (key.type == KeyType.f6) {
      _cycleWindows();
      return tui.Cmd.none();
    }
    if (key.alt) {
      switch (key.type) {
        case KeyType.left:
          _moveActive(-1, 0);
          return tui.Cmd.none();
        case KeyType.right:
          _moveActive(1, 0);
          return tui.Cmd.none();
        case KeyType.up:
          _moveActive(0, -1);
          return tui.Cmd.none();
        case KeyType.down:
          _moveActive(0, 1);
          return tui.Cmd.none();
        default:
          break;
      }
      if (key.type == KeyType.runes) {
        final ch = key.char?.toLowerCase();
        if (ch == 'w') {
          _closeActive();
          return tui.Cmd.none();
        }
        if (ch == 'm') {
          _minimizeActive();
          return tui.Cmd.none();
        }
      }
    }
    return null;
  }

  @override
  tui.Cmd? handleUpdate(tui.Msg msg) {
    if (msg is tui.HitTestMouseMsg) {
      if (_dialogOpen) return null;
      final event = msg.event;
      if (event.action == tui.MouseAction.press &&
          event.button == tui.MouseButton.left) {
        final hit = _topWindowAt(event.x, event.y);
        if (hit != null) {
          _activateWindow(hit.id);
          if (_windowForFocusId(_focus.focusedId) != hit.id) {
            _focus.requestFocus(_titleFocusId(hit.id));
          }
        }
      }
      return null;
    }
    if (msg is _ClockTick) {
      setState(() {
        _now = msg.time;
        _logTick++;
        _logs.add('[${_formatClock(msg.time)}] heartbeat $_logTick');
        if (_logs.length > 120) {
          _logs.removeRange(0, _logs.length - 120);
        }
      });
    }
    return null;
  }

  // ---------------------------------------------------------------------------
  // Window model helpers
  // ---------------------------------------------------------------------------

  void _initializeWindows(int cols, int rows) {
    _windows.clear();
    _zOrder.clear();
    for (final (id, title) in _windowDefs) {
      final rect = _initialRect(id, cols, rows);
      _windows.add(
        _WindowModel(
          id: id,
          title: title,
          x: rect.x,
          y: rect.y,
          width: rect.w,
          height: rect.h,
        ),
      );
    }
    // Paint order bottom -> top. Settings starts active/topmost so the
    // dialog flow button is immediately reachable.
    _zOrder.addAll(const <String>['logs', 'files', 'notes', 'settings']);
    _activeId = 'settings';
  }

  _WindowModel? _windowById(String id) {
    for (final win in _windows) {
      if (win.id == id) return win;
    }
    return null;
  }

  String? _windowForFocusId(String? focusId) {
    if (focusId == null) return null;
    for (final win in _windows) {
      if (focusId.startsWith('w:${win.id}:')) return win.id;
    }
    return null;
  }

  String _titleFocusId(String id) => 'w:$id:title';

  _WinRect _initialRect(String id, int cols, int rows) {
    final logsW = _clampInt((cols * 0.47).round(), 20, 64);
    final logsH = _clampInt((rows * 0.39).round(), 6, 13);
    final notesW = _clampInt((cols * 0.45).round(), 20, 56);
    final notesH = _clampInt((rows * 0.39).round(), 6, 12);
    final filesW = _clampInt((cols * 0.32).round(), 18, 44);
    final filesH = _clampInt((rows * 0.35).round(), 5, 11);
    final settingsW = _clampInt((cols * 0.42).round(), 20, 50);
    final settingsH = _clampInt((rows * 0.35).round(), 6, 11);

    return switch (id) {
      'logs' => _clampRectToScreen(1, 1, logsW, logsH, cols, rows),
      'notes' => _clampRectToScreen(
        (cols * 0.32).round(),
        (rows * 0.20).round(),
        notesW,
        notesH,
        cols,
        rows,
      ),
      'files' => _clampRectToScreen(
        2,
        rows - filesH - 2,
        filesW,
        filesH,
        cols,
        rows,
      ),
      _ => _clampRectToScreen(
        (cols * 0.52).round(),
        rows - settingsH - 2,
        settingsW,
        settingsH,
        cols,
        rows,
      ),
    };
  }

  _WinRect _clampedRect(_WindowModel win) => _clampRectToScreen(
    win.x,
    win.y,
    win.width,
    win.height,
    _cols,
    _desktopRows,
  );

  _WinRect _clampRectToScreen(int x, int y, int w, int h, int cols, int rows) {
    final cw = _clampInt(w, 1, math.max(1, cols));
    final ch = _clampInt(h, 1, math.max(1, rows));
    final cx = _clampInt(x, 0, math.max(0, cols - cw));
    final cy = _clampInt(y, 0, math.max(0, rows - ch));
    return (x: cx, y: cy, w: cw, h: ch);
  }

  int _clampInt(int value, int minValue, int maxValue) {
    if (maxValue < minValue) return minValue;
    if (value < minValue) return minValue;
    if (value > maxValue) return maxValue;
    return value;
  }

  _WindowModel? _topWindowAt(int x, int y) {
    for (final id in _zOrder.reversed) {
      final win = _windowById(id);
      if (win == null || !win.open || win.minimized) continue;
      final rect = _clampedRect(win);
      if (x >= rect.x &&
          x < rect.x + rect.w &&
          y >= rect.y &&
          y < rect.y + rect.h) {
        return win;
      }
    }
    return null;
  }

  String? _topmostOpenVisibleId() {
    for (final id in _zOrder.reversed) {
      final win = _windowById(id);
      if (win != null && win.open && !win.minimized) return win.id;
    }
    return null;
  }

  void _activateWindow(String id) {
    final win = _windowById(id);
    if (win == null || !win.open) return;
    final alreadyTop = _zOrder.isNotEmpty && _zOrder.last == id;
    if (_activeId == id && !win.minimized && alreadyTop) return;
    setState(() {
      win.minimized = false;
      _activeId = id;
      _zOrder.remove(id);
      _zOrder.add(id);
    });
  }

  void _focusWindow(String id) {
    final win = _windowById(id);
    if (win == null || !win.open) return;
    final wasMinimized = win.minimized;
    setState(() {
      win.minimized = false;
      _activeId = id;
      _zOrder.remove(id);
      _zOrder.add(id);
    });
    if (!wasMinimized) {
      _focus.requestFocus(_titleFocusId(id));
    } else {
      // The restored window mounts on the next rebuild; focus its title once
      // that focusable has registered.
      Future<void>.microtask(() {
        if (!mounted) return;
        _focus.requestFocus(_titleFocusId(id));
      });
    }
  }

  void _cycleWindows() {
    final open = _windows.where((win) => win.open).toList();
    if (open.isEmpty) return;
    final index = open.indexWhere((win) => win.id == _activeId);
    final next = open[(index + 1) % open.length];
    _focusWindow(next.id);
  }

  void _minimizeWindow(String id) {
    final win = _windowById(id);
    if (win == null || !win.open || win.minimized) return;
    final wasActive = _activeId == id;
    String? nextId;
    setState(() {
      win.minimized = true;
      _zOrder.remove(id);
      if (wasActive) {
        _activeId = _topmostOpenVisibleId();
        nextId = _activeId;
      }
    });
    if (wasActive) {
      if (nextId != null) {
        _focus.requestFocus(_titleFocusId(nextId!));
      } else {
        _focus.clearFocus();
      }
    }
  }

  void _closeWindow(String id) {
    final win = _windowById(id);
    if (win == null || !win.open) return;
    final wasActive = _activeId == id;
    String? nextId;
    setState(() {
      win.open = false;
      win.minimized = false;
      _zOrder.remove(id);
      if (wasActive) {
        _activeId = _topmostOpenVisibleId();
        nextId = _activeId;
      }
    });
    if (wasActive) {
      if (nextId != null) {
        _focus.requestFocus(_titleFocusId(nextId!));
      } else {
        _focus.clearFocus();
      }
    }
  }

  void _minimizeActive() {
    final id = _activeId;
    if (id != null) _minimizeWindow(id);
  }

  void _closeActive() {
    final id = _activeId;
    if (id != null) _closeWindow(id);
  }

  void _moveActive(int dx, int dy) {
    final id = _activeId;
    if (id == null) return;
    final win = _windowById(id);
    if (win == null || !win.open || win.minimized) return;
    _moveWindowBy(win, dx, dy);
  }

  void _moveWindowBy(_WindowModel win, int dx, int dy) {
    final rect = _clampedRect(win);
    final nextX = _clampInt(rect.x + dx, 0, math.max(0, _cols - rect.w));
    final nextY = _clampInt(rect.y + dy, 0, math.max(0, _desktopRows - rect.h));
    if (nextX == win.x &&
        nextY == win.y &&
        rect.w == win.width &&
        rect.h == win.height) {
      return;
    }
    setState(() {
      win.x = nextX;
      win.y = nextY;
      win.width = rect.w;
      win.height = rect.h;
    });
  }

  tui.Cmd? _onTitleDragStart(String id, w.DragStartDetails details) {
    final win = _windowById(id);
    if (win == null || !win.open) return null;
    final rect = _clampedRect(win);
    setState(() {
      win.x = rect.x;
      win.y = rect.y;
      win.width = rect.w;
      win.height = rect.h;
      win.minimized = false;
      _activeId = id;
      _zOrder.remove(id);
      _zOrder.add(id);
    });
    _focus.requestFocus(_titleFocusId(id));
    return null;
  }

  tui.Cmd? _onTitleDragUpdate(String id, w.DragUpdateDetails details) {
    final win = _windowById(id);
    if (win == null || !win.open) return null;
    final dx = details.delta.dx.round();
    final dy = details.delta.dy.round();
    if (dx == 0 && dy == 0) return null;
    _moveWindowBy(win, dx, dy);
    return null;
  }

  tui.Cmd? _onTitleDragEnd(String id, w.DragEndDetails details) => null;

  void _handleFocusChanged() {
    final owner = _windowForFocusId(_focus.focusedId);
    if (owner == null) return;
    final win = _windowById(owner);
    if (win == null || !win.open || win.minimized) return;
    final alreadyRaised =
        _activeId == owner && _zOrder.isNotEmpty && _zOrder.last == owner;
    if (alreadyRaised) return;
    if (!mounted) return;
    setState(() {
      _activeId = owner;
      _zOrder.remove(owner);
      _zOrder.add(owner);
    });
  }

  // ---------------------------------------------------------------------------
  // Settings dialog flow
  // ---------------------------------------------------------------------------

  Future<void> _openResetDialog() async {
    if (_dialogOpen) return;
    _dialogOpen = true;
    final result = await w.Dialog.show<bool>(
      context,
      width: math.min(46, math.max(20, _cols - 4)),
      titleBuilder: (ctx) => w.Text(
        'Reset desktop layout?',
        style: w.ThemeScope.of(ctx).titleMedium,
      ),
      contentBuilder: (ctx) => w.Text(
        'Restore initial window positions and unminimize open windows.',
        style: w.ThemeScope.of(ctx).bodyMedium,
      ),
      actionsBuilder: (ctx) => <w.Widget>[
        w.Button(
          label: 'Cancel',
          variant: w.ButtonVariant.outline,
          focusId: 'dialog:cancel',
          focusController: _focus,
          onPressed: () {
            w.Navigator.of(ctx).pop(false);
            return null;
          },
        ),
        w.Button(
          label: 'Confirm',
          variant: w.ButtonVariant.danger,
          focusId: 'dialog:confirm',
          focusController: _focus,
          autofocus: true,
          onPressed: () {
            w.Navigator.of(ctx).pop(true);
            return null;
          },
        ),
      ],
    );
    if (!mounted) return;
    _dialogOpen = false;
    setState(() {
      _dialogResult = switch (result) {
        true => 'confirmed',
        false => 'cancelled',
        null => 'dismissed',
      };
      if (result == true) {
        _applyResetLayout(_cols, _desktopRows);
      }
    });
  }

  void _applyResetLayout(int cols, int rows) {
    for (final win in _windows) {
      if (!win.open) continue;
      final rect = _initialRect(win.id, cols, rows);
      win.x = rect.x;
      win.y = rect.y;
      win.width = rect.w;
      win.height = rect.h;
      win.minimized = false;
    }
    _zOrder
      ..clear()
      ..addAll(
        const <String>[
          'logs',
          'files',
          'notes',
          'settings',
        ].where((id) => _windowById(id)?.open ?? false),
      );
    if (_activeId != null && (_windowById(_activeId!)?.open ?? false)) {
      _zOrder.remove(_activeId);
      _zOrder.add(_activeId!);
    } else {
      _activeId = _topmostOpenVisibleId();
    }
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  w.Widget build(w.BuildContext context) {
    final theme = w.ThemeScope.of(context);
    final media = w.MediaQuery.of(context);
    final hasSize =
        media.size.width.isFinite &&
        media.size.width > 0 &&
        media.size.height.isFinite &&
        media.size.height > 0;
    final cols = hasSize ? media.size.width.round() : 80;
    final rows = hasSize ? media.size.height.round() : 24;
    final desktopRows = math.max(1, rows - 1);

    _cols = cols;
    _desktopRows = desktopRows;
    if (_windows.isEmpty && hasSize) {
      _initializeWindows(cols, desktopRows);
    }

    final windowWidgets = <w.Widget>[];
    for (final id in _zOrder) {
      final win = _windowById(id);
      if (win == null || !win.open || win.minimized) continue;
      windowWidgets.add(_buildWindow(win, theme));
    }

    return w.Container(
      width: cols,
      height: rows,
      color: theme.background,
      child: w.Stack(
        width: cols,
        height: rows,
        children: <w.Widget>[
          w.Positioned(
            left: 0,
            top: 0,
            child: _Wallpaper(width: cols, height: desktopRows),
          ),
          ...windowWidgets,
          w.Positioned(
            left: 0,
            top: desktopRows,
            child: _buildTaskbar(theme, cols),
          ),
        ],
      ),
    );
  }

  w.Widget _buildWindow(_WindowModel win, w.Theme theme) {
    final rect = _clampedRect(win);
    final active = _activeId == win.id;
    final border = active ? Border.thick : Border.normal;
    final borderColor = active ? theme.primary : theme.border;
    final titleBg = active
        ? theme.primary
        : (theme.surfaceVariant ?? theme.surface);
    final titleFg = active ? theme.onPrimary : theme.onSurface;
    final chromeStyle = theme.labelSmall.copy()..foreground(titleFg);
    final titleStyle = theme.labelMedium.copy()..foreground(titleFg);
    if (active) titleStyle.bold();

    final innerW = math.max(1, rect.w - 2);
    final innerH = math.max(1, rect.h - 2);
    final contentW = math.max(1, innerW - 2);
    final contentH = math.max(1, innerH - 1);

    return w.Positioned(
      key: w.Key('window-${win.id}'),
      left: rect.x,
      top: rect.y,
      child: w.Container(
        width: rect.w,
        height: rect.h,
        foreground: borderColor,
        decoration: w.BoxDecoration(color: theme.surface, border: border),
        child: w.Column(
          mainAxisSize: w.MainAxisSize.max,
          crossAxisAlignment: w.CrossAxisAlignment.stretch,
          children: <w.Widget>[
            w.Container(
              height: 1,
              color: titleBg,
              child: w.Row(
                mainAxisSize: w.MainAxisSize.max,
                crossAxisAlignment: w.CrossAxisAlignment.center,
                children: <w.Widget>[
                  w.Expanded(
                    child: w.GestureDetector(
                      key: w.Key('w:${win.id}:title'),
                      onDragStart: (details) =>
                          _onTitleDragStart(win.id, details),
                      onDragUpdate: (details) =>
                          _onTitleDragUpdate(win.id, details),
                      onDragEnd: (details) => _onTitleDragEnd(win.id, details),
                      child: w.Text(
                        '${active ? '●' : '○'} ${win.title}',
                        style: titleStyle,
                        softWrap: false,
                        overflow: w.TextOverflow.clip,
                      ),
                    ),
                  ),
                  _ChromeButton(
                    key: w.Key('min-${win.id}'),
                    label: ' _ ',
                    focusId: 'w:${win.id}:min',
                    controller: _focus,
                    onActivate: () => _minimizeWindow(win.id),
                    style: chromeStyle,
                  ),
                  _ChromeButton(
                    key: w.Key('close-${win.id}'),
                    label: ' × ',
                    focusId: 'w:${win.id}:close',
                    controller: _focus,
                    onActivate: () => _closeWindow(win.id),
                    style: chromeStyle,
                  ),
                ],
              ),
            ),
            w.Expanded(
              child: w.Container(
                padding: const w.EdgeInsets.symmetric(horizontal: 1),
                child: w.ClipRect(
                  width: contentW,
                  height: contentH,
                  child: _buildWindowContent(win.id, contentW, contentH, theme),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  w.Widget _buildWindowContent(
    String id,
    int width,
    int height,
    w.Theme theme,
  ) {
    final hint = theme.labelSmall.copy()..foreground(theme.muted);
    switch (id) {
      case 'logs':
        final style = theme.labelSmall.copy()..foreground(theme.onSurface);
        final start = math.max(0, _logs.length - height);
        final lines = _logs.sublist(start);
        return w.Column(
          mainAxisSize: w.MainAxisSize.min,
          crossAxisAlignment: w.CrossAxisAlignment.start,
          children: <w.Widget>[
            for (final line in lines)
              w.Text(
                line,
                style: style,
                softWrap: false,
                overflow: w.TextOverflow.clip,
              ),
          ],
        );
      case 'notes':
        return w.Column(
          mainAxisSize: w.MainAxisSize.min,
          crossAxisAlignment: w.CrossAxisAlignment.start,
          children: <w.Widget>[
            w.TextField(
              key: const w.Key('notes-field'),
              controller: _notesController,
              focusController: _focus,
              focusId: 'w:notes:field',
              prompt: 'note > ',
              placeholder: 'Type a note',
              width: math.max(4, width),
              onChanged: (_) => setState(() {}),
            ),
            if (height >= 2)
              w.Text(
                'chars: ${_notesController.text.length}',
                style: hint,
                softWrap: false,
                overflow: w.TextOverflow.clip,
              ),
          ],
        );
      case 'files':
        return w.NavigationList<String>(
          key: const w.Key('files-list'),
          items: _files,
          value: _selectedFile,
          labelOf: (file) => file,
          focusController: _focus,
          focusId: 'w:files:list',
          pageSize: math.max(1, math.min(_files.length, height)),
          onChanged: (file) {
            setState(() {
              _selectedFile = file;
            });
            return null;
          },
        );
      case 'settings':
        final children = <w.Widget>[];
        if (height >= 2) {
          children.add(
            w.Text(
              'Desktop settings',
              style: hint,
              softWrap: false,
              overflow: w.TextOverflow.clip,
            ),
          );
        }
        children.add(
          w.Button(
            key: const w.Key('settings-reset'),
            label: 'Reset layout',
            size: w.ButtonSize.small,
            focusController: _focus,
            focusId: 'w:settings:reset',
            onPressed: () {
              _openResetDialog();
              return null;
            },
          ),
        );
        if (height >= 3) {
          children.add(
            w.Text(
              'Dialog: $_dialogResult',
              style: hint,
              softWrap: false,
              overflow: w.TextOverflow.clip,
            ),
          );
        }
        return w.Column(
          mainAxisSize: w.MainAxisSize.min,
          crossAxisAlignment: w.CrossAxisAlignment.start,
          children: children,
        );
    }
    return w.Container();
  }

  w.Widget _buildTaskbar(w.Theme theme, int cols) {
    final openWindows = _windows.where((win) => win.open).toList();
    final taskbarBg = theme.surfaceVariant ?? theme.surface;
    final textStyle = theme.labelSmall.copy()..foreground(theme.onSurface);
    final launcher = _ChromeButton(
      key: const w.Key('task-launcher'),
      label: cols >= 64 ? ' ▣ Windows ' : '▣',
      focusId: 'task:launcher',
      controller: _focus,
      onActivate: _cycleWindows,
      style: textStyle,
    );

    return w.Container(
      width: cols,
      height: 1,
      color: taskbarBg,
      child: w.Row(
        mainAxisSize: w.MainAxisSize.max,
        crossAxisAlignment: w.CrossAxisAlignment.center,
        children: <w.Widget>[
          launcher,
          for (final win in openWindows) _buildTaskButton(win, theme, cols),
          w.Expanded(child: w.Container(height: 1)),
          w.Container(
            padding: const w.EdgeInsets.only(left: 1, right: 1),
            alignment: w.Alignment.centerRight,
            child: w.Text(
              _formatClock(_now),
              style: textStyle,
              softWrap: false,
            ),
          ),
        ],
      ),
    );
  }

  w.Widget _buildTaskButton(_WindowModel win, w.Theme theme, int cols) {
    final active = _activeId == win.id;
    final style = theme.labelSmall.copy()
      ..foreground(active ? theme.onPrimary : theme.onSurface);
    if (win.minimized) style.dim();
    if (active) style.bold();
    return _ChromeButton(
      key: w.Key('task-${win.id}'),
      label: _taskbarLabel(win, cols),
      focusId: 'task:${win.id}',
      controller: _focus,
      onActivate: () => _focusWindow(win.id),
      style: style,
      background: active ? theme.primary : null,
    );
  }

  String _taskbarLabel(_WindowModel win, int cols) {
    if (cols >= 64) {
      return win.minimized ? ' [${win.title}] ' : ' ${win.title} ';
    }
    final initial = win.title.isEmpty ? '?' : win.title.substring(0, 1);
    return win.minimized ? '[$initial]' : ' $initial ';
  }
}

class _WindowModel {
  _WindowModel({
    required this.id,
    required this.title,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  final String id;
  final String title;
  int x;
  int y;
  int width;
  int height;
  bool minimized = false;
  bool open = true;
}

class _ClockTick extends tui.Msg {
  const _ClockTick(this.time);

  final DateTime time;
}

class _ChromeButton extends w.StatefulWidget {
  _ChromeButton({
    required this.label,
    required this.focusId,
    required this.controller,
    required this.onActivate,
    required this.style,
    this.background,
    super.key,
  });

  final String label;
  final String focusId;
  final w.FocusController controller;
  final void Function() onActivate;
  final Style style;
  final Color? background;

  @override
  w.State<_ChromeButton> createState() => _ChromeButtonState();
}

class _ChromeButtonState extends w.State<_ChromeButton> {
  bool _focused = false;

  tui.Cmd? _handleKey(tui.KeyMsg msg) {
    if (msg.key.isRelease) return null;
    final key = msg.key;
    if (key.type == KeyType.enter ||
        key.type == KeyType.space ||
        key.char == ' ') {
      widget.onActivate();
      return tui.Cmd.none();
    }
    return null;
  }

  @override
  w.Widget build(w.BuildContext context) {
    final style = widget.style.copy();
    if (_focused) style.reverse();
    w.Widget result = w.GestureDetector(
      onTap: () {
        widget.onActivate();
        return null;
      },
      child: w.Text(widget.label, style: style, softWrap: false),
    );
    result = w.Focusable(
      controller: widget.controller,
      focusId: widget.focusId,
      onKey: _handleKey,
      onFocusChange: (focused) {
        if (mounted) setState(() => _focused = focused);
      },
      child: result,
    );
    if (widget.background != null) {
      result = w.Container(color: widget.background, child: result);
    }
    return result;
  }
}

class _Wallpaper extends w.StatelessWidget {
  _Wallpaper({required this.width, required this.height});

  final int width;
  final int height;

  @override
  w.Widget build(w.BuildContext context) {
    final theme = w.ThemeScope.of(context);
    final primary = Style().foreground(theme.border);
    final accent = Style().foreground(theme.muted);
    final rows = <w.Widget>[];
    for (var y = 0; y < height; y++) {
      final line = StringBuffer();
      for (var x = 0; x < width; x++) {
        final v = (x * 3 + y * 5) % 29;
        if (v == 0) {
          line.write('◆');
        } else if (v < 3) {
          line.write('·');
        } else if (v < 6) {
          line.write('░');
        } else {
          line.write(' ');
        }
      }
      rows.add(
        w.Text(
          line.toString(),
          style: y.isEven ? primary : accent,
          softWrap: false,
          overflow: w.TextOverflow.clip,
        ),
      );
    }
    return w.Container(
      width: width,
      height: height,
      decoration: w.BoxDecoration(
        gradient: w.Gradient(<Color>[
          theme.surfaceVariant ?? theme.surface,
          theme.background,
        ]),
      ),
      child: w.Column(
        mainAxisSize: w.MainAxisSize.min,
        crossAxisAlignment: w.CrossAxisAlignment.start,
        children: rows,
      ),
    );
  }
}
