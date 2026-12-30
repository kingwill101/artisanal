# GitHub CLI

A standalone GitHub terminal dashboard built with Artisanal. This application
lives in the Artisanal Dart workspace and uses its local toolkit packages.

## Run

Install the Flutter SDK (required to resolve the whole workspace) and the
[GitHub CLI](https://cli.github.com/), then authenticate with `gh auth login`.

From the repository root:

```sh
flutter pub get
dart run apps/github_cli/bin/github_cli.dart --help
dart run apps/github_cli/bin/github_cli.dart owner/repo
```

Or run from this app directory:

```sh
dart run bin/github_cli.dart owner/repo
```

The dashboard requires an interactive terminal. It also accepts an owner or
organization instead of a repository; use `--help` for available options.

## Web build

Serve `web/` (compiled with `dart compile js web/main.dart`) and open it in a
browser. Sign-in is a pasted fine-grained PAT stored in `localStorage`
(`?token=…` in the URL also works and is remembered). A GitHub device-flow
OAuth handshake cannot run from the browser (no CORS headers on the
device/code endpoint, and no registered OAuth client for this demo), so a
PAT is the supported web credential. The gh-CLI and HTTP clients now expose
the same feature surface; the one exception is workflow job logs, which the
HTTP client cannot fetch (the REST endpoint returns a zip archive).

## Keybindings

Press `?` in the app for the shortcuts of the current context. Bindings can
be remapped per action id in `~/.config/github_cli/keybinds.json` (next to
`state.json`); a string is one binding (space-separated = leader sequence),
a list is alternative specs for the same action:

```json
{
  "quit": "ctrl+q",
  "nextItem": ["j", "down"],
  "closeItem": "ctrl+x c"
}
```

Action ids are the shortcut names shown in the `?` help (e.g. `viewDiff`,
`submitReview`, `diffToggleFiles`). Unknown ids and malformed entries are
ignored. The help dialog and footer labels reflect overrides.

## Demo

`.vhs/github_cli.tape` records a GIF of the dashboard against
`dart-lang/sdk` (requires [VHS](https://github.com/charmbracelet/vhs) and an
authenticated `gh`):

```sh
vhs apps/github_cli/.vhs/github_cli.tape
```

Replay scenarios in `scenarios/` drive the app headlessly through the
replay harness (e.g. `--replay-scenario=diff_review_keys`); they parse via
`loadGithubCliReplayPlan` and are covered by `test/app_test.dart`.

## Development

From the repository root:

```sh
dart analyze apps/github_cli
dart test apps/github_cli
```

The offline SIMD issue bench uses the attributed issue-body fixture in
`artisanal_capture`. It tests the actual `GithubMarkdownBody` widget, including
comment visibility, scrolling, and F12 over linked tables:

```sh
dart test apps/github_cli/test/markdown_issue_bench_test.dart
```

`lib/` contains app logic, `test/` the app tests, `web/` the browser entrypoint
and reproduction pages, and `tool/` debugging utilities. Replay scenarios live
in `scenarios/` and can be resolved by name from the app or repository root.
