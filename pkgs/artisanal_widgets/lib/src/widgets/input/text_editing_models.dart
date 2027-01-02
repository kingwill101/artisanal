library;

import 'package:artisanal/runtime.dart' show Cmd;

import '../focus/focus.dart' show FocusController;

import '../core/element.dart' show Element, StatefulElement;
import 'text_area.dart';
import 'text_field.dart';

/// Whether a [TextField] or [TextArea] in [root]'s subtree currently has
/// focus.
///
/// Used by WidgetApp so global selection copy does not steal Ctrl+C from a
/// focused text input.
bool hasFocusedTextInput(Element root) {
  var focused = false;
  void visit(Element element) {
    if (focused) return;
    if (element is StatefulElement) {
      final state = element.state;
      if ((state is TextFieldState && state.focused) ||
          (state is TextAreaState && state.focused)) {
        focused = true;
        return;
      }
    }
    for (final child in element.children) {
      visit(child);
    }
  }

  visit(root);
  return focused;
}

/// Clears focus if a [TextField] or [TextArea] in [root]'s subtree is focused.
///
/// Used when a pointer press starts global selection so a previously focused
/// input does not keep Ctrl+C or subsequent keys.
bool blurFocusedTextInput(Element root) {
  var blurred = false;
  void blur(
    FocusController? controller,
    void Function() sync,
    void Function() fallback,
  ) {
    if (controller != null) {
      controller.clearFocus();
      sync();
    } else {
      fallback();
    }
  }

  void visit(Element element) {
    if (element is StatefulElement) {
      final state = element.state;
      if (state is TextFieldState && state.focused) {
        blur(state.focusController, state.syncFocusFromController, () {
          state.focused = false;
          state.model.blur();
          state.setState(() {});
        });
        blurred = true;
      } else if (state is TextAreaState && state.focused) {
        blur(state.focusController, state.syncFocusFromController, () {
          state.focused = false;
          state.model.blur();
          state.setState(() {});
        });
        blurred = true;
      }
    }
    for (final child in element.children) {
      visit(child);
    }
  }

  visit(root);
  return blurred;
}

/// Signature for text change notifications from [TextField].
typedef TextChangedCallback = void Function(String value);

/// Called when the line-number gutter is pressed; the returned
/// [Cmd] runs as part of the same update.
typedef GutterTapCallback = Cmd? Function(int lineIndex);

/// Called with the document (line, column) under the mouse on
/// hover motion; the returned [Cmd] runs as part of the same update.
typedef HoverPositionCallback = Cmd? Function(int line, int column);

/// Called on right-button press over content with the document
/// (line, column) hit; the returned [Cmd] runs as part of the
/// same update (e.g. code actions at that position).
typedef ContextMenuCallback = Cmd? Function(int line, int column);

/// Range of text that is selected.
class TextSelection {
  /// Creates a selection between [baseOffset] and [extentOffset].
  const TextSelection({required this.baseOffset, required this.extentOffset});

  /// Creates a collapsed selection at [offset].
  const TextSelection.collapsed({required int offset})
    : baseOffset = offset,
      extentOffset = offset;

  /// Anchor position for this selection.
  final int baseOffset;

  /// Active edge position for this selection.
  final int extentOffset;

  /// Whether this selection has no selected range.
  bool get isCollapsed => baseOffset == extentOffset;

  /// The smaller of [baseOffset] and [extentOffset].
  int get start => baseOffset < extentOffset ? baseOffset : extentOffset;

  /// The larger of [baseOffset] and [extentOffset].
  int get end => baseOffset < extentOffset ? extentOffset : baseOffset;

  /// Returns a copy with optional overrides.
  TextSelection copyWith({int? baseOffset, int? extentOffset}) {
    return TextSelection(
      baseOffset: baseOffset ?? this.baseOffset,
      extentOffset: extentOffset ?? this.extentOffset,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TextSelection &&
        other.baseOffset == baseOffset &&
        other.extentOffset == extentOffset;
  }

  @override
  int get hashCode => Object.hash(baseOffset, extentOffset);
}

/// The current state of a text field.
class TextEditingValue {
  /// Creates a text editing value.
  const TextEditingValue({
    this.text = '',
    this.selection = const TextSelection.collapsed(offset: 0),
  });

  /// Current plain-text value.
  final String text;

  /// Current selection range.
  final TextSelection selection;

  /// Empty value with collapsed selection at offset 0.
  static const empty = TextEditingValue();

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TextEditingValue &&
        other.text == text &&
        other.selection == selection;
  }

  @override
  int get hashCode => Object.hash(text, selection);
}
