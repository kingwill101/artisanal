import 'package:artisanal/bubbles.dart' as b;
import 'package:artisanal/tui.dart' as runtime;
import 'package:artisanal/tui.dart' show TuiTrace;
import 'package:artisanal/style.dart';
import 'package:artisanal_widgets/widgets.dart' as tui;

import '_editor_demo_theme.dart' as demo_theme;

import 'package:artisanal/runtime.dart'
    show KeyBinding, KeyMap, ZoneInBoundsMsg;

const List<b.TextPatternDiagnosticRule> _showcaseDiagnosticRules =
    <b.TextPatternDiagnosticRule>[
      b.TextPatternDiagnosticRule(
        pattern: 'FIXME',
        severity: b.TextDiagnosticSeverity.error,
        code: 'FIX001',
        message: 'Replace the placeholder host runner with the real hosted bootstrap flow.',
        source: 'showcase',
        wholeWord: true,
      ),
      b.TextPatternDiagnosticRule(
        pattern: 'TODO',
        severity: b.TextDiagnosticSeverity.warning,
        code: 'TODO001',
        message: 'Finish the pending editor-core showcase work.',
        source: 'showcase',
        wholeWord: true,
      ),
      b.TextPatternDiagnosticRule(
        pattern: 'NOTE',
        severity: b.TextDiagnosticSeverity.info,
        code: 'NOTE001',
        message: 'Review the release-notes callout for extra context.',
        source: 'showcase',
        wholeWord: true,
      ),
    ];

const String _initialEditorBodyText =
    'Build the widget showcase\n'
    'Refine hosted runners\n'
    'TODO: surface live editor diagnostics in the root demo';

const String _initialCodeEditorText = '''
Future<void> bootHostedApp() async {
  // TODO: sync diagnostics in the root showcase
  await runWidgetApp(
    ArtisanalApp(title: 'Hosted Demo', home: DemoScreen()),
  ); // FIXME: replace placeholder bootstrap wiring
}
''';

const String _initialMarkdownEditorText = '''
# Release Notes

- Shipped `TextEditor`
- Shipped `CodeEditor`
- Drafting `MarkdownEditor`

> NOTE: Shared editor transforms now live in the base surface.
''';

void _trace(String msg) {
  TuiTrace.log('EXAMPLE $msg');
}

class AppWidget extends tui.StatefulWidget {
  AppWidget({super.key});

  @override
  tui.State createState() => _AppWidgetState();
}

class _AppWidgetState extends tui.State<AppWidget> {
  static const _tabs = ['Layout', 'Theme', 'Stack', 'Components'];
  int _counter = 0;
  int _selectedTab = 0;
  int? _hoveredTab;
  final _bodyScroll = tui.WidgetScrollController();

  final ClickCounter _clickCounter = ClickCounter(
    key: tui.ValueKey<String>('click-counter'),
  );

  bool _checkboxValue = true;
  bool _switchValue = false;
  int _radioValue = 1;
  String _selectValue = 'Alpha';
  double _sliderValue = 0.5;
  tui.RangeValues _rangeValues = const tui.RangeValues(0.2, 0.8);
  bool _chipSelected = true;
  bool _choiceDark = true;
  bool _filterVerified = true;
  int _demoTabIndex = 0;
  String _popupRegion = 'None';
  final tui.FocusController _editorFocus = tui.FocusController();
  final tui.TextEditingController _editorTitleController =
      tui.TextEditingController();
  final tui.TextAreaController _editorBodyController = tui.TextAreaController(
    text: _initialEditorBodyText,
  );
  final tui.TextAreaController _codeEditorController = tui.TextAreaController(
    text: _initialCodeEditorText,
  );
  final tui.TextAreaController _markdownEditorController =
      tui.TextAreaController(text: _initialMarkdownEditorText);
  late final List<tui.TextPositionDiagnosticsSource> _diagnosticsSources;
  late final List<tui.TextDiagnosticsBinding> _diagnosticsBindings;
  String _editorTitle = '';
  String _editorBody = _initialEditorBodyText;
  String _editorStatus = 'Press Ctrl+S to save';
  String _codeEditorStatus = 'Press Ctrl+S to save code changes';
  String _markdownEditorStatus = 'Press Ctrl+S to save markdown changes';
  int _componentSection = 0;
  int _page = 1;
  bool _accordionExpanded = true;
  bool _accentExpanded = true;
  bool _paletteOpen = false;
  bool _drawerOpen = false;
  double _progressValue = 0.35;
  String _lastAction = 'None';
  String _themePresetName = 'adaptive';
  final _helpKeyMap = _ComponentHelpKeyMap();

  final List<tui.TabItem> _componentTabs = const [
    tui.TabItem('Core'),
    tui.TabItem('Forms'),
    tui.TabItem('Layout'),
    tui.TabItem('Overlays'),
  ];

  final List<tui.SelectOption<String>> _selectOptions = const [
    tui.SelectOption(label: 'Alpha', value: 'Alpha'),
    tui.SelectOption(label: 'Beta', value: 'Beta'),
    tui.SelectOption(label: 'Gamma', value: 'Gamma'),
  ];

