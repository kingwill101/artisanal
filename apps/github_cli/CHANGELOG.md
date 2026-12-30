# Changelog

## Unreleased

- Removed the hand-maintained static help-row lists; `?` help is
  derived entirely from the registered hub catalogs (plus the
  intentionally unbound `esc` row). `shift+tab` is now a real
  previous-tab binding in both views.
- Fixed the timeline GraphQL queries against the live schema:
  PR timeline nodes are a union (per-type fragments carrying
  `createdAt`/`actor`), reactions use `reactionGroups` (not
  `ReactionConnection.groups`), `Assignee` needs User/Bot
  fragments, and `IssueComment` has no `actor` field. Validated
  live against kingwill101/artisanal issue #7 and PR #61.
- Demo collateral: `diff_review_keys` replay scenario (parses via
  the replay harness, covered by a test) and a VHS tape under
  `.vhs/` for recording the README GIF against a live repo.
- Create pull request from a branch (`P` / palette): wizard dialog
  (branch → title → body → draft) backed by new
  `loadBranches`/`createPullRequest` client calls; on success the
  dashboard reloads and lands on the new PR's conversation.
- Stale-while-revalidate snapshot: the last dashboard (metadata,
  counts, first pages) is cached to `~/.cache/github_cli/` and
  painted instantly on launch for the same target, then replaced
  by the live parallel loads. Model serializers round-trip through
  the existing fromJson parsers.
- Conversation timelines: comments now load via GraphQL timeline
  (both clients, paginated) interleaving label/assign/close/
  reopen/cross-reference/milestone events as muted event rows,
  with reaction groups mapped to the existing chip counts.
- Comment reactions: counts parsed from REST reaction summaries
  and shown as chips on comment cards; the thumbs-up chip toggles
  your reaction (REST list + add/remove in both clients) and the
  comments pane reloads.
- Remappable keybindings: `keybinds.json` next to `state.json`
  overrides bindings by action id (single keys, alternatives, or
  `ctrl+x c` leader sequences); catalogs are now builders applying
  overrides, and help/footer labels reflect them.
- Inbox unread badge refreshes in the background (one-minute poll
  that skips while the inbox tab is visible or a load is running).
- Leader chords via the keymap hub: `ctrl+x` sequences for close,
  reopen, merge, and dispatch (2s pending timeout), with a
  `ctrl+x …` pending hint pinned first in the footer while a
  sequence is in flight (dashboard and PR view).
- Close/reopen issues and PRs: `X`/`O` keys, hub bindings, and
  palette commands with typed confirmation (`close`/`reopen`),
  backed by new client calls in both clients; issue/PR models now
  carry normalized `state` so closed items (reachable via search)
  expose Reopen and hide Close.
- Diff-level keys are handled in the diff views: the dashboard/PR
  diff surfaces claim diff keys (file cycling, layout, range,
  sides, resolve) in the live hub path, the full-screen commit
  diff page got its own `github-commit-diff` surface, and all
  dialog states (action prompt, labels, commit detail, dispatch,
  run logs, releases, detail/merge dialogs) now gate the hub so
  their widgets keep the keyboard in the live program.
- `?` now shows contextual help from inline panes: help is exempt
  from the detail-pane gate (except while typing a comment or in
  the labels dialog), in both the dashboard and PR view, and
  contextual groups (diff/focused/run) are listed first so they
  stay above the dialog fold.
- Keyboard shortcuts now run on artisanal's `KeymapHub`:
  conditional surfaces for the dashboard base, focused layout,
  run tab, diff tab, and the single-PR view (modal dialogs empty
  the bindings so keys pass through to inputs). The runner installs
  the hub as the program interceptor (replay/custom interceptors
  become base layers), actions dispatch through the same handlers
  as raw keys (raw fallback kept for embedded/test contexts), and
  the `?` help dialog now shows the active surfaces' bindings
  grouped by scope instead of a static list.
