# Reusing the Jaspr site and simplifying runnable examples

Design and migration record. See the [author guide](README.md) for the current
syntax and [Field Notes](docs_site/example/lib/main.server.dart) for a standalone
consumer. The inventory below describes the site before migration.

The implementation keeps a single metadata index shared with the hero and
gallery. Inline models and widgets name their factory directly. Console
fragments can import a named setup library. The source pane displays the
original Markdown code. Browser playback and bundle comparisons remain
separate checks from building the static site.

## What should become easy

1. A maintainer starts a docs site with a title, a Markdown directory and a Jaspr entrypoint. It builds with no example registry, symlinks, terminal packages, Node, Cloudflare account or demo generation.
2. An Artisanal author writes a few statements in one fence and saves. The local preview updates. No entry in a second file, naming convention for local variables, manual generation or JavaScript edits.
3. An author who already has a working Dart example embeds that file once. Preview and Source come from the same file. Adding it to a gallery is optional.

Keep Jaspr static rendering, jaspr_content, deferred loading and the working browser hosts. Remove decisions from the build by making the handful of execution choices explicit. Start inside this site. Extract one shared library after a second site uses it. Skip a plugin system, a configuration language, a new CLI package and a separate runtime service.

## Proposed author workflow

Ordinary `dart` stays highlighted source. The only new shorthand needed for statements is `dart run`. It means an asynchronous console body with the Artisanal import and a fresh local `console`. No parsing declarations out of a fragment. For imports, classes or custom setup, use a complete program or file.

````md
```dart run
console.success('Ready');
```

```dart run id=greeting answers=["Ada Lovelace","y"]
final name = console.ask('Name?');
if (console.confirm('Continue?')) console.info('Hello, $name!');
```
````

The optional `id` gives a browser check or link a stable target. Use a single trailing JSON array for answers, including spaces and empty strings. Parse the entire suffix. Answers are public and fictional. Console playback gets an empty queue by default and EOF when exhausted. Keep the current generic answers only for legacy fences until their behavior has been recorded. A snippet that needs keyboard input uses the terminal host explicitly.

| Author intent | Proposed form | What runs |
| --- | --- | --- |
| Show code, including native-only code | `dart` | Highlight only |
| Run console statements | `dart run` | Fixed async wrapper |
| Show a complete copyable program | `dart run main` | Zero-argument main with console playback |
| Read live terminal input | `dart run terminal` | Zero-argument main in the browser terminal session |
| Embed a model or widget | `<Example src="example/counter.dart" model="buildDemo" />` or `widget="buildDemo"` | Named zero-argument factory, fresh instance per mount |
| Reuse a catalog entry | `<Example id="dashboard" />` | Existing source, factory and options |

Use existing example component machinery for these forms. Resolve files from one configured source root. Accept exactly one of src or id. Use an explicit factory for apps whose native main owns the event loop. Preserve shared program options. For short self-contained inline models and widgets, allow `dart run model` and `dart run widget` with a single documented `buildDemo()` factory if migration needs them. A gallery entry can refer to an example already on disk. Avoid requiring authors to repeat the same path as source, entry source and run command.

The visible fragment stays short. Offer the complete generated program for copying when the wrapper adds required context. Source viewing must preserve the running session. Editors can move a fence without retargeting answers or browser checks.

## What the current code makes expensive

A source scan across docs found 448 plain Dart fence openings, 78 full and 34 runner. The registry has 231 entries, 189 with browser metadata. These are inventory counts, not evidence of successful execution. Migrate the marked fences only.

