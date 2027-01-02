# Widget directory

Building your first screen? [Start with a small app](../guides/widgets.md#quick-start).
If you already know the widget you need, find its name below and follow
the link beside it.

Click inside a preview to send it keys. In the browser, **Tab** can also
move focus out of the preview. Click a control to focus it again. Use
**Source** to copy an example, then run it with `dart run` in a project
that has [artisanal_widgets installed](../installation.md#add-widgets).

## Compose a screen

- [Size and arrange children](layout.md) — `Row`, `Column`, `Flex`, `HBox`,
  `VBox`, `Flexible`, `Expanded`, `Spacer`, `Wrap`, `Divider`, `VerticalDivider`,
  `Align`, `Center`, `Padding`, `SizedBox`, `ShrinkWrap`, `ConstrainedBox`,
  `LimitedBox`, `OverflowBox`, `SizedOverflowBox`, `ClipRect`.
- [Layer content](layout.md#stacks-and-visibility) — `Stack`, `Positioned`,
  `Visibility`, `Opacity`.
- [Group related information](layout.md#containers-and-panels) — `Container`,
  `ColoredBox`, `DecoratedBox`, `Frame`, `Card`, `PanelBox`, `AccentPanel`.
- [Apply effects](layout.md#effects) — `Shadow`, `Transform`, `Tint`,
  `AnimatedTint`, `FadeTint`, `CellFilter`.
- [Display text and images](text.md) — `Text`, `Label`, `RichText`, `Icon`,
  `AsciiText`, `StyledAsciiText`, `MarkdownText`, `HyperlinkText`, `Image`.
- [Select and copy](text.md#selecting-and-copying-text) — `SelectionArea`,
  `GlobalSelectionScope`, `SelectableView`, `SelectableText`,
  `SelectableRichText`, `SelectableMarkdownText`.

## Take input

- [Run an action](controls.md#trigger-an-action) — `Button`, `ElevatedButton`,
  `FilledButton`, `OutlinedButton`, `TextButton`, `IconButton`, `ActionButton`.
- [Tag and filter](controls.md#represent-tags-and-filters) — `Chip`,
  `ActionChip`, `ChoiceChip`, `FilterChip`, `InputChip`.
- [Choose values](controls.md#choose-one-option-or-several) — `Checkbox`,
  `Radio`, `Switch`, `CheckboxListTile`, `RadioListTile`, `SwitchListTile`,
  `Slider`, `RangeSlider`.
- [Offer a menu](controls.md#cycle-through-values-or-open-a-menu) — `Select`,
  `DropdownButton`, `DropdownMenuItem`, `PopupMenuButton`, `PopupMenuItem`,
  `CheckedPopupMenuItem`, `PopupMenuDivider`, `SettingsList`.
- [Edit a field](input.md) — `TextField`, `TextArea`, `SelectableTextFieldView`,
  `SelectableTextAreaView`.
- [Route keys and clicks](input.md#focusscope-focusable-and-keyboardlistener) —
  `FocusScope`, `Focusable`, `KeyboardListener`, `BlockFocus`, `GestureDetector`,
  `MouseRegion`, `Zone`, `IgnorePointer`.
- [Expose shortcuts](input.md#keyhint-helpview-and-whichkeypanel) — `KeyHint`,
  `HelpView`, `WhichKeyPanel`, `WhichKeySlot`, `ShortcutsSheet`, `ChordHost`,
  `ChordScope`, `KeymapHubScope`, `KeymapHubInherited`, `ShortcutSurfaceScope`,
  `CommandPalette`.
- [Ask a question or float a panel](dialogs.md) — `Dialog`, `DialogAlert`,
  `DialogConfirm`, `DialogPrompt`, `DialogSelect`, `Overlay`, `DialogStack`,
  `Modal`, `FadeModalBarrier`.

## Browse and navigate

- [Scroll content](collections.md) — `Viewport`, `SingleChildScrollView`,
  `ScrollView`, `ScrollArea`, `Scrollbar`, `ScrollBehaviorScope`, `ListView`,
  `VirtualListView`.
- [Browse records](collections.md#listtile-expansiontile-and-accordion) —
  `ListTile`, `ExpansionTile`, `Accordion`, `DataTable`, `Pagination`,
  `TreeView`, `FilePicker`, `MonthlyCalendar`.
- [Switch views](navigation.md) — `Tabs`, `Breadcrumbs`, `NavigationList`,
  `Sidebar`, `SplitView`, `ResizableSplitView`, `Drawer`, `StepIndicator`, `Wizard`.
- [Open another screen](navigation.md#navigator-pageroute-and-routescope) —
  `Navigator`, `RouteScope`, `RestorationScope`, `RestorationBucketScope`,
  `Router`, `MemoryRouteInformationProvider`.

## Show results

- [Report status](feedback.md) — `Badge`, `ConnectionBadge`, `AlertBox`,
  `Toast`, `Tooltip`, `MetricDisplay`, `StatusBar`, `StatusLine`,
  `StatusSection`, `ProgramStatusBar`.
- [Track progress](feedback.md#show-work-in-progress) — `ProgressIndicator`,
  `LinearProgressIndicator`, `CircularProgressIndicator`, `SpinnerIndicator`.
- [Visualize data](charts.md) — `SparklineChart`, `LineChart`, `BarChart`,
  `HeatmapChart`, `PieChart`, `RibbonChart`, `SequenceDiagramChart`,
  `ChartBuilder`, `CustomChart`.
- [Edit and review changes](editors.md) — `TextEditor`, `CodeEditor`,
  `MarkdownEditor`, `GitDiffViewer`, `DiffReviewPane`, `DiffReviewViewport`.
- [Compose prompts and review actions](workflows.md) — `AutocompleteOverlay`,
  `PromptStashPanel`, `PromptFooterBar`, `ToolCard`, `ToolCardInline`,
  `SubagentRow`, `PermissionDock`, `DecisionCard`.
- [Inspect history](workflows.md#replayeventpanel-inspect-one-event) —
  `ReplayEventPanel`, `ReplayEventHistoryBrowser`, `ReplayEventHistoryPanel`,
  `HistoryPanel`.

## Manage state and inspect builds

- [Respond to changes](state.md) — `ValueListenableBuilder`, `ListenableBuilder`,
  `AnimatedBuilder`, `FutureBuilder`, `StreamBuilder`.
- [Read the surrounding screen](state.md#read-the-surrounding-screen) —
  `Builder`, `LayoutBuilder`, `StaticWidget`, `ThemeScope`, `MediaQuery`, `MotionScope`.
- [Inspect a running app](state.md#inspect-a-running-app) — `DebugConsole`,
  `DebugConsoleScope`, `DebugConsoleHost`, `DebugOverlay`, `PerformanceOverlay`,
  `RenderMetricsProvider`, `Budgeted`, `TUIErrorWidget`, `ErrorThrowingWidget`,
  `ReloadHost`, `ReloadScope`.
