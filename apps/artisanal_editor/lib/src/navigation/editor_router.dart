/// Declarative navigation state for the editor shell (Navigator 2.0).
///
/// [EditorRouterDelegate] owns the current [EditorRouteConfig] and
/// builds a single workbench page; chrome visibility (command palette,
/// explorer, bottom panel) is part of the configuration rather than
/// ad-hoc booleans in widget state, so it round-trips through
/// [EditorRouteInformationParser] as a URI:
///
/// - `/` — workbench
/// - `/palette` — workbench with the command palette open
/// - query: `panel=problems|output|terminal`, `t=<terminal index>`,
///   `from=<panel hidden from>`, `explorer=0` (hidden)
///
/// The editor is a single-window shell, so (unlike a phone app) panel
/// and palette changes are configuration changes on the workbench
/// route, not new pages; modal dialogs still use imperative
/// `showDialog` routes on top of the workbench page.
library;

import 'package:artisanal_widgets/widgets.dart' as w;

/// Which surface the bottom panel shows.
enum EditorPanel {
  /// Bottom panel hidden.
  hidden,

  /// Problems list.
  problems,

  /// Output lines.
  output,

  /// Workspace text search results.
  search,

  /// Git working-tree status.
  git,

  /// Debugger session (variables, call stack, breakpoints).
  debug,

  /// Integrated terminal (index into the terminal sessions).
  terminal,
}

/// Immutable navigation configuration for the editor workbench.
final class EditorRouteConfig {
  const EditorRouteConfig({
    this.paletteOpen = false,
    this.explorerVisible = true,
    this.panel = EditorPanel.hidden,
    this.terminalIndex = 0,
    this.hiddenFrom = EditorPanel.problems,
  });

  /// Parses [uri] into a configuration. Unknown values fall back to
  /// defaults so deep links never crash the shell.
  factory EditorRouteConfig.fromUri(Uri uri) {
    final panel = switch (uri.queryParameters['panel']) {
      'problems' => EditorPanel.problems,
      'output' => EditorPanel.output,
      'search' => EditorPanel.search,
      'git' => EditorPanel.git,
      'debug' => EditorPanel.debug,
      'terminal' => EditorPanel.terminal,
      _ => EditorPanel.hidden,
    };
    final hiddenFrom = switch (uri.queryParameters['from']) {
      'output' => EditorPanel.output,
      'search' => EditorPanel.search,
      'git' => EditorPanel.git,
      'debug' => EditorPanel.debug,
      'terminal' => EditorPanel.terminal,
      _ => EditorPanel.problems,
    };
    return EditorRouteConfig(
      paletteOpen:
          uri.pathSegments.contains('palette') ||
          uri.queryParameters['palette'] == '1',
      explorerVisible: uri.queryParameters['explorer'] != '0',
      panel: panel,
      terminalIndex: int.tryParse(uri.queryParameters['t'] ?? '') ?? 0,
      hiddenFrom: hiddenFrom,
    );
  }

  /// Whether the command palette overlay is open.
  final bool paletteOpen;

  /// Whether the explorer sidebar is shown.
  final bool explorerVisible;

  /// Bottom panel surface (hidden when not shown).
  final EditorPanel panel;

  /// Selected terminal tab when [panel] is [EditorPanel.terminal]
  /// (retained while hidden so toggling the terminal restores it).
  final int terminalIndex;

  /// Panel that was visible before [panel] became hidden; drives the
  /// tab selection the panel reopens on.
  final EditorPanel hiddenFrom;

  /// Bottom-panel tab index: Problems 0, Output 1, Search 2,
  /// Git 3, Debug 4, Terminals 5+n.
  int get panelIndex => switch (panel) {
    EditorPanel.hidden => switch (hiddenFrom) {
      EditorPanel.output => 1,
      EditorPanel.search => 2,
      EditorPanel.git => 3,
      EditorPanel.debug => 4,
      EditorPanel.terminal => terminalIndex + 5,
      _ => 0,
    },
    EditorPanel.problems => 0,
    EditorPanel.output => 1,
    EditorPanel.search => 2,
    EditorPanel.git => 3,
    EditorPanel.debug => 4,
    EditorPanel.terminal => terminalIndex + 5,
  };

  /// Whether a terminal tab is the panel's current/reopened surface.
  bool get terminalSelected =>
      panel == EditorPanel.terminal ||
      (panel == EditorPanel.hidden && hiddenFrom == EditorPanel.terminal);

  /// Whether the bottom panel is shown.
  bool get panelVisible => panel != EditorPanel.hidden;

