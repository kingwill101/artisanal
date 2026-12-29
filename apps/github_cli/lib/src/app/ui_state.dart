import 'package:artisanal_widgets/widgets.dart' as w;

import 'layout_mode.dart';
import 'theme.dart';

final class GithubDashboardUiState {
  GithubDashboardLayoutMode layoutMode = GithubDashboardLayoutMode.split;
  int themeIndex = 0;

  /// Invoked after [themeIndex] changes (for persistence).
  void Function(int themeIndex)? onThemeIndexChanged;
  w.DiffViewMode diffViewMode = w.DiffViewMode.unified;
  bool commandPaletteOpen = false;

  GithubDashboardThemeChoice get themeChoice =>
      githubDashboardThemes[themeIndex];
}
