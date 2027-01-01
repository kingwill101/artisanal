import 'dart:async';
import 'dart:convert';

import 'package:artisanal/artisanal.dart' as art;
import 'package:artisanal/style.dart' as style;
import 'package:artisanal/tui.dart' as tui;
import 'package:ultraviolet/terminal.dart'
    show
        TerminalBasicColor,
        TerminalIndexedColor,
        TerminalRgbColor,
        TerminalScreenColor,
        TerminalScreenDriver,
        TerminalScreenSnapshot,
        TerminalScreenStyle,
        TerminalUnderlineStyle;
import 'package:web/web.dart' as web;

/// Runs a documented main in the browser program's terminal zone.
/// A non-null answer list selects scripted line-mode playback.
final class SnippetHost implements tui.Model {
  SnippetHost(this.main, {List<String>? answers}) {
    if (answers != null) _console = _Playback(answers, _changed);
  }

  final FutureOr<void> Function() main;
  _Playback? _console;
  final _canvas = Completer<web.HTMLCanvasElement>();
  final _updates = StreamController<tui.Msg>();

  web.HTMLCanvasElement? _attachedCanvas;

  /// Bind only this run's canvas, after the initial blank frame.
  void attach(web.HTMLCanvasElement canvas) {
    _attachedCanvas = canvas;
    if (!_canvas.isCompleted) _canvas.complete(canvas);
  }

  @override
  tui.Cmd? init() {
    unawaited(_run());
    return _console == null ? null : tui.Cmd.listen<tui.Msg>(_updates.stream, onData: (msg) => msg);
  }

  int _lastPublishMicros = 0;

  void _changed() {
    // Publish the live snapshot text as it changes (not only at finish) so
    // transient output — e.g. a task spinner line that is cleared on done —
    // remains observable while the snippet runs. Throttled: a snapshot is a
    // full grid copy, and progress frames arrive far faster than readers poll.
    final now = DateTime.now().microsecondsSinceEpoch;
    if (now - _lastPublishMicros >= 100000) {
      _lastPublishMicros = now;
      _attachedCanvas?.setAttribute('data-live-demo-output', _console?.plainText ?? '');
    }
    if (!_updates.isClosed) _updates.add(const _Changed());
  }

  Future<void> _run() async {
    final canvas = await _canvas.future;
    if (!canvas.isConnected) return;
    final console = _console;
    try {
      if (console == null) {
        await main();
      } else {
        await art.ConsoleDefaults.runWithBackend(
          console,
          () => style.runWithWriter(
            art.TerminalRenderer(forceProfile: art.ColorProfile.trueColor, forceDarkBackground: true),
            () => runZoned(
              () => Future<void>.sync(main),
              zoneSpecification: ZoneSpecification(
                print: (_, _, _, line) => console.writeLine(line),
              ),
            ),
          ),
          // Size formatted output (alert boxes, tables, leaders) to the
          // pane the snippet actually renders in, not Console's wide
          // default. The driver was resized to the frame width by the
          // first paint, which happens before attach() releases _run.
          terminalWidth: console.driverColumns,
        );
      }
    } catch (error) {
      canvas.setAttribute('data-live-demo-error', '$error');
      console?.writeErrorLine(art.Style().foreground(art.Colors.error).render('Error: $error'));
    } finally {
      if (console != null) {
        console._finished = true;
        canvas.setAttribute('data-live-demo-output', console.plainText);
        _changed();
        unawaited(_updates.close());
      }
      canvas.setAttribute('data-live-demo-finished', 'true');
    }
  }

  @override
  (tui.Model, tui.Cmd?) update(tui.Msg msg) => (this, null);

  @override
  Object view() {
    final console = _console;
    if (console == null) return '';
    return tui.FrameView(
      content: console.plainText,
      paint: (frame) {
        final styled = console.styledTail(frame.area.width, frame.area.height);
        if (styled.isNotEmpty) frame.write(styled, target: frame.area, wrap: false);
      },
    );
  }
}

final class _Changed extends tui.Msg {
  const _Changed();
}

final class _Playback extends art.ConsoleBackend {
  _Playback(this.answers, this.changed);
  final List<String> answers;
  final void Function() changed;

  /// Screen interpreter for everything the snippet writes. Interpreting the
  /// raw byte stream (instead of collecting lines) is what makes in-place
  /// redraws work: cursor-to-column, erase-to-end, and CR in spinner and
  /// progress frames land on one screen line instead of appending a new
  /// text line per frame.
  final TerminalScreenDriver _driver = TerminalScreenDriver(columns: 100, rows: 200);
  int _nextAnswer = 0;
  bool _finished = false;

  // Playback renders ANSI through the driver above (inline animations
  // redraw in place), but inputIsTerminal stays false so Console prompts
  // keep their scripted line-mode path instead of taking the TUI prompt
  // path that would wait on a live input stream.
  @override
  bool get supportsAnsi => true;

