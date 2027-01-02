# Changelog

## 1.0.0 - 2027-01-02

- `WidgetApp` (and `ArtisanalApp`) now quit on Ctrl+C / `InterruptMsg`
  by default when no widget consumes the key/interrupt during dispatch
  (widgets that handle it — e.g. selection copy returning its own
  command, or a state returning `Cmd.none()` — keep precedence).
  Both Ctrl+C representations are recognized (raw `0x03` rune and
  parsed ctrl+`c`). Opt out with `quitOnCtrlC: false`. The
  fatal-error screen always allows Ctrl+C to quit.

- Inherited-widget dependencies registered during `build` (or event
  handlers) are now pruned at the next build start and re-registered
  only if read again, so conditionally-reading widgets no longer stay
  subscribed forever. Subscriptions made in `initState` /
  `didChangeDependencies` persist. Unkeyed children in the
  middle of a dynamic list are unmounted on insertion/removal — key
  them to preserve state (see `updateChildren`).

1.0.0 cleanup (breaking):

- Removed theme globals (`currentTheme`, `setTheme`, `setHasDarkBackground`,
  `hasDarkBackground`, `updateThemeFromBackground`). Brightness now lives on
  `Theme.hasDarkBackground` and `MediaQueryData.hasDarkBackground`;
  `WidgetApp(initialHasDarkBackground:)` (mirrored by `ArtisanalApp` and
  `WidgetTester`) owns it and is the only writer, via terminal background /
  color-scheme reports. `Widget.theme` was removed — read
  `ThemeScope.of(context)` in `build()`. `backgroundColorBuilder` now takes
  the current brightness (`Color? Function(bool)`), and the internal
  `copyStyle` helper requires an explicit `hasDarkBackground:` argument.
  Plain (non-`WidgetApp`) `Widget` models no longer auto-detect terminal
  background. New pure helper: `isDarkBackgroundFromHex`.

- Removed the legacy `package:artisanal_widgets/artisanal_widgets.dart`
  entrypoint, the internal `src/widgets/widgets.dart` umbrella, the one-line
  `src/widgets/*.dart` shim files, and the stale `components/components.dart`
  barrel. Import `widgets.dart`, `app.dart`, `editors.dart`, `charting.dart`,
  `selection.dart`, or `testing.dart` instead. Internal `Element` types are
  no longer exported from `widgets.dart`.
- Removed the chords compatibility facade (`ChordController`, `ChordHost`,
  `ChordScope`, and `whichKeyEntriesFromChords`). `KeymapHub` with
  `KeymapHubScope` + `ShortcutSurfaceScope` is canonical; legacy
  `KeyChord*Msg` compatibility handling in widgets was removed.
- Removed the compatibility `TreeView(nodes: ...)` constructor. Use
  `TreeView.model(model: treeModelFromNodes(nodes))` with `TreeViewNode`
  entries, or a shared `bubbles.TreeModel`. Pass
  `showExpandIndicators: false, showSelection: false` to preserve the old
  defaults. `TreeView` branch chevrons now animate on toggle.
- Removed deprecated dialog surfaces: `Modal`, `DialogStack`,
  `FadeModalBarrier`, and `ModalRoute`. Use `Dialog`/`DialogRoute` via
  `Navigator.of(context).showDialog()` or `Dialog.show(...)`.
- Removed zone compatibility APIs: `Zone` widget, `WidgetApp.scanZones`,
  `WidgetTester(enableZones:)`, `pumpWidget(scanZones:)`,
  `WidgetTester.tapZone`, `gestureZoneIds`, `getZone`, and the
  `Finder.zone`/`gesture`/`hasZone`/`gestureZones` helpers.
- Removed `TextFieldController` typedef (use `TextEditingController`),
  `CommandPaletteItem`/`CommandPaletteMatch`/`CommandPaletteController`
  typedefs (use the types from `package:artisanal/tui.dart`), `HBox`/`VBox`
  (use `Row`/`Column`), `ScrollView` (use `SingleChildScrollView`, which now
  also accepts the auto-copy selection parameters), `LoggingNavigatorObserver`,
  `KeyBindingMixin`, and `StateSetter` (now callback-based `State.attach`).
- The rendering, render-metrics, and charting libraries exported by the
  stable entrypoints are no longer marked `@experimental`.
- Added framework-wide animation disabling: `WidgetApp.disableAnimations`
  (and `ArtisanalApp` passthrough, `ARTISANAL_NO_ANIMATION`/`NO_ANIMATION`
  environment detection on native, `prefers-reduced-motion` on web,
  `WidgetTester(disableAnimations:)`/`pumpWidget(disableAnimations:)`, and
  `WidgetTester.pumpAndSettle`). Resize no longer resets the preference.
- Fixed `AnimatedWidgetBaseState` ignoring `curve` and freezing `duration`
  at init.
- CI now runs this package with `dart test` instead of `flutter test`
  (the package has no Flutter SDK dependency).
- `testing.dart` no longer exports the internal fuzz/storm/gauntlet/flicker/
  harness-artifact tooling (kept in `src/widgets/testing/` for this repo's
  own tests). The public testing surface is `WidgetTester`, `Finder`,
  `testWidgets`, and `ManualClock`.
- Added composed core motions (`DelayedMotion`, `SequenceMotion`,
  `ParallelMotion`, `PingPongMotion` in `package:artisanal/runtime.dart`)
  and rewired `AnimationTimeline` onto them (new
  `AnimationTimelineStep.motion`); timelines honor reduced motion instead
  of stalling. `example/motions` demonstrates every builtin motion.
- Extracted OpenCode-specific widgets (`SubagentRow`, `DecisionCard`,
  `PromptStashPanel`, `PromptFooterBar`, `DiffReviewPane`, `StatusSection`)
  to the opencode app; deleted framework `ToolCard`/`PermissionDock`
  duplicates. OpenCode themes moved behind `package:artisanal_widgets/themes.dart`.
- Merged `ActionButton` into `Button` (`isSelected` + color overrides),
  `Toast` into `AlertBox.toast`, `ProgramStatusBar` into `status_line.dart`;
  `SpinnerIndicator` runs on `AnimationController` and `CircularProgressIndicator`
  moved to `progress_indicator.dart`. Framework `SpinnerController` removed
  (opencode keeps a local `ScannerController`).
- `Overlay`/`OverlayEntry` moved from components to navigation;
  `Dialog.showAlert`/`showConfirm`/`showPrompt` are the canonical dialog
  helpers (standalone `DialogAlert`/`DialogConfirm`/`DialogPrompt` widgets
  left the public barrel). `widgets.dart` no longer re-exports
  `ZoneInBoundsMsg`/`KeyBinding`/`KeyMap`/`Spinner`/`Spinners` from artisanal.
- Core: plain `Widget.update` no longer forwards to children (element
  dispatch is the only tree dispatch), accessibility-tree stub and
  `FocusableWidget` mixin removed, `ReloadController` is stream-only,
  duplicated `Render*` alignment enums merged into layout enums.
- Widget animations: DialogRoute panel fade, Drawer slide-in, PopupMenu
  and CommandPalette fade-ins, Tooltip hover delay + fade, animated
  Switch/Checkbox/Radio/Accordion/Tabs/Slider/Wizard transitions, concrete
  `AnimatedOpacity`, and `StatusItem.animatedSpinner()` — all gated by the
  framework-wide `disableAnimations` policy.
- **Breaking** — `Widget.handleUpdate`/`handleIntercept` now return `Cmd?`
  like `State`; tuple-style overrides no longer compile. `RenderRow` and
  `RenderColumn` merged into `RenderFlex` behind thin subclasses (public
  API unchanged), and flex direction flips now take effect.
- Added public `Expandable`, a hybrid controlled/uncontrolled disclosure
  widget (`initiallyExpanded` seed, `expanded`/`onChanged` controlled
  mode), with a 120ms chevron and measured height-reveal animation:
  content stays mounted while collapsing and unmounts at zero, with no
  blank row at progress 0. `Accordion` is now a thin controlled wrapper
  with unchanged public API.