  static const List<runtime.CommandPaletteItem> _paletteItems = [
    runtime.CommandPaletteItem(
      id: 'nav.layout',
      label: 'Go to Layout tab',
      shortcut: '1',
      group: 'Navigate',
      tags: ['tab', 'layout', 'row', 'column'],
    ),
    runtime.CommandPaletteItem(
      id: 'nav.theme',
      label: 'Go to Theme tab',
      shortcut: '2',
      group: 'Navigate',
      tags: ['tab', 'theme', 'colors'],
    ),
    runtime.CommandPaletteItem(
      id: 'nav.stack',
      label: 'Go to Stack tab',
      shortcut: '3',
      group: 'Navigate',
      tags: ['tab', 'stack', 'positioned'],
    ),
    runtime.CommandPaletteItem(
      id: 'nav.components',
      label: 'Go to Components tab',
      shortcut: '4',
      group: 'Navigate',
      tags: ['tab', 'components', 'widgets'],
    ),
    runtime.CommandPaletteItem(
      id: 'theme.next',
      label: 'Next theme palette',
      shortcut: ']',
      group: 'Theme',
      tags: ['palette', 'preset', 'color', 'dark', 'light'],
    ),
    runtime.CommandPaletteItem(
      id: 'theme.prev',
      label: 'Previous theme palette',
      shortcut: '[',
      group: 'Theme',
      tags: ['palette', 'preset', 'color', 'dark', 'light'],
    ),
    runtime.CommandPaletteItem(
      id: 'counter.increment',
      label: 'Increment counter',
      shortcut: '+',
      group: 'Demo',
      tags: ['counter', 'plus', 'add'],
    ),
    runtime.CommandPaletteItem(
      id: 'counter.decrement',
      label: 'Decrement counter',
      shortcut: '-',
      group: 'Demo',
      tags: ['counter', 'minus', 'subtract'],
    ),
    runtime.CommandPaletteItem(
      id: 'app.quit',
      label: 'Quit',
      shortcut: 'q',
      group: 'Demo',
      tags: ['exit', 'close', 'quit'],
    ),
  ];

  tui.Theme get theme => demo_theme.resolveEditorDemoTheme(_themePresetName);

  @override
  void initState() {
    super.initState();
    _diagnosticsSources = <tui.TextPositionDiagnosticsSource>[
      tui.TextPositionDiagnosticsSource.patternRules(
        text: _editorBodyController,
        rules: _showcaseDiagnosticRules,
      ),
      tui.TextPositionDiagnosticsSource.patternRules(
        text: _codeEditorController,
        rules: _showcaseDiagnosticRules,
      ),
      tui.TextPositionDiagnosticsSource.patternRules(
        text: _markdownEditorController,
        rules: _showcaseDiagnosticRules,
      ),
    ];
    _diagnosticsBindings = <tui.TextDiagnosticsBinding>[
      tui.TextDiagnosticsBinding.fromPositionListenable(
        controller: _editorBodyController,
        diagnostics: _diagnosticsSources[0],
      ),
      tui.TextDiagnosticsBinding.fromPositionListenable(
        controller: _codeEditorController,
        diagnostics: _diagnosticsSources[1],
      ),
      tui.TextDiagnosticsBinding.fromPositionListenable(
        controller: _markdownEditorController,
        diagnostics: _diagnosticsSources[2],
      ),
    ];
  }

  @override
  void dispose() {
    for (final binding in _diagnosticsBindings) {
      binding.dispose();
    }
    for (final source in _diagnosticsSources) {
      source.dispose();
    }
    super.dispose();
  }

  @override
  tui.Widget build(tui.BuildContext context) {
    _trace(
      'build _counter=$_counter _selectedTab=$_selectedTab _componentSection=$_componentSection',
    );
    final media = tui.MediaQuery.of(context);
    final width = media.size.width.round();
    final compact = media.size.height < 32;

    return tui.ThemeScope(
      theme: theme,
      child: tui.CommandPalette(
        open: _paletteOpen,
        title: 'Commands',
        hint: 'Type to search...',
        items: _paletteItems,
        onDismiss: () {
          setState(() => _paletteOpen = false);
          return null;
        },
        onSelect: _runPaletteCommand,
        child: tui.Column(
          gap: compact ? 0 : 1,
          children: [
            _buildHeader(width, compact),
            _buildTabs(width, compact),
            tui.Expanded(
              child: tui.SingleChildScrollView(
                controller: _bodyScroll,
                child: _buildBody(width),
              ),
            ),
            tui.Divider(width: width > 0 ? width : 72),
            _buildFooter(width),
          ],
        ),
      ),
    );
  }

  tui.Widget _buildHeader(int width, bool compact) {
    return tui.SizedBox(
      width: width > 0 ? width : null,
      child: tui.Frame(
        padding: tui.EdgeInsets.symmetric(
          horizontal: 2,
          vertical: compact ? 0 : 1,
        ),
        background: theme.surface,
        child: tui.Row(
          mainAxisSize: tui.MainAxisSize.max,
          mainAxisAlignment: tui.MainAxisAlignment.spaceBetween,
          children: [
            tui.Row(
              gap: 1,
              children: [
                tui.Icon(tui.Icons.star, color: theme.warning),
                tui.Text(
                  width < 40 ? 'Widget demo' : 'Widget + Zone Demo',
                  style: theme.titleLarge,
                ),
              ],
            ),
            tui.Row(
              gap: 2,
              children: [
                if (width >= 64)
                  tui.Text(
                    'Preset: ${demo_theme.editorDemoThemeLabel(_themePresetName)}',
                    style: theme.labelSmall,
                  ),
                tui.Text('Counter: $_counter', style: theme.bodyMedium),
              ],
            ),
          ],
        ),
      ),
    );
  }

  tui.Widget _buildTabs(int width, bool compact) {
    final gap = width >= 48 ? 2 : 1;
    final labelWidth = _tabs.fold<int>(
      0,
      (sum, label) => sum + Style.visibleLength(label),
    );
    final remaining = width - labelWidth - gap * (_tabs.length - 1);
    final padding = tui.EdgeInsets.symmetric(
      horizontal: (remaining ~/ (_tabs.length * 2)).clamp(0, 2),
      vertical: compact ? 0 : 1,
    );
    return tui.Row(
      gap: gap,
      children: [
        for (final (index, label) in _tabs.indexed) _tab(index, label, padding),
      ],
    );
  }

