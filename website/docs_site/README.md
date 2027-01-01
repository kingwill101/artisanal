# Jaspr docs shell

The [Field Notes example](example/lib/main.server.dart) is a standalone
Jaspr static app. From example/ run `dart pub get` and `jaspr build` with
Dart 3.13+ and the Jaspr 0.24 beta CLI. The output goes to build/jaspr.
For local development run `jaspr serve`. Keep the two entrypoints and
adjust the path dependency if moving the example.

Call `docsSite(title: 'Field Notes', content: Directory('manual'))` after
Jaspr initialization. The home page lists Markdown files in path order.
An index.md becomes /docs and nested pages retain their subdirectories.
Use a leading H1 or a title in frontmatter. Relative Markdown links, a
sidebar, previous and next links, /search and /search-index.json are included.

Supply a Jaspr header, footer or ContentTheme for custom branding. For a
custom ContentApp, use readPages, indexPages, DocsSidebar and SiteDocsLayout
independently, as the Artisanal website does. Keep application-specific
components and build steps in the consuming app.