- `ScrollController` gains a member `animateTo(target, {duration, curve})`
  (default snaps via `jumpTo`). `WidgetScrollController` and the TreeView,
  terminal, and editor scroll controllers override it with
  generation-guarded tick animations; `jumpTo`/`scrollBy` cancel in-flight
  animations. **Breaking** for external `implements ScrollController`
  classes, which must add `animateTo` or switch to `extends`.
- Leaf widgets (`Text`, `Icon`, `RichText`, `Tint`, `ColoredBox`, `Shadow`,
  `MarkdownText`, `Frame`, `Container`) accept optional
  `hasDarkBackground` overrides for detached rendering, resolved as
  override > ancestor chain > dark default. `Frame` forwards its override
  to its `Container` and `Tint`; tooltip measurement passes theme
  brightness through.
- `RangeSlider` thumb glides like `Slider` (snapping on drag/rebind), and
  `StepIndicator` pulses its active label (freezing bold under reduced
  motion).
- `TextEditor` gains a `belowBody` slot, and `TextSyntaxBinding` owns the
  syntax-session lifecycle. `CodeEditor` and `MarkdownEditor` are now thin
  presets on `TextEditor` with unchanged public APIs; the CodeEditor
  preview renders via `belowBody` and its key logic is exposed as the
  public `codeKeyHandler(controller)` factory.
- Picker keyboard handling now runs on core `ListNavigationBehavior`:
  `DialogSelect`/`SettingsList` Page/End land on the nearest enabled row
  over disabled tails, and `CommandPalette` gains
  PageUp/PageDown/Home/End (Ctrl+arrows are trapped as no-ops). Added
  additive `DialogSelect.onDelete`, fired by Delete on the selected
  non-disabled item.
- Fixed animations started from `didUpdateWidget` stalling until the next
  input dispatch (forward commands are now scheduled), and floored the
  DialogRoute panel fade at 0.01 opacity so content stays findable during
  fade-in.

## 1.0.0-dev.1 - 2027-01-02

- Replaced remaining hardcoded escape literals in scroll and selection ANSI
  checks with canonical `Ansi`/`UvAnsi` constants and builders; output unchanged.

- Widget components now reference the canonical glyph, box-drawing, ANSI, and
  scrollbar-character constants from `artisanal` instead of inline copies,
  with identical rendered output.

- Widget launchers apply host defaults before widget and caller options.
  The fallback entry point now supplies the same static type for Dart dot
  shorthand. The widget tester uses the typed options and terminal host.

- **Breaking** — Replace `defaultWidgetProgramOptions` with
  `defaultWidgetProgramOptionList`. Launchers apply the same package defaults
  on native and web, including all-motion mouse tracking, disabled startup
  probes and diagnostics. Caller options override individual defaults,
  including the inferred title. Removed `legacyOptions`.

- `DebugOverlay` and `PerformanceOverlay` now show windowed delivered FPS
  (`RenderMetrics.deliveredFps`) with the configured target rate when set,
  and include a p95 frame-time line instead of the deprecated `averageFps`.

## 0.5.0

- `NavigationList` gains optional grouped rendering via `groupOf`, `headerOf`,
  `separatorBetweenGroups`, `separatorAfter`, and `separatorText`, mirroring
  `CollectionBehavior` (which wraps the internal `ListSource`). Headers and
  separators are drawable-only rows: navigation, typeahead, activation, and
  selection remain in item index space, so structural rows are never
  focusable, highlightable, or selectable. `itemBuilder` is called only for
  item rows; header and separator rows render through optional `headerBuilder`
  and `separatorBuilder` (defaults exposed as
  `NavigationList.defaultHeaderBuilder` / `defaultSeparatorBuilder`) using the
  new `NavigationListRowSpec` facts (`kind`, `isItem`/`isHeader`/`isSeparator`,
  `label`, `group`, `groupLabel`). `NavigationListItemSpec` now extends
  `NavigationListRowSpec`, keeps all existing required constructor parameters,
  and adds optional `group`/`groupLabel` defaults so existing custom specs and
  builders stay compatible.

- `NavigationList` gains optional behavior-owned selection via
  `selectionMode` (`NavigationSelectionMode.none` default, `single`,
  `multiple`), `initialSelectedValues` (uncontrolled seed), `selectedValues`
  (controlled; null = uncontrolled), and `onSelectionChanged` (proposal
  callback receiving selected values in source order). Selection is hosted by
  `SelectionBehavior` over the same internal `ListSource` as
  `ListNavigationBehavior`: Space toggles the highlighted row, Shift+Space
  extends the range from the anchor and skips disabled rows, and Enter
  activation through `onChanged` is unchanged. Selection keys come from the
  shared source key projection (`keyOf`, default row index); without `keyOf`,
  uncontrolled selection re-anchors selected values to their new indices when
  `items` changes, while a stable `keyOf` also retains selections across
  temporary absence. `NavigationListItemSpec.selected` reflects
  `SelectionBehavior` state when selection is enabled and keeps the F1
  active-value meaning when disabled.

- `Slider` now delegates clamping, `divisions` snapping, keyboard
  stepping/paging, pointer track mapping, and `format` display to
  `RangeBehavior` from `artisanal` via `WidgetBehaviorContext`; the widget
  stays controlled by `value`/`onChanged` and keeps gesture drag/hover/focus
  presentation host-owned.
- `RangeSlider` now delegates dual-thumb mechanics to `DualRangeBehavior` from
  `artisanal` via `WidgetBehaviorContext`: `divisions` snapping per thumb,
  active-thumb state, nearest-thumb pointer picking (midpoint ties select
  start), drag-thumb locking, cross-thumb clamping, midpoint-collapse
  normalization, `s`/`e` selection keys, and arrows/Home/End on the active
  thumb. The widget stays controlled by `values`/`onChanged` (silent
  `setValues` sync) with its public API, tap/drag/key semantics, and
  hover/focus/drag presentation preserved; no-op arrow keys still bubble.
- Add `Dialog`, a general-purpose modal dialog panel built from
  `titleBuilder`/`contentBuilder`/`actionsBuilder` or a custom `child`, with
  optional `width`/`height`/`padding` and `DialogThemeData` surface styling.
  `Dialog.show<T>` presents it through `DialogRoute`, forwards
  `barrierDismissible`, `barrierColor`, `barrierLabel`, `alignment`, route
  settings, and `animationStyle`, and returns a `Future<T?>` completed by
  `Navigator.of(context).pop(result)`. Escape/backdrop dismissal, stacked
  dialogs, modal input blocking, and focus trapping reuse the Navigator route
  and widget focus system; `PopupBehavior` is intentionally not hosted because
  those mechanics already exist natively on the widget side.
- `FocusController` now saves focus per nested trap frame and restores it in
  LIFO order, so closing a dialog (including stacked dialogs) returns focus to
  the previously focused node in the enclosing scope. Re-pushing the same
  trap id remains a no-op and preserves the original saved focus.
- `DialogRoute` now hit-tests only the centered panel bounds and lets backdrop
  taps reach the barrier while still blocking pointer input to content below
  when `barrierDismissible` is false.

- `NavigationList` gains `defaultValue` for uncontrolled mode: when `value` is
  null the initial selection is seeded once and activation updates the internal
  selection while still proposing through `onChanged`. A non-null `value` stays
  controlled (host rebuild required; `defaultValue` is ignored).

- `NavigationList` gains an optional `itemBuilder` for custom row bodies
  (icons, multi-line text, trailing badges, etc.) while keeping
  `ListNavigationBehavior`-owned keyboard navigation, typeahead, focus,
  disabled skipping, and activation proposals unchanged. The builder receives
  a read-only `NavigationListItemSpec` snapshot (`item`, `index`, `label`,
  `enabled`/`disabled`, `highlighted`, `selected`, `focused`), and
  `NavigationList.defaultItemBuilder` exposes the default marker + label
  drawing for delegation. Rows keep component-owned width and builder-owned
  intrinsic height. Adds the `example/navigation_list_custom` showcase.

