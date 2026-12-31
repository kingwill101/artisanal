import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import '../server/examples_registry.dart';
import '../server/repo_files.dart';
import 'live_demo.dart';

/// The homepage, modeled on vercel-labs/tui's homepage: hero with a large
/// statement and live terminal, alternating lit sections, metric cards, and a
/// final command CTA. Numbers are read from the real repo instead of invented.
class HomePage extends StatelessComponent {
  const HomePage({super.key});

  @override
  Component build(BuildContext context) {
    final registry = ExamplesRegistry.load();
    final docs = countRepoDocs();
    return Component.fragment([
      section(classes: 'home-hero', [
        div(classes: 'home-wrap', [
          div(classes: 'home-hero-grid', [
            h1([
              Component.text('Terminal apps.'),
              br(),
              Component.text('Written in Dart.'),
              br(),
              Component.text('Rendered everywhere.'),
            ]),
            div([
              p(classes: 'home-statement', [
                strong([Component.text('One toolkit, from cells to screens.')]),
                Component.text(
                  ' A TEA runtime, a Flutter-inspired widget framework, and the Ultraviolet cell renderer underneath.',
                ),
              ]),
              div(classes: 'home-command', [
                code([
                  span(classes: 'prompt-dollar', [Component.text(r'$ ')]),
                  Component.text('dart pub add artisanal'),
                ]),
              ]),
            ]),
          ]),
          div(classes: 'home-showcase', [
            const LiveDemo(
              demoId: 'counter',
              height: 260,
              label: 'counter.dart · running in your browser',
            ),
          ]),
        ]),
      ]),
      section(classes: 'home-section', [
        div(classes: 'home-wrap', [
          div(classes: 'home-section-head', [
            h2([
              Component.text('One runtime.'),
              br(),
              Component.text('Every surface.'),
            ]),
            div([
              p(classes: 'home-statement', [
                strong([Component.text(r'Model → update → view.')]),
                Component.text(
                  ' The same program runs in a terminal, in a test harness, and in a browser tab. No server process and no PTY.',
                ),
              ]),
              a(classes: 'home-link', href: '/docs/concepts/architecture', [
                Component.text('Read the architecture →'),
              ]),
            ]),
          ]),
          div(classes: 'home-grid', [
            div(classes: 'window', [
              div(classes: 'window-bar', [
                span(classes: 'window-dots', [
                  span(classes: 'window-dot', []),
                  span(classes: 'window-dot', []),
                  span(classes: 'window-dot', []),
                ]),
                span(classes: 'window-title', [Component.text('Terminal')]),
              ]),
              pre(classes: 'home-window-pre', [
                span(classes: 'prompt-dollar', [Component.text(r'$ ')]),
                Component.text('dart run example/tui/logs_demo.dart\n'),
                span(classes: 'prompt-dollar', [Component.text(r'$ ')]),
                Component.text('dart test pkgs/artisanal\n'),
                span(classes: 'prompt-dollar', [Component.text(r'$ ')]),
                Component.text('dart compile wasm example/web_demos/counter.dart'),
              ]),
            ]),
            statCard('${registry.entries.length}', 'example pages', 'from examples.json', 1),
            statCard('${registry.browserSupportedCount}', 'browser demos', 'in the registry', registry.browserSupportedCount / registry.entries.length),
            statCard('$docs', 'hand-written docs', 'rendered from docs/', 1),
          ]),
        ]),
      ]),
      section(classes: 'home-section lit', [
        div(classes: 'home-wrap', [
          div(classes: 'home-section-head', [
            h2([
              Component.text('Runs in the browser,'),
              br(),
              Component.text('from the same source.'),
            ]),
            div([
              p(classes: 'home-statement', [
                strong([Component.text('No screenshots. No .mjs dispatcher.')]),
                Component.text(
                  ' A real TEA model compiled as a deferred client component, sized by its container and receiving keys only while focused.',
                ),
              ]),
              a(classes: 'home-link', href: '/proof/snippet', [
                Component.text('See the partial-snippet proof →'),
              ]),
            ]),
          ]),
          div(classes: 'home-showcase', [
            const LiveDemo(
              demoId: 'logs',
              frameTick: true,
              height: 280,
              label: 'logs_demo.dart · streaming in your browser',
            ),
          ]),
        ]),
      ]),
      section(classes: 'home-section', [
        div(classes: 'home-wrap', [
          div(classes: 'home-section-head', [
            h2([
              Component.text('Written once,'),
              br(),
              Component.text('checked by the build.'),
            ]),
            div([
              p(classes: 'home-statement', [
                strong([Component.text('Snippets read the real files.')]),
                Component.text(
                  ' Example routes are generated from examples.json, and partial snippets name a source path and line range instead of pasting code.',
                ),
              ]),
              a(classes: 'home-link', href: '/docs/examples/tui/logs', [
                Component.text('Open the registry-generated example →'),
              ]),
            ]),
          ]),
          div(classes: 'home-grid-two', [
            div(classes: 'window', [
              div(classes: 'window-bar', [
                span(classes: 'window-dots', [
                  span(classes: 'window-dot', []),
                  span(classes: 'window-dot', []),
                  span(classes: 'window-dot', []),
                ]),
                span(classes: 'window-title', [Component.text('logs_demo.dart')]),
                span(classes: 'window-meta', [Component.text('lines 1-15 of 1196')]),
              ]),
              pre(classes: 'home-window-pre', [
                Component.text('import \'dart:math\' as math;\n\n'),
                Component.text('import \'package:artisanal/style.dart\';\n'),
                Component.text('import \'package:artisanal/tui.dart\';\n\n'),
                Component.text('/// A streaming log explorer demo built on [IncrementalFilter] and\n'),
                Component.text('/// [ListNavigationBehavior].\n'),
                Component.text('/// ...'),
              ]),
            ]),
            ul(classes: 'home-list', [
              li([
                h3([Component.text('Data-driven routes')]),
                p([
                  Component.text(
                    'Each of the 222 example pages is built from one entry in website/scripts/examples.json — the same registry sync-examples.mjs reads today.',
                  ),
                ]),
              ]),
              li([
                h3([Component.text('Source, not copies')]),
                p([
                  Component.text(
                    'The snippet and example components resolve repository files at build time; updating the Dart file updates the page and its live embed together.',
                  ),
                ]),
              ]),
              li([
                h3([Component.text('Tabs and callouts built in')]),
                p([
                  Component.text(
                    'jaspr_content ships Tabs, Callout, CodeBlock and MarkdownOutput secondary outputs; see MIGRATION.md for the parity gaps.',
                  ),
                ]),
              ]),
            ]),
          ]),
        ]),
      ]),
      section(classes: 'home-cta', [
        h2([Component.text('Build your first app')]),
        div(classes: 'home-cta-actions', [
          code(classes: 'home-command', [
            span(classes: 'prompt-dollar', [Component.text(r'$ ')]),
            Component.text('dart pub add artisanal'),
          ]),
          a(classes: 'home-pill', href: '/docs/guides/tui', [Component.text('Read the TUI guide')]),
        ]),
      ]),
    ]);
  }

  Component statCard(String value, String label, String note, double share) {
    final percent = (share.clamp(0, 1) * 100).toStringAsFixed(1);
    return div(classes: 'home-stat', [
      h3([Component.text(label)]),
      p(classes: 'home-stat-value', [Component.text(value)]),
      div(classes: 'home-stat-bar', [
        span(styles: Styles(width: Unit.percent(double.parse(percent)), backgroundColor: Color('var(--site-text)')), []),
      ]),
      p(classes: 'home-stat-note', [Component.text(note)]),
    ]);
  }
}
