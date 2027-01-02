import 'package:artisanal/text_editing.dart'
    show
        CodeLanguageProfile,
        CursorModel,
        TextAreaKeyMap,
        TextAreaModel,
        TextAreaStyles,
        TextDecorationRange,
        TextSyntaxBuildResult,
        TextSyntaxDecorationPatch,
        TextSyntaxSession,
        TextSyntaxSnapshot,
        TextSyntaxProvider,
        TextDocument,
        TextDocumentChange,
        keyMatchesSingle,
        codeHandleClosingDelimiterAlignment,
        codeHandlePairBackspace,
        codeHandleAutoPair,
        codeInsertIndentedNewline,
        codeToggleBlockComments,
        resolveCodeLanguageProfile,
        textSyntaxChangeWindow,
        textSyntaxDecorationLayerKey,
        textSyntaxDecorationLayerPriority;

import '_component_foundation.dart';
import 'frame.dart';
import 'scroll_area.dart';
import 'text_editor.dart';

import 'package:artisanal/markdown.dart'
    show
        AdaptiveChromaTheme,
        ChromaTheme,
        SyntaxHighlighter,
        highlightCodeString;
import 'package:artisanal/style.dart';
import 'package:artisanal/terminal.dart' as terminal_keys;
import 'package:artisanal/runtime.dart' show Cmd, KeyMsg, KeyBinding;

import 'text_area_controller_core_bridge.dart'
    show TextAreaControllerCoreBridge;

/// A higher-level code editor built on top of [TextEditor].
///
/// `CodeEditor` composes the editable surface with a syntax-highlighted
/// preview using artisanal's existing syntax highlighter.
///
/// ```dart
/// final controller = TextAreaController(
///   text: 'void main() {\n  print("hello");\n}',
/// );
///
/// CodeEditor(
///   title: 'main.dart',
///   language: 'dart',
///   controller: controller,
///   height: 8,
/// )
/// ```
class CodeEditor extends StatefulWidget {
  CodeEditor({
    this.title = 'Code',
    this.controller,
    this.model,
    this.focusController,
    this.focusId,
    this.autofocus = false,
    this.enabled = true,
    this.prompt,
    this.placeholder,
    this.width,
    this.height = 8,
    this.showLineNumbers = true,
    this.softWrap = true,
    this.useVirtualCursor,
    this.keyMap,
    this.styles,
    this.cursor,
    this.showHelpBar = true,
    this.helpExpanded = false,
    this.showChrome = true,
    this.showDiagnosticBanner = true,
    this.headerTrailing,
    this.footer,
    this.onChanged,
    this.onGutterTap,
    this.onHoverPosition,
    this.onContextMenu,
    this.onSave,
    this.showSaveStatus = true,
    this.cleanLabel = 'saved',
    this.dirtyLabel = 'modified',
    this.indentWidth = 2,
    this.language = 'dart',
    this.showPreview = true,
    this.previewTitle = 'Preview',
    this.previewHeight = 8,
    this.previewWrap = true,
    this.previewController,
    this.showPreviewScrollbar = true,
    this.syntaxTheme,
    this.adaptiveSyntaxTheme,
    this.syntaxHighlightingEnabled = true,
    super.key,
  });

  final String title;
  final TextAreaController? controller;
  final TextAreaModel? model;
  final FocusController? focusController;
  final String? focusId;
  final bool autofocus;
  final bool enabled;
  final String? prompt;
  final String? placeholder;
  final int? width;
  final int height;
  final bool showLineNumbers;
  final bool softWrap;
  final bool? useVirtualCursor;
  final TextAreaKeyMap? keyMap;
  final TextAreaStyles? styles;
  final CursorModel? cursor;
  final bool showHelpBar;
  final bool helpExpanded;

  /// Whether to render the embedded editor's title band and framed shell.
  final bool showChrome;

  /// Whether to render the embedded editor's active diagnostic banner.
  final bool showDiagnosticBanner;

  final Widget? headerTrailing;
  final Widget? footer;
  final TextChangedCallback? onChanged;

  /// Gutter-press callback forwarded to the editor.
  final GutterTapCallback? onGutterTap;

  /// Mouse-hover callback forwarded to the editor.
  final HoverPositionCallback? onHoverPosition;

