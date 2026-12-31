# Behavior Contract Decision Record

A3 record for the shared interaction-behavior layer introduced by E1–E7 of
`tui_sprint_index.md`. Documentation only; no code changes accompany this
record.

## Context

Bubbles/TEA models and `artisanal_widgets` use separate runtimes and state
models, but they need the same interaction mechanics: list navigation and
typeahead, selection, scroll math, popup layering and dismissal, pointer
capture and drag, text editing and history, and budgeted filtering. Duplicating
those mechanics in both runtimes caused drift and made behavior hard to test
without a terminal or widget tree.

The sprint reference was the behavior layer in `vercel-labs/tui`
(`tui_sprint_index.md`: research source `third_party/vercel-tui/` @ `908ff8e`,
gitignored). Its behavior-factory style informed the feature split, but not the
Dart API shape. The layer lives in `artisanal` rather than in either runtime:
`pkgs/artisanal/lib/behaviors.dart` is the public barrel, re-exported by
`pkgs/artisanal/lib/src/tui/runtime.dart:4` (and therefore by `tui.dart`).
Widgets depend on it (`artisanal_widgets` imports
`package:artisanal/behaviors.dart`), while `artisanal` never imports the widget
package, matching the workspace boundary rules. Sharing mechanics, not
merging runtimes, is the point.

## Decision (as implemented)

The repository implements a **typed stateful behavior object** contract under
`pkgs/artisanal/lib/src/tui/behaviors/`. Behaviors implement narrow capability
interfaces, receive a fresh capability-scoped `BehaviorContext` per dispatch,
own mechanical state, and communicate outcomes through `Handled`/`Bubble` plus
data effects. Hosts own the committed value, dispatch ordering, and rendering.

### 1. Capability-scoped `BehaviorContext` (never global)

- `BehaviorContext` is a per-dispatch host service object; its contract
explicitly says it is created for one dispatch and never stored globally
(`pkgs/artisanal/lib/src/tui/behaviors/behavior.dart:105-176`). Services are
`ownerId`, `isFocused`, layout, rebuild/repaint requests, pointer capture,
layer stack access, focus registry access, and effect reporting.
- Missing host capabilities are explicit, not global fallbacks: hosts return
`null` from `layerHost` and/or throw `UnsupportedError` from
`capturePointer`/`releasePointer`/`pushLayer`/`popLayer`/`currentFocus`/
`requestFocus`/`restoreFocus` (`behavior.dart:130-169`). Hosts in this branch
do exactly that: `ModelBehaviorContext`
(`pkgs/artisanal/lib/src/tui/behaviors/model_behavior_context.dart:42-89`),
the private `_ListModelBehaviorContext`
(`pkgs/artisanal/lib/src/tui/bubbles/list.dart:1608-1684`),
`_PopupModelContext` (`pkgs/artisanal/lib/src/tui/bubbles/popup.dart:350-421`),
and `_TextInputBehaviorContext`
(`pkgs/artisanal/lib/src/tui/bubbles/textinput.dart:3265-3331`).
- Behavior-side capabilities are narrow mixins with no universal base class:
`KeyHandling`, `PointerHandling`, `MessageHandling`, `LayoutAware`,
`FrameAware`, `DisposableBehavior` (`behavior.dart:178-212`). The contract test
asserts a class can implement all interfaces and that ordering does not depend
on a common base
(`pkgs/artisanal/test/tui/behaviors/behavior_contract_test.dart:219-233`).
- One narrow, documented exception to per-dispatch lifetime: while a pointer
capture is active, `PointerCaptureBehavior` retains the context that accepted
capture so `dispose()` (which takes no context) can release it; the field is
cleared on release/cancel (`pkgs/artisanal/lib/src/tui/behaviors/pointer_capture_behavior.dart:88-92`).

### 2. `DispatchResult`: `Handled` / `Bubble`

