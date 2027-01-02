/// Stable editor and text-input entrypoint for terminal widget apps.
///
/// Prefer this library when you want the supported text editing surface
/// without importing the full widget namespace:
///
/// - `TextField` / `TextEditingController`
/// - `TextArea` / `TextAreaController`
/// - `TextDiagnosticsBinding`
/// - `TextPositionDiagnosticsSource`
/// - `TextInputKeyMap` / `TextAreaKeyMap`
/// - `TextEditor`
/// - `CodeEditor`
/// - `MarkdownEditor`
///
/// {@category Editors}
library;

export 'src/widgets/input/input_widgets.dart'
    show
        TextChangedCallback,
        TextSelection,
        TextEditingValue,
        TextEditingController,
        TextAreaController,
        SelectableTextFieldView,
        SelectableTextAreaView,
        TextField,
        TextArea;
export 'src/widgets/input/text_diagnostics_binding.dart'
    show TextDiagnosticsBinding, TextDiagnosticsBuilder;
export 'src/widgets/input/text_diagnostics_source.dart'
    show TextPositionDiagnosticsBuilder, TextPositionDiagnosticsSource;
export 'src/widgets/input/text_decoration_binding.dart'
    show
        TextDecorationLayerBinding,
        TextDecorationLayerBuilder,
        TextLineDecorationLayerBinding,
        TextLineDecorationLayerBuilder;

export 'package:artisanal/text_editing.dart'
    show
        TextInputKeyMap,
        TextAreaKeyMap,
        TextDecorationRange,
        TextLineDecoration,
        TextDiagnosticSeverity,
        TextDiagnosticRange,
        TextPositionDiagnosticRange,
        TextPatternDiagnosticRule,
        textPatternDiagnostics;

export 'src/widgets/components/text_editor.dart' show TextEditor, TextSyntaxBinding;
export 'src/widgets/components/code_editor.dart' show CodeEditor, codeKeyHandler;
export 'src/widgets/components/markdown_editor.dart' show MarkdownEditor;
