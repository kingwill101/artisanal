/// Cloudflare redirects for old documentation routes.
class RedirectRule {
  const RedirectRule(this.from, this.to);
  final String from;
  final String to;
}

const List<RedirectRule> legacyUppercaseRedirects = [
  RedirectRule('/docs/ANIMATION', '/docs/animation'),
  RedirectRule('/docs/ARCHITECTURE', '/docs/architecture'),
  RedirectRule('/docs/ARGS', '/docs/args'),
  RedirectRule('/docs/BUBBLES', '/docs/bubbles'),
  RedirectRule('/docs/CHARTING', '/docs/charting'),
  RedirectRule('/docs/COLORPROFILE', '/docs/colorprofile'),
  RedirectRule('/docs/CONSOLE', '/docs/console'),
  RedirectRule('/docs/DOCS_INDEX', '/docs/docs_index'),
  RedirectRule('/docs/INLINE_TUI', '/docs/inline_tui'),
  RedirectRule('/docs/IO_COMPONENTS', '/docs/io_components'),
  RedirectRule('/docs/LAYOUT', '/docs/layout'),
  RedirectRule('/docs/LIQUID', '/docs/docs_index'),
  RedirectRule('/docs/MARKDOWN', '/docs/markdown'),
  RedirectRule('/docs/RENDERER', '/docs/renderer'),
  RedirectRule('/docs/REPLAY', '/docs/replay'),
  RedirectRule('/docs/STYLE', '/docs/style'),
  RedirectRule('/docs/TERMINAL', '/docs/terminal'),
  RedirectRule('/docs/TERMINAL_GRAPHICS', '/docs/terminal_graphics'),
  RedirectRule('/docs/TESTING', '/docs/testing'),
  RedirectRule('/docs/TUI', '/docs/tui'),
  RedirectRule('/docs/UNICODE', '/docs/unicode'),
  RedirectRule('/docs/UV', '/docs/uv'),
  RedirectRule('/docs/WIDGETS', '/docs/widgets'),
  RedirectRule('/docs/TUI_INLINE_SUPPORT_PLAN', '/docs/inline_tui'),
];

const List<RedirectRule> iaCategoryRedirects = [
  RedirectRule('/docs', '/docs/docs_index'),
  RedirectRule('/docs/animation', '/docs/behaviors/animation'),
  RedirectRule('/docs/architecture', '/docs/concepts/architecture'),
  RedirectRule('/docs/args', '/docs/components/args'),
  RedirectRule('/docs/bubbles', '/docs/components/bubbles'),
  RedirectRule('/docs/capture', '/docs/guides/capture'),
  RedirectRule('/docs/charting', '/docs/components/charting'),
  RedirectRule('/docs/colorprofile', '/docs/behaviors/colorprofile'),
  RedirectRule('/docs/console', '/docs/components/console'),
  RedirectRule('/docs/diff_rebuild', '/docs/reference/diff_rebuild'),
  RedirectRule('/docs/editors', '/docs/components/editors'),
  RedirectRule('/docs/editors/editing', '/docs/components/editors/editing'),
  RedirectRule('/docs/editors/fundamentals', '/docs/components/editors/fundamentals'),
  RedirectRule('/docs/editors/integration', '/docs/components/editors/integration'),
  RedirectRule('/docs/editors/language-tooling', '/docs/components/editors/language-tooling'),
  RedirectRule('/docs/editors/presentation', '/docs/components/editors/presentation'),
  RedirectRule('/docs/inline_tui', '/docs/behaviors/inline_tui'),
  RedirectRule('/docs/io_components', '/docs/components/io_components'),
  RedirectRule('/docs/layout', '/docs/components/layout'),
  RedirectRule('/docs/liquid', '/docs/docs_index'),
  RedirectRule('/docs/guides/experimental/liquid', '/docs/docs_index'),
  RedirectRule('/docs/markdown', '/docs/components/markdown'),
  RedirectRule('/docs/math_rendering_design', '/docs/components/markdown'),
  RedirectRule('/docs/reference/math_rendering_design', '/docs/components/markdown'),
  RedirectRule('/docs/concepts', '/docs/concepts/architecture'),
  RedirectRule('/docs/behaviors', '/docs/docs_index'),
  RedirectRule('/docs/program_status', '/docs/reference/program_status'),
  RedirectRule('/docs/renderer', '/docs/concepts/renderer'),
  RedirectRule('/docs/replay', '/docs/behaviors/replay'),
  RedirectRule('/docs/style', '/docs/components/style'),
  RedirectRule('/docs/terminal', '/docs/components/terminal'),
  RedirectRule('/docs/terminal_graphics', '/docs/components/terminal_graphics'),
  RedirectRule('/docs/testing', '/docs/guides/testing'),
  RedirectRule('/docs/tui', '/docs/guides/tui'),
  RedirectRule('/docs/unicode', '/docs/reference/unicode'),
  RedirectRule('/docs/uv', '/docs/components/uv'),
  RedirectRule('/docs/widget_layout', '/docs/concepts/widget_layout'),
  RedirectRule('/docs/widgets', '/docs/guides/widgets'),
];

/// Renders the Cloudflare `_redirects` file (same format as before).
String buildRedirects() {
  final buffer = StringBuffer()
    ..writeln('# Legacy uppercase doc URLs (formerly @docusaurus/plugin-client-redirects;')
    ..writeln('# moved here because generated redirect files collide with lowercase')
    ..writeln('# doc pages on case-insensitive filesystems). Served by Cloudflare.');
  for (final rule in legacyUppercaseRedirects) {
    buffer.writeln('${rule.from} ${rule.to} 301');
  }
  buffer
    ..writeln()
    ..writeln('# IA categories (K2): flat doc URLs -> category folder URLs.');
  for (final rule in iaCategoryRedirects) {
    buffer.writeln('${rule.from} ${rule.to} 301');
  }
  return buffer.toString();
}
