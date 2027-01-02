import 'package:artisanal/style.dart' show Arrows, DotChars;
import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import '../server/examples_registry.dart';
import '../site.dart';
import 'hero_demo_browser.dart';

/// The homepage, modeled on vercel-labs/tui's homepage: hero with a large
/// statement and tabbed live-demo browser, alternating lit sections, metric
/// cards, and a final command CTA. Numbers are read from the real repo instead
/// of invented.
class HomePage extends StatelessComponent {
  const HomePage({required this.registry, required this.docCount, super.key});

  final ExamplesRegistry registry;
  final int docCount;

  @override
  Component build(BuildContext context) {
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
              p(classes: 'home-stat-note', [
                Component.text(
                  'Also available: artisanal_widgets ${DotChars.middle} '
                  'ultraviolet ${DotChars.middle} artisanal_capture',
                ),
              ]),
            ]),
          ]),
          div(classes: 'home-showcase', [
            const HeroDemoBrowser(),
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
                strong([
                  Component.text(
                    'Model ${Arrows.right} update ${Arrows.right} view.',
                  ),
                ]),
                Component.text(
                  ' The same program runs in a terminal, in a test harness, and in a browser tab. No server process and no PTY.',
                ),
              ]),
              a(classes: 'home-link', href: '/docs/concepts/architecture', [
                Component.text('Read the architecture ${Arrows.right}'),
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
                Component.text('dart create -t console hello\n'),
                span(classes: 'prompt-dollar', [Component.text(r'$ ')]),
                Component.text('cd hello\n'),
                span(classes: 'prompt-dollar', [Component.text(r'$ ')]),
                Component.text('dart pub add artisanal'),
              ]),
            ]),
            statCard('${registry.entries.length}', 'example pages', 'to explore', 1),
            statCard('${registry.browserSupportedCount}', 'browser demos', 'with live output', registry.browserSupportedCount / registry.entries.length),
            statCard('$docCount', 'hand-written docs', 'with practical guides', 1),
          ]),
        ]),
      ]),
      section(classes: 'home-section lit', [
        div(classes: 'home-wrap', [
          div(classes: 'home-section-head', [
            h2([
              Component.text('Pick the layer'),
              br(),
              Component.text('your idea needs.'),
            ]),
            div([
              p(classes: 'home-statement', [
                strong([Component.text('From one prompt to a full TUI.')]),
                Component.text(
                  ' You do not need the whole toolkit for every script. Start with Console, add the TEA runtime or widgets when the app grows.',
                ),
              ]),
              a(classes: 'home-link', href: docsPath, [
                Component.text(
                  'Start reading the docs ${Arrows.right}',
                ),
              ]),
            ]),
          ]),
          div(classes: 'home-card-grid', [
            card(
              '01',
              'For scripts and CLIs',
              'Make output worth reading.',
              'Prompts, progress, tables, errors, and status messages that feel considered—not cobbled together from escape codes.',
              '/docs/components/console',
              'Explore console tools',
            ),
            card(
              '02',
              'For interactive apps',
              'Give the terminal a heartbeat.',
              'Build responsive interfaces with a small Model, update, and view loop that keeps state and side effects understandable.',
              '/docs/guides/tui',
              'Build your first TUI',
            ),
            card(
              '03',
              'For richer interfaces',
              'Compose, instead of coordinate.',
              'Reach for screens, forms, lists, editors, and navigation from a widget system that feels familiar to Dart developers.',
              '/docs/guides/widgets',
              'Browse the widgets',
            ),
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

  Component card(
    String number,
    String eyebrow,
    String title,
    String description,
    String href,
    String linkLabel,
  ) {
    return article(classes: 'home-card', [
      div(classes: 'home-card-meta', [
        span(classes: 'home-card-eyebrow', [Component.text(eyebrow)]),
        span(classes: 'home-card-eyebrow', [Component.text(number)]),
      ]),
      p(classes: 'home-card-number', [Component.text(number)]),
      h3([Component.text(title)]),
      p([Component.text(description)]),
      a(classes: 'home-link', href: href, [
        Component.text('$linkLabel ${Arrows.right}'),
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