- Startup is lazy and parallel: the dashboard metadata (repo view
  and counts, now fetched concurrently in both clients) and the
  initially visible tab's first page load in parallel, with an
  early page buffered in the data layer if it beats the dashboard.
  All other tabs (issues/PRs/actions/inbox/overview) and detail
  sections (comments/commits/diff/review/merge/run) load only on
  first visit, as before, now pinned by a startup call-count test.
- Linked issues/PRs fetched by number are pinned in the data layer
  so a replace page load landing afterwards (the new repository's
  first page, still in flight when the linked item opens) no longer
  drops them and resets the selection to the first listed item.
- Cross-repo markdown links now open the target issue/PR even when it
  is not in the target repository's loaded first page (e.g. an older
  issue in another repo): after the repo switch, the pending
  selection fetches the item by number instead of opening comments
  for whatever was selected. Issue links clicked in the PR view now
  also pass their repository/number to the dashboard instead of
  opening the PR's own repo.
- Commit detail gains a full-screen diff viewer: Enter on a file in
  the commit dialog pushes a page route reusing the PR diff-review
  session/viewport (`[`/`]` files, `s` layout, `j`/`k` anchors),
  Escape pops back to the dialog.
- Move the GitHub dashboard from `pkgs/artisanal_widgets/example/github_cli`
  to `apps/github_cli` as a standalone workspace application.
- Update replay scenario lookup for the new application location.
- Add the Dart SDK SIMD issue as an offline app-level Markdown/F12 regression
  bench. Commented-out disclosures stay hidden, and enabling the debug overlay
  over linked tables no longer exposes OSC 8 payload text.
- Refresh dialogs and footers to current widget APIs: rebuild both key-hint
  footers on `StatusBar`/`KeyHint`, and make work-queue row ellipsizing
  cell-aware via `Layout.truncate`/`visibleLength` instead of UTF-16
  `substring` counting.
- Item-route back restoration: link jumps record the pre-jump
  tab+selection; popping the item route with Escape restores it
  (previously selection stayed on the linked item). Fetched-item
  jumps push their route via a loader callback.
- Route handling now uses typed arguments instead of name parsing:
  item routes carry `_GithubItemRouteArgs(tab, number, openComments)`
  in `RouteSettings.arguments`, tab derivation reads arguments/exact
  table names only, deep-link seeding happens in
  `onGenerateInitialRoutes` via `RouteSettings.matchPattern`, and
  item-route pops restore selection by argument type.
- Item routes now use the Navigator's pattern matching
  (`/pulls/:number/comments` etc. in the routes table, replacing the
  manual `onGenerateRoute` parse; deep-link seeding uses
  `RouteSettings.matchPattern`).
- Tabs are Navigator routes: `/overview|issues|pulls|actions|inbox`
  reflect tab state (observer-synced both ways, deferred to the next
  message so mid-gesture pushes can't swap the tree under a tap
  release), item deep-links push `/pulls/{n}/comments`-style routes,
  and Escape pops the route stack before repo-history Back. CLI
  targets accept route suffixes (`owner/repo/pulls/9/comments`, also
  full github.com URLs) via `GithubCliConfig.initialRoute`.
- Navigation history / Back: repository switches (link jumps, repo
  prompt, overview picks) push the previous target+tab+selection onto
  a capped back-stack in ui state; Escape (after focused/search/diff
  handling) or the palette "Back" item restores it, including after
  the reload completes. The single-PR view has the same stack for
  linked-PR jumps.
- Contextual markdown links: clicking a GitHub issue/PR link in a
  comment or body now opens it in-app (switching repository and
  selecting the item when needed, with a pending-selection handoff
  after reload); commit links open the commit detail dialog and
  blob/tree links open the repository browser. All other links still
  open in the system browser. Wired through `MarkdownText.onLinkTap`
  in both views via a pure URL resolver (`link_router.dart`).
