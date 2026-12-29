import 'dart:convert';
import 'dart:io';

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
