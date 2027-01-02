import 'package:jaspr_content/components/callout.dart';
import 'package:jaspr_content/jaspr_content.dart';
import 'package:jaspr_docs_shell/code_highlight.dart';
import 'package:markdown/markdown.dart' as md;

import '../components/example_embed.dart';
import '../components/examples_index.dart';
import '../components/hero_demo_browser.dart';
import '../components/home_page.dart';
import '../components/html_report.dart';
import '../components/not_found_page.dart';
import '../components/run_snippet.dart';
import '../markdown/dart_fence_syntax.dart';
import 'examples_registry.dart';
import 'live_demos.dart';

/// Markdown syntax and components specific to the Artisanal manual.
MarkdownParser artisanalMarkdown() => MarkdownParser(
  documentBuilder: (page) => md.Document(
    blockSyntaxes: [
      DartFenceSyntax(docSlug: snippetDocSlugForPagePath(page.path)),
      ...MarkdownParser.defaultBlockSyntaxes,
    ],
    extensionSet: md.ExtensionSet.gitHubWeb,
  ),
);

List<CustomComponent> siteComponents(ExamplesRegistry registry, int docCount) => [
  Callout(),
  CustomComponent(
    pattern: 'HomePage',
    builder: (_, _, _) => HomePage(registry: registry, docCount: docCount),
  ),
  CustomComponent(
    pattern: 'ExamplesIndex',
    builder: (_, _, _) => const ExamplesIndex(),
  ),
  CustomComponent(
    pattern: 'LiveDemo',
    builder: (_, attributes, _) => liveDemoFromAttributes(attributes),
  ),
  CustomComponent(
    pattern: 'FeaturedApps',
    builder: (_, _, _) => const HeroDemoBrowser(height: 460),
  ),
  CustomComponent(
    pattern: 'HtmlReport',
    builder: (_, _, _) => htmlReport(),
  ),
  CustomComponent(
    pattern: 'RunSnippet',
    builder: (_, attributes, _) => snippetFromAttributes(attributes),
  ),
  CustomComponent(
    pattern: 'FullSnippet',
    builder: (_, attributes, _) => fullSnippetFromAttributes(attributes),
  ),
  CustomComponent(
    pattern: 'CodeBlock',
    builder: (_, attributes, _) => CodeBlock(
      source: decodeDartFenceSource(attr(attributes, 'data-source')),
    ),
  ),
  CustomComponent(
    pattern: 'ExampleEmbed',
    builder: (_, attributes, _) => ExampleEmbed(
      embedded: attr(attributes, 'embedded') == 'true',
      slug: attr(attributes, 'slug') ?? '',
      category: attr(attributes, 'category'),
    ),
  ),
  CustomComponent(
    pattern: 'NotFoundPage',
    builder: (_, _, _) => const NotFoundPage(),
  ),
];