  /// Right-click context callback forwarded to the editor.
  final ContextMenuCallback? onContextMenu;
  final ValueCmdCallback<String>? onSave;
  final bool showSaveStatus;
  final String cleanLabel;
  final String dirtyLabel;
  final int indentWidth;
  final String? language;
  final bool showPreview;
  final String previewTitle;
  final int previewHeight;
  final bool previewWrap;
  final ScrollController? previewController;
  final bool showPreviewScrollbar;
  final ChromaTheme? syntaxTheme;
  final AdaptiveChromaTheme? adaptiveSyntaxTheme;

  /// Whether the built-in syntax highlighting session runs.
  ///
  /// Set to false when the host supplies its own decorations (for
  /// example an external Tree-sitter layer): running both
  /// highlighters makes colors flap between the two palettes on
  /// every keystroke. Toggling off clears the built-in layer.
  final bool syntaxHighlightingEnabled;

  @override
  State createState() => _CodeEditorState();
}

final KeyBinding _toggleCommentBinding = KeyBinding.withHelp(
  ['ctrl+/', 'ctrl+_'],
  'ctrl+/',
  'toggle comments',
);
final KeyBinding _toggleBlockCommentBinding = KeyBinding.withHelp(
  ['alt+shift+a'],
  'alt+shift+a',
  'toggle block comment',
);

/// Creates the code-aware key handler used by [CodeEditor], suitable for
/// [TextEditor.onKey] when composing a code editor surface directly.
///
/// The handler implements auto-pairing, pair backspace, closing-delimiter
/// alignment, indented newlines, tab indent/outdent, alt+arrow line moves,
/// alt+shift+arrow line duplication, and the line/block comment toggles,
/// delegating the actual edits to the core `code*` text operations.
///
/// [controller] is read live on every key event, so selection and document
/// changes made through it are honored. Recreate the handler when
/// [language] or [indentWidth] changes; [CodeEditor] does so on build.
FocusKeyCallback codeKeyHandler({
  required TextAreaController controller,
  String? language,
  int indentWidth = 2,
}) {
  return _CodeKeyHandler(
    controller: controller,
    language: language,
    indentWidth: indentWidth,
  ).call;
}

final class _CodeKeyHandler {
  _CodeKeyHandler({
    required TextAreaController controller,
    required String? language,
    required int indentWidth,
  }) : _controller = controller,
       _bridge = TextAreaControllerCoreBridge(controller),
       _language = language,
       _languageProfile = resolveCodeLanguageProfile(language),
       _indentWidth = indentWidth < 1 ? 1 : indentWidth;

  final TextAreaController _controller;
  final TextAreaControllerCoreBridge _bridge;
  final String? _language;
  final CodeLanguageProfile _languageProfile;
  final int _indentWidth;