  void _selectTab(int index) {
    _bodyScroll.jumpTo(0);
    setState(() => _selectedTab = index);
  }

  tui.Widget _tab(int index, String label, tui.EdgeInsets padding) {
    final isSelected = _selectedTab == index;
    final isHovered = _hoveredTab == index;
    // Trace which tab is selected during build
    if (isSelected) {
      _trace('_tab($index, $label) isSelected=true');
    }

    final bg = isSelected
        ? theme.primary
        : isHovered
        ? theme.surface
        : theme.background;
    final fg = isSelected ? theme.onPrimary : theme.onSurface;
    final style = (isSelected ? theme.labelLarge : theme.bodyMedium)
        .copy()
        .foreground(fg);

    return tui.GestureDetector(
      key: tui.ValueKey<int>(index),
      onTap: () {
        _trace('tab.onTap index=$index _selectedTab(before)=$_selectedTab');
        _selectTab(index);
        _trace('tab.onTap _selectedTab(after)=$_selectedTab');
        return null;
      },
      onEnter: (_) {
        setState(() => _hoveredTab = index);
        return null;
      },
      onExit: (_) {
        if (_hoveredTab == index) {
          setState(() => _hoveredTab = null);
        }
        return null;
      },
      child: tui.Container(
        padding: padding,
        color: bg,
        child: tui.Text(label, style: style),
      ),
    );
  }

  tui.Widget _buildBody(int width) {
    final isWide = width >= 96;
    final contentPanel = tui.Frame(
      padding: width < 38 ? tui.EdgeInsets.zero : const tui.EdgeInsets.all(1),
      background: theme.surface,
      child: _contentForTab(width),
    );
    final sidePanel = tui.Column(
      gap: 1,
      children: [_clickCounter, _buildTips()],
    );
    final bodyLayout = isWide
        ? tui.Row(
            gap: 2,
            children: [
              tui.Expanded(child: contentPanel),
              tui.SizedBox(width: 24, child: sidePanel),
            ],
          )
        : contentPanel;

    return tui.SizedBox(
      width: width > 0 ? width : null,
      child: tui.Frame(
        padding: width < 38
            ? tui.EdgeInsets.zero
            : const tui.EdgeInsets.symmetric(horizontal: 1),
        child: bodyLayout,
      ),
    );
  }

  tui.Widget _contentForTab(int width) {
    switch (_selectedTab) {
      case 0:
        return _layoutDemo();
      case 1:
        return _themeDemo();
      case 2:
        return _stackDemo();
      case 3:
        return _componentsDemo(width);
      default:
        return tui.Text('Unknown tab');
    }
  }

  tui.Widget _layoutDemo() {
    return tui.Column(
      gap: 1,
      children: [
        tui.Text('Row + Column', style: theme.titleMedium),
        tui.Divider(width: 30),
        tui.Row(
          gap: 2,
          children: [
            tui.Container(
              width: 8,
              height: 3,
              color: theme.primary,
              alignment: tui.Alignment.center,
              child: tui.Text('A', style: theme.labelLarge),
            ),
            tui.Container(
              width: 20,
              height: 3,
              color: theme.surface,
              alignment: tui.Alignment.center,
              child: tui.Text('Fixed', style: theme.bodyMedium),
            ),
            tui.Container(
              width: 8,
              height: 3,
              color: theme.secondary,
              alignment: tui.Alignment.center,
              child: tui.Text('C', style: theme.labelLarge),
            ),
          ],
        ),
        tui.Text('Align + Padding + SizedBox', style: theme.labelSmall),
        tui.Row(
          gap: 2,
          children: [
            tui.Padding(
              padding: const tui.EdgeInsets.all(1),
              child: tui.Container(
                color: theme.warning,
                child: tui.Text('Pad', style: theme.labelSmall),
              ),
            ),
            tui.Container(
              width: 14,
              height: 5,
              color: theme.surface,
              child: tui.Align(
                alignment: tui.Alignment.bottomRight,
                child: tui.Text('BR', style: theme.labelSmall),
              ),
            ),
            tui.SizedBox(
              width: 10,
              height: 3,
              child: tui.Container(
                color: theme.primary,
                alignment: tui.Alignment.center,
                child: tui.Text('Box', style: theme.labelSmall),
              ),
            ),
          ],
        ),
        tui.Text('Wrap', style: theme.labelSmall),
        tui.Wrap(
          spacing: 1,
          runSpacing: 1,
          children: [
            _chip('Wrap'),
            _chip('fits'),
            _chip('to'),
            _chip('width'),
            _chip('nicely'),
          ],
        ),
        tui.Text('Spacing uses gap + padding', style: theme.labelSmall),
      ],
    );
  }

  tui.Widget _chip(String label) {
    return tui.Container(
      padding: const tui.EdgeInsets.symmetric(horizontal: 1),
      color: theme.background,
      child: tui.Text(label, style: theme.labelSmall),
    );
  }

  tui.Widget _themeDemo() {
    return tui.Column(
      gap: 1,
      children: [
        tui.Text('Theme Colors', style: theme.titleMedium),
        tui.Divider(width: 30),
        tui.Row(
          gap: 2,
          children: [
            tui.Text('Primary', style: Style().foreground(theme.primary)),
            tui.Text('Secondary', style: Style().foreground(theme.secondary)),
          ],
        ),
        tui.Row(
          gap: 2,
          children: [
            tui.Text('Success', style: Style().foreground(theme.success)),
            tui.Text('Error', style: Style().foreground(theme.error)),
            tui.Text('Warning', style: Style().foreground(theme.warning)),
          ],
        ),
        tui.Row(
          gap: 2,
          children: [
            tui.Text('Muted', style: Style().foreground(theme.muted)),
            tui.Text('Border', style: Style().foreground(theme.border)),
          ],
        ),
      ],
    );
  }

