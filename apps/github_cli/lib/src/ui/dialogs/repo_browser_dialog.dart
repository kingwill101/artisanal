import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/widgets.dart' as w;

import '../../models/repo_entry.dart';

/// Repository file browser: directory listing with `↑↓`/`j`/`k`,
/// `enter` to descend/open, `backspace` to go up, `esc` back/close.
/// Files render as plain text lines in a scrollable viewer.
final class GithubRepoBrowserDialog extends w.StatefulWidget {
  GithubRepoBrowserDialog({
    required this.repository,
    required this.path,
    required this.entries,
    required this.loading,
    required this.error,
    required this.fileText,
    required this.fileName,
    required this.onNavigate,
    required this.onOpenFile,
    required this.onBackToListing,
    required this.onClose,
    super.key,
  });

  final String repository;
  final String path;
  final List<GithubRepoEntry> entries;
  final bool loading;
  final String? error;
  final String? fileText;
  final String fileName;
  final tui.Cmd? Function(String path) onNavigate;
  final tui.Cmd? Function(GithubRepoEntry entry) onOpenFile;
  final tui.Cmd? Function() onBackToListing;
  final tui.Cmd? Function() onClose;

  @override
  w.State<GithubRepoBrowserDialog> createState() =>
      _GithubRepoBrowserDialogState();
}