- `DispatchResult` is a sealed hierarchy with `Handled` (optionally carrying
`List<BehaviorEffect> effects`) and `Bubble`
(`behavior.dart:21-42`). `isHandled` is the stop signal for a host dispatch
loop.
- Behaviors return `Handled` when they consume an event, even when a requested
change is refused or clamped; they return `Bubble` when another behavior may
handle it. Examples: `ListNavigationBehavior.onKey` gates focus/disposal and
returns `Bubble` for non-navigation keys or an empty source
(`pkgs/artisanal/lib/src/tui/behaviors/list_navigation.dart:237-278`);
`SelectionBehavior` owns Space while an active item exists even if the change
is refused (`pkgs/artisanal/lib/src/tui/behaviors/selection_behavior.dart:290-309`);
`DismissBehavior` consumes Escape/outside press while open
(`pkgs/artisanal/lib/src/tui/behaviors/dismiss_behavior.dart:154-175`).

### 3. Effects are data; the host executes

- The only effect vocabulary is sealed `BehaviorEffect` with two variants:
`Emit(Msg)` and `Run(Cmd)` (`behavior.dart:44-67`). Behaviors never execute
commands or start asynchronous work.
- Effects can travel two equivalent routes: returned on `Handled.effects`, or
reported through `BehaviorContext.emit`/`run` for hooks that cannot return a
`DispatchResult` (e.g., `onFrame`) (`behavior.dart:29-35,111-113,171-175`).
- Hosts merge `context.effects` and `result.effects` after dispatch and decide
what to do: `ListModel` (`list.dart:1158-1186`), the widget `NavigationList`
(`pkgs/artisanal_widgets/lib/src/widgets/components/navigation_list.dart:323-350`),
and `PopupModel` (`popup.dart:287-304`). Hosts may translate named proposals
into props callbacks and/or `Cmd.message`; `Run` commands are forwarded as
commands for the host runtime.
- Proposal messages carry enough data for the host to commit without reaching
into behavior internals: `ListActivatedMsg<T>`
(`list_navigation.dart:11-47`), `SelectionChangedMsg<T>`
(`selection_behavior.dart:28-58`), `TextChangedMsg`/`TextSubmittedMsg`
(`pkgs/artisanal/lib/src/tui/behaviors/text_editing.dart:14-85`), and
`InputHistoryChangedMsg`
(`pkgs/artisanal/lib/src/tui/behaviors/input_history.dart:10-41`).
- Implementation nuance: several behaviors also accept synchronous host
callbacks for local mechanics or proposals — `SelectionBehavior.onSelectionChanged`
(`selection_behavior.dart:135-136,365-377`), drag/resize/press callbacks
(`pkgs/artisanal/lib/src/tui/behaviors/drag_behavior.dart:127-138`,
`pkgs/artisanal/lib/src/tui/behaviors/resize_behavior.dart:79-88`,
`pkgs/artisanal/lib/src/tui/behaviors/press_behavior.dart:39-45`), popup
open/dismiss callbacks (`pkgs/artisanal/lib/src/tui/behaviors/popup_behavior.dart:75-77`,
`pkgs/artisanal/lib/src/tui/behaviors/dismiss_behavior.dart:30-38`). These are
synchronous notifications, not command execution; async work still leaves the
behavior only as `Emit`/`Run` effects.

### 4. Host owns the committed value (controlled proposals)

- `SelectionBehavior` owns selection mechanics (selected keys, anchor, mode
caps) but in `controlled` mode computes a proposal without mutating the
selected set; the host applies it and calls `setSelectedKeys` to sync
(`selection_behavior.dart:71-96,126-130,204-216`). Proposals carry complete
replacement keys/items and are emitted from key handling via
`Emit(SelectionChangedMsg)` (`selection_behavior.dart:290-309,365-393`).
- `TextEditingBehavior` owns the transient grapheme buffer/cursor/selection but
not the committed value or document: edits propose `TextChangedMsg`, Enter in
single-line mode proposes `TextSubmittedMsg`, and cursor/selection moves are
observable getters without emitting (`text_editing.dart:87-101,334-351,504-525`).
Hosts sync committed state back with `setText`/`setGraphemes`/`setSelection`
(`text_editing.dart:214-313`). `TextInputModel` mirrors host state into the
behavior and applies results (`pkgs/artisanal/lib/src/tui/bubbles/textinput.dart:1650-1720`).
- `ListNavigationBehavior` owns only highlight/key/typeahead mechanics; it
proposes activation and never changes the host's selected value
(`list_navigation.dart:60-82,308-326`). The `NavigationList` widget keeps
`value` controlled: activation calls `onChanged` or emits the message, and the
row's selected state follows the parent's `value`
(`navigation_list.dart:54-63,323-350`).
- `InputHistoryBehavior` proposes text changes (`InputHistoryChangedMsg`) and
leaves applying them to the host editing model
(`input_history.dart:10-16,154-195`).
- `PopupBehavior`/`DismissBehavior` own open state and layer registration, but
layer push/pop and focus changes go through the host context
(`popup_behavior.dart:111-158`, `dismiss_behavior.dart:120-152,188-202`).

