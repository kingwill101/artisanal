import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import '../server/examples_registry.dart';
import '../server/repo_files.dart';
import 'live_demo.dart';
import 'run_snippet.dart';

/// The live gallery is ordered independently of the complete package catalog.
const featuredPorts = [
  'fireworks',
  'koi',
  'shooter',
  'regions',
  'dashboard',
  'ink',
  'runner',
  'radar',
  'desktop',
  'graph',
  'rollout',
  'ridgeline',
  'trace',
  'assistant',
  'logs',
  'finder',
  'deploy',
];

/// Short routes into the concepts taught by the interactive TUI guides.
const _guides = {
  'Counter': 'counter',
  'List box': 'list_simple',
  'Table': 'table',
  'Tree': 'tree_view',
  'Chat': 'chat',
  'Shader': 'shader',
  'Spring motion': 'motion_glide',
  'Drawing canvas': 'ink',
  'Filter a list': 'list_default',
};

class ExamplesIndex extends StatelessComponent {
  const ExamplesIndex({super.key});

  @override
  Component build(BuildContext context) {
    final registry = ExamplesRegistry.load();
    final live = {
      for (final entry in registry.entries)
        if (entry.liveDemoId case final id?) id: entry,
    };
    final ports = {
      for (final entry in registry.entries)
        if (entry.port != null) entry.port!: entry,
    };
    return div(classes: 'examples-index', [
      nav(
        classes: 'gallery-jump',
        attributes: {'aria-label': 'Browse examples'},
        [
          a(href: '#showcase', [Component.text('Live gallery')]),
          a(href: '#guides', [Component.text('Learn by example')]),
          a(href: '#ports', [Component.text('TUI examples (${ports.length})')]),
          a(href: '#catalog', [Component.text('All examples (${registry.entries.length})')]),
        ],
      ),
      div(id: 'showcase', [
        for (final name in featuredPorts) _showcase(registry, ports[name]!),
      ]),
      h2(id: 'guides', [Component.text('Learn by example')]),
      div(classes: 'example-directory guide-links', [
        for (final guide in _guides.entries)
          a(href: registry.routeFor(live[guide.value]!), [Component.text(guide.key)]),
      ]),
      h2(id: 'ports', [Component.text('TUI examples')]),
      p([
        Component.text('Explore the Dart versions of the '),
        a(href: 'https://tui-sdk.dev/docs/examples', [Component.text('TUI examples')]),
        Component.text('. Each opens with a live terminal and its source.'),
      ]),
      div(classes: 'port-links', [
        for (final name in ports.keys.toList()..sort())
          a(href: registry.routeFor(ports[name]!), [Component.text(name)]),
      ]),
      h2(id: 'catalog', [Component.text('All examples')]),
      for (final category in registry.categories) ...[
        h3(id: category.id, [Component.text(category.label)]),
        div(classes: 'example-directory', [
          for (final entry in registry.inCategory(category.id))
            a(href: registry.routeFor(entry), [
              span([Component.text(entry.title)]),
              small([Component.text(entry.browserSupported ? 'Live' : 'Source')]),
            ]),
        ]),
      ],
    ]);
  }

  Component _showcase(ExamplesRegistry registry, ExampleEntry entry) {
    final route = registry.routeFor(entry);
    return section(id: entry.port, classes: 'showpiece', [
      h2([
        a(href: route, [Component.text(entry.title)]),
      ]),
      p([Component.text(entry.tagline)]),
      DemoWindow(
        title: entry.displaySource.split('/').last,
        source: readRepoText(entry.displaySource),
        preview: LiveDemo(
          demoId: entry.liveDemoId!,
          title: entry.title,
          height: 440,
          frameTick: entry.frameTick,
          mouse: entry.mouse,
          caption: '',
          recycle: true,
        ),
      ),
      div(classes: 'showpiece-foot', [
        if (entry.run != null) code([Component.text(entry.run!)]),
        a(href: route, [Component.text('Open example ↗')]),
      ]),
    ]);
  }
}