  tui.Widget _stackDemo() {
    return tui.Column(
      gap: 1,
      children: [
        tui.Text('Stack + Positioned', style: theme.titleMedium),
        tui.Divider(width: 30),
        tui.Stack(
          width: 32,
          height: 6,
          alignment: tui.Alignment.center,
          children: [
            tui.Container(
              width: 32,
              height: 6,
              color: theme.surface,
              alignment: tui.Alignment.center,
              child: tui.Text('Base Panel', style: theme.bodyMedium),
            ),
            tui.Positioned(
              right: 1,
              top: 0,
              child: tui.Text('Badge', style: theme.labelSmall),
            ),
            tui.Positioned(
              left: 1,
              bottom: 0,
              child: tui.Text('Bottom Left', style: theme.labelSmall),
            ),
          ],
        ),
      ],
    );
  }

  tui.Widget _componentsDemo(int width) {
    final isWide = width >= 110;
    final sections = switch (_componentSection) {
      0 => [_panelButtons(), _panelIndicators(), _panelHelp()],
      1 => [_panelInputs(), _panelEditors(), _panelSelect()],
      2 => [_panelNavigation(), _panelData(), _panelLayout()],
      _ => [_panelOverlays()],
    };

    final header = tui.Tabs(
      tabs: _componentTabs,
      gap: width < 38 ? 0 : 1,
      index: _componentSection,
      onChanged: (index) {
        _bodyScroll.jumpTo(0);
        setState(() => _componentSection = index);
        return null;
      },
    );

    final body = isWide && sections.length > 1
        ? _splitColumns(sections)
        : tui.Column(gap: 1, children: sections);

    return tui.Column(gap: 1, children: [header, body]);
  }

  tui.Widget _splitColumns(List<tui.Widget> sections) {
    final split = (sections.length / 2).ceil();
    final left = sections.sublist(0, split);
    final right = sections.sublist(split);
    return tui.Row(
      gap: 2,
      children: [
        tui.Expanded(child: tui.Column(gap: 1, children: left)),
        tui.Expanded(child: tui.Column(gap: 1, children: right)),
      ],
    );
  }

  tui.Widget _panelButtons() {
    return tui.PanelBox(
      title: 'Buttons + Badges',
      child: tui.Column(
        gap: 1,
        children: [
          tui.Row(
            gap: 1,
            children: [
              tui.Button(
                label: 'Primary',
                onPressed: () {
                  setState(() => _lastAction = 'Primary');
                  return null;
                },
              ),
              tui.Button(
                label: 'Secondary',
                variant: tui.ButtonVariant.secondary,
                onPressed: () {
                  setState(() => _lastAction = 'Secondary');
                  return null;
                },
              ),
              tui.Button(
                label: 'Outline',
                variant: tui.ButtonVariant.outline,
                onPressed: () {
                  setState(() => _lastAction = 'Outline');
                  return null;
                },
              ),
            ],
          ),
          tui.Row(
            gap: 1,
            children: [
              tui.Button(
                label: 'Ghost',
                variant: tui.ButtonVariant.ghost,
                onPressed: () {
                  setState(() => _lastAction = 'Ghost');
                  return null;
                },
              ),
              tui.Button(
                label: 'Danger',
                variant: tui.ButtonVariant.danger,
                onPressed: () {
                  setState(() => _lastAction = 'Danger');
                  return null;
                },
              ),
              tui.Button(label: 'Disabled', enabled: false),
            ],
          ),
          tui.Row(
            gap: 1,
            children: [
              tui.Button(
                label: 'Small',
                size: tui.ButtonSize.small,
                onPressed: () {
                  setState(() => _lastAction = 'Small');
                  return null;
                },
              ),
              tui.Button(
                label: 'Medium',
                size: tui.ButtonSize.medium,
                onPressed: () {
                  setState(() => _lastAction = 'Medium');
                  return null;
                },
              ),
              tui.Button(
                label: 'Large',
                size: tui.ButtonSize.large,
                onPressed: () {
                  setState(() => _lastAction = 'Large');
                  return null;
                },
              ),
            ],
          ),
          tui.Row(
            gap: 1,
            children: [
              tui.Badge('New'),
              tui.Badge(
                'Beta',
                background: theme.warning,
                foreground: theme.onPrimary,
              ),
              tui.Badge(
                'Muted',
                background: theme.surface,
                foreground: theme.onSurface,
              ),
            ],
          ),
          tui.Text('Last action: $_lastAction', style: theme.labelSmall),
        ],
      ),
    );
  }

  tui.Widget _panelInputs() {
    return tui.PanelBox(
      title: 'Inputs',
      child: tui.Column(
        gap: 1,
        children: [
          tui.Text('Click, then Tab to cycle focus.', style: theme.labelSmall),
          tui.Checkbox(
            value: _checkboxValue,
            label: tui.Text('Email alerts'),
            onChanged: (value) {
              setState(() => _checkboxValue = value);
              return null;
            },
          ),
          tui.Switch(
            value: _switchValue,
            label: tui.Text('Auto sync'),
            onChanged: (value) {
              setState(() => _switchValue = value);
              return null;
            },
          ),
          tui.Column(
            gap: 0,
            children: [
              tui.Radio<int>(
                value: 1,
                groupValue: _radioValue,
                label: tui.Text('Alpha'),
                onChanged: (value) {
                  setState(() => _radioValue = value);
                  return null;
                },
              ),
              tui.Radio<int>(
                value: 2,
                groupValue: _radioValue,
                label: tui.Text('Beta'),
                onChanged: (value) {
                  setState(() => _radioValue = value);
                  return null;
                },
              ),
              tui.Radio<int>(
                value: 3,
                groupValue: _radioValue,
                label: tui.Text('Gamma'),
                onChanged: (value) {
                  setState(() => _radioValue = value);
                  return null;
                },
              ),
            ],
          ),
          tui.Checkbox(
            value: true,
            enabled: false,
            label: tui.Text('Disabled'),
          ),
        ],
      ),
    );
  }