### 5. Explicit host ordering: innermost-first

- Hosts keep an explicit behavior list and stop at the first `Handled`
(`behavior.dart:10-12`). No ordering is inferred from behavior types or
registration.
- `ListModel` documents `_behaviors` as its innermost-first dispatch list
(`list.dart:615-618`) and loops over it in `_dispatchKeyToBehaviors`, breaking
on `Handled` (`list.dart:1139-1156`). The widget `NavigationList` uses the
same explicit list/loop (`navigation_list.dart:313-321`). The contract test
pins this contract with an explicit-order host and outer-first control
(`behavior_contract_test.dart:179-217`).
- The layer stack has a separate, documented topmost-first routing order for
layers (`keysFirst` before app, then app, then non-`keysFirst` layers) in
`LayerHost.routeKey` (`pkgs/artisanal/lib/src/tui/behaviors/layer_host.dart:139-145,246-270`).

### 6. Behaviors own mechanics, not drawing

- Behavior files import only runtime message/key types, pure helpers, and
sibling behavior types; no style, view widget, or renderer imports. They
expose state and return dispatch results. The UI layer stays with hosts:
`NavigationList` builds rows/specs and exposes `itemBuilder` for drawing
(`navigation_list.dart:11-80,367-390`); `PopupModel.render` overlays lines
using the placement rect (`popup.dart:263-285`); `ViewportScrollPane` renders
its bar while `DragBehavior` owns drag mechanics
(`pkgs/artisanal/lib/src/tui/bubbles/viewport_scroll_pane.dart:26-38`).
- `PositionBehavior` is pure placement math over integer cell rects and has no
host state or rendering (`position_behavior.dart:157-261`).
- `ScrollBehavior` explicitly keeps scroll position mechanics, not wheel input
policy or styling (`scroll_behavior.dart:1-21`).

### 7. Timeouts and frame work are tick-driven; no wall-clock globals

- `ListNavigationBehavior` advances typeahead age only through `tick(delta)` /
`FrameAware.onFrame` and clears when the injected duration reaches timeout
(`list_navigation.dart:80-82,198-207,328-338`). The default timeout is a
constructor value (`list_navigation.dart:108-109`), and page size can come
from per-dispatch layout (`list_navigation.dart:328-333,467-473`).
- `IncrementalFilter` converts injected `onFrame(delta)` into an integer
microsecond budget and calls `step`; there is no wall-clock consultation
(`incremental_filter.dart:92-97,254-326`). `step(budget)` is deterministic and
returns units spent.
- A search of `pkgs/artisanal/lib/src/tui/behaviors/` confirms no `DateTime.now`,
`Stopwatch`, or `Timer` use. Widget hosts inject frame deltas, e.g.
`NavigationList.handleUpdate` forwards `FrameTickMsg.delta`
(`navigation_list.dart:352-365`).

### 8. `ListSource` and shared index space with `CollectionBehavior`