  Cmd? call(KeyMsg msg) {
    final key = msg.key;

    if (_handlePairBackspaceKey(key)) {
      return Cmd.none();
    }

    if (_handleClosingDelimiterAlignment(key, indentWidth: _indentWidth)) {
      return Cmd.none();
    }

    if (_handleAutoPairKey(key)) {
      return Cmd.none();
    }

    if (key.type == terminal_keys.KeyType.enter &&
        !key.shift &&
        !key.ctrl &&
        !key.alt &&
        !key.meta) {
      _insertIndentedNewline(indentWidth: _indentWidth);
      return Cmd.none();
    }

    if (key.type == terminal_keys.KeyType.tab &&
        !key.ctrl &&
        !key.alt &&
        !key.meta &&
        !_controller.model.hasActiveSnippet) {
      if (key.shift) {
        _controller.outdentLines(width: _indentWidth);
        return Cmd.none();
      }
      if (_controller.hasSelection) {
        _controller.indentLines(width: _indentWidth);
        return Cmd.none();
      }
    }

    if (key.type == terminal_keys.KeyType.up &&
        key.alt &&
        !key.shift &&
        !key.ctrl &&
        !key.meta) {
      _controller.moveLinesUp();
      return Cmd.none();
    }

    if (key.type == terminal_keys.KeyType.down &&
        key.alt &&
        !key.shift &&
        !key.ctrl &&
        !key.meta) {
      _controller.moveLinesDown();
      return Cmd.none();
    }

    if (key.type == terminal_keys.KeyType.up &&
        key.alt &&
        key.shift &&
        !key.ctrl &&
        !key.meta) {
      _controller.duplicateLinesAbove();
      return Cmd.none();
    }

    if (key.type == terminal_keys.KeyType.down &&
        key.alt &&
        key.shift &&
        !key.ctrl &&
        !key.meta) {
      _controller.duplicateLinesBelow();
      return Cmd.none();
    }

    if (key.alt &&
        key.shift &&
        !key.ctrl &&
        !key.meta &&
        key.type == terminal_keys.KeyType.runes &&
        key.runes.isNotEmpty &&
        String.fromCharCode(key.runes.first).toLowerCase() == 'f') {
      _controller.cleanupWhitespace();
      return Cmd.none();
    }

    if (key.alt &&
        key.shift &&
        !key.ctrl &&
        !key.meta &&
        key.type == terminal_keys.KeyType.runes &&
        key.runes.isNotEmpty &&
        String.fromCharCode(key.runes.first).toLowerCase() == 'a') {
      _toggleBlockComments();
      return Cmd.none();
    }

    if (key.alt &&
        !key.shift &&
        !key.ctrl &&
        !key.meta &&
        key.type == terminal_keys.KeyType.runes &&
        key.runes.isNotEmpty &&
        String.fromCharCode(key.runes.first).toLowerCase() == 'j') {
      _controller.joinLines();
      return Cmd.none();
    }

    if (key.ctrl &&
        key.shift &&
        !key.alt &&
        !key.meta &&
        key.type == terminal_keys.KeyType.runes &&
        key.runes.isNotEmpty &&
        String.fromCharCode(key.runes.first).toLowerCase() == 'd') {
      _controller.duplicateLinesBelow();
      return Cmd.none();
    }

    if (key.ctrl &&
        key.shift &&
        !key.alt &&
        !key.meta &&
        key.type == terminal_keys.KeyType.runes &&
        key.runes.isNotEmpty &&
        String.fromCharCode(key.runes.first).toLowerCase() == 'k') {
      _controller.deleteLines();
      return Cmd.none();
    }

    if (!keyMatchesSingle(msg.key, _toggleCommentBinding)) {
      return null;
    }
    _toggleLineComments();
    return Cmd.none();
  }

  bool _handleClosingDelimiterAlignment(
    terminal_keys.Key key, {
    required int indentWidth,
  }) {
    if (key.ctrl ||
        key.alt ||
        key.meta ||
        key.type != terminal_keys.KeyType.runes ||
        key.runes.length != 1 ||
        _controller.hasSelection) {
      return false;
    }

    final typed = String.fromCharCode(key.runes.first);
    final document = _controller.document;
    final result = codeHandleClosingDelimiterAlignment(
      document: document,
      state: _bridge.currentOffsetStateSnapshot(document: document),
      profile: _languageProfile,
      typed: typed,
      indentWidth: indentWidth,
    );
    if (!result.changed) {
      return false;
    }

    _bridge.applyTextCommandResult(result);
    return true;
  }

  bool _handlePairBackspaceKey(terminal_keys.Key key) {
    if (key.ctrl ||
        key.alt ||
        key.meta ||
        key.shift ||
        key.type != terminal_keys.KeyType.backspace ||
        _controller.hasSelection) {
      return false;
    }

    final document = _controller.document;
    final result = codeHandlePairBackspace(
      document: document,
      state: _bridge.currentOffsetStateSnapshot(document: document),
      profile: _languageProfile,
    );
    if (!result.changed) {
      return false;
    }

    _bridge.applyTextCommandResult(result);
    return true;
  }

  bool _handleAutoPairKey(terminal_keys.Key key) {
    if (key.ctrl ||
        key.alt ||
        key.meta ||
        key.type != terminal_keys.KeyType.runes ||
        key.runes.length != 1) {
      return false;
    }

    final typed = String.fromCharCode(key.runes.first);
    final document = _controller.document;
    final result = codeHandleAutoPair(
      document: document,
      state: _bridge.currentOffsetStateSnapshot(document: document),
      profile: _languageProfile,
      typed: typed,
    );
    if (!result.changed) {
      return false;
    }

    _bridge.applyTextCommandResult(result);
    return true;
  }

