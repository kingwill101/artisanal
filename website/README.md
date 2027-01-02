# Jaspr documentation site

For a standalone Markdown site, start with [the shared shell](docs_site/README.md).
This application adds the Artisanal gallery, terminal runtime and deployment rules.
The [migration plan](reuse-plan.md) records the original design.

## Where to make changes

- Change [site metadata and shared links](lib/site.dart) once for the header,
  footer, page titles, redirects, search and build tools.
- Edit [the section map](lib/server/repo_docs.dart) to order pages or shorten
  sidebar labels. New pages appear under API Reference until assigned.
- Register Artisanal Markdown syntax and embeds in [site components](lib/server/site_components.dart).
  Keep terminal dependencies here in the app so other manuals can use the shell alone.
- The [gallery pages](lib/server/example_pages.dart) and their search entries
  use the same registry. The [server entrypoint](lib/main.server.dart) combines
  them with the manual, home page and deployment routes.

## Develop

From this directory use Dart 3.13 or newer and the Jaspr CLI matching the
pubspec. Run `dart pub get` once, then `dart run tool/dev.dart` (or `npm start`).
The command prepares demos, starts Jaspr and watches docs, the registry and
example directories. If a generated import changes, refresh the browser after
the rebuild. Production uses `dart run tool/build.dart`.

## Write a runnable example

Use plain `dart` for highlighted source and `dart static` for a source window
with no preview. For console statements, write just the body.

~~~~md
```dart run
console.success('Ready');
```

```dart run id=greeting answers=["Ada Lovelace","y"]
final name = console.ask('Name?');
if (console.confirm('Continue?')) console.info('Hello, $name!');
```
~~~~

A fresh local console and async main are provided. Use `dart run main` for a
complete program with imports, classes or a custom main. Scripted line reads
return EOF after the last answer. Use fictional answers as they ship to clients.
For a shared import use `setup=diff` to import `lib/snippets/diff.dart` in a
statement block. Put setup before the optional page-local id and answers last.
Names use lowercase letters, digits and underscores, starting with a letter.

Use `dart run terminal` for a program reading browser terminal events,
`dart run model=CounterModel` for a zero-argument TEA constructor or factory,
and `dart run widget=buildDemo` for a factory returning a WidgetApp.
The browser constructs the model without calling `main()`. To share settings
such as mouse tracking, define a top-level `List<ProgramOption> programOptions()`
in the model example and pass `options: programOptions()` to `runProgram`.
Use a separate line to embed an existing example by gallery slug or by its
repository-relative file and public factory.

~~~~md
<Example id="dashboard" />

<Example src="pkgs/artisanal_widgets/example/artisanal_app/main.dart" widget="buildDemo" />
~~~~

File embeds also accept `model="CounterModel"`. Use `ExampleEmbed` with
category and slug when the gallery slug is ambiguous. Keep package imports
in inline programs. File embeds preserve relative imports using generated
symlinks under lib/. Edit the original files.

The generator and renderer use the same Markdown syntax. The generator emits
deferred factories and one metadata index under .native-demos. The client
creates a fresh instance for every mount. Use `dart run tool/check_snippets.dart`
for parser checks and Dart diagnostics mapped to Markdown lines. The production build compiles
the browser factories. Use `node tool/verify_site.mjs` with Chrome for the
interactive checks.

## Comparing bundle changes

Save the JSON output of `node tool/verify_site.mjs` before and after changing
`_bundle` in the generator. Compare `deferredParts` for the whole site and
`nativePartsCount` and `nativePartsBytes` for each tested route. The latter
sums unique deferred files on disk, excluding the main client script. It
doesn't measure compressed network traffic. The homepage check also reports
the initial dashboard separately from the sequence of tab changes.

Keep large dependencies such as Markdown rendering out of simple controls.
Check the Earth tab still loads code on demand after the dashboard appears.

## Example gallery

Set `source` once. The gallery uses it for the preview and defaults to
`dart run <source>`. Override `browser.entrySource` for a separate browser
entrypoint or `run` for a custom launch command.

Use `browser.bundle` only when related examples should load together.
The default groups are tea, widgets and programs.

Set `browser.port` to the upstream example basename in `scripts/examples.json`
for a Dart adaptation of a TUI SDK example. Keep one entry per port.
`featuredPorts` in `lib/components/examples_index.dart` controls the order
of the live gallery. The full directory includes native-only examples too.

Use a model factory for interactive apps. A zero-argument `main` can run
through `SnippetHost` with optional `browser.answers` for scripted playback.
Use fictional inputs only. The answers ship in the client bundle.

The Preview and Source controls share a window. Switching views keeps the
canvas mounted. Scrolling away from a gallery item releases its program,
so returning to it starts a new session.


## Sharing runtime options

A registry example may export a zero-argument `programOptions()` function
returning `List<ProgramOption>`. Call it from the native launcher too.
The generator detects this declaration without executing the example. Each
deferred factory calls it when mounting a fresh app. Keep session-specific
closures and native I/O outside shared presets.

Use `.mouseCellMotion()` for drag input or `.mouseAllMotion()` for hover.
Implement `FrameTickModel` and return the current animation demand from
`wantsFrameTicks`. A single `Cmd.tick` schedules itself. The site registry
only needs presentation data such as height and scripted answers.