- `ListSource<T>` is a read-only ordered projection with stable keys, item
identity, labels, enabled state, typeahead keywords, and key lookup
(`pkgs/artisanal/lib/src/tui/behaviors/list_source.dart:6-31`).
`ListSourceAdapter<T>` projects a plain `List<T>` with optional key/label/
keywords/enabled callbacks (`list_source.dart:45-125`). It is the common
input for `ListNavigationBehavior`, `SelectionBehavior`, and
`IncrementalFilter` vocabulary.
- `CollectionBehavior<T>` adds group/separator-aware drawable rows **without
changing the item index space**: it implements `ListSource<T>` itself, so
navigation/selection indices remain exactly the wrapped source's indices.
Headers and separators exist only in `rows`; disabled items remain in the
projection and are skipped by navigation through `isEnabled`
(`pkgs/artisanal/lib/src/tui/behaviors/collection_behavior.dart:142-167,236-261,284-332`).
`CollectionRow` carries row kind, text, item/key/sourceIndex, enabled, and
selectability (`collection_behavior.dart:8-127`). Tests pin the mapping and
navigation integration
(`pkgs/artisanal/test/tui/behaviors/collection_behavior_test.dart`,
`pkgs/artisanal/test/tui/behaviors/selection_behavior_test.dart:560+`).
- `TreeView` currently projects flattened rows itself and wraps them with
`ListSourceAdapter<TreeRow<T>>` (`pkgs/artisanal/lib/src/tui/bubbles/tree_view.dart:257,680`),
not with `CollectionBehavior`; see Open follow-ups.

### 9. Scroll mechanics shared by both runtimes

- `ScrollBehavior` is a plain headless mechanics object (no capability
interfaces): metrics clamping, stick-to-end, wheel-step movement, and
`ensureVisible` reveal math (`scroll_behavior.dart:23-194`). It explicitly
distinguishes itself from the widget package's wheel-policy `ScrollBehavior`
(`scroll_behavior.dart:16-21`; the widget package imports the core one as
`core_behaviors.ScrollBehavior` in
`pkgs/artisanal_widgets/lib/src/widgets/scroll/scroll_widgets.dart:9,142-153`).
- TEA `ViewportModel` builds `ScrollBehavior` instances for bounded metrics and
clamps (`pkgs/artisanal/lib/src/tui/bubbles/viewport.dart:9,533-540,896`).
The widget `WidgetScrollController` delegates clamping/wheel math to the same
core behavior while keeping listeners, selection, and thumb-drag policy local
(`scroll_widgets.dart:142-153,215-246`).
- `ensureVisible(index, itemExtent:)` scrolls minimally and clamps, leaving
visible items untouched and aligning tall items to their leading edge
(`scroll_behavior.dart:153-186`).

### 10. Pointer capture semantics

- `PointerCaptureBehavior` owns one owner's capture lifecycle over
`BehaviorContext.capturePointer`/`releasePointer`. Capture is lazy (no host
capability touched at construction), idempotent while held, and optional:
`UnsupportedError` from a host without capture is swallowed once and recorded
as unsupported, degrading to normal hit-tested delivery rather than crashing
dispatch (`pointer_capture_behavior.dart:1-16,96-134`).
- Release/cancel/blur/escape/dispose transitions are explicit
(`pointer_capture_behavior.dart:136-202`); `cancel` records a
`PointerCaptureCancelReason` and notifies `onCancel`. Disposal releases a
still-held capture through the narrowly retained context and notifies with
reason `dispose`.
- Higher-level pointer behaviors compose on that contract:
`DragBehavior` uses capture lazily, arms on matching press, crosses a
Manhattan threshold, emits immutable `DragSample`s, and consumes its events
(`drag_behavior.dart:71-247`); `ResizeBehavior` delegates drag to
`DragBehavior` and adds arrow keys plus cancel restore
(`resize_behavior.dart:31-68,139-156,214-250`); `PressBehavior` handles
Enter/Space/left-click activation without capture (`press_behavior.dart:9-96`).
`PointerCaptureBehavior` tests cover capture, escape/blur, replace/cancel,
and disposal (`pkgs/artisanal/test/tui/behaviors/pointer_capture_behavior_test.dart`).

### 11. Popup stack: host-owned layers, placement, dismissal, focus trap