final class _GithubRepoBrowserDialogState
    extends w.State<GithubRepoBrowserDialog> {
  final _scrollController = w.WidgetScrollController();
  int _selectedIndex = 0;

  bool get _viewingFile => widget.fileText != null;

  @override
  tui.Cmd? didUpdateWidget(covariant GithubRepoBrowserDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path ||
        oldWidget.fileText != widget.fileText) {
      _selectedIndex = 0;
    }
    return null;
  }

  String? get _parentPath {
    if (widget.path.isEmpty) return null;
    final index = widget.path.lastIndexOf('/');
    return index < 0 ? '' : widget.path.substring(0, index);
  }

  @override
  tui.Cmd? handleIntercept(tui.Msg msg) {
    if (msg is! tui.KeyMsg) return null;
    final key = msg.key;
    if (key.type == tui.KeyType.escape) {
      return _viewingFile ? widget.onBackToListing() : widget.onClose();
    }
    if (_viewingFile) {
      if (key.isChar('j') || key.type == tui.KeyType.down) {
        _scrollController.scrollBy(1);
        return tui.Cmd.none();
      }
      if (key.isChar('k') || key.type == tui.KeyType.up) {
        _scrollController.scrollBy(-1);
        return tui.Cmd.none();
      }
      if (key.type == tui.KeyType.pageDown) {
        _scrollController.scrollBy(10);
        return tui.Cmd.none();
      }
      if (key.type == tui.KeyType.pageUp) {
        _scrollController.scrollBy(-10);
        return tui.Cmd.none();
      }
      if (key.type == tui.KeyType.backspace) {
        return widget.onBackToListing();
      }
      return null;
    }
    if (key.isChar('q')) return widget.onClose();
    final entries = widget.entries;
    if (entries.isEmpty) return null;
    if (key.isChar('j') || key.type == tui.KeyType.down) {
      setState(() => _selectedIndex = (_selectedIndex + 1) % entries.length);
      return tui.Cmd.none();
    }
    if (key.isChar('k') || key.type == tui.KeyType.up) {
      setState(
        () => _selectedIndex =
            (_selectedIndex + entries.length - 1) % entries.length,
      );
      return tui.Cmd.none();
    }
    if (key.type == tui.KeyType.backspace) {
      final parent = _parentPath;
      if (parent == null) return tui.Cmd.none();
      return widget.onNavigate(parent);
    }
    if (key.type == tui.KeyType.enter) {
      final entry = entries[_selectedIndex.clamp(0, entries.length - 1)];
      return entry.isDirectory
          ? widget.onNavigate(entry.path)
          : widget.onOpenFile(entry);
    }
    return null;
  }

  @override
  w.Widget build(w.BuildContext context) {
    final theme = w.ThemeScope.of(context);
    final hint = theme.bodySmall.copy()..foreground(theme.muted);
    final title = _viewingFile
        ? '${widget.repository}/${widget.path.isEmpty ? widget.fileName : widget.path}'
        : '${widget.repository}/${widget.path.isEmpty ? '' : widget.path}';

    return w.SizedBox(
      width: 100,
      height: 34,
      child: w.Frame(
        background: theme.surface,
        padding: const w.EdgeInsets.only(left: 2, right: 2, top: 1, bottom: 1),
        child: w.Column(
          crossAxisAlignment: w.CrossAxisAlignment.stretch,
          children: [
            w.Row(
              mainAxisAlignment: w.MainAxisAlignment.spaceBetween,
              children: [
                w.Text(
                  title,
                  style: theme.titleMedium,
                  overflow: w.TextOverflow.ellipsis,
                  maxWidth: 88,
                ),
                w.Text('esc', style: hint),
              ],
            ),
            w.SizedBox(height: 1),
            w.Expanded(
              child: _viewingFile ? _fileView(theme) : _listing(theme),
            ),
            w.Text(
              _viewingFile
                  ? 'j/k scroll | esc back'
                  : '↑↓ select | enter open | backspace up | esc close',
              style: hint,
            ),
          ],
        ),
      ),
    );
  }

  w.Widget _fileView(w.Theme theme) {
    final lines = (widget.fileText ?? '').split('\n');
    final monoStyle = theme.bodySmall;
    return w.Scrollbar(
      controller: _scrollController,
      child: w.VirtualListView.builder(
        controller: _scrollController,
        variableHeight: true,
        estimatedItemExtent: 1,
        itemCount: lines.length,
        itemBuilder: (context, index) => w.Text(
          lines[index].isEmpty ? ' ' : lines[index],
          style: monoStyle,
          softWrap: false,
          overflow: w.TextOverflow.ellipsis,
          maxWidth: 96,
        ),
      ),
    );
  }

  w.Widget _listing(w.Theme theme) {
    final hint = theme.bodySmall.copy()..foreground(theme.muted);
    if (widget.loading) {
      return w.Text('Loading directory from gh...', style: hint);
    }
    if (widget.error != null) {
      return w.Text(
        widget.error!,
        style: theme.bodyMedium.copy()..foreground(theme.error),
      );
    }
    if (widget.entries.isEmpty) {
      return w.Text('Empty directory.', style: hint);
    }
    if (_selectedIndex >= widget.entries.length) {
      _selectedIndex = widget.entries.length - 1;
    }
    const windowSize = 24;
    final start = (_selectedIndex - windowSize ~/ 2).clamp(
      0,
      widget.entries.length > windowSize
          ? widget.entries.length - windowSize
          : 0,
    );
    final visible = widget.entries.skip(start).take(windowSize).toList();
    final selectedStyle = theme.bodyMedium.copy()
      ..foreground(theme.listRowSelectedForeground);
    final normalStyle = theme.bodyMedium.copy()
      ..foreground(theme.listRowForeground);
    return w.Column(
      crossAxisAlignment: w.CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < visible.length; i++)
          w.GestureDetector(
            onTap: () {
              final entry = visible[i];
              return entry.isDirectory
                  ? widget.onNavigate(entry.path)
                  : widget.onOpenFile(entry);
            },
            child: w.Container(
              color: start + i == _selectedIndex
                  ? theme.listRowSelectedBackground
                  : null,
              padding: const w.EdgeInsets.symmetric(horizontal: 1),
              child: w.Row(
                children: [
                  w.Text(
                    visible[i].isDirectory ? '▸' : ' ',
                    style: start + i == _selectedIndex
                        ? selectedStyle
                        : normalStyle,
                  ),
                  w.Spacer(size: 1),
                  w.Expanded(
                    child: w.Text(
                      visible[i].isDirectory
                          ? '${visible[i].name}/'
                          : visible[i].name,
                      style: start + i == _selectedIndex
                          ? selectedStyle
                          : normalStyle,
                    ),
                  ),
                  if (!visible[i].isDirectory && visible[i].size > 0)
                    w.Text('${visible[i].size}b', style: hint),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
