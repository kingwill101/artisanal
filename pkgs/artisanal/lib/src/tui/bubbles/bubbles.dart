/// TUI Bubbles - Interactive widgets for terminal applications.
///
/// This library provides a collection of reusable TUI components (called "bubbles")
/// that follow the Elm Architecture pattern. Each bubble is a [Model] that can
/// be composed into larger applications.
///
/// ## Available Widgets
///
/// - [KeyBinding] - Declarative key bindings with help text
/// - [CursorModel] - Blinking cursor for text inputs
/// - [SpinnerModel] - Animated loading spinners
/// - [HelpModel] - Help view for displaying key bindings
/// - [PaginatorModel] - Pagination state and rendering
/// - [ViewportModel] - Scrollable content viewport
/// - [ProgressModel] - Animated progress bars
/// - [TextInputModel] - Single-line text input (supports `TextMark` styled ranges)
/// - [FormModel] - Multi-field form (Tab order, validation, focus-first-invalid)
/// - [TextAreaModel] - Multi-line text editing
/// - [TableModel] - Interactive tables
/// - [ListModel] - Filterable list selection
/// - [TreeModel] - Expandable hierarchical selection and viewport state
/// - [TimerModel] - Countdown timer
/// - [StopwatchModel] - Stopwatch/elapsed time
/// - [FilePickerModel] - File/directory browser and selection
/// - [AnticipateModel] - Autocomplete input with suggestions
/// - [WizardModel] - Multi-step form wizard
/// - [NumberInputModel] - Interactive numeric input with increment/decrement
/// - [SuggestModel] - Text input with a prefix-matched suggestion dropdown
/// - [TabsModel] - Horizontal tab bar on ListNavigationBehavior
/// - [SliderModel] - Bounded numeric slider with step/format and click-to-set
/// - [PopupModel] - Minimal popup layer driven by PopupBehavior
///
/// ## Usage
///
/// Bubbles can be composed within your own models using [ComponentHost]:
///
/// ```dart
/// class MyModel with ComponentHost implements Model {
///   final TextInputModel input;
///   final SpinnerModel spinner;
///
///   MyModel({
///     TextInputModel? input,
///     SpinnerModel? spinner,
///   }) : input = input ?? TextInputModel(),
///        spinner = spinner ?? SpinnerModel();
///
///   @override
///   (Model, Cmd?) update(Msg msg) {
///     // Delegate to child bubbles
///     final (newInput, inputCmd) = updateComponent(input, msg);
///     return (
///       MyModel(input: newInput, spinner: spinner),
///       inputCmd,
///     );
///   }
///
///   @override
///   String view() => '${spinner.view()} ${input.view()}';
/// }
/// ```
library;

export 'components.dart';
export 'presentation.dart';
export 'forms.dart';
export 'data.dart';
export 'debug_overlay.dart';
export 'navigation.dart';
export 'popup.dart';
export 'slider.dart';
export 'tabs.dart';
export 'git_diff.dart';
export '../editor_core/editor_core.dart';
export '../editor_core/code_extensions.dart';