  tui.Widget _panelSelect() {
    return tui.PanelBox(
      title: 'Select + Status',
      child: tui.Column(
        gap: 1,
        children: [
          tui.Select<String>(
            options: _selectOptions,
            value: _selectValue,
            onChanged: (value) {
              setState(() => _selectValue = value);
              return null;
            },
          ),
          tui.Text(
            'Selected: $_selectValue (←/→ cycles)',
            style: theme.labelSmall,
          ),
          tui.Divider(width: 32),
          tui.Text('Sliders + chip:', style: theme.labelSmall),
          tui.Slider(
            value: _sliderValue,
            label: 'Volume',
            onChanged: (value) {
              setState(() => _sliderValue = value);
              return null;
            },
          ),
          tui.RangeSlider(
            values: _rangeValues,
            label: 'Range',
            onChanged: (values) {
              setState(() => _rangeValues = values);
              return null;
            },
          ),
          tui.Text(
            'Slider: ${(_sliderValue * 100).round()}% · Range: ${(_rangeValues.start * 100).round()}–${(_rangeValues.end * 100).round()}%',
            style: theme.labelSmall,
          ),
          tui.InputChip(
            label: tui.Text('dart'),
            selected: _chipSelected,
            showCheckmark: true,
            onSelected: (value) {
              setState(() => _chipSelected = value);
              return null;
            },
            onDeleted: () {
              setState(() => _lastAction = 'Chip deleted');
              return null;
            },
          ),
          tui.Row(
            gap: 1,
            children: [
              tui.ActionChip(
                label: tui.Text('Action'),
                onPressed: () {
                  setState(() => _lastAction = 'Action chip');
                  return null;
                },
              ),
              tui.ChoiceChip(
                label: tui.Text('Dark'),
                selected: _choiceDark,
                onSelected: (value) {
                  setState(() => _choiceDark = value);
                  return null;
                },
              ),
              tui.FilterChip(
                label: tui.Text('Verified'),
                selected: _filterVerified,
                onSelected: (value) {
                  setState(() => _filterVerified = value);
                  return null;
                },
              ),
            ],
          ),
        ],
      ),
    );
  }

  tui.Widget _panelEditors() {
    return tui.PanelBox(
      title: 'Text Editors',
      child: tui.Column(
        gap: 1,
        children: [
          tui.TextField(
            focusController: _editorFocus,
            focusId: 'editor-title',
            controller: _editorTitleController,
            prompt: 'Title: ',
            placeholder: 'Sprint notes',
            onChanged: (value) {
              setState(() => _editorTitle = value);
            },
          ),
          tui.TextEditor(
            title: _editorTitle.isEmpty ? 'Untitled draft' : _editorTitle,
            controller: _editorBodyController,
            focusController: _editorFocus,
            focusId: 'editor-body',
            height: 5,
            showHelpBar: false,
            placeholder: 'Write a few lines...',
            onChanged: (value) {
              setState(() => _editorBody = value);
            },
            onSave: (value) {
              setState(() {
                _editorStatus = 'Saved ${value.runes.length} characters';
              });
              return null;
            },
          ),
          tui.Text(_editorStatus, style: theme.labelSmall),
          tui.Text('Draft Preview', style: theme.labelSmall),
          tui.Text(_editorBody, style: theme.bodySmall, softWrap: true),
          tui.Divider(width: 32),
          tui.CodeEditor(
            title: 'host_runner.dart',
            language: 'dart',
            controller: _codeEditorController,
            focusController: _editorFocus,
            focusId: 'editor-code',
            height: 5,
            previewHeight: 5,
            showHelpBar: false,
            onSave: (value) {
              setState(() {
                _codeEditorStatus = 'Saved ${value.runes.length} code chars';
              });
              return null;
            },
          ),
          tui.Text(_codeEditorStatus, style: theme.labelSmall),
          tui.Divider(width: 32),
          tui.MarkdownEditor(
            title: 'release_notes.md',
            controller: _markdownEditorController,
            focusController: _editorFocus,
            focusId: 'editor-markdown',
            height: 5,
            previewHeight: 5,
            showHelpBar: false,
            onSave: (value) {
              setState(() {
                _markdownEditorStatus =
                    'Saved ${value.runes.length} markdown chars';
              });
              return null;
            },
          ),
          tui.Text(_markdownEditorStatus, style: theme.labelSmall),
        ],
      ),
    );
  }

  tui.Widget _panelIndicators() {
    return tui.PanelBox(
      title: 'Indicators',
      child: tui.Column(
        gap: 1,
        children: [
          tui.Row(
            gap: 2,
            children: [
              tui.ProgressIndicator(value: _progressValue, showLabel: true),
              tui.SpinnerIndicator(key: tui.ValueKey<String>('spinner')),
            ],
          ),
          tui.Button(
            label: 'Advance',
            size: .small,
            onPressed: () {
              setState(() {
                final next = _progressValue + 0.1;
                _progressValue = next > 1 ? 0 : next;
              });
              return null;
            },
          ),
        ],
      ),
    );
  }