| Current dependency | Simplification |
| --- | --- |
| [Repository discovery](lib/server/repo_files.dart) searches up to eight ancestors for files including docs/docs_index.md. [Page loading](lib/server/repo_docs.dart) excludes workspace_architecture.md while the [snippet scanner](tool/src/doc_snippets.dart) walks it. | Resolve the content root once. Feed the same published pages to rendering, indexing, snippet preparation and build checks. |
| [Markdown rendering](lib/markdown/dart_fence_syntax.dart) and the scanner count marked blocks separately. [Generation](tool/src/generate_native_demos.dart) keys five answer scripts by ordinal. [Browser checks](tool/verify_site.mjs) know those ordinals too. | Parse once with the Markdown block syntax. Keep answers beside the source. Give only externally referenced demos a human name. |
| The wrapper searches for unifiedDiff and diffText from earlier examples. [Call inspection](tool/src/demo_source.dart) and the generator infer the host from identifiers and calls. | Use independent bodies or real example files. Put shared diff setup in a normal Dart helper imported by the complete examples. Never depend on execution order. |
| A separate JS compile probe imports candidates, parses compiler output and can downgrade a requested preview to source. [Server metadata](lib/server/live_demos.dart) treats missing or malformed data as empty. | Compile explicit entries in the real client build. Report failures at their source. Only deliberately static examples should silently display source alone. |
| [The build](tool/build.dart) requires nonempty demo metadata, deferred JS, a gallery and specific routes. | A docs build checks its published routes. Artisanal checks its own gallery, bundles and interactive behavior. |

## Smallest reusable boundary

Use ordinary Dart arguments and Jaspr components. A site definition needs the name, optional public origin, content directory, optional navigation groups and optional theme. Default to page titles from Markdown and deterministic path order. Let a site pass its own home, header or footer as components. Keep the first shared API small enough to describe in one call.

```dart
// Illustrative API for a second site, after Jaspr initialization.
runApp(docsSite(
  title: 'Field Notes',
  content: Directory('manual'),
  origin: Uri.parse('https://notes.example'),
));
```

| Shared code | Artisanal application |
| --- | --- |
| Markdown pages, layouts, sidebar, breadcrumbs, previous/next, code window, search UI and index | Existing page order and labels, branded home, hero tabs, links, examples, related-example ranking and terminal CSS |
| One route calculation per page used for links, search and optional absolute URLs | Current /docs paths, legacy redirects, example categories, site origin and deployment settings |
| Existing Jaspr custom components and Markdown extensions supplied by the caller | Runnable Dart syntax, example embeds, deferred factories, SnippetHost, LiveDemo and canvas lifecycle |
| Optional catalog exports from the same page list | llms.txt copy, docs MCP identity and resources, Cloudflare headers and project assertions |

Use a plain list of pages with id, source path, URL, title, description and body. Derive navigation and search from it. Keep file I/O on the server. Pass just the needed labels and URLs into hydrated search controls. Remove hardcoded search actions, index URLs and title text together. Keep generated Jaspr options owned by the consuming application. A docs-only build must work without resolving any Artisanal imports, including through a barrel or a disabled conditional branch.

## One preparation pass for Artisanal

1. Read the published pages with the same Markdown configuration used for rendering. Collect runnable blocks through the parser and retain path, line and source. Share the parsed result within a process. Across Jaspr build processes use the same deterministic parser and identity function. Avoid a second line scanner. Preserve source positions through frontmatter stripping and template expansion.
2. Normalize a marked fence or file reference to source, entrypoint, host, optional answers and location. Use an explicit name for stable links and checks. Otherwise derive a deterministic key from page path, source and options. Reuse identical compiled code but give every mounted occurrence a distinct DOM id and session. Reject duplicate explicit names with both locations.
3. Emit the minimal Dart libraries needed for deferred imports. Keep one generated client lookup with typed factory calls for the existing hosts. Keep heavy Markdown, widget and graphics dependencies off the initial page. Keep the current grouping until bundle measurements justify simplifying it. Source outside lib still needs staging for Jaspr. Confine that to file-backed examples. Inline bodies need no source links.
4. Render the preview directly from the declared host and key. Once legacy inference is gone, server rendering needs no JSON lookup to discover whether a fence runs. Remove the two ID lists, live metadata and classification report after their consumers migrate. An optional diagnostic listing may be printed on demand.
5. Keep [SnippetHost](lib/components/snippet_host.dart) responsible for per-run console construction, playback, terminal attachment and teardown. Generate code only from trusted repository content at build time. The browser loads compiled factories. No runtime compilation or execution of visitor input.