- `LayerHost` is a plain host-owned stack (not a global singleton) with
`LayerEntry` metadata: id, optional scope, focus owner, dismissibility,
`keysFirst`, dismiss callback, bounds. Scope helpers allow ownership grouping
without introducing a subtree registry
(`layer_host.dart:40-129,131-286`). `PopupModel` owns a `LayerHost` and
delegates its context's push/pop to it (`popup.dart:116-117,398-410`).
`LayerHost.routeKey` and `outsidePressTarget` centralize topmost-first
routing and inner-first dismissal (`layer_host.dart:246-286`).
- `PositionBehavior` computes flip/fit/clamp placement from anchor, size, and
bounds (`position_behavior.dart:157-261`).
- `DismissBehavior` owns open state and registers exactly one layer while open;
Escape and outside press request dismissal with a veto callback, programmatic
close bypasses refusal, and disposal leaves host teardown to the host
(`dismiss_behavior.dart:12-24,120-210`).
- `FocusTrapBehavior` traps Tab/Shift-Tab within a focus order and restores or
redirects focus on close, transactionally at activation (`focus_trap_behavior.dart:10-148`).
- `PopupBehavior` composes position/dismiss/focus-trap; `open` activates focus
first and rolls focus back if layer push fails, and `close` restores/redirects
focus after popping (`popup_behavior.dart:13-25,111-203`). `PopupModel` is the
Bubbles proof host (`popup.dart:43-120,225-258`).

### 12. Text editing and input history

- `TextEditingBehavior` implements `KeyHandling`/`DisposableBehavior`, owns a
grapheme-indexed buffer/cursor/selection/preferred column, reuses editor-core
pure operations (`text_edit_ops`, `text_navigation`) and grapheme helpers
without owning a `TextDocument`; visual-line movement and horizontal scroll
remain host/editor concerns (`text_editing.dart:87-128`).
- Documented key handling covers printable insertion, grapheme/word/line/
document motion, selection extension, kill operations, and multiline Enter
versus single-line submit (`text_editing.dart:103-127,334-493`). Text edits
return `Handled(effects: [Emit(TextChangedMsg)])` and request rebuild
(`text_editing.dart:496-525`); single-line Enter emits `TextSubmittedMsg`
(`text_editing.dart:346-352`).
- `InputHistoryBehavior` owns entries, active index, and captured draft; it
reads host text through an optional `currentText` callback and emits
`InputHistoryChangedMsg` proposals for previous/next, resetting browsing when
host text changed (`input_history.dart:43-104,139-220`).

### 13. Incremental filter (E7)

- `IncrementalFilter<T>` is a pull-based, budgeted scan over append-only
batches with no wall clock: `addAll`, `setQuery`, `step(budget)`,
`at`/`findMatch`, and prefix-extension candidate reuse (`incremental_filter.dart:65-100,197-282`).
Labels/keywords follow `ListSource` vocabulary (`incremental_filter.dart:69-72`).
- `ListModel`'s default filter path delegates scanning and query-extension
reuse to `IncrementalFilter` while a custom `FilterFunc` keeps the legacy
batch path (`list.dart:532-548,602-606,967-1010`). Tests cover the engine at
scale and the delegation (`pkgs/artisanal/test/tui/behaviors/incremental_filter_test.dart`).

## Alternatives Considered

### tui-style behavior factories returning handlers

The reference model constructs behaviors as factories that hand back event
handlers. Rejected because closures obscure mechanical state: hosts cannot
inspect highlight/typeahead/selection state or sync sources/host values
declaratively, and tests cannot assert state transitions or build
`setHighlightKey`/`setSelectedKeys`-style reset paths without poking hidden
captured variables. Since one implementation must serve both TEA models and
widget states, the stateful object + capability interface shape is easier to
inspect, update, dispose, and prove across both hosts. Handlers also embed
host-specific wiring at construction, whereas the Dart contract keeps host
services on the per-dispatch context.

### Flutter-widget-only composition

Using widgets and inherited state to share mechanics would only cover
`artisanal_widgets` hosts and force Bubbles/TEA models to keep duplicate
implementations; the reverse dependency is forbidden by workspace boundaries
(`artisanal` must not depend on `artisanal_widgets`). Sharing mechanics in
`artisanal` keeps TEA models, widgets, and other consumers on one
implementation without merging runtimes.

### Global service locator context

