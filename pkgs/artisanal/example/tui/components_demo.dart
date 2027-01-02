// Five linked components on one screen — a project list, environment
// tabs, a filter field, a deployments table, and an action dialog —
// drawn as styled text rows in a single TEA model. Left idle for a
// few seconds, it replays a short keyboard demo of itself.
import 'dart:math' as math;

import 'package:artisanal/style.dart';
import 'package:artisanal/tui.dart';

/// Runtime settings shared by terminal and browser sessions.
List<ProgramOption> programOptions() => [
  .fullScreen(),
  .mouseCellMotion(),
  .fps(30),
];

/// Five components on one screen, each changing what the others show:
/// projects, environments, a filter, a deployments table, and a dialog.
///
/// Run with:
///
/// ```sh
/// dart run pkgs/artisanal/example/tui/components_demo.dart
/// ```
///
/// Controls: `tab`/`shift+tab` move focus · `↑`/`↓` (or `j`/`k`) choose
/// in the projects or deployments pane · `←`/`→` (or `h`/`l`) choose the
/// environment tab · type in the filter pane to narrow the table
/// (`backspace` edits) · `enter` opens a deployment · in the dialog,
/// `↑`/`↓` pick an action, `enter` runs it, `esc` closes it · click a
/// pane to focus or select · `q` quits (outside the filter).
Future<void> main() async {
  await runProgram(ComponentsDemoModel(), options: programOptions());
}

/// Focusable panes, in tab order (dialog actions trap focus while open).
enum ComponentsFocus { projects, environments, filter, deployments, actions }

/// One deployment row.
final class ComponentsDeployment {
  /// Creates a deployment.
  const ComponentsDeployment({
    required this.id,
    required this.project,
    required this.environment,
    required this.branch,
    required this.status,
    required this.age,
  });

  /// Short hex build id.
  final String id;

  /// Owning project.
  final String project;

  /// `production` or `preview`.
  final String environment;

  /// Branch name (`main` in production).
  final String branch;

  /// Ready / Building / Error.
  final String status;

  /// Age label such as `8s` or `1d`.
  final String age;
}

/// Projects and their own branches, in list order.
const Map<String, List<String>> componentsBranches = <String, List<String>>{
  'storefront': [
    'fix/cart-total',
    'feat/search',
    'fix/locale',
    'feat/wishlist',
    'fix/images',
  ],
  'docs': ['fix/typos', 'feat/guides', 'fix/sidebar', 'feat/versions'],
  'checkout': [
    'fix/tax-rounding',
    'feat/wallets',
    'fix/retries',
    'feat/coupons',
    'fix/address',
  ],
  'search': ['feat/synonyms', 'fix/ranking', 'feat/filters'],
  'billing': ['fix/invoices', 'feat/receipts', 'fix/proration', 'feat/usage'],
  'dashboard': ['feat/charts', 'fix/date-range', 'feat/export'],
  'auth': ['fix/session-expiry', 'feat/passkeys', 'fix/redirect'],
  'images': ['feat/avif', 'fix/cache-headers', 'feat/blur'],
  'status': ['feat/incidents', 'fix/uptime-graph'],
};

const List<String> _sharedBranches = <String>[
  'chore/deps',
  'feat/dark-mode',
  'fix/flaky-test',
  'feat/api-keys',
  'fix/timeouts',
];

/// The same deployments on every run (seeded generator).
List<ComponentsDeployment> buildComponentsDeployments() {
  const statuses = <String>['Ready', 'Ready', 'Ready', 'Error', 'Ready'];
  const ages = <String>['8s', '2m', '14m', '40m', '1h', '3h', '6h', '1d', '2d'];
  var seed = 41;
  int random() {
    seed = (seed * 1664525 + 1013904223) & 0xFFFFFFFF;
    return seed;
  }

  final deployments = <ComponentsDeployment>[];
  for (final entry in componentsBranches.entries) {
    final names = <String>[...entry.value, ..._sharedBranches];
    for (final environment in const <String>['production', 'preview']) {
      final count = environment == 'production' ? 10 : names.length;
      for (var index = 0; index < count; index++) {
        final building = index == 0 && environment == 'preview';
        deployments.add(
          ComponentsDeployment(
            id: random().toRadixString(16).padLeft(8, '0').substring(0, 7),
            project: entry.key,
            environment: environment,
            branch: environment == 'production'
                ? 'main'
                : (index < names.length ? names[index] : 'main'),
            status: building
                ? 'Building'
                : statuses[random() % statuses.length],
            age:
                ages[math.min(
                  ages.length - 1,
                  index + (building ? 0 : 1) + (random() % 2),
                )],
          ),
        );
      }
    }
  }
  return deployments;
}

