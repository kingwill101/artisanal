import 'package:artisanal_widgets/widgets.dart' as w;
import 'package:artisanal_widgets/themes.dart' show OpenCodeThemes;

final class GithubDashboardThemeChoice {
  GithubDashboardThemeChoice({
    required this.label,
    required w.Theme Function() theme,
  }) : _themeFactory = theme;

  final String label;
  final w.Theme Function() _themeFactory;
  w.Theme? _cachedTheme;

  w.Theme theme() => _cachedTheme ??= _themeFactory();
}

final githubDashboardThemes = <GithubDashboardThemeChoice>[
  GithubDashboardThemeChoice(
    label: 'opencode',
    theme: OpenCodeThemes.opencode,
  ),
  GithubDashboardThemeChoice(label: 'github', theme: OpenCodeThemes.github),
  GithubDashboardThemeChoice(
    label: 'tokyonight',
    theme: OpenCodeThemes.tokyonight,
  ),
  GithubDashboardThemeChoice(label: 'gruvbox', theme: OpenCodeThemes.gruvbox),
  GithubDashboardThemeChoice(
    label: 'rosepine',
    theme: OpenCodeThemes.rosepine,
  ),
  GithubDashboardThemeChoice(label: 'matrix', theme: OpenCodeThemes.matrix),
];