- `Tabs` is now keyboard navigable through `ListNavigationBehavior` in
  horizontal mode: it is one focus stop, left/right (plus Home/End) move
  through enabled tabs and skip disabled ones, Enter/Space re-activate the
  selected tab, and new optional `wrap`, `autofocus`, `focusId`, and
  `focusController` parameters control it. `Button` gains additive
  `registerFocus` (default true) so grouped controls can own focus. Disabled
  Switch/Slider/Tabs continue to skip focus registration.
- `Slider` gains an optional `format` callback for its value label; existing
  keyboard/click/drag/`divisions` behavior is unchanged.
- `WidgetScrollController` now delegates offset clamping, scroll bounds, and
  stick-to-end mechanics to `artisanal`'s `ScrollBehavior`, adding a
  `stickToEnd` property. `ScrollArea` accepts `stickToEnd` and
  `ViewportController` exposes/configure it; selection, thumb-drag deferral,
  listeners, tracing, and the legacy `autoScrollToBottom` flag are preserved.

- Add `NavigationList<T>`, a minimal controlled list widget hosted on
  `ListNavigationBehavior` from `artisanal`. Highlight mechanics (navigation,
  disabled skipping, typeahead, paging) live in the behavior and update via
  `setState`; activation is proposed through `onChanged` while `value` stays
  host-owned. The behavior is rebound in `didUpdateWidget` and disposed in
  `State.dispose`.

- Gate the browser `runWidgetApp` export on `dart.library.js_interop` so
  `dart compile wasm` builds select the canvas/DOM entrypoint instead of the
  unsupported stub.

- Add `AnimationController.animateWith(Motion)` to drive animations from the
  shared `artisanal` motion core (`SpringMotion` / `TransitionMotion`). The
  controller advances the simulation by frame delta, snaps to target under
  reduced motion, and hands back to duration playback when other play methods
  are called. Motion types and cubic easings are re-exported from `widgets.dart`
.

- Add an opt-in `motion` factory to `ImplicitlyAnimatedWidget` so property
  changes can drive a core `Motion` through `AnimationController.animateWith`
  instead of duration-based tween playback. The default duration/curve path is
  unchanged, reduced motion snaps changes to their target, and implicit
  animation ticks are scheduled after widget reconciliation so a single
  property change advances without waiting for another event.
- `_RenderTextArea.layout` reuses the cached view when a
  fingerprint of view-relevant model state (document identity/
  revision, cursor/selection, folds, viewport, dimensions,
  virtual/inline versions) is unchanged, instead of rebuilding
  `model.view()` on every layout pass. Model/config assignment
  in `updateRenderObject` invalidates unconditionally as a
  backstop for state outside the fingerprint (decorations,
  styles, completions).

- `TextAreaController.replaceTextRange` exposes the model's
  range-local edit (one undoable edit, no whole-text join) with
  listener notification.

- `CodeEditor` built-in syntax highlighting no longer
  materializes the whole text per notification: the syntax
  session syncs directly (it already identity-checks the
  document storage), and tokenization is skipped above 8M
  graphemes instead of freezing the first frame on multi-MB
  files. `TextArea` change snapshots track document storage
  identity/revision instead of joined text, so `onChanged`
  fires only on real text changes without joining the document
  on cursor moves or notifications. `TextAreaController` gained
  a non-consuming `lastDocumentChange` peek.

- `TextEditor` no longer joins and rescans the whole document on
  every build: dirty state is tracked by document revision
  (reverting content by editing back still counts as dirty until
  saved, matching VS Code), the header is only constructed when
  chrome is shown, and the character count uses the model's
  grapheme length instead of iterating all runes.

- Commands returned by `didUpdateWidget` during a hosted render frame
  now run without waiting for input. Replacing a `FutureBuilder` future
  through `pumpWidget` starts the new subscription on the reused state.
- Removed unconditional timing prints from `WidgetTester.pumpWidget`.

- Stack and container padding measure each row once and reuse content
  that already fits. Containers use a bulk fill for fresh backgrounds.
- `WidgetApp.updateRoot` replaces the root widget in place
  (preserving element/`State` identity where types and keys match).
  `WidgetTester.pumpWidget` now uses it when mount options and
  terminal size are unchanged — matching Flutter test semantics —
  instead of disposing and remounting the whole program per call.
  Renderer capture accumulates across in-place updates and resets
  when a change in mount options or dimensions starts a new program.
- `RenderDelegateBox` reuses its last measured size when the paint
  delegate and layout constraints are unchanged, instead of
  re-measuring the whole painted string on every layout pass.
  The delegate setter still invalidates the cache.


- Navigator 2.0 (declarative routing) parity: `Navigator.pages` with
  `Page` objects (`createRoute` cached by page key; rebuilds
  reconcile push/remove/reorder while retaining routes and State),
  `onPopPage` pop veto, and `onDidRemovePage`; new `Router<T>`
  widget wiring `RouterDelegate<T>` + `RouteInformationParser<T>` +
  `RouteInformationProvider` (with `MemoryRouteInformationProvider`
  and `RouteInformation`); and `BackButtonDispatcher` /
  `RootBackButtonDispatcher` / `ChildBackButtonDispatcher` priority
  stack — when a dispatcher is provided to `Router`, Escape routes
  through it to `delegate.popRoute()` instead of the navigator's
  pop behavior. Concrete page type: `TerminalPage` (the
  `MaterialPage` analog, with optional entrance animation).
  Restoration (`Page.restorationId`) is carried but not yet honored.

- Navigator 2.0 review fixes: page routes for concrete result types
  (e.g. `TerminalPage<String>`) install correctly — route completers
  are created with the route's own type argument instead of
  `Completer<dynamic>`; back-button dispatch snapshots the priority
  stack and offers each dispatcher at most once per invocation, so
  a callback that claims priority mid-dispatch terminates instead
  of looping forever; `Router` drops stale async parse results
  when a newer location has already applied, and a pre-configured
  delegate renders even without a `RouteInformationProvider`
  ancestor (missing both is now a debug assertion).

- Navigator 2.0 follow-up fixes: duplicate page keys now throw a
  `StateError` in release mode too (previously assert-only, with
  silent stack corruption in release); unkeyed pages match as a
  subsequence by runtime type (Flutter-style) instead of
  positionally, so removing one unkeyed page no longer reshuffles
  survivors' routes; Escape declined by every back-button callback
  now falls through to the routed subtree (new
  `BuildContext.dispatchToSubtree`) instead of being swallowed;
  `Router` defers/coalesces setState when a delegate notifies
  synchronously during build; and `Page.restorationId` is honored
  via `RestorationScope`/`RestorationBucketScope` +
  `RestorableStateMixin` (in-memory buckets), with the id carried
  on `RouteSettings.restorationId`.

- Fixed retained declarative page routes freezing at their first
  child builder: `PageRoute.updateContent` now refreshes
  builder/animation from the updated `TerminalPage` during page
  reconciliation, so same-key page rebuilds repaint with new
  content while keeping route State.

- Page refresh generalized: new `Page.updateRoute` hook (implemented
  by `TerminalPage`) refreshes retained routes for custom pages too;
  `PageRoute` builder/animation fields are private with getters
  (`updateContent` is the only mutator); retained route settings
  refresh on reconcile (`Route.updateSettings`); page-route entries
  choose animated/plain per build and frame durations sync live, so
  transition changes apply to retained routes.

