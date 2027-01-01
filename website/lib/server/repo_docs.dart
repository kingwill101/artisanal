import 'package:jaspr_docs_shell/pages.dart';
export 'package:jaspr_docs_shell/pages.dart';

import 'repo_files.dart';

const siteOrigin = 'https://artisanal.dev';

List<RepoDoc> loadRepoDocs() =>
    readPages(repoDocsDir(), origin: siteOrigin, include: publishedDoc, category: categoryLabelForDoc)
      ..sort(compareDocsBySidebarOrder);

/// Sidebar doc order for the published docs (single source of truth for the
/// sidebar, `/llms.txt`, prev/next links, and the MCP docs server). This list
/// was previously a frozen JSON snapshot (`sidebars-data.json`) carried over
/// from the Docusaurus `sidebars.ts`; the Dart loaders now own it directly.
/// Published docs missing from this list are appended alphabetically by id.
const List<String> sidebarDocOrder = [
  'docs_index',
  'installation',
  'quick-start',
  // Core Concepts
  'concepts/architecture',
  'workspace_architecture',
  'concepts/renderer',
  // Behaviors
  'behaviors/input',
  'behaviors/colorprofile',
  'behaviors/inline_tui',
  'behaviors/replay',
  // Prompts & CLI
  'components/console',
  'components/args',
  'components/io_components',
  // Widgets
  'guides/widgets',
  'concepts/widget_layout',
  'behaviors/animation',
  // Components
  'components/bubbles',
  // Text & styling
  'components/layout',
  'components/style',
  'components/markdown',
  'components/charting',
  // Terminal & rendering
  'components/terminal',
  'components/terminal_graphics',
  'components/uv',
  // Editors
  'components/editors/index',
  'components/editors/fundamentals',
  'components/editors/editing',
  'components/editors/presentation',
  'components/editors/language-tooling',
  'components/editors/integration',
  // Guides
  'guides/tui',
  'guides/testing',
  'guides/capture',
  // API Reference
  'reference/unicode',
  'reference/program_status',
];

/// Sorts docs with explicit sidebar entries first (in sidebar order), then any
/// remaining docs alphabetically by id, matching the old Docusaurus catalog.
int compareDocsBySidebarOrder(RepoDoc a, RepoDoc b) {
  final aIndex = sidebarDocOrder.indexOf(a.id);
  final bIndex = sidebarDocOrder.indexOf(b.id);
  if (aIndex >= 0 && bIndex >= 0) return aIndex.compareTo(bIndex);
  if (aIndex >= 0) return -1;
  if (bIndex >= 0) return 1;
  return a.id.compareTo(b.id);
}

/// The three entry pages sit above the collapsible topic groups.
String categoryLabelForDoc(RepoDoc doc) {
  if (const {'docs_index', 'installation', 'quick-start'}.contains(doc.id)) return '';
  if (const {'guides/widgets', 'concepts/widget_layout', 'behaviors/animation'}.contains(doc.id)) return 'Widgets';
  if (doc.id == 'workspace_architecture') return 'Core Concepts';
  return switch (doc.category) {
    'concepts' => 'Core Concepts',
    'behaviors' => 'Behaviors',
    'guides' => 'Guides',
    'reference' => 'API Reference',
    'components' => switch (doc.id) {
      _ when doc.id.startsWith('components/editors/') => 'Editors',
      'components/console' || 'components/args' || 'components/io_components' => 'Prompts & CLI',
      'components/bubbles' => 'Prompts & CLI',
      'components/layout' || 'components/style' || 'components/markdown' || 'components/charting' => 'Text & styling',
      _ => 'Terminal & rendering',
    },
    _ => 'API Reference',
  };
}
