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
custom ContentApp, use the same two helpers as the Artisanal site.

- `docsLoader(pages)` serves the manual and builds the search index. Add generated
  routes with `extraPages` and supply their searchable metadata in `extraEntries`.
- `docsConfig(searchTitle: ..., layouts: ...)` handles headings, relative links,
  the table of contents and the `<SearchPage />` component. Provide your own
  search page when composing the loaders yourself. Pass a Markdown parser
  and components here if your project has custom fences or embeds.