- Navigator Flutter-parity additions: pattern routes capture path
  parameters (`/pulls/:number/comments` → `RouteSettings.pathParameters`,
  read via the new `Route.of(context)` accessor backed by a route
  scope installed around every entry); `onGenerateInitialRoutes` for
  deep-link stacks; `pushAndRemoveUntil`/`pushNamedAndRemoveUntil`,
  `removeRoute`/`removeRouteBelow`, and `maybePop`; `Navigator.of(
  rootNavigator:)` / new `BuildContext.findRootAncestorStateOfType`;
  `RouteAware` + `RouteObserver` lifecycle forwarding; and animated
  `PageRoute`s via `animationStyle`/`transitionBuilder` (forward-only
  fade/custom transition, no reverse or secondary animation).
  Pattern matching is a go_router-style extension beyond Flutter
  (Flutter named routes are exact-match only).


- Fixed element identity handling: `StatelessElement`,
  `StatefulElement`, and `InheritedElement` now skip update
  entirely for identical widget instances. Previously they
  marked themselves dirty (and fired `didUpdateWidget`)
  regardless, so `InheritedWidget` subtrees rebuilt wholesale
  on every ancestor update and `updateShouldNotify: false`
  scopes still rebuilt their dependents with fresh values.
  Dependents now rebuild only when notified, and identical
  children short-circuit reconciliation.


- `KeyHint` gained an optional `onTap` callback: when set, the
  whole hint (badge + description) is clickable and runs the
  callback — the same handler the keyboard shortcut triggers —
  without taking keyboard focus. This matches OpenCode/OpenTUI
  footer hints and Textual's clickable `FooterKey`, and applies
  to `StatusBar` items built from `KeyHint`s.

- `PromptFooterBar` hints now allocate greedily: early hints
  render whole at natural width, the first overflowing hint
  ellipsizes, and later hints drop — instead of proportional
  flex shrinking every hint to fragments (or dropping nearly
  all of them) at moderate widths. `StatusBar` likewise drops
  `KeyHint` items that overflow whole instead of clipping them
  mid-hint, and reserves measurable leading/trailing widths.
  Row/Column layout snapshots its children so layout-time
  rebuilds cannot corrupt flex allocation.

- `NavigatorObserver.didReplace` now fires on `pushReplacement`
  (a single replace event instead of remove + push). `PanelBox`
  titles ellipsize within the header instead of clipping
  mid-word, and `Text` with ellipsis overflow but no `maxWidth`
  now ellipsizes to its allocated constraint at paint time.
  `ReloadFileWatcher`'s hidden-file filtering only applies to
  segments below the watched root, so roots inside hidden
  directories (e.g. `~/.config/app`) receive events again.

- Escape dispatch hardening: `DialogStack` pops via a guard around
  the dialog subtree (a dialog callback that already popped the
  stack is not popped twice, and Escape no longer falls through
  the modal blocker into the frozen background), `Drawer` dismisses
  via a guard around its panel so nested/covered drawers cannot
  steal Escape from the visible one, and `Modal`'s input blocker
  consumes Escape to keep the background shielded. Tab recovery no
  longer steals Tab from a focused control in a sibling controller
  (recovery requires that no controller holds focus), removing a
  focused control no longer strands a dirty registration in the
  build queue, and `PromptFooterBar` renders short hints that
  already fit instead of dropping them under the truncation budget.

- Opt-in global text selection: `WidgetApp` now accepts
  `textSelectionMode` (`global`, `scopedOnly` default, `disabled`) and
  `copySelectionOnRelease`. In `global` mode `WidgetApp` owns a
  `SelectionController` exposed through `GlobalSelectionScope`, registers
  plain `Text`/rich text renderables from the render tree, supports
  cross-widget drag selection with Ctrl+press extension, highlights selected
  cells in the final frame, and copies on release when configured. Existing
  `SelectionArea` subtrees shadow global selection and the default
  `scopedOnly` mode preserves prior behavior. Global selection respects
  clipping/occlusion, clears when content scrolls, preserves link, menu, and
  focused-input interactions, and honors widget/rich-text selection highlight
  style overrides over the app theme fallback. The active mode can be changed at runtime
  through `WidgetApp.textSelectionMode`, and `GlobalSelectionScope.modeOf`
  exposes it to descendants. The selection demo (`example/selection/main.dart`)
  switches between all three modes.

- Add `ProgramStatusBar`, a compact OSC 7501 program status summary widget
  backed by `ProgramStatusStore` or `ProgramStatusPresentation`. Preserve
  complete percentages in narrow panes and measure status text in cells.

- Keep `DialogSelect` and `SettingsList` selections visible on open, after
  filtering, and when wrapped descriptions reflow on resize. Settings hints
  reflect keyboard focus and adjustment bounds.
- Show focus on the button frame even for custom children, without shifting
  nearby controls. Keep the widget gallery's controls visible while scrolling.

- Distinguish keyboard focus from mouse hover on `Checkbox`, `Radio`,
  `Switch`, `InputChip`, `Slider`, and `RangeSlider` by underlining the
  indicator/thumb on focus (hover stays bold). `ListTile` and the
  `Accordion` header now activate with Enter/Space when focused, with a
  matching focus underline and optional `autofocus`/`focusId`/
  `focusController` parameters.
- Ellipsize `Tabs` labels, collapse `Breadcrumbs` middles, and ellipsize
  `StatusBar` text items when they exceed the available width, instead of
  clipping tabs/items off the edge. `CommandPalette` now reveals its
  selection through the shared measured-bounds picker scrolling used by
  `DialogSelect` and `SettingsList`; the gallery demo gains a working
  Ctrl+P command palette and the standalone palette demo now wraps its
  scroller so palette keys are not shadowed.

- Keep `PopupMenuButton` menus on screen: cap the menu to the rows
  available below the trigger (or the new `menuMaxHeight`) and scroll the
  highlighted item into view with measured picker scrolling, including
  scroll-aware hit testing in floating overlay mode. Dim disabled
  `Accordion` headers and disabled breadcrumb items so they no longer
  render identically to enabled ones.

- Fix `PopupMenuButton` hover lag in floating mode: stop clearing the
  row/line caches and marking the floating entry dirty on every host
  rebuild (mouse motion in `MouseMode.allMotion` made every motion event
  pay a full menu rebuild plus geometry walk). Caches now key on item
  values and invalidate only when entries actually change; measured
  floating hover cost dropped from ~46ms to ~0.6ms per motion event.
- Add default Tab traversal: when a focused widget does not consume Tab
  itself, Tab moves focus to the next focusable (Shift+Tab: previous)
  within its `FocusController`, respecting traps. Components that treat
  Tab as an editing/navigation key (`SettingsList`, editors,
  `DialogConfirm`, command palette) keep their behavior.
- Budget `Tabs`, `Breadcrumbs`, and `StatusBar` ellipsizing against the
  widget's own layout constraints (via `LayoutBuilder`) instead of the
  whole terminal, so they collapse correctly inside panels and split
  panes. The widget gallery now exercises sliders, range slider, input
  chip, disabled controls, a tall scrolling popup menu, long collapsing
  breadcrumbs, ellipsizing tabs, and a status bar.

- `Select` cycles backward as well as forward: ←/→/↑/↓ now move between
  options when focused (Enter/Space still cycles forward), and `Select`
  accepts `autofocus`/`focusId`/`focusController`. `Button` gains an
  additive `onKey` hook consulted before activation.
- Wrap long `Tooltip` messages to the viewport width instead of
  truncating them mid-sentence, tint focused `ListTile` row backgrounds
  so widget titles (which cannot be underlined) still show focus, fail
  `TreeView` compatibility conversion with an actionable message when a
  node value is required but missing, and add a `TreeView` demo to the
  widget gallery.
- Add `WidgetTester.mouseWheel(x, y, delta)` for scripted wheel pulses
  (signed like scrollbars, with shift/ctrl/alt modifiers), so wheel
  scrolling — including over popup menus — is directly testable.
