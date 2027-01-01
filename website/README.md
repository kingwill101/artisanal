# Jaspr documentation site

Run these commands from `website/` with the workspace Dart SDK, Jaspr CLI,
Node.js and Chrome available.

```sh
dart pub get
dart run tool/doc_snippets_smoke.dart
dart run tool/check_snippets.dart
dart run tool/build.dart
node tool/verify_site.mjs
```

For local development, run `dart run tool/generate_native_demos.dart` before
`jaspr serve`. Regenerate after changing the registry, snippet fences, or
relative imports in examples. The production build does this automatically.

## How demos reach the browser

The generator reads `scripts/examples.json` through the same registry as the
server. It uses the Dart analyzer to inspect declarations and calls without
executing example code. The checker and generator share the Markdown scanner.
The classification report in `.native-demos/snippet_classification.json`
explains which full snippets stay static.

Jaspr compiles imports under the site's `lib/`. The ignored directories
`lib/native_demos_src/` and `lib/native_widgets_src/` contain links to the
original example files, extracted snippets and generated bundle factories.
They are replaced on regeneration. Edit the original examples or documentation.
The build requires permission to create file symlinks.

The client loads a group on demand and constructs a fresh model or widget app
for each embed. The shared `SnippetHost` runs terminal examples in the browser
program's session and supplies scripted input for line-oriented console examples.
The two Node scripts in `tool/` run locally. The deployed site uses dart2js.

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
