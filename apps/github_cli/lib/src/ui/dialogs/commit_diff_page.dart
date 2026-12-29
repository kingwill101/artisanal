import 'package:artisanal/tui.dart' as tui;

import 'package:artisanal_widgets/widgets.dart' as w;

import '../../app/diff_review_session.dart';
import '../../models/display_item.dart';
import '../../models/pull_request_commit.dart';
import '../../utils/time.dart';

/// Full-screen diff viewer for one commit, pushed as a page route from
/// the commit detail dialog. Reuses the PR diff-review session and
/// viewport (line numbers, unified/side-by-side modes, anchor
/// navigation); commit files cycle with `[`/`]`, `s` switches layout,
/// `esc` pops back to the detail dialog.
final class GithubCommitDiffPage extends w.StatefulWidget {
  GithubCommitDiffPage({
    required this.detail,
    required this.initialFileIndex,
    super.key,
  });

  final GithubCommitDetail detail;
  final int initialFileIndex;

  @override
  w.State<GithubCommitDiffPage> createState() => _GithubCommitDiffPageState();
}

final class _GithubCommitDiffPageState extends w.State<GithubCommitDiffPage> {
  final _session = GithubDiffReviewSession();
  late int _fileIndex;
  w.DiffViewMode _viewMode = w.DiffViewMode.unified;

  @override
  void initState() {
    super.initState();
    final files = widget.detail.files;
    _fileIndex = files.isEmpty
        ? 0
        : widget.initialFileIndex.clamp(0, files.length - 1);
  }

  GithubDisplayItem get _item => GithubDisplayItem(
    target: GithubDisplayTarget.pullRequest,
    kind: 'commit',
    number: 0,
    title: widget.detail.message.split('\n').first,
    body: widget.detail.message,
    url: '',
    repository: widget.detail.repository,
    author: widget.detail.authorName,
    status: '',
    updatedAt: widget.detail.committedAt,
    footer: '',
    headRefOid: widget.detail.sha,
  );

  String _patchFor(GithubCommitFile file) {
    final patch = file.patch;
    if (patch.isEmpty) return '';
    return 'diff --git a/${file.filename} b/${file.filename}\n'
        '--- a/${file.filename}\n'
        '+++ b/${file.filename}\n'
        '$patch';
  }

  int get _pageStep {
    final extent = _session.controller.scrollController.viewportExtent;
    return extent <= 2 ? 1 : extent - 2;
  }

  @override
  tui.Cmd? handleIntercept(tui.Msg msg) {
    if (msg is! tui.KeyMsg) return null;
    final key = msg.key;
    if (key.type == tui.KeyType.escape) {
      w.Navigator.of(context).pop();
      return tui.Cmd.none();
    }
    final files = widget.detail.files;
    if (key.isChar(']') && files.isNotEmpty) {
      setState(() => _fileIndex = (_fileIndex + 1) % files.length);
      return tui.Cmd.none();
    }
    if (key.isChar('[') && files.isNotEmpty) {
      setState(
        () => _fileIndex = (_fileIndex + files.length - 1) % files.length,
      );
      return tui.Cmd.none();
    }
    if (key.isChar('s')) {
      setState(() {
        final modes = w.DiffViewMode.values;
        _viewMode = modes[(_viewMode.index + 1) % modes.length];
      });
      return tui.Cmd.none();
    }
    if (key.isChar('j') || key.type == tui.KeyType.down) {
      _session.move(1);
      return tui.Cmd.none();
    }
    if (key.isChar('k') || key.type == tui.KeyType.up) {
      _session.move(-1);
      return tui.Cmd.none();
    }
    if (key.type == tui.KeyType.pageDown ||
        (key.isChar('d', requireNoModifiers: false) && key.ctrl)) {
      _session.scrollBy(_pageStep);
      return tui.Cmd.none();
    }
    if (key.type == tui.KeyType.pageUp ||
        (key.isChar('u', requireNoModifiers: false) && key.ctrl)) {
      _session.scrollBy(-_pageStep);
      return tui.Cmd.none();
    }
    return null;
  }

  @override
  w.Widget build(w.BuildContext context) {
    final theme = w.ThemeScope.of(context);
    final detail = widget.detail;
    final files = detail.files;
    final file = files.isEmpty ? null : files[_fileIndex];
    final size = w.MediaQuery.maybeOf(context)?.size ?? const w.Size(120, 40);
    final width = size.width.toInt().clamp(40, 240);
    final height = size.height.toInt().clamp(18, 80);
    final hint = theme.bodySmall.copy()..foreground(theme.muted);
    final shortSha = detail.sha.length > 7
        ? detail.sha.substring(0, 7)
        : detail.sha;

    if (file != null) {
      _session.synchronize(
        item: _item,
        patch: _patchFor(file),
        fileIdentity: file.filename,
        comments: const [],
        viewMode: _viewMode,
      );
    }

    return w.Container(
      color: theme.background,
      padding: const w.EdgeInsets.all(1),
      child: w.Column(
        crossAxisAlignment: w.CrossAxisAlignment.stretch,
        children: [
          w.Row(
            mainAxisAlignment: w.MainAxisAlignment.spaceBetween,
            children: [
              w.Text(
                'Commit $shortSha — ${detail.message.split('\n').first}',
                style: theme.titleMedium,
                overflow: w.TextOverflow.ellipsis,
                maxWidth: (width - 24).clamp(20, 160),
              ),
              w.Text('esc back', style: hint),
            ],
          ),
          w.Text(
            '${detail.authorName} · ${relativeGithubTime(detail.committedAt)}'
            '${file == null ? '' : ' · ${file.filename} (${_fileIndex + 1}/${files.length})'}'
            ' · ${_viewModeLabel(_viewMode)} · [ ] files · s layout',
            style: hint,
            overflow: w.TextOverflow.ellipsis,
            maxWidth: (width - 4).clamp(20, 220),
          ),
          if (file == null)
            w.Text('No files in this commit.', style: hint)
          else if (file.patch.isEmpty)
            w.Text('Binary or large file — no patch available.', style: hint)
          else
            w.Expanded(
              child: w.Scrollbar(
                controller: _session.controller.scrollController,
                child: w.DiffReviewViewport(
                  controller: _session.controller,
                  width: width - 4,
                  height: (height - 5).clamp(4, height),
                  handleKeys: false,
                  // Commit pages have no review threads to render.
                  threadBuilder: (context, placement) => w.SizedBox.shrink(),
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _viewModeLabel(w.DiffViewMode mode) => switch (mode) {
    w.DiffViewMode.unified => 'unified',
    w.DiffViewMode.sideBySide => 'side-by-side',
    w.DiffViewMode.pretty => 'pretty',
  };
}