  tui.Widget _panelNavigation() {
    tui.BreadcrumbItem crumb(String label) => tui.BreadcrumbItem(
      label,
      onTap: () {
        setState(() => _lastAction = label);
        return null;
      },
    );
    return tui.PanelBox(
      title: 'Navigation',
      child: tui.Column(
        gap: 1,
        children: [
          tui.Text(
            'Breadcrumbs collapse the middle (and dim disabled items) when narrow:',
            style: theme.labelSmall,
          ),
          tui.Breadcrumbs(
            items: [
              crumb('Home'),
              crumb('Projects'),
              crumb('Widget Gallery'),
              crumb('Components'),
              const tui.BreadcrumbItem('Archive', enabled: false),
              const tui.BreadcrumbItem('Settings'),
            ],
          ),
          tui.Text(
            'Tabs and status items ellipsize when narrow:',
            style: theme.labelSmall,
          ),
          tui.Tabs(
            tabs: const [
              tui.TabItem('Overview'),
              tui.TabItem('Metrics'),
              tui.TabItem('Activity Log'),
              tui.TabItem('Notifications'),
              tui.TabItem('Settings'),
            ],
            index: _demoTabIndex,
            onChanged: (index) {
              setState(() => _demoTabIndex = index);
              return null;
            },
          ),
          tui.StatusBar(
            items: [
              tui.Text('main'),
              tui.Text('Ln 12, Col 34'),
              tui.Text('UTF-8'),
              tui.Text('feature/widget-polish'),
            ],
          ),
          tui.Pagination(
            page: _page,
            pageCount: 12,
            onChanged: (value) {
              setState(() => _page = value);
              return null;
            },
          ),
          tui.Text('DataTable fits narrow widths:', style: theme.labelSmall),
          tui.DataTable(
            columns: const ['Name', 'Owner', 'Status'],
            rows: const [
              ['alpha-service', 'platform', 'healthy'],
              ['beta-worker', 'jobs', 'degraded'],
            ],
          ),
        ],
      ),
    );
  }

  tui.Widget _panelHelp() {
    return tui.PanelBox(
      title: 'Shortcuts + Help',
      child: tui.Column(
        gap: 1,
        children: [
          tui.Text('Compact summary', style: theme.labelSmall),
          tui.HelpView(keyMap: _helpKeyMap),
          tui.Divider(width: 34),
          tui.Text('Full grouped help', style: theme.labelSmall),
          tui.HelpView(keyMap: _helpKeyMap, showAll: true, columnGap: 6),
        ],
      ),
    );
  }

