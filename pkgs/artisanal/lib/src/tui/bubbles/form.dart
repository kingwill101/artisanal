/// Multi-field form bubble for TUI applications.
///
/// [FormModel] lays out named text/textarea fields, moves focus with
/// Tab/Shift-Tab, validates all editable fields on submit, focuses the first
/// invalid field, and emits a values map or a distinct cancel outcome.
///
/// Reuse notes (improve-don't-replace audit):
/// - Fields are hosted by [TextInputModel], which already delegates editing
///   mechanics to `TextEditingBehavior` and owns its validation `error` slot.
///   [FormFieldType.textarea] uses `TextInputModel(multiline: true)` instead of
///   the separate `TextAreaModel` because that is the TextEditingBehavior-backed
///   multi-line host; `TextAreaModel` remains the full editor_core editor.
/// - Validators reuse the existing [ValidateFunc] shape `(String) -> String?`
///   (the same shape exposed by `Validators`/Acanthis), so no validator type is
///   introduced. Validation is synchronous only.
/// - `WizardModel` remains the sequential one-step-at-a-time flow; it has no
///   simultaneous field layout, Tab order, or validate-all/focus-first-invalid
///   behavior. [FormModel] is the multi-field host instead of changing wizard
///   step semantics.
/// - Bubbles [TextInputModel] has no enabled/readOnly flags of its own (it
///   only edits while focused). [FormModel] enforces them at the host boundary:
///   disabled (`enabled: false`) and `readOnly` fields are skipped in Tab
///   order, never focused/receive input, and are skipped by validation, while
///   their values still render and appear in the submitted values map.
library;

import 'package:artisanal/style.dart';

import '../cmd.dart';
import '../component.dart';
import '../key.dart';
import '../msg.dart';
import '../view.dart' as tui_view;
import 'key_binding.dart';
import 'textinput.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Messages
// ─────────────────────────────────────────────────────────────────────────────

/// Emitted when a [FormModel] submits successfully.
class FormSubmittedMsg extends Msg {
  /// Creates a submitted message with the field [values] keyed by field name.
  const FormSubmittedMsg(this.values);

  /// Submitted field values keyed by [FormField.name].
  final Map<String, String> values;

  @override
  String toString() => 'FormSubmittedMsg($values)';
}

/// Emitted when the user cancels a [FormModel] (Escape).
///
/// Distinct from [FormSubmittedMsg]: hosts can tell cancel apart from an
/// empty/valid submit.
class FormCancelledMsg extends Msg {
  const FormCancelledMsg();

  @override
  String toString() => 'FormCancelledMsg()';
}

/// Proposal emitted when a controlled [FormModel] field changes and no
/// [FormModel.onChanged] callback was supplied.
class FormFieldChangedMsg extends Msg {
  /// Creates a field change proposal for [name] with proposed [value].
  const FormFieldChangedMsg(this.name, this.value);

  /// Stable field name.
  final String name;

  /// Proposed field value.
  final String value;

  @override
  String toString() => 'FormFieldChangedMsg($name, $value)';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is FormFieldChangedMsg &&
          name == other.name &&
          value == other.value;

  @override
  int get hashCode => Object.hash(name, value);
}

// ─────────────────────────────────────────────────────────────────────────────
// Field definitions
// ─────────────────────────────────────────────────────────────────────────────

/// Field kind hosted by a [FormModel].
enum FormFieldType {
  /// Single-line text input ([TextInputModel.multiline] is `false`).
  text,

  /// Multi-line text input ([TextInputModel.multiline] is `true`).
  textarea,
}

/// Definition of one named field in a [FormModel].
///
/// Validation is synchronous only: [validate] receives the current string
/// value and returns an error message, or `null` when valid. Existing
/// `Validators` functions (Acanthis-backed) fit this signature directly.
class FormField {
  const FormField({
    required this.name,
    required this.label,
    this.type = FormFieldType.text,
    this.defaultValue = '',
    this.validate,
    this.placeholder = '',
    this.prompt = '> ',
    this.width = 0,
    this.maxHeight = 0,
    this.charLimit = 0,
    this.enabled = true,
    this.readOnly = false,
  });

