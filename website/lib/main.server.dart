/// Server entrypoint for the Jaspr static docs site.
library;

import 'package:jaspr/server.dart';
import 'package:jaspr_content/jaspr_content.dart';
import 'package:jaspr_docs_shell/docs_sidebar.dart';
import 'package:jaspr_docs_shell/docs_site.dart';
import 'package:jaspr_docs_shell/site_docs_layout.dart';
import 'package:jaspr_router/jaspr_router.dart';

import 'components/site_header.dart';
import 'layouts/home_layout.dart';
import 'server/example_pages.dart';
import 'server/examples_registry.dart';
import 'server/llms_txt.dart';
import 'server/redirects.dart';
import 'server/repo_docs.dart';
import 'server/site_components.dart';
import 'server/site_navigation.dart';
import 'site.dart';
import 'theme/site_theme.dart';
import 'main.server.options.dart';

void main() {
  Jaspr.initializeApp(options: defaultServerOptions);

  final repoDocs = loadRepoDocs();
  final registry = ExamplesRegistry.load();

  final navigation = SiteNavigation(docs: repoDocs, registry: registry);
  final docsLayout = SiteDocsLayout(
    headerComponent: const SiteHeader(showSidebarToggle: true),
    sidebar: DocsSidebar(groups: navigation.sidebarGroups),
    navigation: navigation.forUrl,
  );

  final configResolver = docsConfig(
    searchTitle: 'Search $siteName docs',
    dataLoaders: [const MemoryDataLoader(siteData)],
    parser: artisanalMarkdown(),
    rawPaths: ['llms.txt'],
    components: siteComponents(registry, repoDocs.length),
    layouts: [docsLayout, const HomeLayout()],
    theme: buildContentTheme(),
  );

  runApp(
    ContentApp.custom(
      loaders: [
        FilesystemLoader('content', filterExtensions: {'.md'}),
        docsLoader(
          repoDocs,
          extraEntries: exampleSearchEntries(registry),
          extraPages: [
            ...buildExamplePages(registry),
            MemoryPage(
              path: 'llms.txt',
              keepSuffix: true,
              content: buildLlmsTxt(repoDocs, registry),
            ),
          ],
        ),
      ],
      configResolver: configResolver,
      routerBuilder: (routes) => Router(
        routes: [
          for (final group in routes) ...group,
          // `_redirects` starts with `_`, which jaspr_content treats as a
          // private page path; add it as a raw route instead so both the dev
          // server and static generation can serve it. tool/build.dart moves
          // the generated file to the output root.
          Route(
            path: '/_redirects',
            builder: (context, state) => Builder(
              builder: (context) {
                context.setHeader('Content-Type', 'text/plain; charset=utf-8');
                context.setStatusCode(200, responseBody: buildRedirects());
                return Component.fragment([]);
              },
            ),
          ),
        ],
      ),
    ),
  );
}