Use the existing build wrapper for production and one local command, proposed as `npm start` wrapping `dart run tool/dev.dart`. Prepare before Jaspr starts. Watch published Markdown, the registry and example dependencies, debounce writes and regenerate only changed files. Exclude generated directories. Reload the page when the import graph changes if Jaspr cannot pick it up. A clean checkout and an edit to an already running preview must both work. The shared site needs only Jaspr.

## Implementation sequence

### 1. Fix the author experience first

- Capture the existing route list, runnable and static outcomes, console transcripts and deferred bundle measurements. Record static reasons before changing the generator. Preserve the original checks as independent evidence during migration.
- Add the explicit console path alongside full and runner. Share option parsing and key generation between rendering and generation. Route explicit bodies straight to the fixed wrapper. Update the checker to analyze exactly that wrapper and map diagnostics to Markdown lines, including the injected console binding.
- Move all five tailored prompt scripts in [console.md](../docs/components/console.md) into their fences together. Accept inline answers on legacy forms during migration. Replace every ordinal check on this page before converting any fence that would shift the remaining ordinals. Remove the answer map. Wire startup and regeneration into the development command.
- **Done when** a new one-line example and a scripted prompt require only Markdown edits. Inserting a fence above the quick start preserves its answers. Restarting playback writes to the new canvas. Invalid code reports the original file and line.

### 2. Retire inference and redundant outputs

- Inventory the remaining marked blocks by actual outcome. Convert simple runners to bodies, complete programs to explicit hosts, and shared or complex examples to file references. Preserve useful source-only full examples and their disclosure layout. Keep native-only cases explicitly static with a short reason where helpful.
- Migrate the diff examples together. Remove the variable-name prelude and declaration hoisting after the last dependent fragment moves. Preserve console imports, widget roots, factory arguments via small factories, program options and sync input semantics.
- Switch browser checks from numeric IDs to stable names and user-visible behavior. Keep independent expectations for representative output and intentionally static examples. Remove the classifier, probe and legacy syntax branches only when every marked block has an accounted-for replacement. Remove generator-specific checks from build.dart at the same time as the files they check.
- **Done when** no document path, example variable name or prompt answer lives in the generic scanner. One deliberately broken runnable example fails the build. Existing console, terminal, TEA and widget examples still run. Compare cold dashboard and subsequent Earth tab requests against the baseline.

### 3. Make the site independent of this repository

- Move project values from [main.server.dart](lib/main.server.dart), header, footer, search, link rewriting, redirects, sitemap and MCP into the Artisanal entrypoint and its local data. Consolidate sidebar order, section and label definitions. Resolve roots relative to the site directory. Derive page counts from published pages instead of sidebar length.
- Separate shared layouts and code display from demo imports. Pass optional preview content as a Jaspr component. Register Artisanal's custom tags, gallery pages and runnable syntax only from its entrypoint. Split shared styles from terminal, hero and gallery rules.
- Build a minimal second consumer with two pages under manual/, a different title, a nested relative link and search. Give it its own pubspec and entrypoints. Extract the code both sites use into one local Dart package with only the dependencies it imports. Keep this package outside the Flutter dependency graph if the site needs separate resolution.
- **Done when** that consumer builds standalone without the Artisanal repository layout, demo generator, symlinks or deployment scripts. Its output has no Artisanal branding, gallery links, terminal client code or broken links. The original site's URLs, search, redirects, 404, llms.txt and MCP resources still work.

### 4. Finish the migration

- Replace the setup instructions with a docs-only quick start and a short Artisanal author guide covering statements, prompts, files and native-only examples. Document which command reports errors and how to find their source.
- Run the existing snippet smoke, analyzer check, production build, browser verification and docs MCP smoke against Artisanal. Build the second site from a clean directory. Compare route lists, visible output and deferred bytes with the baseline. Investigate missing previews and unexpected eager imports before deleting compatibility code.
- Keep changes independently reviewable. Land support before converting content and delete each old path only after its last caller moves. Defer publishing a package until both sites work from the same source.