  /// Stable key used for the submitted values map and error lookup.
  final String name;

  /// Label rendered above the field's input.
  final String label;

  /// Whether this field is single-line or multi-line.
  final FormFieldType type;

  /// Initial field value (uncontrolled seed).
  ///
  /// Seeded into the hosted input once at construction and never locks later
  /// edits; controlled callers own committed values through
  /// [FormModel.setValue].
  final String defaultValue;

  /// Synchronous validator returning an error message or `null`.
  final ValidateFunc? validate;

  /// Placeholder shown while the field is empty.
  final String placeholder;

  /// Prompt rendered before the field's input (passed to [TextInputModel]).
  final String prompt;

  /// Display width in cells (`0` = unlimited, passed to [TextInputModel]).
  final int width;

  /// Maximum visible rows for [FormFieldType.textarea] (`0` = grow to fit).
  final int maxHeight;

  /// Maximum grapheme count (`0` = unlimited).
  final int charLimit;

  /// Whether the field is enabled. A disabled field is skipped in Tab order,
  /// receives no input, and skips validation.
  final bool enabled;

  /// Whether the field is read-only. A read-only field is skipped in Tab
  /// order, receives no input, and skips validation.
  final bool readOnly;
}

// ─────────────────────────────────────────────────────────────────────────────
// Key map and styles
// ─────────────────────────────────────────────────────────────────────────────

/// Key bindings for [FormModel].
class FormKeyMap extends KeyMap {
  /// Creates a form key map with default bindings.
  FormKeyMap({
    KeyBinding? nextField,
    KeyBinding? previousField,
    KeyBinding? submit,
    KeyBinding? cancel,
  }) : nextField =
           nextField ??
           KeyBinding(
             keys: ['tab'],
             help: Help(key: 'tab', desc: 'next field'),
           ),
       previousField =
           previousField ??
           KeyBinding(
             keys: ['shift+tab', 'backtab'],
             help: Help(key: 'shift+tab', desc: 'previous field'),
           ),
       // Enter submits single-line fields; Ctrl+S also submits forms whose
       // active field is multi-line (where plain Enter inserts a newline).
       submit =
           submit ??
           KeyBinding(
             keys: ['enter', 'ctrl+s'],
             help: Help(key: KeyboardChars.enter, desc: 'submit'),
           ),
       // Escape only: TextInputModel binds Ctrl+C to copy on editable fields,
       // so the form must not steal it as cancel.
       cancel =
           cancel ??
           KeyBinding(
             keys: ['esc'],
             help: Help(key: 'esc', desc: 'cancel'),
           ) {
    shortHelp = [this.nextField, this.previousField, this.submit, this.cancel];
    fullHelp = [
      [this.nextField, this.previousField, this.submit, this.cancel],
    ];
  }

  /// Move focus to the next focusable field.
  final KeyBinding nextField;

  /// Move focus to the previous focusable field.
  final KeyBinding previousField;

  /// Validate and submit the form.
  final KeyBinding submit;

  /// Cancel the form.
  final KeyBinding cancel;
}

/// Visual styles for a [FormModel].
class FormStyles {
  /// Creates form styles with sensible defaults.
  FormStyles({
    Style? title,
    Style? label,
    Style? focusedLabel,
    Style? error,
    Style? disabled,
    Style? readOnly,
    Style? help,
  }) : title = title ?? Style().bold(),
       label = label ?? Style().foreground(const AnsiColor(7)),
       focusedLabel =
           focusedLabel ?? Style().bold().foreground(const AnsiColor(6)),
       error = error ?? Style().foreground(const AnsiColor(9)),
       disabled = disabled ?? Style().foreground(const AnsiColor(8)),
       readOnly = readOnly ?? Style().foreground(const AnsiColor(8)),
       help = help ?? Style().foreground(const AnsiColor(8));

