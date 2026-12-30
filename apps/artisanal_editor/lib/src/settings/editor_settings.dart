import 'dart:convert';
import 'dart:io';

import 'package:artisanal_widgets/widgets.dart' show OpenCodeThemes;
import 'package:path/path.dart' as p;

/// Per-language tool overrides (`languages.<id>` in JSON).
final class EditorLanguageSettings {
  const EditorLanguageSettings({
    this.lspCommand,
    this.debugAdapter,
    this.debugLaunchArguments = const {},
  });

  /// Language server command line (whitespace-split), if overridden.
  final String? lspCommand;

  /// Debug adapter command line for this language, if overridden.
  final String? debugAdapter;

  /// Extra DAP launch arguments for this language's adapter,
  /// merged over the editor's defaults (e.g. `type`/`console`
  /// for CodeLLDB, or a `program` override for compiled languages).
  final Map<String, Object?> debugLaunchArguments;

  Map<String, Object?> toJson() => {
    if (lspCommand != null) 'lspCommand': lspCommand,
    if (debugAdapter != null) 'debugAdapter': debugAdapter,
    if (debugLaunchArguments.isNotEmpty)
      'debugLaunchArguments': debugLaunchArguments,
  };

  factory EditorLanguageSettings.fromJson(Map<String, Object?> json) {
    String? stringField(String key) {
      final value = json[key];
      return value is String && value.isNotEmpty ? value : null;
    }

    final rawArgs = json['debugLaunchArguments'];
    return EditorLanguageSettings(
      lspCommand: stringField('lspCommand'),
      debugAdapter: stringField('debugAdapter'),
      debugLaunchArguments: rawArgs is Map
          ? {
              for (final entry in rawArgs.entries)
                if (entry.key is String) entry.key as String: entry.value,
            }
          : const {},
    );
  }

  @override
  bool operator ==(Object other) =>
      other is EditorLanguageSettings &&
      other.lspCommand == lspCommand &&
      other.debugAdapter == debugAdapter &&
      jsonEncode(other.debugLaunchArguments) ==
          jsonEncode(debugLaunchArguments);

  @override
  int get hashCode => Object.hash(
    lspCommand,
    debugAdapter,
    jsonEncode(debugLaunchArguments),
  );
}

/// User-editable editor preferences persisted as JSON.
final class EditorSettings {
  const EditorSettings({
    this.showLineNumbers = true,
    this.softWrap = false,
    this.theme = 'ayu',
    this.debugAdapter = 'dart debug_adapter',
    this.showInlayHints = true,
    this.languages = const {},
    this.snippetVariables = const {},
  });

  final bool showLineNumbers;
  final bool softWrap;

  /// Theme name from [OpenCodeThemes.names].
  final String theme;

  /// Debug adapter command line (whitespace-split) for DAP sessions.
  final String debugAdapter;

  /// Whether LSP inlay hints are shown inline.
  final bool showInlayHints;

  /// Per-language tool overrides keyed by language id.
  final Map<String, EditorLanguageSettings> languages;

  /// Extra snippet variables supplied to language services
  /// (e.g. a configured `$CLIPBOARD`); explicit entries win over
  /// the computed context.
  final Map<String, String> snippetVariables;

  /// Settings for [languageId], or null when unconfigured.
  EditorLanguageSettings? languageSettings(String languageId) =>
      languages[languageId];

  EditorSettings copyWith({
    bool? showLineNumbers,
    bool? softWrap,
    String? theme,
    String? debugAdapter,
    bool? showInlayHints,
    Map<String, EditorLanguageSettings>? languages,
    Map<String, String>? snippetVariables,
  }) {
    return EditorSettings(
      showLineNumbers: showLineNumbers ?? this.showLineNumbers,
      softWrap: softWrap ?? this.softWrap,
      theme: theme ?? this.theme,
      debugAdapter: debugAdapter ?? this.debugAdapter,
      showInlayHints: showInlayHints ?? this.showInlayHints,
      languages: languages ?? this.languages,
      snippetVariables: snippetVariables ?? this.snippetVariables,
    );
  }

