import 'package:jaspr/dom.dart';
import 'package:jaspr_content/theme.dart';

/// ContentTheme configured with the geistdocs tokens from DESIGN.md.
ContentTheme buildContentTheme() {
  return ContentTheme(
    primary: ThemeColor(Color('oklch(0.205 0 0)'), dark: Color('oklch(0.946 0 0)')),
    background: ThemeColor(Color('oklch(0.984 0 0)'), dark: Color('oklch(0.027 0 0)')),
    text: ThemeColor(Color('oklch(0.205 0 0)'), dark: Color('oklch(0.946 0 0)')),
  );
}