  /// Style for the optional form title.
  final Style title;

  /// Style for field labels.
  final Style label;

  /// Style for the focused field label.
  final Style focusedLabel;

  /// Style for per-field validation error lines.
  final Style error;

  /// Style for disabled field labels.
  final Style disabled;

  /// Style for read-only field labels.
  final Style readOnly;

  /// Style for the help line.
  final Style help;
}

// ─────────────────────────────────────────────────────────────────────────────
// Model
// ─────────────────────────────────────────────────────────────────────────────

class _FormEntry {
  _FormEntry({required this.field, required this.model});

  final FormField field;
  TextInputModel model;

  bool get focusable => field.enabled && !field.readOnly;
}

/// Multi-field form model.
///
/// ## Example
/// ```dart
/// final form = FormModel(
///   fields: [
///     FormField(
///       name: 'email',
///       label: 'Email',
///       validate: Validators.combine([
///         Validators.required(),
///         Validators.email(),
///       ]),
///     ),
///     FormField(name: 'bio', label: 'Bio', type: FormFieldType.textarea),
///   ],
/// );
///
/// switch (msg) {
///   case FormSubmittedMsg(:final values):
///     // values['email'], values['bio']
///   case FormCancelledMsg():
///     // cancelled
/// }
/// ```
///
/// ## Validation lifecycle
/// Fields start without errors. On submit, every editable field is validated:
/// invalid forms surface per-field error messages and focus the first invalid
/// field; valid forms emit [FormSubmittedMsg] with [values]. After a failed
/// submit, corrected fields re-validate as they are edited (using
/// [TextInputModel.validate]/`error`) and errors clear when fixed.
///
/// Validation is synchronous only; async validation is intentionally out of
/// scope. Disabled/read-only fields are skipped by validation and Tab order,
/// but their values remain part of [values].
class FormModel extends ViewComponent {
  /// Creates a form model from field definitions.
  FormModel({
    required List<FormField> fields,
    this.title,
    this.showHelp = true,
    FormKeyMap? keyMap,
    FormStyles? styles,
    this.inputStyles,
    this.controlled = false,
    this.onChanged,
  }) : fields = List<FormField>.unmodifiable(fields),
       keyMap = keyMap ?? FormKeyMap(),
       styles = styles ?? FormStyles() {
    final seen = <String>{};
    for (final field in this.fields) {
      if (field.name.isEmpty) {
        throw ArgumentError.value(
          field.name,
          'fields',
          'Form field name must not be empty.',
        );
      }
      if (!seen.add(field.name)) {
        throw ArgumentError.value(
          field.name,
          'fields',
          'Duplicate form field name.',
        );
      }
    }
    _entries = [
      for (final field in this.fields)
        _FormEntry(field: field, model: _buildInputModel(field)),
    ];
    _focusedIndex = _nextFocusable(-1, 1);
    if (_focusedIndex >= 0) {
      _initialFocusCmd = _entries[_focusedIndex].model.focus();
    }
  }

  /// Field definitions in display/tab order.
  final List<FormField> fields;

  /// Optional title rendered above the fields.
  final String? title;

  /// Whether to render the key-binding help line.
  final bool showHelp;

  /// Key bindings.
  final FormKeyMap keyMap;

  /// Form chrome styles.
  final FormStyles styles;

  /// Optional styles passed to each hosted [TextInputModel].
  final TextInputStyles? inputStyles;

  /// Whether the host owns the committed field values.
  ///
  /// When `true`, user edits are delivered as proposals through [onChanged]
  /// (or [FormFieldChangedMsg] when no callback is supplied) without mutating
  /// the hosted inputs; the host commits with [setValue]. When `false`
  /// (default), edits update the hosted inputs immediately and still notify
  /// [onChanged]. Per-field `FormField.defaultValue` seeds are uncontrolled
  /// initial values and never lock later edits.
  final bool controlled;