  tui.Widget _panelData() {
    return tui.PanelBox(
      title: 'Lists + Accordion',
      child: tui.Column(
        gap: 1,
        children: [
          tui.Text(
            'Tab + Enter activates the focused tile or accordion header.',
            style: theme.labelSmall,
          ),
          tui.ListTile(
            title: 'Release Notes',
            subtitle: 'Today, 9:41 AM',
            leading: tui.Icon(tui.Icons.star, color: theme.primary),
            trailing: tui.Badge('New'),
            selected: true,
            onTap: () {
              setState(() => _lastAction = 'Release Notes');
              return null;
            },
          ),
          tui.ListTile(
            title: 'System Status',
            subtitle: 'All services healthy',
            leading: tui.Icon(tui.Icons.check, color: theme.success),
            onTap: () {
              setState(() => _lastAction = 'System Status');
              return null;
            },
          ),
          tui.Accordion(
            title: 'More details',
            expanded: _accordionExpanded,
            onChanged: (value) {
              setState(() => _accordionExpanded = value);
              return null;
            },
            child: tui.Text(
              'Accordions let you show and hide extra context.',
              style: theme.bodySmall,
            ),
          ),
          tui.Accordion(
            title: 'Disabled section',
            enabled: false,
            expanded: false,
            onChanged: (value) {
              setState(() => _accordionExpanded = value);
              return null;
            },
            child: tui.Text('Never shown.', style: theme.bodySmall),
          ),
          tui.Text(
            'TreeView (click, then arrows; ←/→ collapse/expand):',
            style: theme.labelSmall,
          ),
          tui.TreeView<String>.model(
            height: 8,
            showExpandIndicators: false,
            showSelection: false,
            model: tui.treeModelFromNodes<String>([
              tui.TreeViewNode(
                label: 'lib',
                value: 'lib',
                children: [
                  tui.TreeViewNode(label: 'main.dart', value: 'main.dart'),
                  tui.TreeViewNode(label: 'app.dart', value: 'app.dart'),
                ],
              ),
              tui.TreeViewNode(
                label: 'test',
                value: 'test',
                children: [
                  tui.TreeViewNode(
                    label: 'app_test.dart',
                    value: 'app_test.dart',
                  ),
                ],
              ),
              tui.TreeViewNode(label: 'README.md', value: 'README.md'),
            ]),
            onSelected: (item) {
              setState(() => _lastAction = item.label);
              return null;
            },
          ),
          tui.AccentPanel(
            title: 'Release notes',
            expanded: _accentExpanded,
            onExpandChanged: (value) {
              setState(() => _accentExpanded = value);
              return null;
            },
            child: tui.Text(
              'AccentPanel headers toggle with Enter when focused.',
              style: theme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }

  tui.Widget _panelLayout() {
    final scrollContent = tui.Column(
      gap: 0,
      children: [
        for (var i = 0; i < 8; i++)
          tui.Text('Scrollable line ${i + 1}', style: theme.labelSmall),
      ],
    );

    return tui.PanelBox(
      title: 'Layout',
      child: tui.Column(
        gap: 1,
        children: [
          tui.SplitView(
            gap: 2,
            first: tui.Container(
              color: theme.background,
              padding: const tui.EdgeInsets.all(1),
              child: tui.Text('Left pane', style: theme.labelSmall),
            ),
            second: tui.Container(
              color: theme.background,
              padding: const tui.EdgeInsets.all(1),
              child: tui.Text('Right pane', style: theme.labelSmall),
            ),
          ),
          tui.Sidebar(
            width: 14,
            sidebar: tui.Container(
              color: theme.background,
              padding: const tui.EdgeInsets.all(1),
              child: tui.Text('Nav', style: theme.labelSmall),
            ),
            child: tui.Container(
              color: theme.surface,
              padding: const tui.EdgeInsets.all(1),
              child: tui.Text('Content', style: theme.labelSmall),
            ),
          ),
          tui.ScrollArea(
            height: 4,
            width: 32,
            showScrollbar: true,
            child: scrollContent,
          ),
          tui.Text(
            'Resizable (drag, or Tab to the separator + arrows):',
            style: theme.labelSmall,
          ),
          tui.ResizableSplitView(
            initialFirstExtent: 12,
            first: tui.Text('Resizable A', style: theme.labelSmall),
            second: tui.Text('pane B', style: theme.labelSmall),
          ),
        ],
      ),
    );
  }

  tui.Widget _panelOverlays() {
    tui.Widget modalDialog(tui.BuildContext dialogContext) => tui.Card(
      padding: const tui.EdgeInsets.all(1),
      child: tui.Column(
        gap: 1,
        children: [
          tui.Text('Modal Dialog', style: theme.titleSmall),
          tui.Text('Press close to dismiss.', style: theme.bodySmall),
          tui.Button(
            label: 'Close',
            size: tui.ButtonSize.small,
            onPressed: () {
              tui.Navigator.of(dialogContext).pop();
              return null;
            },
          ),
        ],
      ),
    );

    final drawerPanel = tui.Container(
      color: theme.surface,
      padding: const tui.EdgeInsets.all(1),
      child: tui.Column(
        gap: 1,
        children: [
          tui.Text('Drawer', style: theme.titleSmall),
          tui.Text('Side panel content', style: theme.bodySmall),
          tui.Button(
            label: 'Close',
            size: tui.ButtonSize.small,
            onPressed: () {
              setState(() => _drawerOpen = false);
              return null;
            },
          ),
        ],
      ),
    );

    final overlayPreview = tui.Column(
      gap: 1,
      children: [
        tui.Tooltip(
          message: 'Hover to preview tooltips',
          child: tui.Button(
            label: 'Hover me',
            size: tui.ButtonSize.small,
            onPressed: () {
              setState(() => _lastAction = 'Tooltip');
              return null;
            },
          ),
        ),
        tui.Container(
          color: theme.background,
          padding: const tui.EdgeInsets.all(1),
          child: tui.Row(
            gap: 1,
            children: [
              tui.Text('Modal preview', style: theme.labelSmall),
              tui.Button(
                label: 'Open',
                size: tui.ButtonSize.small,
                onPressed: () {
                  tui.Dialog.show<void>(context, contentBuilder: modalDialog);
                  return null;
                },
              ),
            ],
          ),
        ),
        tui.Container(
          color: theme.background,
          padding: const tui.EdgeInsets.all(1),
          child: tui.Row(
            gap: 1,
            children: [
              tui.Text('Drawer preview', style: theme.labelSmall),
              tui.Button(
                label: 'Open',
                size: tui.ButtonSize.small,
                onPressed: () {
                  setState(() => _drawerOpen = true);
                  return null;
                },
              ),
            ],
          ),
        ),
        tui.Row(
          gap: 1,
          children: [
            tui.Button(
              label: 'Allow once',
              onPressed: () {
                setState(() => _lastAction = 'Allow once');
                return null;
              },
            ),
            tui.Button(
              label: 'Deny',
              onPressed: () {
                setState(() => _lastAction = 'Deny');
                return null;
              },
            ),
            tui.Text('Last action: $_lastAction', style: theme.labelSmall),
          ],
        ),
        tui.Container(
          color: theme.background,
          padding: const tui.EdgeInsets.all(1),
          child: tui.Row(
            gap: 1,
            children: [
              tui.Text('Popup menu', style: theme.labelSmall),
              tui.PopupMenuButton<String>(
                child: tui.Text('Regions'),
                items: [
                  for (var i = 0; i < 15; i++)
                    tui.PopupMenuItem(
                      value: 'Region $i',
                      child: tui.Text('Region $i'),
                    ),
                ],
                onSelected: (value) {
                  setState(() => _popupRegion = value);
                  return null;
                },
              ),
              tui.Text('Region: $_popupRegion', style: theme.labelSmall),
            ],
          ),
        ),
        tui.Text(
          'The region menu scrolls — press ↓ repeatedly.',
          style: theme.labelSmall,
        ),
      ],
    );

    tui.Widget layeredPreview = overlayPreview;
    layeredPreview = tui.Drawer(
      open: _drawerOpen,
      width: 20,
      onDismiss: () {
        setState(() => _drawerOpen = false);
        return null;
      },
      drawer: drawerPanel,
      child: layeredPreview,
    );

    return tui.PanelBox(title: 'Overlays + Tooltip', child: layeredPreview);
  }

  tui.Widget _buildTips() {
    return tui.SizedBox(
      width: 20,
      height: 7,
      child: tui.Frame(
        padding: const tui.EdgeInsets.all(1),
        background: theme.surface,
        child: tui.Column(
          gap: 1,
          children: [
            tui.Text('Mouse', style: theme.labelLarge),
            tui.Text('Click tabs', style: theme.labelSmall),
            tui.Text('Hover buttons', style: theme.labelSmall),
            tui.Text('Scroll for more', style: theme.labelSmall),
          ],
        ),
      ),
    );
  }

  tui.Widget _buildFooter(int width) {
    if (width < 80) {
      return tui.Text(
        '1-4: tabs  ctrl+p cmds  q: quit',
        style: theme.labelSmall,
      );
    }
    return tui.Row(
      gap: 2,
      children: [
        tui.Text('1-4: tabs', style: theme.labelSmall),
        tui.Text('↑↓ scroll', style: theme.labelSmall),
        tui.Text('ctrl+p: commands', style: theme.labelSmall),
        tui.TextButton(
          child: tui.Text('Theme prev'),
          onPressed: () {
            _cycleThemePreset(forward: false);
            return null;
          },
        ),
        tui.TextButton(
          child: tui.Text('Theme next'),
          onPressed: () {
            _cycleThemePreset(forward: true);
            return null;
          },
        ),
        tui.Text('q: quit', style: theme.labelSmall),
      ],
    );
  }

  runtime.Cmd? _runPaletteCommand(runtime.CommandPaletteItem item) {
    setState(() => _paletteOpen = false);
    switch (item.id) {
      case 'nav.layout':
        _selectTab(0);
      case 'nav.theme':
        _selectTab(1);
      case 'nav.stack':
        _selectTab(2);
      case 'nav.components':
        _selectTab(3);
      case 'theme.next':
        _cycleThemePreset(forward: true);
      case 'theme.prev':
        _cycleThemePreset(forward: false);
      case 'counter.increment':
        setState(() => _counter++);
      case 'counter.decrement':
        setState(() => _counter--);
      case 'app.quit':
        return runtime.Cmd.quit();
    }
    return null;
  }

  void _cycleThemePreset({required bool forward}) {
    setState(() {
      _themePresetName = demo_theme.nextEditorDemoThemePreset(
        _themePresetName,
        forward: forward,
      );
    });
  }

  // Page keys scroll the gallery body even when an embedded editor
  // could consume them for its own paging: intercept before children
  // so nested scrollables don't starve the outer gallery scroll.
  @override
  runtime.Cmd? handleIntercept(runtime.Msg msg) {
    if (msg is runtime.KeyMsg && !_paletteOpen) {
      final viewport = _bodyScroll.viewportExtent;
      if (msg.key.type == runtime.KeyType.pageDown) {
        _bodyScroll.jumpTo(_bodyScroll.offset + viewport);
        return runtime.Cmd.none();
      }
      if (msg.key.type == runtime.KeyType.pageUp) {
        _bodyScroll.jumpTo(_bodyScroll.offset - viewport);
        return runtime.Cmd.none();
      }
    }
    return null;
  }

  @override
  runtime.Cmd? handleUpdate(runtime.Msg msg) {
    if (msg is runtime.KeyMsg) {
      final key = msg.key;
      _trace(
        'handleUpdate KeyMsg char=${key.char} type=${key.type} _counter=$_counter _selectedTab=$_selectedTab mounted=$mounted',
      );

      // The palette owns the keyboard while open (search typing,
      // arrows, enter/esc); gallery shortcuts must not fire underneath it.
      if (_paletteOpen) return null;

      if (key.ctrl && key.char == 'p') {
        setState(() => _paletteOpen = true);
        return null;
      }

      if (key.char == 'q' || key.char == 'Q') {
        return runtime.Cmd.quit();
      }

      if (key.char == '+' || key.char == '=') {
        final before = _counter;
        setState(() => _counter++);
        _trace('handleUpdate +/= _counter $before -> $_counter');
      }
      if (key.char == '-') {
        final before = _counter;
        setState(() => _counter--);
        _trace('handleUpdate - _counter $before -> $_counter');
      }

      if (key.char == '[') {
        _cycleThemePreset(forward: false);
      }
      if (key.char == ']') {
        _cycleThemePreset(forward: true);
      }

      final tab = int.tryParse(key.char ?? '');
      if (tab != null && tab >= 1 && tab <= _tabs.length) _selectTab(tab - 1);
    }

    if (msg is ZoneInBoundsMsg) {
      _trace('handleUpdate ZoneInBoundsMsg zone=${msg.zone.id}');
    }

    return null;
  }
}

class ClickCounter extends tui.StatefulWidget {
  ClickCounter({super.key});

  @override
  tui.State createState() => _ClickCounterState();
}

class _ClickCounterState extends tui.State<ClickCounter> {
  int _clicks = 0;

  tui.Theme get theme => tui.ThemeScope.of(context);

  @override
  tui.Widget build(tui.BuildContext context) {
    return tui.GestureDetector(
      onTap: () {
        setState(() => _clicks++);
        return null;
      },
      child: tui.Stack(
        width: 20,
        height: 6,
        alignment: tui.Alignment.center,
        children: [
          tui.Container(
            width: 20,
            height: 6,
            color: theme.surface,
            alignment: tui.Alignment.center,
            child: tui.Column(
              gap: 1,
              children: [
                tui.Text('Clicks', style: theme.labelLarge),
                tui.Text('$_clicks', style: theme.titleMedium),
              ],
            ),
          ),
          tui.Positioned(
            right: 1,
            top: 0,
            child: tui.Text('tap', style: theme.labelSmall),
          ),
        ],
      ),
    );
  }
}

class _ComponentHelpKeyMap extends KeyMap {
  _ComponentHelpKeyMap() {
    shortHelp = [palette, search, help, quit];
    fullHelp = [
      [up, down, open],
      [palette, search, help],
      [quit],
    ];
  }

  final up = KeyBinding.withHelp(['up', 'k'], '↑/k', 'move up');
  final down = KeyBinding.withHelp(['down', 'j'], '↓/j', 'move down');
  final open = KeyBinding.withHelp(['enter'], '↵', 'open');
  final palette = KeyBinding.withHelp(['ctrl+p'], 'ctrl+p', 'commands');
  final search = KeyBinding.withHelp(['/'], '/', 'search');
  final help = KeyBinding.withHelp(['?'], '?', 'toggle help');
  final quit = KeyBinding.withHelp(['q'], 'q', 'quit');
}