  EditorRouteConfig copyWith({
    bool? paletteOpen,
    bool? explorerVisible,
    EditorPanel? panel,
    int? terminalIndex,
    EditorPanel? hiddenFrom,
  }) {
    return EditorRouteConfig(
      paletteOpen: paletteOpen ?? this.paletteOpen,
      explorerVisible: explorerVisible ?? this.explorerVisible,
      panel: panel ?? this.panel,
      terminalIndex: terminalIndex ?? this.terminalIndex,
      hiddenFrom: hiddenFrom ?? this.hiddenFrom,
    );
  }

  /// Shows [panel] (remembering the terminal tab for terminals).
  EditorRouteConfig showPanel(EditorPanel panel, {int? terminalIndex}) {
    return copyWith(
      panel: panel,
      terminalIndex: terminalIndex ?? this.terminalIndex,
    );
  }

  /// Hides the bottom panel, remembering which surface was showing.
  EditorRouteConfig hidePanel() {
    return copyWith(
      panel: EditorPanel.hidden,
      hiddenFrom: panel == EditorPanel.hidden ? hiddenFrom : panel,
    );
  }

  /// Encodes this configuration as a route URI.
  Uri toUri() {
    final query = <String, String>{
      if (panel != EditorPanel.hidden) 'panel': panel.name,
      if (panel == EditorPanel.terminal || terminalIndex != 0)
        't': '$terminalIndex',
      if (panel == EditorPanel.hidden && hiddenFrom != EditorPanel.problems)
        'from': hiddenFrom.name,
      if (!explorerVisible) 'explorer': '0',
    };
    return Uri(
      path: paletteOpen ? '/palette' : '/',
      queryParameters: query.isEmpty ? null : query,
    );
  }

  @override
  bool operator ==(Object other) {
    return other is EditorRouteConfig &&
        other.paletteOpen == paletteOpen &&
        other.explorerVisible == explorerVisible &&
        other.panel == panel &&
        other.terminalIndex == terminalIndex &&
        other.hiddenFrom == hiddenFrom;
  }

  @override
  int get hashCode =>
      Object.hash(paletteOpen, explorerVisible, panel, terminalIndex, hiddenFrom);

  @override
  String toString() => 'EditorRouteConfig(${toUri()})';
}

/// Converts between [w.RouteInformation] URIs and [EditorRouteConfig].
final class EditorRouteInformationParser
    extends w.RouteInformationParser<EditorRouteConfig> {
  @override
  EditorRouteConfig parseRouteInformation(w.RouteInformation info) =>
      EditorRouteConfig.fromUri(info.uri);

  @override
  w.RouteInformation restoreRouteInformation(
    EditorRouteConfig configuration,
  ) => w.RouteInformation(uri: configuration.toUri(), state: configuration);
}

/// Owns the current [EditorRouteConfig] and builds the workbench page
/// stack (Navigator 2.0 declarative routing).
final class EditorRouterDelegate
    extends w.RouterDelegate<EditorRouteConfig> {
  EditorRouterDelegate({
    required this.workbenchBuilder,
    EditorRouteConfig initialConfiguration = const EditorRouteConfig(),
  }) : _configuration = initialConfiguration;

  /// Builds the single workbench page content for a route change.
  final w.Widget Function(w.BuildContext context) workbenchBuilder;

  EditorRouteConfig _configuration;
  final List<void Function()> _listeners = [];

  @override
  EditorRouteConfig get currentConfiguration => _configuration;

  @override
  void setNewRoutePath(EditorRouteConfig configuration) {
    updateConfiguration(configuration);
  }

  /// Replaces the configuration and notifies the [w.Router].
  void updateConfiguration(EditorRouteConfig configuration) {
    if (configuration == _configuration) return;
    _configuration = configuration;
    for (final listener in List.of(_listeners)) {
      listener();
    }
  }

  @override
  w.Widget build(w.BuildContext context) {
    return w.Navigator(
      key: const w.ValueKey('editor-navigator'),
      popBehavior: const w.PopBehavior(escapeEnabled: false),
      pages: [
        w.TerminalPage<dynamic>(
          key: const w.ValueKey('editor-workbench'),
          name: '/',
          child: workbenchBuilder(context),
        ),
      ],
      // The workbench is the root page: it is never popped.
      onPopPage: (route, result) => false,
    );
  }

  @override
  void addListener(void Function() listener) => _listeners.add(listener);

  @override
  void removeListener(void Function() listener) => _listeners.remove(listener);
}