  /// Called with the proposed field [name] and new [value] after a user edit.
  ///
  /// Return a [Cmd] to run with the update. Not called for programmatic
  /// [setValue]. In controlled mode the field keeps its previous value until
  /// the host applies the proposal through [setValue].
  Cmd? Function(String name, String value)? onChanged;

  late final List<_FormEntry> _entries;
  int _focusedIndex = -1;
  bool _submitted = false;
  Cmd? _initialFocusCmd;

  /// Submitted values keyed by field name, in field order.
  ///
  /// Includes disabled/read-only fields (their current/default value).
  Map<String, String> get values => <String, String>{
    for (final entry in _entries) entry.field.name: entry.model.value,
  };

  /// Current field errors keyed by field name.
  Map<String, String> get errors => <String, String>{
    for (final entry in _entries)
      if (entry.model.error != null) entry.field.name: entry.model.error!,
  };

  /// Name of the focused field, or `null` when no field is focusable.
  String? get focusedFieldName =>
      _focusedIndex >= 0 && _focusedIndex < _entries.length
      ? _entries[_focusedIndex].field.name
      : null;

  /// Index of the focused field in [fields], or `-1`.
  int get focusedIndex => _focusedIndex;

  /// Current error for [name], or `null`.
  String? errorFor(String name) => _entryFor(name)?.model.error;

  /// The hosted [TextInputModel] for [name], or `null` if unknown.
  ///
  /// Exposed so hosts can configure input-specific rendering (for example
  /// [TextInputModel.setMarks] for command/mention highlighting).
  TextInputModel? inputFor(String name) => _entryFor(name)?.model;

  /// Sets the value of field [name] programmatically.
  ///
  /// Host sync point for controlled mode: it does not invoke [onChanged].
  /// Returns `false` when [name] is unknown. Re-validates through the hosted
  /// model when the form has already attempted a submit.
  bool setValue(String name, String value) {
    final entry = _entryFor(name);
    if (entry == null) return false;
    entry.model.value = value;
    return true;
  }

  /// Focuses the field named [name] if it exists and is focusable.
  ///
  /// Returns the focus command, or `null` when the field is missing,
  /// disabled/read-only, or already focused.
  Cmd? focusField(String name) {
    final index = _entries.indexWhere((entry) => entry.field.name == name);
    if (index < 0 || !_entries[index].focusable) return null;
    return _setFocusIndex(index);
  }

  _FormEntry? _entryFor(String name) {
    for (final entry in _entries) {
      if (entry.field.name == name) return entry;
    }
    return null;
  }

  _FormEntry? get _focusedEntry =>
      _focusedIndex >= 0 && _focusedIndex < _entries.length
      ? _entries[_focusedIndex]
      : null;

  TextInputModel _buildInputModel(FormField field) {
    return TextInputModel(
      prompt: field.prompt,
      placeholder: field.placeholder,
      defaultValue: field.defaultValue,
      multiline: field.type == FormFieldType.textarea,
      maxHeight: field.maxHeight,
      width: field.width,
      charLimit: field.charLimit,
      styles: inputStyles,
      // Controlled mode delegates the reject/commit mechanics to the hosted
      // TextInputModel so the form only routes field names and proposals.
      controlled: controlled,
      onChanged: (!controlled && onChanged == null)
          ? null
          : (value) {
              final callback = onChanged;
              if (callback != null) return callback(field.name, value);
              if (controlled) {
                return Cmd.message(FormFieldChangedMsg(field.name, value));
              }
              return null;
            },
      // Reuse TextInputModel's validation slot for post-submit re-validation;
      // before the first submit attempt errors stay suppressed.
      validate: field.validate == null
          ? null
          : (value) {
              if (!_submitted) return null;
              return _validateField(field, value);
            },
    );
  }

  String? _validateField(FormField field, String value) {
    if (!field.enabled || field.readOnly) return null;
    return field.validate?.call(value);
  }