- Responsive diff layout: the files sidebar auto-hides below 100-col
  detail panes (diff takes full width), toggles with `F` in both views,
  uses wider tiers (30/38), and file rows now show basename first with
  the parent path tail-ellipsized on its own dim line so sibling files
  stay distinguishable.
- Clickable footer hints: dashboard and PR-view key hints now carry the
  new `KeyHint.onTap` callback and trigger their keyboard actions on
  mouse click (palette, refresh, theme, focus, diff, search, quit, …).
- Commit details, workflow dispatch, and releases: tapping a commit
  (or palette "View latest commit") opens its files/patch dialog;
  `W`/palette dispatches a workflow on the default branch; palette
  "View releases" lists releases and opens them in the browser.
- Edit item title/body (`E` for title, palette for body) via
  `gh issue/pr edit` / REST PATCH, with prompts prefilled from the
  current values; `g`/`G` jump to queue top/bottom (or detail
  top/bottom when focused); the single-PR view can open the full
  dashboard as a pushed page (`D`/palette, `q` pops back).
- Web sign-in: `?token=` is remembered in localStorage, and visiting
  without a token now shows a paste-a-PAT prompt instead of a dead-end
  error (device-flow OAuth is not viable from the browser). Verified with
  `dart compile js`.
- Search scopes and saved searches: the search prompt cycles scope with
  `ctrl+o` (target → owner → all GitHub, honored by paging too) and lists
  recent queries (auto-recorded on submit, persisted, ↑↓ to pick with an
  empty query).
- Repository browser and code search: `B` opens a directory browser
  (default branch, contents API) with a plain-text file viewer; `S`
  searches code via REST `search/code` and opens hits in the browser.
  Both are also palette commands, in dashboard and PR view.
- Create issues and edit assignees: `C`/palette opens a wizard dialog
  (title → body → labels → assignees) creating via `gh issue create`/REST;
  palette "Edit assignees" opens a filterable toggle dialog backed by the
  repo assignable-users list, applied immediately per toggle.
- CI actions from the run tab: `R` reruns failed jobs, `l` opens the
  first failed job's logs in a viewer dialog, and `x` prompts to cancel
  the run (type `cancel` to confirm). Palette gains matching entries.
  Job database ids are now parsed from run-detail payloads; the HTTP
  client's log fetch reports unsupported (REST returns a zip).
- Submit-review flow: `V` (or palette "Submit review") opens a verdict
  dialog (approve / request changes / comment, tab or 1/2/3 to pick) with
  a summary body, submitted via REST `POST .../pulls/{n}/reviews` in both
  clients.
- Notifications inbox: new fifth tab (`5`, palette "Inbox tab") listing the
  authenticated user's unread notifications with unread dots and count in
  the top bar; issue/PR subjects open through the existing detail loaders
  (auto-marked read), `x` marks a thread done. Unsupported subject types
  count toward unread but are not listed.
- Review-thread resolution: load GraphQL `reviewThreads` states (best
  effort) alongside review comments, badge threads resolved/unresolved in
  the Review tab, and toggle with `X` at the diff anchor line (both
  views). Single-PR view gains `N`/`B` next/previous PR navigation.
- Quick-win UX pass: fix duplicated "updated updated" in detail headers,
  drop trailing footer hints by width budget instead of clipping (notice
  keeps reserved space), show PR assignees (fetched via GraphQL/`gh` JSON),
  add a `?` keyboard-shortcut help dialog, and persist theme + last target
  to `~/.config/github_cli/state.json` (native only).
- Migrate dialogs from the deprecated `Modal` overlay to
  `Navigator`/`DialogRoute`: both views now host a `Navigator` and sync the
  notifier-driven dialog fields to pushed routes (`dialog_navigator.dart`),
  deleting the old modal stack. Dialog-route Escape dismissal completes on
  the next tick, and Tab is intercepted in both views so the Navigator's
  `FocusScope` Tab-recovery cannot steal tab cycling.
