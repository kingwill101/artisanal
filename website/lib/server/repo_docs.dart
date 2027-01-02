import 'package:jaspr_docs_shell/pages.dart';

import '../site.dart';
import 'repo_files.dart';

export 'package:jaspr_docs_shell/pages.dart';

/// Section order, page order and optional short titles. The empty section
/// contains the landing links. Null keeps the page's Markdown heading.
const _sections = <String, Map<String, String?>>{
  '': {
    introductionId: null,
    'installation': null,
    'quick-start': null,
  },
  'Core Concepts': {
    'concepts/architecture': null,
    'concepts/renderer': null,
    'concepts/rendering-model': null,
    'concepts/components': null,
    'concepts/input': null,
    'concepts/keybindings': null,
    'concepts/layout': null,
  },
  'Behaviors': {
    'behaviors/input': null,
    'behaviors/colorprofile': 'Color support',
    'behaviors/inline_tui': 'Inline output',
    'behaviors/replay': 'Record and replay',
  },
  'Prompts & CLI': {
    'components/console': 'Console',
    'components/args': 'Commands and flags',
    'components/io_components': 'Console components',
    'components/bubbles': 'Prompts and controls',
  },
  'Widgets': {
    'guides/widgets': 'Build a widget app',
    'widgets/index': 'Component directory',
    'widgets/state': 'State and builders',
    'concepts/widget_layout': 'Layout and constraints',
    'widgets/layout': 'Layout widgets',
    'widgets/text': 'Text and selection',
    'widgets/controls': 'Buttons and controls',
    'widgets/input': 'Input and shortcuts',
    'widgets/collections': 'Lists and tables',
    'widgets/navigation': 'Navigation',
    'widgets/dialogs': 'Dialogs and overlays',
    'widgets/feedback': 'Status and feedback',
    'widgets/charts': 'Chart widgets',
    'widgets/editors': 'Editors and diffs',
    'widgets/workflows': 'Workflow panels',
    'behaviors/animation': 'Animation',
  },
  'Text & styling': {
    'components/layout': 'Text layout',
    'components/style': 'Styling',
    'components/markdown': 'Markdown',
    'components/charting': 'Charts',
  },
  'Terminal & rendering': {
    'components/terminal': 'Terminal I/O',
    'components/terminal_graphics': 'Images',
    'components/uv': 'Ultraviolet',
  },
  'Editors': {
    'components/editors/index': null,
    'components/editors/fundamentals': null,
    'components/editors/editing': null,
    'components/editors/presentation': null,
    'components/editors/language-tooling': null,
    'components/editors/integration': null,
  },
  'Guides': {
    'guides/tui': null,
    'guides/testing': null,
    'guides/capture': null,
    'guides/agents': null,
    'guides/customizing': null,
    'guides/design': null,
    'guides/games': null,
    'guides/graphics': null,
    'guides/long-lists': null,
    'guides/motion': null,
    'guides/performance': null,
    'guides/prompts': null,
  },
  'API Reference': {
    'reference/unicode': null,
    'reference/program_status': null,
    'reference/diff_rebuild': null,
  },
};

final _sectionsById = {
  for (final section in _sections.entries)
    for (final id in section.value.keys) id: section.key,
};

String sidebarTitle(RepoDoc doc) => _sections[doc.categoryLabel]?[doc.id] ?? doc.title;

/// Include new pages even before they are placed in the navigation.
List<RepoDoc> loadRepoDocs() {
  final docs = readPages(
    repoDocsDir(),
    origin: siteOrigin,
    include: publishedDoc,
    category: (doc) => _sectionsById[doc.id] ?? 'API Reference',
  );
  final byId = {for (final doc in docs) doc.id: doc};
  return [
    for (final id in _sectionsById.keys)
      if (byId.remove(id) case final doc?) doc,
    ...(byId.values.toList()..sort((a, b) => a.id.compareTo(b.id))),
  ];
}