  void _insertIndentedNewline({required int indentWidth}) {
    final document = _controller.document;
    final result = codeInsertIndentedNewline(
      document: document,
      state: _bridge.currentOffsetStateSnapshot(document: document),
      indentWidth: indentWidth,
      language: _language,
    );
    _bridge.applyTextCommandResult(result);
  }

  void _toggleBlockComments() {
    final delimiters = _languageProfile.blockCommentDelimiters;
    if (delimiters == null) {
      return;
    }

    final document = _controller.document;
    if (document.length == 0) {
      return;
    }

    final result = codeToggleBlockComments(
      document: document,
      state: _bridge.currentOffsetStateSnapshot(document: document),
      profile: _languageProfile,
    );
    if (!result.changed) {
      return;
    }
    _bridge.applyTextCommandResult(result);
  }

  void _toggleLineComments() {
    _controller.toggleLinePrefix(_languageProfile.lineCommentPrefix);
  }
}

class _CodeEditorState extends State<CodeEditor> {
  TextAreaController? _internalController;
  late final TextSyntaxSession<void> _syntaxSession;
  TextAreaController get _controller =>
      widget.controller ??
      (_internalController ??= TextAreaController(model: widget.model));

  @override
  void initState() {
    super.initState();
    _syntaxSession = TextSyntaxSession<void>(
      provider: _CodeEditorSyntaxProvider(),
    );
    _controller.addListener(_handleControllerChanged);
    if (widget.syntaxHighlightingEnabled) {
      _syncSyntaxDecorations();
    }
  }