- Fit `DataTable` columns to the available width: shrink columns
  proportionally and ellipsize cell text instead of painting past the
  edge of narrow panes. Make the `ResizableSplitView` separator
  keyboard-adjustable (focus it, then arrows resize by one cell, Shift
  by five, Home/End jump to the extremes; additive
  `autofocus`/`focusId`/`focusController`). The gallery gains
  `DataTable` and `ResizableSplitView` demos.
- Consume arrow keys that change `Slider`/`RangeSlider`/`Select`
  values (and split-view drag deltas) so enclosing scroll views don't
  also scroll; `Checkbox`/`Radio`/`Switch` gain a `registerFocus`
  opt-out so list-tile variants expose a single Tab stop owned by the
  tile. `DataTable` fitting now copies pristine measured widths per
  layout pass and truncates/pads by terminal cells. `PopupMenuButton`
  no longer applies a stale scroll offset when the menu fits, resets
  its offset on close, and rebuilds the floating menu when appearance
  properties change. `Tooltip` wrap width accounts for custom
  padding.
- Make `SubagentRow` keyboard-openable: the row is now focusable
  (Enter/Space opens it, title underlines on focus) with additive
  `autofocus`/`focusId`/`focusController`.
- `GitDiffViewer` now jumps to the top/bottom with Home/End (via new
  viewport goto bindings in core).
- `Drawer` dismisses with Escape when dismissible (previously
  backdrop-tap only), handled post-child so nested content keeps
  first claim on Escape and `onDismiss`'s command is returned;
  width now comes from layout constraints with a MediaQuery
  fallback. `Sidebar` clamps its width to the available space minus
  the gap instead of painting past the edge.
- Focus disable paths drop navigation membership before clearing
  focus (a synchronous `onBlur: controller.next` can no longer
  re-select the just-disabled control), and explicitly-controlled
  `Focusable`s recover Tab traversal without a `FocusScope`.
- `PromptFooterBar` hints allocate proportionally to natural width
  (hints that fit together render in full); `StatusLine` reserves
  spacer cells inside its width budget.
- More narrow-width ellipsizing: `KeyHint` descriptions,
  `ProgressIndicator`/`LinearProgressIndicator` bar cells clamp to
  the available width including label/borders, `StatusLine` text
  regions allocate by priority (left, right, center) and ellipsize,
  `DiffReviewPane` header path and file names ellipsize, and
  `PromptFooterBar` hints shrink/drop cleanly instead of clipping
  key labels mid-word. `DebugConsole` rows now pass an explicit
  `maxWidth` so their ellipsis overflow actually engages.