A singleton/global context (or global service locator) was rejected because it
hides capabilities and state across owners, makes tests order-dependent, breaks
multi-instance hosts (multiple lists/popups/text fields in one tree or model),
and would make optional capabilities ambiguous. The implemented context is
per-dispatch, with missing services explicit via `null`/`UnsupportedError`;
`PointerCaptureBehavior`'s retained context is only the documented capture
lifetime exception needed by context-less `dispose()`.

### Behavior-owns-rendering components

Letting behaviors draw or own widgets/styles would couple mechanics to one
runtime's rendering (ANSI strings in TEA vs widget trees), prevent headless
testing, and violate package boundaries. The contract keeps behaviors
headless: hosts draw (`NavigationList.itemBuilder`, `PopupModel.render`,
`ViewportScrollPane`), while behaviors expose specs/state and proposals.

## Consequences

### Host boilerplate

Hosts must:

- create a per-dispatch `BehaviorContext` implementation (the interface has
fifteen members: identity/focus/layout, rebuild/repaint, capture,
layers, focus registry, emit/run) and decide which capabilities are supported;
- keep an explicit innermost-first behavior list and stop at the first
`Handled`;
- merge context effects and `Handled.effects`, convert proposals to messages or
host callbacks, and execute `Run` commands;
- sync host state into behaviors on updates (`updateSource`, `updateOptions`,
`setText`/`setSelectedKeys`, layout/frame forwarding);
- own rendering, geometry, focus systems, layer stacks, and host policy such as
wheel acceleration.

Today that context boilerplate is duplicated across hosts. `ModelBehaviorContext`
exists in `pkgs/artisanal/lib/src/tui/behaviors/model_behavior_context.dart:1-100`
for immediate-mode TEA models (used by `SelectModel`/`MultiSelectModel`,
`TableModel`, `TreeModel`, `TabsModel`, and `ViewportScrollPane`), but the file
is intentionally internal and is **not exported** from
`pkgs/artisanal/lib/src/tui/behaviors/behaviors.dart` or `behaviors.dart`.
Other hosts still carry private contexts (`_ListModelBehaviorContext`,
`_PopupModelContext`, `_TextInputBehaviorContext`), and the widget package has
its own internal `WidgetBehaviorContext`
(`pkgs/artisanal_widgets/lib/src/widgets/components/widget_behavior_context.dart:12-90`,
not exported from a public widgets barrel). Capability behavior also varies
between these contexts (for example pointer capture is a no-op in
`_TextInputBehaviorContext` but throws in `ModelBehaviorContext`).

The benefit of this cost is that no hidden global state exists and hosts can
support exactly the capabilities they own without runtime-type probing.

### What behaviors cannot do

- **No drawing.** Behavior code has no rendering/style/widget imports; it
cannot print, paint cells, or decide layout/ANSI styling. Hosts interpret
state and specs.
- **No IO, async work, timers, or command execution.** Behaviors only propose
`Emit(Msg)`/`Run(Cmd)` and return data; they never run `Cmd`, start Futures,
read clocks, or use terminal IO. Time arrives only through `tick`/`onFrame`.
- **No document/commit authority.** Text editing does not own a `TextDocument`
or committed value; selection does not own the host's committed selection;
navigation does not own activation consequences; popup/dismiss do not own
layer storage or focus registries.
- **No host policy.** Wheel acceleration, scrollbar rendering, visual-line
movement/wrapping, host keymaps, and focus order construction stay with hosts
or editor core.

### Testing benefits

- All behaviors are tested headlessly through capabilities and injected
time: 198 test cases across 17 test files plus the shared fake under
`pkgs/artisanal/test/tui/behaviors/`, including contract tests
(`behavior_contract_test.dart`) and shared `FakeBehaviorContext` with
configurable focus/layer/capture capabilities and injectable malformed-host
throw modes (`pkgs/artisanal/test/tui/behaviors/fake_behavior_context.dart:4-151`).
- Determinism: typeahead timeouts and filter budgets advance by explicit
deltas, so tests do not sleep or depend on wall-clock timing.
- Host integration is testable at both ends without a terminal: Bubbles
`ListModel` delegation tests and widget `NavigationList`/`Tabs` tests
(`pkgs/artisanal_widgets/test/components/navigation_list_test.dart` 8 tests,
`tabs_test.dart` 26 tests), plus `PopupModel`/`ViewportScrollPane` proofs.