  int _nextFocusable(int current, int delta) {
    final count = _entries.length;
    if (count == 0) return -1;
    final start = current < 0 ? (delta > 0 ? -1 : 0) : current;
    for (var step = 1; step <= count; step++) {
      var index = (start + delta * step) % count;
      if (index < 0) index += count;
      if (_entries[index].focusable) return index;
    }
    return -1;
  }

  Cmd? _setFocusIndex(int index) {
    if (index == _focusedIndex) return null;
    _initialFocusCmd = null;
    if (_focusedIndex >= 0 && _focusedIndex < _entries.length) {
      _entries[_focusedIndex].model.blur();
    }
    _focusedIndex = index;
    if (index < 0 || index >= _entries.length) {
      _focusedIndex = -1;
      return null;
    }
    return _entries[index].model.focus();
  }

  Cmd? _submit() {
    _submitted = true;
    var firstInvalid = -1;
    for (var i = 0; i < _entries.length; i++) {
      final entry = _entries[i];
      final error = _validateField(entry.field, entry.model.value);
      entry.model.error = error;
      if (error != null && firstInvalid < 0) {
        // Non-editable fields never produce errors above, so the first
        // invalid field is always focusable.
        firstInvalid = i;
      }
    }
    if (firstInvalid >= 0) {
      return _setFocusIndex(firstInvalid);
    }
    _submitted = false;
    return Cmd.message(FormSubmittedMsg(values));
  }

  @override
  Cmd? init() {
    final cmd = _initialFocusCmd;
    _initialFocusCmd = null;
    return cmd;
  }

  @override
  (FormModel, Cmd?) update(Msg msg) {
    if (msg is KeyMsg) {
      final key = msg.key;
      if (keyMatches(key, [keyMap.cancel])) {
        return (this, Cmd.message(const FormCancelledMsg()));
      }
      if (keyMatches(key, [keyMap.nextField])) {
        return (this, _setFocusIndex(_nextFocusable(_focusedIndex, 1)));
      }
      if (keyMatches(key, [keyMap.previousField])) {
        return (this, _setFocusIndex(_nextFocusable(_focusedIndex, -1)));
      }
      final active = _focusedEntry;
      final multiline = active?.field.type == FormFieldType.textarea;
      final plainEnter =
          key.type == KeyType.enter &&
          !key.ctrl &&
          !key.alt &&
          !key.meta &&
          !key.hyper &&
          !key.superKey;
      // Plain Enter inserts a newline in textarea fields; use Ctrl+S to
      // submit there. Single-line fields submit on Enter.
      if (keyMatches(key, [keyMap.submit]) && !(multiline && plainEnter)) {
        return (this, _submit());
      }
      if (active == null) return (this, null);
    } else if (_focusedEntry == null) {
      return (this, null);
    }

    final entry = _focusedEntry;
    if (entry == null) return (this, null);
    final (newModel, cmd) = entry.model.update(msg);
    entry.model = newModel;
    return (this, cmd);
  }

  @override
  String view() {
    final buffer = StringBuffer();
    if (title != null && title!.isNotEmpty) {
      buffer.writeln(styles.title.render(title!));
    }
    for (var i = 0; i < _entries.length; i++) {
      final entry = _entries[i];
      final field = entry.field;
      final isFocused = i == _focusedIndex;
      final labelStyle = !field.enabled
          ? styles.disabled
          : field.readOnly
          ? styles.readOnly
          : isFocused
          ? styles.focusedLabel
          : styles.label;
      buffer.writeln(labelStyle.render(field.label));
      final rendered = entry.model.view();
      final content = rendered is tui_view.View
          ? rendered.content
          : rendered.toString();
      buffer.writeln(content);
      final error = entry.model.error;
      if (error != null) {
        buffer.writeln(styles.error.render('  $error'));
      }
    }
    if (showHelp) {
      final helpText = keyMap.shortHelp
          .where((binding) => binding.help.hasContent)
          .map((binding) => '${binding.help.key} ${binding.help.desc}')
          .join('  ');
      if (helpText.isNotEmpty) {
        buffer.writeln(styles.help.render(helpText));
      }
    }
    return buffer.toString();
  }
}