- `FadeModalBarrier` dismisses on unconsumed Escape (post-child,
  returning `onDismiss`'s command); `DialogStack` pops on Escape
  only after the top dialog's own Escape handling runs, so
  `DialogConfirm.onCancel` fires before the pop. `Modal`'s input
  blocker lets Escape fall through to post-child handlers instead
  of consuming it mid-dispatch.
- Heatmap x labels align to their cells (truncated to cell width)
  over a reserved label row instead of running together across the
  full width.
- Focus recovery moved to scope/input boundaries (`FocusController.
  recoverTabTraversal`): Tab resumes after disable/re-enable in
  Focusable and input-only scopes without an idle sibling scope
  stealing Tab from a focused control elsewhere. `Focusable`
  controller transfers unregister from the previous controller.
  Deletable `Chip` only deletes on primary focus (nested controls
  keep their activation).
- LayoutBuilder width lookups fall back to intrinsic sizing when no
  MediaQuery ancestor exists instead of throwing.
- `CommandPalette` descriptions get an explicit bounded width so
  short descriptions no longer reserve half the row; `Pagination`
  compact label budget matches the actual compact controls;
  `ToolCard` flex weights use usable natural widths so short headings
  don't starve long file paths.
- `StatusSection` headers are now keyboard-focusable toggles
  (Enter/Space) with a focus underline, and long titles ellipsize
  inside the row. `Chip` delete is keyboard-operable (Enter/Space/
  Delete/Backspace) with focus styling when `onDeleted` is set.
- Narrow-width fixes: `PermissionDock` title ellipsizes and its
  action chips wrap with the hint stacked below; `ToolCard` heading
  and file path ellipsize against layout width (a long path no longer
  starves the heading to invisibility) and `ToolCardInline` labels
  ellipsize; `Pagination` compacts to icon prev/next around an
  ellipsized page label below 48 columns; `WhichKeyPanel` columns
  never exceed the available width and descriptions ellipsize by
  display width; `SubagentRow`, `ConnectionBadge`, `PromptStashPanel`,
  and `CommandPalette` descriptions ellipsize against layout budgets
  instead of clipping mid-word.
- Focus traversal hardening: disabled `Focusable`/`TextField`/`TextArea`
  nodes keep their ancestry entry (only navigation membership follows
  `enabled`, clearing focus on disable) so enabled descendants stay
  reachable inside trapped scopes; Tab/Shift+Tab resume traversal when
  nothing holds focus (disable → re-enable recovery); disabled text
  fields are skipped by Tab instead of stranding focus.
- Preserve model-supplied `TextField` suggestion settings when neither
  `suggestions` nor `showSuggestions` is passed as a widget property.
- `Select` arrow keys propagate when the value cannot change (single
  enabled option), matching `Slider` at-bound behavior.
- `ListTile` row activation only fires on primary row focus (nested
  trailing actions keep their Enter/Space), and selected tiles with
  widget titles tint on focus.
- `PopupMenuButton` detects in-place `items` mutations via a retained
  snapshot, caps never shrink below border + one row, and the
  scrolling menu frame is constrained to the placement/hit-test width.
- `DataTable` width correction removes the full excess in one pass
  instead of stopping at a fixed pass limit over budget.
- `TextEditor` find/goto bars flow below a body that shrinks by the
  bar height, keeping the revealed match visible above the bar.
- `AutocompleteOverlay` now windows around the selected item (the
  highlighted row stays visible when `selectedIndex` is past the first
  page, with above/below overflow counts) and ellipsizes header query,
  labels, and descriptions against its actual layout width instead of
  clipping mid-word.
- Ellipsize `CommandPalette` item labels against the palette width
  (accounting for row/list padding, frame border, and the trailing
  description/shortcut columns) instead of clipping them mid-word at
  narrow widths. The label is allocated first and the description
  takes the remainder (ellipsized, or hidden when fewer than four
  cells remain), so a long description can no longer starve the
  label to a stub.
- Overlay the `TextEditor` find/goto bars on the bottom of the editor
  instead of extending its height, so at full-screen sizes the bar and
  its match status stay on-screen instead of rendering below the fold.
  Toggling the bar no longer remounts the editor subtree.
- Show `TextField` suggestions when only `suggestions` is passed
  (previously they stayed hidden unless `showSuggestions: true` was
  also set, because the core model defaults to hidden).
- Wrap `StepIndicator` labels/descriptions within the available width
  instead of overflowing narrow panes, and add
  `autofocus`/`focusId`/`focusController` passthrough to `ActionChip`,
  `ChoiceChip`, and `FilterChip` (matching `Button`, `InputChip`, and
  `Select`). The gallery's Forms panel gains an action/choice/filter
  chip row.
- Clamp `DialogSelect`/`SettingsList` dialog size and `Drawer` width to
  the viewport (with a 1-cell backdrop strip preserved for drawers), and
  ellipsize the `DialogSelect` footer hints instead of colliding with
  the item count at narrow widths.
- Add a visual regression gallery (`test/visual_gallery_test.dart`):
  native-frame text goldens for focused buttons, dialogs, settings,
  popup menus, tables, palettes, tabs, and the main gallery demo at
  representative sizes (including sparkline legends and the git diff
  viewer). Regenerate with `UPDATE_VISUAL_GOLDENS=1`.
- Make `AccentPanel` headers and `ActionButton` keyboard-focusable:
  both were pointer-only (no focus registration, Enter/Space did
  nothing). Headers toggle expansion and buttons activate from the
  keyboard, with visible focus (title underline / background tint +
  label underline) and additive `autofocus`/`focusId`/
  `focusController`. Stack `MetricDisplay` label over value when the
  row exceeds its available width. The gallery gains `AccentPanel` and
  `ActionButton` demos.

- Repaint asynchronous state and listenable changes without waiting for input
  or enabling periodic frame ticks.

- Clear completed repeat state on stop, keep enabled fuzzy search results in
  view, and honor explicit spinner frame resets after parent rebuilds.

- Add reusable fuzzy relevance scoring and optional threshold-based ranked
  filtering to `SettingsList` and `DialogSelect`, while preserving exact
  matching by default. `DialogSelect` reports query-driven highlight changes
  and provides a separate clear event when no results remain, for live previews.

- Add a composable reduced-motion policy to `MediaQueryData` and `MotionScope`;
  `SpinnerIndicator` displays a stable busy frame and stops its tick loop while
  motion is disabled, then resumes when the policy is lifted.
- Propagate reduced-motion policy through `AnimationMixin` to registered
  controllers, completing one-shot transitions and suspending/resuming repeating
  animations from their frozen value and direction.
- Add `State.schedule(Cmd)` for safely queueing runtime effects from lifecycle
  callbacks after widget-tree reconciliation.
- Stop `SpinnerIndicator`'s tick chain when deactivated or unmounted, and restart
  from one fresh tick chain when reactivated.
- Add a searchable `SettingsList` with typed stable row IDs, grouped settings,
  bounded directional edits, action rows, async-save serialization, and
  host-owned accepted values. Saving feedback stays on the row with the pending
  request; hosts can route adjustment keys while search retains focus.
- Preserve Shift-wheel horizontal navigation in non-wrapping viewports and
  Git diff viewers when a scroll policy is installed.

- Add optional `maximumBytes` budgets to `FileImage` and `MemoryImage`, include
  budgets in provider identity, and report `ImageByteLimitException` consistently
  across file, memory and network sources. File budgets use streaming reads.
  These encoded-byte limits do not bound decoded pixel/frame allocations.

- Add controlled `ExpansionTile.expanded` state. Toggle requests leave the
  accepted value unchanged until the parent updates it.

- Add inherited `ScrollBehaviorScope`, per-widget wheel-policy overrides and
  bounded fractional accumulation with optional adaptive acceleration across
  scroll views, lists, scrollbars and diff surfaces. Selection wheel dragging
  shares the viewport policy; keyboard and edge-autoscroll behavior is unchanged.
- Allow `WidgetScrollController` to start at a requested content-row offset,
  clamped when its first layout reports viewport and content extents.

- Fix automatic parent-width wrapping and resize reflow for selectable plain
  text, Markdown, and view content without requiring a caller-supplied width.
- Allow selectable text to discover its enclosing scroll viewport, accept wheel
  scrolling during a drag, and continue edge scrolling until release.
- Drive stationary edge scrolling through runtime messages so selection and
  rendered output advance without additional pointer input or frame ticks.
- Add plain-text `onSelectionChanged` and `onSelectionEnd` callbacks to
  selectable widgets, their adapters, and `SelectionArea`. Standalone selection
  now consistently notifies external controller listeners.
- Fix shared drag-selection coordinates for virtual-list items, including
  scrolled and cross-item selections with selection-completion callbacks.

## 0.4.2

- Require Dart SDK 3.13.0 or newer.

### Added

- Added `BoxConstraints.enforce` to compose child size requests within
  authoritative parent bounds without inverted constraint intervals.
- Added opt-in production UV renderer capture to `WidgetTester` via
  `enableRenderer: true`, exposing raw ANSI output through `rendererOutput`.
  Use `altScreen: true` for full-viewport capture instead of inline rendering.
  The default renderer-disabled test behavior is unchanged.
- Added opt-in `enableNativeFrameCapture` and `latestNativeFrame` for structured
  final UV cell snapshots. `artisanal_capture` uses this through
  `WidgetCaptureMode.renderedFrame`; drawable payloads are not represented.
- Added a model-backed interactive `TreeView.model` surface for Artisanal's
  shared `TreeModel`, including focus-aware keyboard navigation, pointer
  expansion and activation, custom row builders, bounded scrolling, and
  scrollbars. The original `TreeView(nodes: ...)` API remains compatible.
- Added `ResizableSplitView`, a reusable horizontal or vertical split with a
  pointer-draggable separator and minimum pane extents.
- Added controlled extents and zero-width/zero-height hidden separators to
  `ResizableSplitView`, allowing panes such as integrated terminals to retain
  mounted state while being resized or collapsed.

### Changed

- `Stack` now reuses clean child layout and paint output during subtree-only
  repaints, reducing work for scrollbars and other frequently updated overlays.
- Stream eligible full-size styled container content directly into its target
  canvas, avoiding a temporary cell grid and copy. Reusable background and
  gradient fill templates now update destination cells without cloning.
- Added idempotent `WidgetApp.dispose()` teardown for mounted element trees.
  `WidgetTester` and `runWidgetApp` now explicitly release widget state and
  inherited dependencies without coupling the core `Program` model contract
  to arbitrary model disposal.
- `LayoutBuilder` now builds from incoming parent layout constraints rather than
  `MediaQuery` viewport dimensions. Use `MediaQuery` directly for viewport-based
  decisions; unbounded parent axes remain unbounded.
- `Stack` now rejects unsupported `Overflow.visible` instead of silently clipping.
  Use an ancestor `Overlay` for content outside a component's bounds.
- Explicit `Container`, `SizedBox`, and flex extents now respect parent minimum
  and maximum constraints before laying out children. A small application-root
  widget should use an `Align`/`Center` host to loosen the viewport's minimums.
- `ConstrainedBox` maximum bounds now limit a child's natural size rather than
  forcing it to fill the maximum. Use minimum or tight constraints for expansion.
- Added `showChrome` to `TextEditor` and `CodeEditor` so workbenches that
  already provide tabs and status bars can use an unboxed editor surface.
- Added `showDiagnosticBanner` so unchromed editors retain reusable diagnostic
  feedback by default while application workbenches can provide their own.
- Updated OpenCode theme selected-row colors to retain readable text contrast
  instead of using the active border color as a row background.

### Fixed

- Reuse document layout and the allocated scrollbar gutter during offset-only
  scrolling, avoiding repeated width reflow while preserving paint-wrapper
  updates, resize handling, and content invalidation.
- Prevent layout-example failures on unbounded constraints, provide a narrow-pane
  hint for effect scenes, and bound the vertical split-view showcase inside its
  scrollable page. Add startup, keyboard, and resize smoke coverage for examples.
- Preserve layout-built child state across inherited-data updates and initialize
  children mounted during a frame through the normal runtime command loop.
- Align offsets and painting with measured child allocations, resolve explicit
  bounds before child layout, and retain mounted geometry in legacy `view()`.
- Resolve Stack sizes before positioned stretches, preserve signed negative
  insets, and implement `StackFit.passthrough` constraint forwarding.
- Allocate all available integer cells among tight flex children deterministically,
  reserving loose children's share caps. Reuse measured child sizes for offsets
  and paint instead of independently redistributing space in each phase.
- Resolve container dimensions before deflating padding, borders, and margins;
  clamp excessive margin painting to the allocated outer box.
- Keep offstage navigator entries invisible and excluded from pointer hit testing
  even under tight viewport constraints, while preserving their mounted state.
- Count list separators by additional rendered rows: a single newline joins
  items without adding a phantom row to content extents and hit-test offsets.
- Dispose the previous `WidgetTester` program before remounting and reset
  terminal capture offsets for the new mount.
- Preserve the caller's `ThemeScope` when opening dialogs through
  `NavigatorState.showDialog`, and keep the default modal barrier transparent
  as documented instead of painting over the application.
- Catch render failures in the diagnostic error screen, preserving Copy and
  Dismiss/retry behavior. If recovery fails too, report both errors in a bounded
  fallback with a handled Ctrl+C quit path.
- Unregister inherited-widget dependents on unmount, preventing providers from
  retaining removed modal/input subtrees or re-dirtying them on later updates.
- Dispose temporary container, stack, and scrollbar composition canvases,
  releasing owned cell references without waiting for garbage collection.

## 0.4.1

### Added

- Added `DiffReviewController` and `DiffReviewViewport` over the core TEA review
  model, with one composed code/comment scroll extent, lazy expanded thread
  widgets, sparse height indexing, source-anchored selection, and shared
  split-panel geometry. Measured thread size changes preserve the visible
  content anchor. The legacy `GitDiffViewer` remains available unchanged.
- Added `DiffReviewController.firstVisibleSource` for source lookup in composed
  viewport coordinates without treating comment rows as diff rows.

### Fixed

- Size `DiffReviewViewport` from actual parent layout constraints, keeping
  wrapping, scroll metrics, and source hit testing aligned in nested panes.
- Keep implicit `TextField` and `TextArea` focus IDs stable across parent
  rebuilds, preserving autofocus and keyboard input in newly opened modals.
- Preserve terminal graphics escape sequences when clipping rich diff-review
  cards. Avatar payloads no longer become visible text or consume neighboring
  author text and diff output.
- Keep scrollbar content geometry stable while dragging, then apply the latest
  measured extent on release. Growing inline comments no longer trigger a drag
  assertion, and collapsing comments after release can shrink the scroll extent.
  Extent-only changes on release now notify listeners even without an offset change.

## 0.4.0

### Added

- Added `example/text_style`, a runnable catalog covering immutable updates,
  `Style` composition, span inheritance and resets, selectable text,
  decorations, and the separate ASCII-art font model.

### Changed

- Moved command-palette item and scored-match primitives plus deterministic
  matching, selection, and visible-window calculation into `artisanal`; the
  widget keeps compatibility aliases, mouse/focus/theme chrome, and
  delegates ranking plus scrolling to the shared controller.
- Forwarded `RenderMetricsInjector` custom entries to Artisanal's universal
  program developer tools overlay while preserving the existing widget-local
  metrics stream.
- Removed `WidgetApp`'s separate built-in metrics overlay and F12 handler.
  Widget hosts now enable program diagnostics by default; configure visibility,
  position, and shortcuts with `ProgramDiagnosticsOptions`.
- Routed framework internals through Artisanal's narrow runtime entrypoint so
  widget app imports do not load unrelated native Markdown dependencies.
- Kept both `app.dart` and the complete `widgets.dart` public surface
  JavaScript-compilable, including Markdown text rendering with browser image
  placeholders.
- Reduced the published package archive by excluding repository-hosted demo
  media and generated GitHub CLI web artifacts.
- Moved `runWidgetApp`, `serveWidgetApp`, `Transport`, and widget-oriented
  program defaults into the package-owned `app.dart` entrypoint.
- Moved the lower-level chart-painter grid demo into this package because its
  application shell uses the widget framework.
- Switched the observer primitives (`Listenable`, `ValueListenable`,
  `ChangeNotifier`, `ValueNotifier`, `VoidCallback`) to `package:listen`
  (`listen: ^1.0.1`). `src/widgets/animation/listenable.dart` is now a
  scoped compatibility re-export of those types; new code should import
  `package:listen/listen.dart` directly. Public API via
  `package:artisanal_widgets/widgets.dart` keeps the same names.
- Aligned `ChangeNotifier` semantics with `package:listen`/Flutter: `hasListeners`
  and `notifyListeners` are `@protected` (`notifyListeners` remains
  `@visibleForTesting`). Subclasses calling them internally are unaffected;
  only direct external callers must route through a subclass wrapper.
  Listener exceptions route through `Listenable.onError`, and `dispose()`
  during notification is rejected by `package:listen` (asserts in debug).

### Removed

- Removed the unused slot registry, plugin mounting, mixed slot region, and
  remote plugin surface widget APIs and examples.

### Fixed

- Fixed a startup panic (`Unsupported operation: Infinity or NaN toInt`)
  when a scroll viewport had unbounded height: `RenderSingleChildViewport`
  now shrink-wraps to its content height instead of reporting an infinite
  size, and the `scrollbar` example bounds its `Scrollbar` with an explicit
  height like the `scroll` example does.
- Fixed a reentrant-publish crash (`Bad state: Cannot fire new event`) in
  `RenderMetricsInjector`: publishes made from inside dispatch (e.g. the
  metrics listener synchronously triggering another render) are deferred
  one microtask instead of throwing.
- Ensured `ReloadFileWatcher.watch` waits for native watcher installation before
  returning, so immediate file changes are not missed.
- Preserved `TextStyle` decoration colors through text rendering copies.
- Preserved `TextStyle` presentation across soft-wrapped continuation lines
  and made plain and rich `Text` wrap content before resizing `Style` borders
  and padding.
- Made the text-style ASCII-font comparison compact and responsive.
- Kept dividers as single-row structural elements when their requested width
  exceeds the available layout width.

## 0.3.0

### Added

- Added optional immutable `textStyle` overlays to `Text`, `TextSpan`,
  `SelectableText`, and `SelectableRichText`, with nested inheritance and
  explicit attribute disabling while retaining the complete `Style` API.
- Added `MonthlyCalendar` with selected, today, adjacent-month, and marker
  styling.
- Added `Shadow` presets and `CellFilter` for applying UV buffer effects to a
  widget subtree.
- Added structured `DataTableCell` content with column spans, alignment, and
  per-cell styles through `DataTable.cells`.
- Added `example/widget_features` demonstrating fixed viewports, shadows,
  calendars, table spans, filters, and canvas shapes together.
- Added `example/uv_effects` demonstrating single and composed UV effects on
  ordinary widget subtrees through `CellFilter`.
- Added `example/inline_build_monitor`, a responsive bottom-pinned build
  dashboard with staged progress, streaming logs, native scrollback, and
  interactive pause, rebuild, and failure controls.

### Changed

- Updated the feature examples and package constraints for `artisanal` 0.5.x
  and the new UV rendering surface.

## 0.2.2

### Changed

- Refactored library exports across all widget modules to simplify import
  paths and reduce the public API surface to stable, documented types.
- Reorganized `git_diff.dart` with streamlined imports and cleaner
  comment-anchor rendering.
- Cleaned up unused imports, trailing whitespace, and formatting across
  the entire widget library (176 files touched).

### Fixed

- Fixed various lint warnings and type annotations across layout utilities,
  gesture handling, and animation tests.

## 0.2.1

### Added

- Added a widget-based `flutter_cli_port` example that ports the Rust
  `flutter-cli` dashboard onto Artisanal Widgets and the Artisanal command
  runner.
- Added an inline widget dashboard example for bottom-pinned non-alt-screen
  status panels with streaming logs.
- Added review-comment mapping support for the GitHub CLI diff pane so inline
  review comments can be highlighted beside rendered diffs.

### Changed

- Moved terminal image decoding off the main TUI isolate and cached rendered
  image output to reduce scroll-time stalls in image-heavy views.
- Improved large scroll/list rendering by preserving scrollbars beside OSC 8
  and terminal-graphics content and avoiding unnecessary render-tree hit-test
  descents.
- Updated workspace dependency constraints for the current `artisanal` release.

### Fixed

- Kept non-overlay scrollbars visible when content includes Kitty graphics or
  OSC 8 hyperlinks.
- Preserved styled foreground spaces in canvas/layout rendering instead of
  treating every space as transparent.
- Reset virtual-list measurement caches correctly after invalidation so scroll
  metrics do not collapse after resize or content changes.
- Updated the flutter-cli port to delegate unknown commands through
  `CommandRunner.unknownCommandFallback`, keeping built-in completion automatic
  while still forwarding non-dashboard Flutter commands.
- Disabled mouse capture in the flutter-cli port inline dashboard so native
  terminal scrollback remains available by default.

## 0.2.0

### Added

- Added a stable `package:artisanal_widgets/widgets.dart` entrypoint for the high-level widget framework surface.
- Added stable `package:artisanal_widgets/charting.dart` and `package:artisanal_widgets/selection.dart` entrypoints for the supported charting and text-selection surfaces.
- Added `ImageAutoMode.sessionCapabilities` so `Image(renderMode: auto)` can follow terminal version and device-attribute reports from the active session instead of only using the local process environment.
- Added a dedicated `example/tooltip_trace` demo with `TuiTrace` instrumentation and built-in replay/trace conversion flags so tooltip hover behavior can be recorded, converted, and replayed during debugging.
- Added external diagnostics sources and listenable diagnostics bindings for editor widgets, so demos and downstream apps can drive diagnostics without custom text-pattern glue.
- Added per-widget selection highlight overrides for the shared read-only selection surfaces, so mixed documents can use different selection palettes within one `SelectionArea`.
- Added span-level selection highlight overrides for `SelectableRichText`, so one shared rich-text selection can mix palettes within a single widget.

### Changed

- Fixed `FadeModalBarrier` so content-backed barriers dim the child in place instead of painting an opaque black layer over the full view, while keeping the standalone overlay fallback for empty-child route barriers.
- Improved `Tint` blending so `FadeTint` and content-backed `FadeModalBarrier` widgets fade proportionally toward the target color instead of snapping between no effect and a full tint.
- Updated `AnimatedTint` to use the shared `blendColor()` helper so animated widget tinting follows the same color interpolation path as the rest of the style system.
- Fixed `Drawer` backdrops so open drawers dim the background content in place instead of blacking out the full terminal view.
- Made `Modal` and `Drawer` honor `backdropColor` through the shared tint path instead of ignoring the configured color while dimming the background.
- Clarified the package guidance so `artisanal_widgets` remains the primary widget dependency, while the `package:artisanal/...` widget entrypoints are documented as optional umbrella convenience re-exports.
- Hosted browser/socket runner helpers now default `Image(renderMode: auto)` to `ImageAutoMode.sessionCapabilities` instead of forcing the portable fallback, so remote terminals can upgrade image rendering from live session capability reports.
- Added hosted-runner regression coverage for session-capability image probing by default and for portable-fallback mode suppressing those extra image capability requests.
- Improved shared read-only selection in scrollable mixed views, including upward and downward edge auto-scroll, mouse-wheel scrolling during drag selection, and row-wide drag starts from surrounding whitespace.
- Kept `package:artisanal_widgets/artisanal_widgets.dart` as the broader experimental compatibility surface while stabilizing the primary widget/app/layout/input/navigation APIs.
- Updated the widget docs to prefer the stable `package:artisanal_widgets/widgets.dart` import path.
- Updated the package README and focused examples to prefer the stable top-level entrypoints over the broad compatibility import.
- Updated the remaining widget examples and tooling to import the stable `package:artisanal_widgets/widgets.dart` entrypoint instead of the broad compatibility surface.
- Made `Tooltip` float from an `Overlay` ancestor instead of reflowing surrounding layout, and updated the gallery example to host its overlay demos through a root overlay so hover tooltips behave like anchored popups.
- Made floating `Tooltip` fall back to the latest hover pointer position when anchor geometry is not ready yet, avoiding delayed tooltip popups in live sessions.
- Made floating `Tooltip` request an immediate repaint on hover enter and exit so overlay tooltips appear and disappear without waiting for a later event.
- Made floating `Tooltip` hit-test transparent so it no longer blocks later mouse hover and click interaction underneath.
- Fixed `GestureDetector` hover handling so commands returned from `onEnter` and `onExit` are dispatched through the widget pipeline, allowing overlay-backed hover widgets like `Tooltip` to repaint immediately in live sessions.
- Fixed `Stack` hit-testing so positioned children use their painted offsets during hit testing, which restores immediate hover interaction for anchored overlays like `Tooltip`.
- Updated the flagship widget app examples to use the stable umbrella imports from `package:artisanal/app.dart` and `package:artisanal/widgets.dart`.
- Updated the editor showcase examples to use the stable umbrella imports from `package:artisanal/app.dart`, `package:artisanal/editors.dart`, and `package:artisanal/widgets.dart`.
- Updated the shared text input test suites to use the stable `package:artisanal/widgets.dart` and `package:artisanal/testing.dart` entrypoints.
- Updated the flagship component and showcase tests to use the stable `package:artisanal/widgets.dart`, `package:artisanal/testing.dart`, and `package:artisanal/app.dart` entrypoints.
- Updated the editor showcase and HelpView regression tests to use the stable `package:artisanal/testing.dart` and `package:artisanal/widgets.dart` entrypoints.
- Updated the app-shell, reload, and core HelpView tests to use the stable `package:artisanal/app.dart`, `package:artisanal/widgets.dart`, and `package:artisanal/testing.dart` entrypoints.
- Updated the status, progress, metric, and key-hint component tests to use the stable `package:artisanal/widgets.dart` and `package:artisanal/testing.dart` entrypoints.
- Updated the button, toggle, slider, dropdown, and popup-menu component tests to use the stable `package:artisanal/widgets.dart` and `package:artisanal/testing.dart` entrypoints.
- Updated the tree, tab, split-view, scroll-area, and list-navigation component tests to use the stable `package:artisanal/widgets.dart` and `package:artisanal/testing.dart` entrypoints.
- Updated the accent-panel, chip, tooltip, accordion, expansion-tile, and hyperlink component tests to use the stable `package:artisanal/widgets.dart` and `package:artisanal/testing.dart` entrypoints.
- Updated the data-table, list-tile control, and select/pagination component tests to use the stable `package:artisanal/widgets.dart` and `package:artisanal/testing.dart` entrypoints.
- Updated the command palette, modal/drawer, and git-diff component tests to use the stable `package:artisanal/widgets.dart` and `package:artisanal/testing.dart` entrypoints.
- Updated the frame border regressions and the OpenCode home layout showcase test to use the stable `package:artisanal/widgets.dart` and `package:artisanal/testing.dart` entrypoints.
- Updated the remaining card/panel/frame regression test to use the stable `package:artisanal/widgets.dart` and `package:artisanal/testing.dart` entrypoints, and to accept stabilized truecolor card-surface rendering.
- Updated the foundational widget and basic layout tests to use the stable `package:artisanal/widgets.dart` and `package:artisanal/testing.dart` entrypoints.
- Updated the main widget gallery example to enable passive all-motion mouse tracking so hover-driven overlays like the tooltip preview work in real terminals.
- Clarified the widget docs and tooltip API docs so passive hover behavior explicitly points callers to `MouseMode.allMotion` and the widget runners that already default to it.
- Updated the widget-friendly runner defaults to disable core startup probes so early hover-driven UI feedback, such as tooltips in the gallery example, is not delayed behind terminal capability probing.
- Added shared `Tooltip` lifecycle trace events for hover transitions, overlay insert/remove, and overlay visible/hidden timing so tooltip traces can measure when the popup is actually requested and rendered.
- Fixed hit-test motion bubbling so nested hover handlers all see the first in-bounds mouse move, which restores immediate `Tooltip` show timing when the tooltip target contains its own `MouseRegion`.
- Stopped floating `Tooltip` from invalidating its overlay entry during every build while hovered, which eliminates repaint churn that could delay later mouse motion and hide updates.
- Stopped `Tooltip.didUpdateWidget()` from resyncing the floating overlay on unrelated parent rebuilds, so hovered tooltips no longer trigger periodic overlay rebuilds from app-shell updates.

## 0.1.0+1
- Documentation + assets
## 0.1.0

### Added

- Initial release of `artisanal_widgets`.
- Flutter-style terminal widget system built on top of `artisanal`.
- Core widget framework, layout primitives, focus/gesture/input systems, and component library.
- Charting widgets, scroll/selection support, and testing harnesses for TUI widget behavior.
