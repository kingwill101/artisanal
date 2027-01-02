import 'package:artisanal/git_diff.dart'
    show
        DiffCommentAnchor,
        DiffCommentLineHighlight,
        DiffCommentSide,
        DiffFile,
        DiffStyles,
        DiffViewMode,
        GitDiffModel;
import 'package:artisanal/runtime.dart' hide ScrollBehavior;
import 'package:artisanal_widgets/src/widgets/core/widget.dart';
import 'package:artisanal_widgets/src/widgets/rendering/render_object.dart';
import 'package:artisanal_widgets/src/widgets/layout/_layout_core.dart';

/// A comment block to render inline in a [GitDiffViewer] at a specific
/// [renderLine] position. The [child] widget is rendered as an additional row
/// between diff lines, and [height] tells the viewer how many terminal rows
/// it occupies so scroll metrics stay correct.
class DiffCommentBlock {
  /// Creates a diff comment block.
  const DiffCommentBlock({
    required this.renderLine,
    required this.child,
    required this.height,
    this.side,
  });

  /// The 0-based render line of the diff line above which this block is
  /// positioned.
  final int renderLine;

  /// The widget to render inline.
  final Widget child;

  /// How many terminal rows this block occupies.
  final int height;

  /// Which diff side this comment belongs to (addition/removal). Used to align
  /// the block under the correct column in side-by-side view.
  final DiffCommentSide? side;
}

/// A single-child render object widget that measures its child's real
/// post-layout height and reports it (once per layout) via [onHeight].
///
/// Unlike a build-time measurement, this probes the child in the real layout
/// pass, so asynchronous content (e.g. loaded images) contributes to the
/// measured height. The reported height is in terminal rows (rounded).
class CardHeightProbe extends SingleChildRenderObjectWidget {
  CardHeightProbe({
    required this.renderLine,
    required this.onHeight,
    required super.child,
  });

  /// The [DiffCommentBlock.renderLine] the measured child belongs to.
  final int renderLine;

  /// Called with the child's measured height in rows after each layout.
  final void Function(int renderLine, int height) onHeight;

  @override
  RenderObject createRenderObject() =>
      RenderCardHeightProbe((height) => onHeight(renderLine, height));

  @override
  Object view() => child?.view() ?? '';
}

/// Render object for [CardHeightProbe].
///
/// Lays the child out with unconstrained height and reports its rendered
/// height back to the parent so scroll metrics can be corrected.
class RenderCardHeightProbe extends RenderBox {
  RenderCardHeightProbe(this._onHeight);

  final void Function(int height) _onHeight;

  @override
  void layout(BoxConstraints constraints) {
    super.layout(constraints);
    if (children.isEmpty) return;

    final child = children.first;
    final childConstraints = BoxConstraints(
      minWidth: constraints.hasBoundedWidth
          ? constraints.maxWidth
          : constraints.minWidth,
      maxWidth: constraints.maxWidth,
      minHeight: 0,
      maxHeight: double.infinity,
    );
    child.layout(childConstraints);

    size = constraints.constrain(
      Size(
        constraints.hasBoundedWidth ? constraints.maxWidth : child.size.width,
        constraints.maxHeight,
      ),
    );

    _onHeight(child.size.height.toInt());
  }

  @override
  String paint() {
    if (children.isEmpty) return '';
    return children.first.paint();
  }
}

/// Controller for [GitDiffViewer].
///
/// Holds a [GitDiffModel] and delegates updates to it. Provides methods for
/// setting diff content and configuring the display.
class GitDiffController {
  /// Creates a controller with an optional initial model.
  GitDiffController({GitDiffModel? initial})
    : _model = initial ?? GitDiffModel(width: 80, height: 24);

  GitDiffModel _model;
  final Set<void Function()> _listeners = <void Function()>{};

  /// The current diff model state.
  GitDiffModel get model => _model;

  /// The parsed diff files.
  List<DiffFile> get files => _model.files;

  /// Total additions across all files.
  int get totalAdditions => _model.totalAdditions;

  /// Total deletions across all files.
  int get totalDeletions => _model.totalDeletions;

  /// Current scroll percentage.
  double get scrollPercent => _model.viewport.scrollPercent;

  /// Current vertical scroll offset.
  int get scrollOffset => _model.viewport.yOffset;

  /// Total rendered line count.
  int get totalLineCount => _model.viewport.totalLineCount;

  /// Commentable anchors in the currently rendered diff.
  List<DiffCommentAnchor> get commentAnchors => _model.commentAnchors;

  /// Comment line highlights in the current model.
  List<DiffCommentLineHighlight> get commentHighlights =>
      _model.commentHighlights;