/// One step of the idle auto-demo: wait, focus a pane, press keys.
final class _ScriptStep {
  const _ScriptStep(this.waitMs, this.part, this.keys);
  final int waitMs;
  final String part;
  final List<String> keys;
}

const List<_ScriptStep> _script = <_ScriptStep>[
  _ScriptStep(1400, 'projects', ['down']),
  _ScriptStep(900, 'projects', ['down']),
  _ScriptStep(1100, 'environments', ['right']),
  _ScriptStep(1100, 'filter', ['f']),
  _ScriptStep(140, 'filter', ['i']),
  _ScriptStep(140, 'filter', ['x']),
  _ScriptStep(1300, 'deployments', ['down']),
  _ScriptStep(800, 'deployments', ['enter']),
  _ScriptStep(1300, '', ['down']),
  _ScriptStep(900, '', ['enter']),
  _ScriptStep(1800, 'filter', ['backspace', 'backspace', 'backspace']),
  _ScriptStep(900, 'environments', ['left']),
  _ScriptStep(900, 'projects', ['up', 'up']),
];

const int _idleRestartMs = 8000;

/// TEA model for the five-component screen.
final class ComponentsDemoModel implements Model, FrameTickModel {
  /// Creates the demo with the deterministic deployment catalog.
  ComponentsDemoModel({List<ComponentsDeployment>? deployments})
    : deployments = deployments ?? buildComponentsDeployments();

  /// All deployments (both environments, every project).
  final List<ComponentsDeployment> deployments;

  /// Selected project (listbox value).
  String project = 'storefront';

  /// Selected environment tab value.
  String environment = 'production';

  /// Filter text.
  String query = '';

  /// Highlighted deployment id, or `null` before any highlight.
  String? rowId;

  /// Open deployment id for the dialog, or `null` when closed.
  String? openId;

  /// Highlighted dialog action value.
  String action = 'Promoted';

  /// Last completed action message.
  String? doneMessage;

  /// Focused pane.
  ComponentsFocus focus = ComponentsFocus.projects;

  int _width = 80;
  int _height = 24;
  Duration _elapsed = Duration.zero;
  Duration _doneAt = Duration.zero;
  Duration _idle = Duration.zero;
  Duration _scriptWait = Duration.zero;
  int _scriptIndex = -1;
  bool _scripted = false;

  /// Project names in list order.
  List<String> get projects => componentsBranches.keys.toList(growable: false);

  /// Deployments matching project, environment, and filter.
  List<ComponentsDeployment> get shownDeployments {
    final q = query.toLowerCase();
    return <ComponentsDeployment>[
      for (final one in deployments)
        if (one.project == project &&
            one.environment == environment &&
            (one.branch.toLowerCase().contains(q) ||
                one.status.toLowerCase().contains(q)))
          one,
    ];
  }

  /// Deployment the dialog is open on, if any.
  ComponentsDeployment? get opened {
    for (final one in deployments) {
      if (one.id == openId) return one;
    }
    return null;
  }

  bool get _dialogOpen => opened != null;
  bool get _narrow => _width < 46;
  int get _leftWidth => _narrow ? 12 : 14;
  int get _gap => _narrow ? 1 : 2;
  int get _rightWidth => math.max(1, _width - _leftWidth - _gap);

