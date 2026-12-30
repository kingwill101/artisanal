import 'dart:convert';
import 'dart:io';

import '../models/dashboard_data.dart';
import 'persistence.dart';

/// JSON-file persistence at `$XDG_CONFIG_HOME/github_cli/state.json`
/// (falling back to `~/.config/github_cli/state.json`). All failures
/// are swallowed: preferences are best-effort.
abstract final class GithubCliPersistence {
  /// Set to false by tests so runs never read/write the developer's
  /// real config directory (which would also make theme tests
  /// order-dependent across runs).
  static bool enabled = true;

  static GithubCliSavedState? load() {
    if (!enabled) return null;
    try {
      final file = _stateFile();
      if (file == null || !file.existsSync()) return null;
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map) return null;
      return GithubCliSavedState(
        themeIndex: (decoded['themeIndex'] as num?)?.toInt(),
        repository: decoded['repository'] as String?,
        owner: decoded['owner'] as String?,
        savedSearches: [
          for (final entry in (decoded['savedSearches'] as List?) ?? const [])
            if (entry is String && entry.isNotEmpty) entry,
        ],
      );
    } catch (_) {
      return null;
    }
  }

  static void save(GithubCliSavedState state) {
    if (!enabled) return;
    try {
      final file = _stateFile();
      if (file == null) return;
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(
        jsonEncode({
          if (state.themeIndex != null) 'themeIndex': state.themeIndex,
          if (state.repository != null) 'repository': state.repository,
          if (state.owner != null) 'owner': state.owner,
          if (state.savedSearches.isNotEmpty)
            'savedSearches': state.savedSearches,
        }),
      );
    } catch (_) {
      // Best-effort preferences; never break the dashboard over them.
    }
  }

  /// Loads user keybinding overrides (`actionId -> key specs`) from
  /// `keybinds.json` next to `state.json`. Format:
  /// `{"quit": "ctrl+q", "nextItem": ["j", "down"], "closeItem": "ctrl+x c"}`
  /// — a string is one binding (space-separated = leader sequence),
  /// a list is alternative specs for the same action. Invalid entries
  /// are ignored. Returns {} when disabled/missing/on web.
  static Map<String, List<String>> loadKeybindings({String? path}) {
    if (path == null && !enabled) return const {};
    try {
      final file = path != null ? File(path) : _keybindingsFile();
      if (file == null || !file.existsSync()) return const {};
      final decoded = jsonDecode(file.readAsStringSync());
      if (decoded is! Map) return const {};
      final result = <String, List<String>>{};
      for (final entry in decoded.entries) {
        final id = entry.key;
        if (id is! String || id.isEmpty) continue;
        final specs = <String>[];
        void addSpec(String spec) {
          for (final part in spec.trim().split(RegExp(r'\s+'))) {
            if (part.isNotEmpty) specs.add(part);
          }
        }

        if (entry.value is String) {
          addSpec(entry.value as String);
        } else if (entry.value is List) {
          for (final item in entry.value as List) {
            if (item is String) addSpec(item);
          }
        }
        if (specs.isNotEmpty) result[id] = specs;
      }
      return result;
    } catch (_) {
      return const {};
    }
  }

  /// Loads the stale-while-revalidate snapshot when its target key
  /// matches [targetKey] (repository `owner/repo` or owner login).
  static GithubDashboardData? loadSnapshot({
    String? path,
    required String targetKey,
  }) {
    if (path == null && !enabled) return null;
    try {
      final file = path != null ? File(path) : _snapshotFile();
      if (file == null || !file.existsSync()) return null;
      final parsed = githubDashboardFromSnapshotJson(
        jsonDecode(file.readAsStringSync()),
      );
      if (parsed == null || parsed.targetKey != targetKey) return null;
      return parsed.data;
    } catch (_) {
      return null;
    }
  }

  /// Persists [data] as the first-paint snapshot for its target.
  static void saveSnapshot(GithubDashboardData data, {String? path}) {
    if (path == null && !enabled) return;
    try {
      final file = path != null ? File(path) : _snapshotFile();
      if (file == null) return;
      final scope = data.resolvedScope;
      final targetKey = scope.isRepository
          ? (scope.repository ?? data.repository.nameWithOwner)
          : (scope.owner ?? scope.label);
      file.parent.createSync(recursive: true);
      file.writeAsStringSync(
        jsonEncode(data.toSnapshotJson(targetKey: targetKey)),
      );
    } catch (_) {
      // Best-effort cache; never break the dashboard over it.
    }
  }

  static File? _snapshotFile() {
    final xdg = Platform.environment['XDG_CACHE_HOME'];
    final home = Platform.environment['HOME'];
    final base = (xdg != null && xdg.isNotEmpty)
        ? xdg
        : (home == null || home.isEmpty ? null : '$home/.cache');
    if (base == null) return null;
    return File('$base/github_cli/snapshot.json');
  }

  static File? _keybindingsFile() {
    final state = _stateFile();
    if (state == null) return null;
    return File('${state.parent.path}/keybinds.json');
  }

  static File? _stateFile() {
    final xdg = Platform.environment['XDG_CONFIG_HOME'];
    final home = Platform.environment['HOME'];
    final base = (xdg != null && xdg.isNotEmpty)
        ? xdg
        : (home == null || home.isEmpty ? null : '$home/.config');
    if (base == null) return null;
    return File('$base/github_cli/state.json');
  }
}
