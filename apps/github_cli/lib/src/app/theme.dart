import 'package:artisanal_widgets/widgets.dart' as w;
import 'package:artisanal_widgets/themes.dart' show PresetThemes;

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
    label: 'default',
    theme: PresetThemes.defaultPreset,
  ),
  GithubDashboardThemeChoice(label: 'github', theme: PresetThemes.github),
  GithubDashboardThemeChoice(
    label: 'tokyonight',
    theme: PresetThemes.tokyonight,
  ),
  GithubDashboardThemeChoice(label: 'gruvbox', theme: PresetThemes.gruvbox),
  GithubDashboardThemeChoice(
    label: 'rosepine',
    theme: PresetThemes.rosepine,
  ),
  GithubDashboardThemeChoice(label: 'matrix', theme: PresetThemes.matrix),
];