  Map<String, Object?> toJson() => {
    'showLineNumbers': showLineNumbers,
    'softWrap': softWrap,
    'theme': theme,
    'debugAdapter': debugAdapter,
    'showInlayHints': showInlayHints,
    if (snippetVariables.isNotEmpty) 'snippetVariables': snippetVariables,
    if (languages.isNotEmpty)
      'languages': {
        for (final entry in languages.entries) entry.key: entry.value.toJson(),
      },
  };

  /// Tolerant parse: unknown/missing/wrong-typed fields fall back
  /// to defaults; unknown theme names fall back to `ayu`.
  factory EditorSettings.fromJson(Map<String, Object?> json) {
    bool boolField(String key, bool fallback) {
      final value = json[key];
      return value is bool ? value : fallback;
    }

    final themeValue = json['theme'];
    final theme =
        themeValue is String &&
            OpenCodeThemes.names
                .any((name) => name.toLowerCase() == themeValue.toLowerCase())
        ? OpenCodeThemes.names.firstWhere(
            (name) => name.toLowerCase() == themeValue.toLowerCase(),
          )
        : 'ayu';
    final debugAdapter = json['debugAdapter'];
    return EditorSettings(
      showLineNumbers: boolField('showLineNumbers', true),
      softWrap: boolField('softWrap', false),
      theme: theme,
      debugAdapter: debugAdapter is String && debugAdapter.isNotEmpty
          ? debugAdapter
          : 'dart debug_adapter',
      showInlayHints: boolField('showInlayHints', true),
      languages: _languagesFromJson(json['languages']),
      snippetVariables: _stringMapFromJson(json['snippetVariables']),
    );
  }

  /// Settings file for a workspace [root]:
  /// `<root>/.artisanal/settings.json`.
  static String pathFor(String root) =>
      p.join(root, '.artisanal', 'settings.json');

  /// Loads settings from [path] synchronously at startup. Any
  /// failure (missing/corrupt file) yields defaults — settings
  /// must never block the editor from opening.
  static EditorSettings load(String path) {
    try {
      final file = File(path);
      if (!file.existsSync()) return const EditorSettings();
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is Map<String, Object?>) {
        return EditorSettings.fromJson(decoded);
      }
      return const EditorSettings();
    } catch (_) {
      return const EditorSettings();
    }
  }

  /// Persists settings (best-effort; failures are ignored).
  Future<void> save(String path) async {
    try {
      final file = File(path);
      await file.parent.create(recursive: true);
      await file.writeAsString(
        const JsonEncoder.withIndent('  ').convert(toJson()),
      );
    } catch (_) {
      // Best-effort persistence.
    }
  }


  static Map<String, EditorLanguageSettings> _languagesFromJson(
    Object? value,
  ) {
    if (value is! Map) return const {};
    return {
      for (final entry in value.entries)
        if (entry.key is String && entry.value is Map)
          entry.key as String: EditorLanguageSettings.fromJson(
            (entry.value as Map).map(
              (key, element) => MapEntry('$key', element),
            ),
          ),
    };
  }

  @override
  bool operator ==(Object other) =>
      other is EditorSettings &&
      other.showLineNumbers == showLineNumbers &&
      other.softWrap == softWrap &&
      other.theme == theme &&
      other.debugAdapter == debugAdapter &&
      other.showInlayHints == showInlayHints &&
      _languagesEqual(other.languages, languages) &&
      _stringMapsEqual(other.snippetVariables, snippetVariables);

  static Map<String, String> _stringMapFromJson(Object? value) {
    if (value is! Map) return const {};
    return {
      for (final entry in value.entries)
        if (entry.key is String && entry.value is String)
          entry.key as String: entry.value as String,
    };
  }

  static bool _stringMapsEqual(Map<String, String> a, Map<String, String> b) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (b[entry.key] != entry.value) return false;
    }
    return true;
  }

  static bool _languagesEqual(
    Map<String, EditorLanguageSettings> a,
    Map<String, EditorLanguageSettings> b,
  ) {
    if (a.length != b.length) return false;
    for (final entry in a.entries) {
      if (b[entry.key] != entry.value) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    showLineNumbers,
    softWrap,
    theme,
    debugAdapter,
    showInlayHints,
    Object.hashAll(
      languages.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    Object.hashAll(
      snippetVariables.entries.map((e) => Object.hash(e.key, e.value)),
    ),
  );

  @override
  String toString() =>
      'EditorSettings(lines: $showLineNumbers, wrap: $softWrap, theme: $theme)';
}
