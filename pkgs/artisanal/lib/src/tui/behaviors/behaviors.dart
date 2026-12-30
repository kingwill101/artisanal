/// Headless, host-agnostic interaction behaviors.
///
/// {@category TUI}
library;

export 'behavior.dart';
export 'dismiss_behavior.dart';
export 'focus_trap_behavior.dart';
export 'incremental_filter.dart';
export 'layer_host.dart';
export 'input_history.dart';
export 'list_navigation.dart';
export 'list_source.dart';
export 'popup_behavior.dart';
export 'position_behavior.dart';
export 'text_editing.dart';

// IncrementalFilter exposes editor highlight ranges from matcher results so
// behavior consumers do not need to import the editor core to use them.
export '../editor_core/text_highlighting.dart' show TextHighlightRange;