  @override
  Cmd? didUpdateWidget(covariant CodeEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      final oldController = oldWidget.controller ?? _internalController;
      oldController?.removeListener(_handleControllerChanged);
      if (!identical(oldController, _controller)) {
        oldController?.clearDecorationLayer(textSyntaxDecorationLayerKey);
      }
      _controller.addListener(_handleControllerChanged);
    }
    if (oldWidget.model != widget.model && widget.model != null) {
      _controller.model = widget.model!;
    }
    if (!widget.syntaxHighlightingEnabled) {
      _syntaxSession.clear();
      _controller.clearDecorationLayer(textSyntaxDecorationLayerKey);
    } else if (oldWidget.controller != widget.controller ||
        oldWidget.model != widget.model ||
        oldWidget.language != widget.language ||
        !oldWidget.syntaxHighlightingEnabled) {
      _syntaxSession.clear();
      _syncSyntaxDecorations();
    }
    return null;
  }

  @override
  void dispose() {
    final controller = widget.controller ?? _internalController;
    controller?.removeListener(_handleControllerChanged);
    controller?.clearDecorationLayer(textSyntaxDecorationLayerKey);
    _internalController?.dispose();
    super.dispose();
  }

  /// Syncs the built-in syntax layer from the session. This
  /// intentionally bypasses the string-based decoration binding:
  /// the session already identity-checks the document storage,
  /// while the binding materialized the whole text (join) on
  /// every notification just to compare it — seconds per
  /// keystroke on multi-MB documents.
  void _syncSyntaxDecorations() {
    final decorations = _buildSyntaxDecorations('');
    if (decorations.isEmpty) {
      _controller.clearDecorationLayer(textSyntaxDecorationLayerKey);
      return;
    }
    _controller.setDecorationLayer(
      textSyntaxDecorationLayerKey,
      decorations,
      priority: textSyntaxDecorationLayerPriority,
    );
  }

  void _handleControllerChanged() {
    if (!mounted) return;
    if (widget.syntaxHighlightingEnabled) {
      _syncSyntaxDecorations();
    }
    setState(() {});
  }

  CodeLanguageProfile get _languageProfile =>
      resolveCodeLanguageProfile(widget.language);

  ChromaTheme _resolvedSyntaxTheme(bool hasDarkBackground) {
    if (widget.syntaxTheme != null) {
      return widget.syntaxTheme!;
    }

    return (widget.adaptiveSyntaxTheme ?? AdaptiveChromaTheme.draculaGithub)
        .resolve(hasDarkBackground: hasDarkBackground);
  }

  TextAreaStyles _resolvedEditorStyles(Theme theme) {
    final baseStyles = widget.styles ?? textAreaStylesFromTheme(theme);
    final syntaxDecorationStyles = SyntaxHighlighter(
      theme: _resolvedSyntaxTheme(theme.hasDarkBackground),
    ).decorationStyles();
    if (syntaxDecorationStyles.isEmpty) {
      return baseStyles;
    }

    return baseStyles.copyWith(
      focused: baseStyles.focused.copyWith(
        decorationStyles: <String, Style>{
          ...baseStyles.focused.decorationStyles,
          ...syntaxDecorationStyles,
        },
      ),
      blurred: baseStyles.blurred.copyWith(
        decorationStyles: <String, Style>{
          ...baseStyles.blurred.decorationStyles,
          ...syntaxDecorationStyles,
        },
      ),
    );
  }

  List<TextDecorationRange> _buildSyntaxDecorations(String _) {
    return _syntaxSession
        .syncDocument(
          _controller.document,
          language: widget.language,
          change: _controller.consumeLastDocumentChange(),
        )
        .decorations;
  }

  String _highlightedPreview() {
    final text = _controller.text;
    final theme = ThemeScope.of(context);
    if (text.isEmpty) {
      return theme.labelSmall
          .copy()
          .foreground(theme.muted)
          .render('No code yet.');
    }

    final resolvedTheme = _resolvedSyntaxTheme(theme.hasDarkBackground);
    return highlightCodeString(
      text,
      language: widget.language,
      theme: resolvedTheme,
    );
  }

  Widget _buildPreviewPane(Theme theme, String previewTitle) {
    final editorTheme = theme.editorTheme;
    final titleStyle =
        copyStyle(theme.titleSmall, hasDarkBackground: theme.hasDarkBackground)
          ..foreground(
            editorTheme?.inactiveTitleForeground ??
                theme.resolvedOnSurfaceVariant,
          );

    return Frame(
      background: editorTheme?.inactiveShellBackground ?? theme.surface,
      border: Border.rounded,
      borderColor: editorTheme?.inactiveShellBorderColor ?? theme.border,
      padding: const EdgeInsets.symmetric(horizontal: 1),
      child: Column(
        gap: 1,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Frame(
            background: editorTheme?.utilityBackground ?? theme.surface,
            border: Border.normal,
            borderColor:
                editorTheme?.utilityBorderColor ?? theme.resolvedOutline,
            padding: const EdgeInsets.symmetric(horizontal: 1),
            child: Text(previewTitle, style: titleStyle),
          ),
          Frame(
            background: editorTheme?.inactiveBodyBackground ?? theme.background,
            border: Border.normal,
            borderColor: editorTheme?.inactiveBodyBorderColor ?? theme.border,
            padding: const EdgeInsets.symmetric(horizontal: 1),
            child: ScrollArea(
              controller: widget.previewController,
              height: widget.previewHeight,
              showScrollbar: widget.showPreviewScrollbar,
              child: Text(_highlightedPreview(), softWrap: widget.previewWrap),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = ThemeScope.of(context);
    final previewTitle = widget.language == null || widget.language!.isEmpty
        ? widget.previewTitle
        : '${widget.previewTitle} ${DotChars.middle} ${widget.language}';

    return TextEditor(
      title: widget.title,
      controller: _controller,
      focusController: widget.focusController,
      focusId: widget.focusId,
      autofocus: widget.autofocus,
      enabled: widget.enabled,
      prompt: widget.prompt,
      placeholder: widget.placeholder,
      width: widget.width,
      height: widget.height,
      showLineNumbers: widget.showLineNumbers,
      softWrap: widget.softWrap,
      useVirtualCursor: widget.useVirtualCursor,
      keyMap: widget.keyMap,
      styles: _resolvedEditorStyles(theme),
      cursor: widget.cursor,
      showHelpBar: widget.showHelpBar,
      helpExpanded: widget.helpExpanded,
      showChrome: widget.showChrome,
      showDiagnosticBanner: widget.showDiagnosticBanner,
      headerTrailing: widget.headerTrailing,
      footer: widget.footer,
      onChanged: widget.onChanged,
      onGutterTap: widget.onGutterTap,
      onHoverPosition: widget.onHoverPosition,
      onContextMenu: widget.onContextMenu,
      onSave: widget.onSave,
      onKey: codeKeyHandler(
        controller: _controller,
        language: widget.language,
        indentWidth: widget.indentWidth,
      ),
      extraHelpBindings: [
        _toggleCommentBinding,
        if (_languageProfile.blockCommentDelimiters != null)
          _toggleBlockCommentBinding,
      ],
      showSaveStatus: widget.showSaveStatus,
      cleanLabel: widget.cleanLabel,
      dirtyLabel: widget.dirtyLabel,
      indentWidth: widget.indentWidth,
      belowBody: widget.showPreview
          ? _buildPreviewPane(theme, previewTitle)
          : null,
    );
  }
}

/// Above this many graphemes/characters the built-in syntax
/// highlighter tokenizes nothing (see `build`/`buildDocument`).
const _maxHighlightChars = 8000000;

final class _CodeEditorSyntaxProvider implements TextSyntaxProvider<void> {
  _CodeEditorSyntaxProvider({SyntaxHighlighter? highlighter})
    : _highlighter = highlighter ?? SyntaxHighlighter();

  final SyntaxHighlighter _highlighter;

  @override
  TextSyntaxBuildResult<void> build(
    String text, {
    TextDocument? document,
    String? language,
    TextSyntaxSnapshot<void>? previous,
    TextDocumentChange? change,
  }) {
    if (document != null) {
      return buildDocument(
        document,
        language: language,
        previous: previous,
        change: change,
      );
    }

    if (text.isEmpty || text.length > _maxHighlightChars) {
      // Tokenizing a multi-MB document synchronously freezes
      // the first frame (and the decoration list itself would
      // hold millions of ranges in memory). Degrade to no
      // built-in highlighting above the threshold, matching the
      // editor app's large-document guards; incremental edits
      // below the threshold still highlight their window.
      return const TextSyntaxBuildResult<void>(
        decorations: <TextDecorationRange>[],
      );
    }

    return TextSyntaxBuildResult<void>(
      decorations: _highlightDecorations(text, language: language),
    );
  }

  @override
  TextSyntaxBuildResult<void> buildDocument(
    TextDocument document, {
    String? language,
    TextSyntaxSnapshot<void>? previous,
    TextDocumentChange? change,
  }) {
    if (document.length == 0) {
      return const TextSyntaxBuildResult<void>(
        decorations: <TextDecorationRange>[],
      );
    }

    final previousDocument = previous?.document;
    if (previous == null ||
        previousDocument == null ||
        change == null ||
        change.isNoop) {
      if (document.length > _maxHighlightChars) {
        return const TextSyntaxBuildResult<void>(
          decorations: <TextDecorationRange>[],
        );
      }
      final fullText = document.textBetweenLines(
        startLine: 0,
        endLine: document.lineCount,
      );
      return TextSyntaxBuildResult<void>(
        decorations: _highlightDecorations(fullText, language: language),
      );
    }

    final window = textSyntaxChangeWindow(
      previousDocument: previousDocument,
      nextDocument: document,
      change: change,
      lookBehindLines: 1,
      lookAheadLines: 1,
    );
    final windowText = document.textBetweenLines(
      startLine: window.nextLines.startLine,
      endLine: window.nextLines.endLine,
    );
    return TextSyntaxBuildResult<void>.patch(
      patch: TextSyntaxDecorationPatch.forChangeWindow(
        previousDocument: previousDocument,
        nextDocument: document,
        window: window,
        decorations: _highlightDecorations(
          windowText,
          language: language,
          offsetBase: window.nextLines.startOffsetIn(document),
        ),
      ),
    );
  }

  List<TextDecorationRange> _highlightDecorations(
    String text, {
    String? language,
    int offsetBase = 0,
  }) {
    final spans = _highlighter.highlightSpans(text, language: language);
    return <TextDecorationRange>[
      for (final span in spans)
        TextDecorationRange(
          startOffset: span.startOffset + offsetBase,
          endOffset: span.endOffset + offsetBase,
          styleKey: span.styleKey,
        ),
    ];
  }
}
