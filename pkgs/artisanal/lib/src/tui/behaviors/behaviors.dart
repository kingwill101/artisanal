/// Headless, host-agnostic interaction behaviors.
///
/// {@category TUI}
library;

export '../frame_layout.dart' show FrameAxis;
export 'behavior.dart';
export 'collection_behavior.dart';
export 'dismiss_behavior.dart';
export 'drag_behavior.dart';
export 'dual_range_behavior.dart';
export 'focus_trap_behavior.dart';
export 'incremental_filter.dart';
export 'layer_host.dart';
export 'input_history.dart';
export 'list_navigation.dart';
export 'list_source.dart';
export 'model_behavior_context.dart';
export 'pointer_capture_behavior.dart';
export 'popup_behavior.dart';
export 'position_behavior.dart';
export 'press_behavior.dart';
export 'range_behavior.dart';
export 'resize_behavior.dart';
export 'scroll_behavior.dart';
export 'selection_behavior.dart';
export 'text_editing.dart';

// IncrementalFilter exposes editor highlight ranges from matcher results so
// behavior consumers do not need to import the editor core to use them.
export '../editor_core/text_highlighting.dart' show TextHighlightRange;
