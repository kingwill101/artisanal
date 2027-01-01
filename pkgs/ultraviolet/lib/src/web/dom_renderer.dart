import 'package:web/web.dart' as web;

import '../uv/buffer.dart';
import '../uv/cell_paint.dart';
import '../uv/renderer/html.dart';
import '../uv/renderer/renderer.dart';

/// Mounts a selectable terminal grid inside a browser element.
///
/// Call [render] for each new frame. Unchanged rows keep their DOM nodes.
/// The caller owns input handling and buffer sizing. The renderer can be used
/// standalone or as a [TerminalRenderer] for a browser host that supports
/// pluggable canvas/DOM backends.
final class DomTerminalRenderer extends TerminalRenderer {
  DomTerminalRenderer(web.Element container, {UvPaintPolicy? paintPolicy})
    : _policy = paintPolicy ?? UvPaintPolicy() {
    _grid.className = 'uv-grid';
    _grid.style.cssText = gridStyle(_policy);
    container.appendChild(_grid);
  }

  final UvPaintPolicy _policy;
  final _grid = web.HTMLDivElement();
  final _rows = <({web.HTMLDivElement element, List<HtmlRun> runs})>[];
  int _cols = 0;
  int _rowsCount = 0;

  /// Current grid width in columns.
  @override
  int width() => _cols;

  /// Current grid height in rows.
  @override
  int height() => _rowsCount;

  /// Sets the advisory grid size reported by [width] and [height].
  ///
  /// [render] updates the reported size to the rendered buffer's dimensions.
  @override
  void resize(int width, int height) {
    _cols = width < 1 ? 1 : width;
    _rowsCount = height < 1 ? 1 : height;
  }

  /// No-op: DOM updates are applied synchronously by [render].
  @override
  void flush() {}

  /// Displays [buffer] without retaining its cells or interpreting markup.
  @override
  void render(Buffer buffer) {
    _cols = buffer.width();
    _rowsCount = buffer.height();
    while (_rows.length > buffer.height()) {
      _rows.removeLast().element.remove();
    }
    for (var y = 0; y < buffer.height(); y++) {
      final runs = rowRuns(buffer.lines[y]);
      if (y == _rows.length) {
        final row = web.HTMLDivElement()..className = 'uv-row';
        _grid.appendChild(row);
        _rows.add((element: row, runs: const <HtmlRun>[]));
      }
      final (element: row, runs: previous) = _rows[y];
      for (var i = 0; i < runs.length; i++) {
        final run = runs[i];
        if (i < previous.length && previous[i] == run) continue;
        final span = web.HTMLSpanElement()
          ..style.cssText = runStyle(run, _policy)
          ..textContent = run.text;
        if (i < previous.length) {
          row.replaceChild(span, row.children.item(i)!);
        } else {
          row.appendChild(span);
        }
      }
      while (row.childElementCount > runs.length) {
        row.lastElementChild!.remove();
      }
      _rows[y] = (element: row, runs: runs);
    }
  }

  /// Removes only this renderer's grid.
  @override
  void dispose() {
    _grid.remove();
    _rows.clear();
  }
}
