// Text selection modes showcase
//
// Demonstrates switching between the three app-level selection modes:
// - global: WidgetApp owns selection; plain Text and selectable widgets merge
//   into one drag selection (no SelectionArea required).
// - scopedOnly: SelectionArea owns selection; only .selectable() widgets inside
//   the mixed document participate.
// - disabled: selection and copy handling are turned off.
//
// Press 1/2/3 to pick a mode, m to cycle, or q to quit.
// Run with: dart run example/selection/main.dart

import 'package:artisanal_widgets/app.dart' as app;
import 'package:artisanal/tui.dart' as runtime;
import 'package:artisanal_widgets/selection.dart' as s;
import 'package:artisanal/style.dart';
import 'package:artisanal/tui.dart' show View;
import 'package:artisanal_widgets/widgets.dart' as w;

Future<void> main() async {
  late final app.ArtisanalApp application;
  application = app.ArtisanalApp(
    title: 'Selection Across View Demo',
    textSelectionMode: s.TextSelectionMode.global,
    home: SelectionShowcase(
      onModeChanged: (mode) => application.textSelectionMode = mode,
    ),
  );
  await app.runWidgetApp(application);
}

class SelectionShowcase extends w.StatefulWidget {
  SelectionShowcase({
    super.key,
    this.controller,
    this.scrollController,
    this.onModeChanged,
  });

  final s.SelectionController? controller;
  final w.WidgetScrollController? scrollController;

  /// Called when the user cycles selection modes in the demo.
  final void Function(s.TextSelectionMode mode)? onModeChanged;

  @override
  w.State createState() => _SelectionShowcaseState();
}

class _SelectionShowcaseState extends w.State<SelectionShowcase> {
  late final w.WidgetScrollController _scrollController =
      widget.scrollController ?? w.WidgetScrollController();
  final w.WidgetScrollController _snapshotScrollController =
      w.WidgetScrollController();
  final w.TextAreaController _editorPreviewController = w.TextAreaController(
    text:
        'Editor-backed preview\n'
        'This read-only fragment follows the textarea controller.\n'
        'Dragging through it should stay in the same selection buffer.',
  );
  s.SelectionController? _ownController;
  s.SelectionController? _listeningController;
  s.SelectionController? _globalController;

  s.SelectionController get _selectionController =>
      widget.controller ?? (_ownController ??= s.SelectionController());

  @override
  void initState() {
    super.initState();
    _attachSelectionController();
  }

