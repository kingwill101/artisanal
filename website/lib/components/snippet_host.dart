import 'dart:async';

import 'package:artisanal/artisanal.dart' as art;
import 'package:artisanal/style.dart' as style;
import 'package:artisanal/tui.dart' as tui;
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

  /// Bind only this run's canvas, after the initial blank frame.
  void attach(web.HTMLCanvasElement canvas) => _canvas.complete(canvas);

  @override
  tui.Cmd? init() {
    unawaited(_run());
    return _console == null ? null : tui.Cmd.listen<tui.Msg>(_updates.stream, onData: (msg) => msg);
  }

  void _changed() {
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
        );
      }
    } catch (error) {
      canvas.setAttribute('data-live-demo-error', '$error');
      console?.writeErrorLine(art.Style().foreground(art.Colors.error).render('Error: $error'));
    } finally {
      if (console != null) {
        console._flushPending();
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
        final lines = console.visibleLines(frame.area.height);
        if (lines.isNotEmpty) frame.write(lines.join('\n'), target: frame.area, wrap: false);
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
  final List<String> _lines = <String>[];
  final StringBuffer _pending = StringBuffer();
  int _nextAnswer = 0;
  bool _finished = false;

  String get plainText => _lines.join('\n');

  List<String> visibleLines(int height) {
    final maxLines = height > 0 ? height : 1;
    final lines = _lines.isNotEmpty
        ? _lines
        : (_finished ? const <String>['(program finished with no output)'] : const <String>[]);
    if (lines.length <= maxLines) return lines;
    return lines.sublist(lines.length - maxLines);
  }

  void _appendLine(String line) {
    _lines.add(line);
    changed();
  }

  void _flushPending() {
    if (_pending.isEmpty) return;
    _lines.add(_pending.toString());
    _pending.clear();
  }

  void _ingest(String text) {
    if (text.isEmpty) return;
    _pending.write(text);
    final combined = _pending.toString();
    final parts = combined.split('\n');
    _pending.clear();
    _pending.write(parts.removeLast());
    if (parts.isEmpty) return;
    _lines.addAll(parts);
    changed();
  }

  String? _readScriptedLine() {
    _flushPending();
    changed();
    if (_nextAnswer < answers.length) {
      final answer = answers[_nextAnswer];
      _nextAnswer += 1;
      _appendLine('> $answer');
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
}