## Open follow-ups

1. **Export shared contexts.** Publish/reuse one documented TEA
`BehaviorContext` (currently `ModelBehaviorContext` is unexported and
duplicated by private list/popup/text-input contexts) and the widget-side
component context (`WidgetBehaviorContext`), or document why hosts should
implement their own. This directly reduces the boilerplate and capability
inconsistency noted above.
2. **Widget adapters for collection/selection/popup.** `CollectionBehavior`
currently has tests but no production host in this branch; `SelectionBehavior`
is headless (no widget selection adapter); popup's widget dialog adapter is
deferred (E4); pointer widget adapter is deferred (E5). The existing widget
proofs cover `ListNavigationBehavior` (`NavigationList`, `Tabs`) and shared
`ScrollBehavior` (`WidgetScrollController`), not these behaviors.
3. **`RangeBehavior` extraction (slider).** `SliderModel` explicitly keeps
range mechanics local until the contract lands and names the extraction
path (`clampValue`, `snapValue`, `effectiveStep`, `thumbIndex`,
`valueForLocalX`) (`pkgs/artisanal/lib/src/tui/bubbles/slider.dart:40-49`).
Widget slider/range-slider should share that behavior once extracted.
4. **Tree-collection behavior.** `TreeView` currently builds a flattened
`ListSourceAdapter<TreeRow<T>>` via its own projection
(`tree_view.dart:257,680`); E2 defers tree-collection to F2. A tree-aware
collection projection (expand/collapse/levels plus drawable rows) is still
needed if trees move to the shared collection layer.

## Status

- **Status:** Accepted — implemented in code (E1–E7); this record documents the
behavior contract as merged on `feat/tui-1-0-foundation` rather than proposing
a new one. No code changed in A3.
- **Date:** 2026-12-30.

### Provenance and index discrepancies

Decision provenance: `tui_sprint_index.md` E1–E7 (E1 contract decision; E2 list
engine; E3 list navigation/selection/scroll; E4 popup stack; E5 pointer;
E6 text; E7 incremental filter), with implementation commits including
`eae36c07` (contract + `ListNavigationBehavior` slice and widget
`NavigationList`), `4afd911e` (Select/Table/Tree delegation), `1e2973b9`
(popup stack), `7adff3b9` (text editing/history), `5c1f8e3a`
(`IncrementalFilter`), `de8e5a5b` (pointer cluster), `c35c2251` (Tabs/Slider
and `ScrollBehavior` delegation), and `fbe5bae5` (`CollectionBehavior`,
`SelectionBehavior`, `ScrollBehavior.ensureVisible`).

Where the index description differs from code, the code above wins:

- **E6 says "range, grid-navigation — done"**, but `behaviors/` contains no
`RangeBehavior` or grid-navigation behavior file, and `slider.dart:45-49`
says `RangeBehavior` is not yet implemented (matching E5's "RangeBehavior
deferred"). Treat range/grid-navigation as not landed; `RangeBehavior`
extraction is an open follow-up above.
- **E1's open question on layer-stack scope** (app-global vs subtree-scoped)
is resolved by implementation as a host-owned `LayerHost` with optional
`scope`/`focusOwner` metadata and topmost-first routing, not an app-global
singleton (`layer_host.dart:4-7,40-47,131-286`; `popup.dart:116-117`).
- **E2's tree-collection delegation via F2**: no tree-aware `CollectionBehavior`
exists; `TreeView` still projects flattened rows through `ListSourceAdapter`.
- **E3/E4/E5 deferred adapters remain deferred**: no widget selection,
collection, popup/dialog, or pointer adapter in this branch; pointer
production use is the Bubbles `ViewportScrollPane` drag path, while
`PressBehavior`/`ResizeBehavior` are headless-tested.
- **E1's simplified "effects via Emit/Run"**: implementation also uses
synchronous host callbacks for local mechanics/proposals (selection change,
drag/resize/press, popup open/dismiss); the hard rule that holds everywhere is
that behaviors never execute commands, start async work, or read wall-clock
time.