  @override
  runtime.Cmd? didUpdateWidget(covariant SelectionShowcase oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      _detachSelectionController();
      _attachSelectionController();
    }
    return null;
  }

  @override
  void dispose() {
    _detachSelectionController();
    _globalController?.removeListener(_handleSelectionChanged);
    _globalController = null;
    _editorPreviewController.dispose();
    super.dispose();
  }

  void _attachSelectionController() {
    final ctrl = _selectionController;
    _listeningController = ctrl;
    ctrl.addListener(_handleSelectionChanged);
  }

  void _detachSelectionController() {
    _listeningController?.removeListener(_handleSelectionChanged);
    _listeningController = null;
  }

  void _syncGlobalController(s.SelectionController? controller) {
    if (identical(controller, _globalController)) return;
    _globalController?.removeListener(_handleSelectionChanged);
    _globalController = controller;
    _globalController?.addListener(_handleSelectionChanged);
  }

  void _handleSelectionChanged() {
    if (!mounted) return;
    setState(() {});
  }

  String _selectedTextFor(s.TextSelectionMode mode) {
    return switch (mode) {
      s.TextSelectionMode.global =>
        _globalController?.getSelectedRegisteredText() ?? '',
      s.TextSelectionMode.scopedOnly =>
        _selectionController.getSelectedRegisteredText(),
      s.TextSelectionMode.disabled => '',
    };
  }

  String _modeDescription(s.TextSelectionMode mode) {
    return switch (mode) {
      s.TextSelectionMode.global =>
        'Global selection: WidgetApp owns one controller across plain Text '
            'and selectable widgets. Drag anywhere in the document.',
      s.TextSelectionMode.scopedOnly =>
        'Scoped selection: SelectionArea owns the document buffer. Only '
            '.selectable() widgets inside it participate.',
      s.TextSelectionMode.disabled =>
        'Selection disabled: drag selection and Ctrl+C copy are turned off.',
    };
  }

  s.TextSelectionMode _nextMode(s.TextSelectionMode mode) {
    return switch (mode) {
      s.TextSelectionMode.global => s.TextSelectionMode.scopedOnly,
      s.TextSelectionMode.scopedOnly => s.TextSelectionMode.disabled,
      s.TextSelectionMode.disabled => s.TextSelectionMode.global,
    };
  }

  void _switchMode(s.TextSelectionMode mode) {
    _selectionController.clearSelection();
    _globalController?.clearSelection();
    widget.onModeChanged?.call(mode);
  }

  @override
  runtime.Cmd? handleUpdate(runtime.Msg msg) {
    if (msg is runtime.KeyMsg) {
      final key = msg.key;
      if (key.char == 'q') {
        return runtime.Cmd.quit();
      }
      final mode =
          context
              .findAncestorWidgetOfExactType<s.GlobalSelectionScope>()
              ?.mode ??
          s.TextSelectionMode.scopedOnly;
      final next = switch (key.char) {
        '1' => s.TextSelectionMode.global,
        '2' => s.TextSelectionMode.scopedOnly,
        '3' => s.TextSelectionMode.disabled,
        'm' => _nextMode(mode),
        _ => null,
      };
      if (next != null && next != mode) {
        _switchMode(next);
      }
    }
    return null;
  }

  @override
  w.Widget build(w.BuildContext context) {
    final mode = s.GlobalSelectionScope.modeOf(context);
    _syncGlobalController(s.GlobalSelectionScope.maybeOf(context));
    final selectedText = _selectedTextFor(mode);
    final theme = w.ThemeScope.of(context);
    final titleStyle = theme.titleLarge.copy()..foreground(theme.onBackground);
    final sectionTitleStyle = theme.titleSmall.copy()
      ..foreground(theme.onSurface);
    final bodyStyle = theme.bodyMedium.copy()..foreground(theme.onSurface);
    final labelStyle = theme.labelSmall.copy()..foreground(theme.onBackground);
    final subtleStyle = theme.bodySmall.copy()..foreground(theme.onBackground);
    final previewText = selectedText.isEmpty
        ? _modeDescription(mode)
        : selectedText;
    final plainSelectionStyle = Style()
      ..background(theme.primary)
      ..foreground(theme.onPrimary);
    final richSelectionStyle = Style()
      ..background(theme.warning)
      ..foreground(theme.resolvedOnWarning);
    final markdownSelectionStyle = Style()
      ..background(theme.success)
      ..foreground(theme.resolvedOnSuccess);
    final viewSelectionStyle = Style()
      ..background(theme.secondary)
      ..foreground(theme.onSecondary);

    return w.Container(
      padding: const w.EdgeInsets.all(1),
      color: theme.background,
      child: w.Scrollbar(
        controller: _scrollController,
        thickness: 1,
        gap: 1,
        enableHover: true,
        trackChar: ' ',
        thumbChar: ' ',
        trackUsesBackground: true,
        thumbUsesBackground: true,
        child: w.SingleChildScrollView(
          controller: _scrollController,
          handleKeys: true,
          child: w.Column(
            gap: 0,
            children: [
              w.Text('Selection Across View Demo', style: titleStyle),
              w.Text(
                'Mode: ${mode.name}  ·  1 global  ·  2 scopedOnly  ·  3 disabled  ·  m cycles  ·  q quits',
                style: labelStyle,
              ),
              w.Text(_modeDescription(mode), style: subtleStyle),
              _sectionCard(
                theme: theme,
                title: 'Selection snapshot (${selectedText.length} chars)',
                child: w.SizedBox(
                  height: 4,
                  child: w.Scrollbar(
                    controller: _snapshotScrollController,
                    thickness: 1,
                    gap: 1,
                    enableHover: true,
                    trackChar: ' ',
                    thumbChar: ' ',
                    trackUsesBackground: true,
                    thumbUsesBackground: true,
                    child: w.SingleChildScrollView(
                      controller: _snapshotScrollController,
                      handleKeys: true,
                      child: w.Text(previewText, style: bodyStyle),
                    ),
                  ),
                ),
              ),
              _documentCard(
                theme: theme,
                mode: mode,
                controller: mode == s.TextSelectionMode.scopedOnly
                    ? _selectionController
                    : null,
                scrollController: _scrollController,
                editorPreviewController: _editorPreviewController,
                sectionTitleStyle: sectionTitleStyle,
                bodyStyle: bodyStyle,
                subtleStyle: subtleStyle,
                plainSelectionStyle: plainSelectionStyle,
                richSelectionStyle: richSelectionStyle,
                markdownSelectionStyle: markdownSelectionStyle,
                viewSelectionStyle: viewSelectionStyle,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

w.Widget _documentCard({
  required w.Theme theme,
  required s.TextSelectionMode mode,
  required s.SelectionController? controller,
  required w.ScrollController scrollController,
  required w.TextAreaController editorPreviewController,
  required Style sectionTitleStyle,
  required Style bodyStyle,
  required Style subtleStyle,
  required Style plainSelectionStyle,
  required Style richSelectionStyle,
  required Style markdownSelectionStyle,
  required Style viewSelectionStyle,
}) {
  return _sectionCard(
    theme: theme,
    title: mode == s.TextSelectionMode.global
        ? 'Shared document surface (global mode)'
        : 'Shared document surface',
    child: _documentSelectionSurface(
      mode: mode,
      controller: controller,
      scrollController: scrollController,
      child: w.Column(
        gap: 0,
        children: [
          w.Text(
            'Cross-component selection document',
            style: sectionTitleStyle.copy()..bold(),
          ).selectable(),
          w.Text(
            'Drag from this title through the footer to copy one combined '
            'buffer across component types.',
            style: bodyStyle,
          ).selectable(),
          w.Text(
            'This plain Text line is selectable only in global mode.',
            style: subtleStyle,
          ),
          _documentBlock(
            theme: theme,
            title: 'Plain text section',
            child: w.Text(
              'SelectableText content should merge cleanly with the sections '
              'below when you drag across the document.',
              style: bodyStyle,
            ).selectable(selectionHighlightStyle: plainSelectionStyle),
          ),
          _documentBlock(
            theme: theme,
            title: 'Rich text section',
            child: w.RichText(
              text: w.TextSpan(
                text: 'Styled spans stay visible on screen while ',
                style: bodyStyle,
                children: [
                  w.TextSpan(
                    text: 'TODO',
                    style: Style().bold().foreground(theme.warning),
                    selectionHighlightStyle: Style()
                      ..background(theme.error)
                      ..foreground(theme.onError),
                  ),
                  w.TextSpan(text: ' labels, '),
                  w.TextSpan(
                    text: 'status flags',
                    style: Style().underline().foreground(theme.primary),
                    selectionHighlightStyle: Style()
                      ..background(theme.secondary)
                      ..foreground(theme.onSecondary),
                  ),
                  w.TextSpan(text: ' and emphasis still copy as plain text.'),
                ],
              ),
            ).selectable(selectionHighlightStyle: richSelectionStyle),
          ),
          _documentBlock(
            theme: theme,
            title: 'Markdown section',
            child: w.MarkdownText(
              data:
                  '## Shared markdown\n'
                  '- bullets still join the same selection buffer\n'
                  '- inline `code` copies as plain text\n'
                  '- **bold** emphasis stays readable while dragging',
              textStyle: bodyStyle,
              maxWidth: 60,
            ).selectable(selectionHighlightStyle: markdownSelectionStyle),
          ),
          _documentBlock(
            theme: theme,
            title: 'View-backed section',
            child:
                View(
                  content:
                      '${Style().foreground(theme.secondary).render('VIEW')} :: '
                      'Raw View() content joins the same drag selection area.',
                ).selectable(
                  controller: controller,
                  selectionHighlightStyle: viewSelectionStyle,
                ),
          ),
          _documentBlock(
            theme: theme,
            title: 'Editor-backed section',
            child: w.SelectableTextAreaView(
              controller: editorPreviewController,
              selectionController: controller,
              maxWidth: 60,
            ),
          ),
          _documentBlock(
            theme: theme,
            title: 'Checklist section',
            child: w.Column(
              gap: 0,
              children: [
                s.SelectableText(
                  '- Drag from the title to here to copy one combined block.',
                  style: bodyStyle,
                ),
                s.SelectableText(
                  '- Triple-click any line to select that entire line.',
                  style: bodyStyle,
                ),
                s.SelectableText(
                  '- Ctrl+C copies the shared selection buffer.',
                  style: bodyStyle,
                ),
              ],
            ),
          ),
          w.Text(
            'Footer: this line proves the selection can span the full document.',
            style: subtleStyle,
          ).selectable(),
        ],
      ),
    ),
  );
}

w.Widget _documentSelectionSurface({
  required s.TextSelectionMode mode,
  required s.SelectionController? controller,
  required w.ScrollController scrollController,
  required w.Widget child,
}) {
  if (mode == s.TextSelectionMode.scopedOnly && controller != null) {
    return s.SelectionArea(
      controller: controller,
      scrollController: scrollController,
      child: child,
    );
  }
  return child;
}

w.Widget _documentBlock({
  required w.Theme theme,
  required String title,
  required w.Widget child,
}) {
  return w.Container(
    decoration: w.BoxDecoration(border: Border.normal, color: theme.surface),
    padding: const w.EdgeInsets.symmetric(horizontal: 1, vertical: 1),
    child: w.Column(
      gap: 0,
      children: [
        w.Text(
          title,
          style: theme.labelLarge.copy()..foreground(theme.primary),
        ).selectable(),
        child,
      ],
    ),
  );
}

w.Widget _sectionCard({
  required w.Theme theme,
  required String title,
  required w.Widget child,
}) {
  return w.Container(
    decoration: w.BoxDecoration(border: Border.rounded, color: theme.surface),
    padding: const w.EdgeInsets.all(1),
    child: w.Column(
      gap: 0,
      children: [
        w.Text(
          title,
          style: theme.labelLarge.copy()..foreground(theme.onSurface),
        ),
        child,
      ],
    ),
  );
}