  // Inline tasks and alert boxes format their lines to the prompt
  // terminal's width, so it must track the driver live: the driver starts
  // at a nominal width and is resized to the pane on the first frame (and
  // again on layout changes). A width captured up front (80, or the
  // driver's initial 100) makes every line wrap inside the narrower
  // driver, staircasing redraws and breaking box borders.
  @override
  art.ConsoleBackendTerminal createPromptTerminal() => _PlaybackTerminal(this, _driver);

  String get plainText => _driver.snapshot().text;

  /// Current driver width in columns (the rendered pane width).
  int get driverColumns => _driver.columns;

  /// Styled snapshot rows (last [height] visible rows) as ANSI text for
  /// `Frame.write`, which re-parses SGR into cells.
  String styledTail(int width, int height) {
    if (width > 0 && width != _driver.columns) {
      _driver.resize(columns: width, rows: _driver.rows);
    }
    final snapshot = _driver.snapshot();
    final visible = snapshot.lines.length;
    if (visible == 0) {
      return _finished ? '(program finished with no output)' : '';
    }
    final maxRows = height > 0 ? height : 1;
    final start = visible > maxRows ? visible - maxRows : 0;
    final out = StringBuffer();
    for (var y = start; y < visible; y++) {
      if (y > start) out.write('\n');
      out.write(_styledRow(snapshot, y));
    }
    return out.toString();
  }

  String _styledRow(TerminalScreenSnapshot snapshot, int y) {
    var end = snapshot.columns;
    while (end > 0) {
      final cell = snapshot.cellAt(end - 1, y);
      if (cell.width != 0 && cell.char != ' ') break;
      end--;
    }
    final out = StringBuffer();
    TerminalScreenStyle? active;
    for (var x = 0; x < end; x++) {
      final cell = snapshot.cellAt(x, y);
      if (cell.width == 0) continue;
      if (cell.style != active) {
        out.write(art.Ansi.reset);
        final codes = _sgrCodes(cell.style);
        if (codes.isNotEmpty) out.write(art.Ansi.sgr(codes));
        active = cell.style;
      }
      out.write(cell.char);
    }
    out.write(art.Ansi.reset);
    return out.toString();
  }

  String _sgrCodes(TerminalScreenStyle style) {
    final codes = <String>[];
    if (style.bold) codes.add('1');
    if (style.dim) codes.add('2');
    if (style.italic) codes.add('3');
    if (style.underline != TerminalUnderlineStyle.none) codes.add('4');
    if (style.blink || style.rapidBlink) codes.add('5');
    if (style.reverse) codes.add('7');
    if (style.hidden) codes.add('8');
    if (style.strikethrough) codes.add('9');
    final fg = _colorCode(style.foreground, base: 30, brightBase: 90, extended: '38');
    if (fg != null) codes.add(fg);
    final bg = _colorCode(style.background, base: 40, brightBase: 100, extended: '48');
    if (bg != null) codes.add(bg);
    return codes.join(';');
  }

  String? _colorCode(
    TerminalScreenColor? color, {
    required int base,
    required int brightBase,
    required String extended,
  }) {
    return switch (color) {
      TerminalBasicColor(:final index, :final bright) => '${bright ? brightBase + index : base + index}',
      TerminalIndexedColor(:final index) => '$extended;5;$index',
      TerminalRgbColor(:final r, :final g, :final b) => '$extended;2;$r;$g;$b',
      null => null,
    };
  }

  void _appendLine(String line) {
    _driver.feed(utf8.encode('$line\n'));
    changed();
  }

  void _ingest(String text) {
    if (text.isEmpty) return;
    // ONLCR normalization (same as BrowserTerminalSession.writeAnsi): the
    // driver treats a bare LF as "down, same column" like a raw terminal,
    // so without this every line staircases rightward.
    final normalized = text.contains('\n') ? text.replaceAll('\n', '\r\n') : text;
    _driver.feed(utf8.encode(normalized));
    changed();
  }

  String? _readScriptedLine({bool masked = false}) {
    if (_nextAnswer < answers.length) {
      final answer = answers[_nextAnswer];
      _nextAnswer += 1;
      _appendLine(masked ? '> ${style.DotChars.bullet * 8}' : '> $answer');
      return answer;
    }
    _appendLine('> <EOF>');
    return null;
  }

  @override
  void writeLine(String line) => _ingest('$line\n');

  @override
  void writeErrorLine(String line) => _ingest('$line\n');

  @override
  void writeRaw(String text) => _ingest(text);

  @override
  void writeErrorRaw(String text) => _ingest(text);

  @override
  String? readLine() => _readScriptedLine();

  @override
  String? readSecretLine() => _readScriptedLine(masked: true);
}

/// Prompt terminal whose size always mirrors the playback driver's
/// current grid, so console formatting (task padding, alert boxes,
/// dotted leaders) matches the width lines are interpreted at.
final class _PlaybackTerminal extends art.ConsoleBackendTerminal {
  _PlaybackTerminal(super.backend, this._driver);

  final TerminalScreenDriver _driver;

  @override
  int get width => _driver.columns;

  @override
  int get height => _driver.rows;
}
