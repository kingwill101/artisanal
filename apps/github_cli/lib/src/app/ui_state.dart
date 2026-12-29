import 'package:artisanal_widgets/widgets.dart' as w;

import 'layout_mode.dart';
import 'theme.dart';

/// One previous dashboard location for Back navigation.
final class GithubNavigationHistoryEntry {
  const GithubNavigationHistoryEntry({
    this.repository,
    this.owner,
    required this.tabIndex,
    this.number,
  });

  final String? repository;
  final String? owner;
  final int tabIndex;

  /// Selected item number in that tab, when known.
  final int? number;
}

final class GithubDashboardUiState {
  GithubDashboardLayoutMode layoutMode = GithubDashboardLayoutMode.split;
  int themeIndex = 0;

  /// Whether the diff view shows the files sidebar (toggle with `F`;
  /// auto-hidden on narrow detail panes regardless).
  bool showDiffFiles = true;

  /// Invoked after [themeIndex] changes (for persistence).
  void Function(int themeIndex)? onThemeIndexChanged;

  /// Recent search queries, most recent first (max 10).
  final List<String> savedSearches = <String>[];

  /// Back-stack of previous dashboard targets (link jumps, repo
  /// switches), restored via Escape / palette Back.
  final List<GithubNavigationHistoryEntry> navigationHistory =
      <GithubNavigationHistoryEntry>[];

  /// Invoked after [savedSearches] changes (for persistence).
  void Function()? onSavedSearchesChanged;

  void recordSavedSearch(String query) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    savedSearches.remove(trimmed);
    savedSearches.insert(0, trimmed);
    if (savedSearches.length > 10) {
      savedSearches.removeRange(10, savedSearches.length);
    }
    onSavedSearchesChanged?.call();
  }

  w.DiffViewMode diffViewMode = w.DiffViewMode.unified;
  bool commandPaletteOpen = false;

  GithubDashboardThemeChoice get themeChoice =>
      githubDashboardThemes[themeIndex];
}