  @override
  bool get wantsFrameTicks => true;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case InterruptMsg():
        return (this, Cmd.quit());
      case WindowSizeMsg(:final width, :final height):
        _width = width;
        _height = height;
      case FrameTickMsg(:final delta):
        _elapsed += delta;
        _idle += delta;
        _runScriptTick(delta);
      case MouseMsg(action: MouseAction.press, :final x, :final y):
        _touch();
        _handleClick(x, y);
      case KeyMsg(key: final key) when !key.isRelease:
        if (_handleKey(key)) return (this, Cmd.quit());
      case _:
        break;
    }
    return (this, null);
  }

  void _touch() {
    _idle = Duration.zero;
    _scriptIndex = -1;
    _scriptWait = Duration.zero;
  }

  bool _handleKey(Key key) {
    if (!_scripted) _touch();
    if (_isCtrlC(key)) return true;

    if (_dialogOpen) {
      if (key.type == KeyType.escape) {
        openId = null;
      } else if (key.type == KeyType.up || _isPlainRune(key, 0x6b)) {
        _moveAction(-1);
      } else if (key.type == KeyType.down || _isPlainRune(key, 0x6a)) {
        _moveAction(1);
      } else if (key.type == KeyType.enter) {
        final open = opened;
        if (open != null) {
          doneMessage = '$action ${open.id}';
          _doneAt = _elapsed;
          openId = null;
          focus = ComponentsFocus.deployments;
        }
      }
      return false;
    }

    if (key.type == KeyType.tab) {
      _cycleFocus(key.shift ? -1 : 1);
      return false;
    }
    if (focus != ComponentsFocus.filter && _isPlainRune(key, 0x71)) {
      return true; // q quits outside the filter
    }

    switch (focus) {
      case ComponentsFocus.projects:
        if (key.type == KeyType.up || _isPlainRune(key, 0x6b)) {
          _moveProject(-1);
        } else if (key.type == KeyType.down || _isPlainRune(key, 0x6a)) {
          _moveProject(1);
        }
      case ComponentsFocus.environments:
        if (key.type == KeyType.left || _isPlainRune(key, 0x68)) {
          _moveEnvironment(-1);
        } else if (key.type == KeyType.right || _isPlainRune(key, 0x6c)) {
          _moveEnvironment(1);
        }
      case ComponentsFocus.filter:
        if (key.type == KeyType.backspace) {
          if (query.isNotEmpty) {
            query = String.fromCharCodes(query.runes.toList()..removeLast());
            rowId = null;
          }
        } else if (key.type == KeyType.runes &&
            !key.ctrl &&
            !key.alt &&
            key.runes.every((r) => r >= 0x20)) {
          query += String.fromCharCodes(key.runes);
          rowId = null;
        } else if (key.type == KeyType.space) {
          query += ' ';
          rowId = null;
        }
      case ComponentsFocus.deployments:
        if (key.type == KeyType.up || _isPlainRune(key, 0x6b)) {
          _moveRow(-1);
        } else if (key.type == KeyType.down || _isPlainRune(key, 0x6a)) {
          _moveRow(1);
        } else if (key.type == KeyType.enter) {
          final shown = shownDeployments;
          final target = rowId ?? (shown.isEmpty ? null : shown.first.id);
          if (target != null) {
            openId = target;
            action = 'Promoted';
            focus = ComponentsFocus.actions;
          }
        }
      case ComponentsFocus.actions:
        break; // handled by the dialog branch above
    }
    return false;
  }

  void _cycleFocus(int delta) {
    const order = <ComponentsFocus>[
      ComponentsFocus.projects,
      ComponentsFocus.environments,
      ComponentsFocus.filter,
      ComponentsFocus.deployments,
    ];
    final current = order.indexOf(
      focus == ComponentsFocus.actions ? ComponentsFocus.deployments : focus,
    );
    final next =
        ((current + delta) % order.length + order.length) % order.length;
    focus = order[next];
  }

  void _moveProject(int delta) {
    final names = projects;
    final index = names.indexOf(project).clamp(0, names.length - 1);
    project = names[(index + delta).clamp(0, names.length - 1)];
    rowId = null;
  }

  void _moveEnvironment(int delta) {
    const values = <String>['production', 'preview'];
    final index = values.indexOf(environment).clamp(0, values.length - 1);
    environment = values[(index + delta).clamp(0, values.length - 1)];
    rowId = null;
  }

  void _moveRow(int delta) {
    final shown = shownDeployments;
    if (shown.isEmpty) return;
    var index = shown.indexWhere((one) => one.id == rowId);
    if (index < 0) index = 0;
    index = (index + delta).clamp(0, shown.length - 1);
    rowId = shown[index].id;
  }

  void _moveAction(int delta) {
    const values = <String>['Promoted', 'Redeployed', 'Rolled back to'];
    final index = values.indexOf(action).clamp(0, values.length - 1);
    action = values[(index + delta).clamp(0, values.length - 1)];
  }

  void _handleClick(int x, int y) {
    if (_dialogOpen) return;
    if (x < _leftWidth) {
      focus = ComponentsFocus.projects;
      final names = projects;
      final index = (y - 2).clamp(0, names.length - 1);
      if (index >= 0 && y >= 2) {
        project = names[index];
        rowId = null;
      }
      return;
    }
    if (y == 0) {
      focus = ComponentsFocus.environments;
      final previewStart = _leftWidth + _gap + ' Production  '.length;
      environment = x < previewStart ? 'production' : 'preview';
      rowId = null;
    } else if (y == 2) {
      focus = ComponentsFocus.filter;
    } else if (y >= 4) {
      focus = ComponentsFocus.deployments;
      final shown = shownDeployments;
      final index = y - 5;
      if (index >= 0 && index < shown.length) rowId = shown[index].id;
    }
  }

  // ── Idle auto-demo script ──────────────────────────────────────────

  void _runScriptTick(Duration delta) {
    if (_idle < const Duration(milliseconds: _idleRestartMs)) return;
    if (_scriptIndex < 0) {
      project = 'storefront';
      environment = 'production';
      query = '';
      rowId = null;
      openId = null;
      focus = ComponentsFocus.projects;
      _scriptIndex = 0;
      _scriptWait = Duration.zero;
      _idle = Duration.zero;
      return;
    }
    _scriptWait += delta;
    final step = _script[_scriptIndex];
    if (_scriptWait < Duration(milliseconds: step.waitMs)) return;
    _scriptWait = Duration.zero;
    _scripted = true;
    _focusPart(step.part);
    for (final name in step.keys) {
      _handleKey(_keyNamed(name));
    }
    _idle = Duration.zero;
    _scripted = false;
    _scriptIndex = (_scriptIndex + 1) % _script.length;
  }

  Key _keyNamed(String name) => switch (name) {
    'down' => const Key(KeyType.down),
    'up' => const Key(KeyType.up),
    'left' => const Key(KeyType.left),
    'right' => const Key(KeyType.right),
    'enter' => const Key(KeyType.enter),
    'backspace' => const Key(KeyType.backspace),
    _ => Key(KeyType.runes, runes: name.runes.toList()),
  };

  void _focusPart(String part) {
    final target = switch (part) {
      'projects' => ComponentsFocus.projects,
      'environments' => ComponentsFocus.environments,
      'filter' => ComponentsFocus.filter,
      'deployments' => ComponentsFocus.deployments,
      _ => null,
    };
    if (target == null || _dialogOpen) return;
    for (var tries = 0; tries < 4 && focus != target; tries++) {
      _handleKey(const Key(KeyType.tab));
    }
  }

  // ── View ───────────────────────────────────────────────────────────

  @override
  String view() {
    final height = math.max(1, _height);
    final width = math.max(1, _width);
    final muted = Style().foreground(Colors.muted);
    final blue = Style().foreground(const BasicColor('#3291ff')).bold();
    final tint = Style().background(const BasicColor('#1f1f1f'));

    bool focused(ComponentsFocus pane) => focus == pane;

    final lines = List<String>.filled(height, '');
    String row(int y, String left, String right) => y < 0 || y >= height
        ? ''
        : _fit('${_padVisible(left, _leftWidth)}${' ' * _gap}$right', width);

    // Projects header + tabs.
    lines[0] = row(
      0,
      ' ${focused(ComponentsFocus.projects) ? blue.render('Projects') : muted.render('Projects')}',
      _tabs(),
    );
    lines[1] = height > 1
        ? muted.render('─' * _leftWidth + ' ' * _gap + '─' * _rightWidth)
        : '';
    // Project listbox.
    final names = projects;
    final leftByRow = <int, String>{};
    for (var i = 0; i < names.length && i + 2 < height; i++) {
      final selected = names[i] == project;
      final label =
          '${focused(ComponentsFocus.projects) && selected ? '›' : ' '} ${names[i]}';
      final left = selected ? tint.render(_fitPlain(label, _leftWidth)) : label;
      leftByRow[i + 2] = left;
      lines[i + 2] = row(
        i + 2,
        left,
        i == 0 ? _filterRow(focused(ComponentsFocus.filter)) : '',
      );
    }
    // Table header (row 4) and rows.
    final shown = shownDeployments;
    final wide = _rightWidth >= 34;
    if (height > 4) {
      final header = wide
          ? '${'Build'.padRight(8)}${'Branch'.padRight(_rightWidth - 25)}${'Status'.padRight(12)}${'Age'.padLeft(4)}'
          : '${'Branch'.padRight(math.max(1, _rightWidth - 13))}${'Status'.padRight(12)}';
      lines[4] = row(
        4,
        leftByRow[4] ?? '',
        ' ${_fitPlain(blue.render(header), _rightWidth - 1)}',
      );
    }
    if (shown.isEmpty && height > 5) {
      lines[5] = row(
        5,
        leftByRow[5] ?? '',
        muted.render(' No deployments match.'),
      );
    }
    for (var i = 0; i < shown.length && i + 5 < height; i++) {
      final one = shown[i];
      final current = one.id == rowId;
      final statusText =
          '${_statusStyle(one.status).render('●')} ${one.status.padRight(10)}';
      final cells = wide
          ? '${one.id.padRight(8)}${one.branch.padRight(_rightWidth - 25)}$statusText${one.age.padLeft(4)}'
          : '${one.branch.padRight(math.max(1, _rightWidth - 13))}$statusText';
      final segment = ' $cells';
      lines[i + 5] = row(
        i + 5,
        leftByRow[i + 5] ?? '',
        current ? tint.render(_fitPlain(segment, _rightWidth)) : segment,
      );
    }

    // Footer: fresh done message, else the keys hint.
    final footerY = height - 1;
    final done = doneMessage;
    if (done != null && _elapsed - _doneAt < const Duration(seconds: 4)) {
      lines[footerY] =
          '${Style().foreground(const BasicColor('#3ecf8e')).bold().render('✓ ')}'
          '${_fitPlain(done, width - 2)}';
    } else {
      lines[footerY] = muted.render(
        _fitPlain(
          _narrow
              ? ' tab moves · enter opens'
              : ' tab moves · ←→ ↑↓ choose · enter opens · q quits',
          width,
        ),
      );
    }

    if (_dialogOpen) {
      final boxWidth = math.min(36, width - 2);
      final boxed = Style()
          .border(Border.rounded)
          .borderForeground(Colors.muted)
          .width(boxWidth - 2)
          .render(_dialogLines(opened!).join('\n'))
          .split('\n');
      final startX = math.max(0, (width - boxWidth) ~/ 2);
      final startY = math.max(0, (height - boxed.length) ~/ 2);
      for (var i = 0; i < boxed.length && startY + i < height; i++) {
        lines[startY + i] = '${' ' * startX}${boxed[i]}';
      }
    }
    return lines.join('\n');
  }

  String _tabs() {
    final selected = Style()
        .foreground(const BasicColor('#ffffff'))
        .background(const BasicColor('#1f1f1f'))
        .bold();
    final idle = Style().foreground(Colors.muted);
    String label(String value, String text) =>
        (value == environment ? selected : idle).render(' $text ');
    return '${label('production', 'Production')} ${label('preview', 'Preview')}';
  }

  String _filterRow(bool focusedPane) {
    final muted = Style().foreground(Colors.muted);
    final text = query.isNotEmpty
        ? query
        : (_narrow ? 'Filter' : 'Filter by branch or status');
    final shown = query.isEmpty ? muted.render(text) : text;
    final cursor = focusedPane ? '▌' : '';
    return '/ $shown$cursor';
  }

  Style _statusStyle(String status) => Style().foreground(switch (status) {
    'Ready' => const BasicColor('#3ecf8e'),
    'Building' => const BasicColor('#f5a623'),
    _ => const BasicColor('#ff6166'),
  });

  List<String> _dialogLines(ComponentsDeployment open) {
    final muted = Style().foreground(Colors.muted);
    final selected = Style()
        .foreground(const BasicColor('#ffffff'))
        .background(const BasicColor('#1f1f1f'))
        .bold();
    const actions = <String>['Promoted', 'Redeployed', 'Rolled back to'];
    const labels = <String, String>{
      'Promoted': 'Promote to production',
      'Redeployed': 'Redeploy',
      'Rolled back to': 'Roll back to this',
    };
    final statusLine =
        '${_statusStyle(open.status).render('●')} ${open.status}'
        '${muted.render(' · ${open.branch} · ${open.age} ago')}';
    return <String>[
      '${open.id} $statusLine',
      '',
      for (final value in actions)
        value == action
            ? selected.render(' ${labels[value]} ')
            : ' ${labels[value]}',
      muted.render('enter runs · esc closes'),
    ];
  }

  String _fit(String text, int width) => Style().maxWidth(width).render(text);

  String _padVisible(String text, int width) {
    final visible = Style.visibleLength(text);
    return visible >= width ? text : '$text${' ' * (width - visible)}';
  }

  /// Truncates by visible width without styling side effects.
  String _fitPlain(String text, int width) {
    if (width <= 0) return '';
    final clipped = Style().maxWidth(width).render(text);
    return clipped;
  }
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