  /// The full list of rendered diff lines (before viewport clipping).
  List<String> get renderedLines => _model.renderedLines;

  /// Returns the nearest comment anchor at or after [renderLine].
  DiffCommentAnchor? nearestCommentAnchor(int renderLine) {
    return _model.nearestCommentAnchor(renderLine);
  }

  /// Returns the comment anchor occupying [renderLine].
  DiffCommentAnchor? commentAnchorAt(int renderLine, {DiffCommentSide? side}) {
    return _model.commentAnchorAt(renderLine, side: side);
  }

  /// Returns the index of the comment anchor occupying [renderLine].
  int? commentAnchorIndexAt(int renderLine, {DiffCommentSide? side}) {
    return _model.commentAnchorIndexAt(renderLine, side: side);
  }

  /// Sets the raw unified diff text.
  void setDiff(String rawDiff) {
    _model = _model.setDiff(rawDiff);
    _notifyListeners();
  }

  /// Updates the viewport size.
  void setSize(int width, int height) {
    if (_model.width == width && _model.height == height) return;
    final widthChanged = _model.width != width;
    _model = _model.copyWith(
      width: width,
      height: height,
      viewport: _model.viewport.copyWith(width: width, height: height),
    );
    if (widthChanged) {
      // Re-render lines for new dimensions that affect diff composition.
      _model = _model.rerender();
    }
    _notifyListeners();
  }

  /// Sets the viewport scroll offset.
  void setScrollOffset(int offset) {
    final viewport = _model.viewport.setYOffset(offset);
    if (viewport.yOffset == _model.viewport.yOffset) return;
    _model = _model.copyWith(viewport: viewport);
    _notifyListeners();
  }

  /// Configures display options.
  ///
  /// When rendering-relevant options change (viewMode, showLineNumbers,
  /// wrapLines, zeroPadLineNumbers, styles), the diff lines are re-rendered
  /// automatically.
  void configure({
    bool? showLineNumbers,
    bool? wrapLines,
    bool? zeroPadLineNumbers,
    DiffViewMode? viewMode,
    DiffStyles? styles,
    List<DiffCommentLineHighlight>? commentHighlights,
  }) {
    if (TuiTrace.enabled) {
      TuiTrace.event(
        'git_diff.configure',
        tag: TraceTag.general,
        fields: <String, Object?>{
          'showLineNumbers': showLineNumbers,
          'wrapLines': wrapLines,
          'zeroPadLineNumbers': zeroPadLineNumbers,
          'viewMode': viewMode?.name,
          'stylesChanged': styles != null,
          'commentHighlights': commentHighlights?.length,
        },
      );
    }

    final needsRerender =
        (viewMode != null && viewMode != _model.viewMode) ||
        (showLineNumbers != null &&
            showLineNumbers != _model.showLineNumbers) ||
        (wrapLines != null && wrapLines != _model.wrapLines) ||
        (zeroPadLineNumbers != null &&
            zeroPadLineNumbers != _model.zeroPadLineNumbers) ||
        (styles != null && styles != _model.styles) ||
        (commentHighlights != null &&
            !_sameCommentHighlights(
              commentHighlights,
              _model.commentHighlights,
            ));

    if (!needsRerender) return;

    _model = _model.copyWith(
      showLineNumbers: showLineNumbers,
      wrapLines: wrapLines,
      zeroPadLineNumbers: zeroPadLineNumbers,
      viewMode: viewMode,
      styles: styles,
      commentHighlights: commentHighlights,
    );

    _model = _model.rerender();
    _notifyListeners();
  }

  /// Forwards a message to the underlying model.
  (GitDiffModel, Cmd?) update(Msg msg) {
    final prev = _model;
    final (next, cmd) = _model.update(msg);
    _model = next;
    if (!identical(prev, next)) {
      _notifyListeners();
    }
    return (next, cmd);
  }

  /// Adds a listener for state changes.
  void addListener(void Function() listener) {
    _listeners.add(listener);
  }

  /// Removes a listener.
  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }

  void _notifyListeners() {
    for (final listener in List<void Function()>.from(_listeners)) {
      listener();
    }
  }

  bool _sameCommentHighlights(
    List<DiffCommentLineHighlight> left,
    List<DiffCommentLineHighlight> right,
  ) {
    if (identical(left, right)) return true;
    if (left.length != right.length) return false;
    for (var index = 0; index < left.length; index++) {
      final l = left[index];
      final r = right[index];
      if (l.key != r.key || l.kind != r.kind) return false;
    }
    return true;
  }
}
