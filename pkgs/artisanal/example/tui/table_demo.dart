import 'package:artisanal/bubbles.dart' show Column, TableModel;
import 'package:artisanal/style.dart';
import 'package:artisanal/tui.dart';

/// Runtime settings shared by terminal and browser sessions.
List<ProgramOption> programOptions() => [.fullScreen()];

/// A keyboard-navigable runs table with enter-to-open and `y`-to-copy.
///
/// Run with:
///
/// ```sh
/// dart run pkgs/artisanal/example/tui/table_demo.dart
/// ```
///
/// A Bubbles [TableModel] over four pipeline runs.
///
/// Controls: `↑`/`↓` (or `j`/`k`) move · `enter` opens the highlighted
/// run · `y` copies its step name to the clipboard (OSC 52,
/// [Cmd.setClipboard]) · `q`/`ctrl+c` quit.
Future<void> main() async {
  await runProgram(TableDemoModel(), options: programOptions());
}

/// One pipeline run shown in the table.
final class TableRun {
  /// Creates a run.
  const TableRun(this.step, this.status, this.took);

  /// Step name (the value `y` copies).
  final String step;

  /// Display status.
  final String status;

  /// Wall time, already right-aligned for its column.
  final String took;
}

/// Runs, in display order.
const List<TableRun> tableRuns = <TableRun>[
  TableRun('lint', 'passed', '3s'),
  TableRun('unit tests', 'failed', '41s'),
  TableRun('native build', 'running', '1m 12s'),
  TableRun('coverage', 'queued', ''),
];

/// TEA model hosting the Bubbles [TableModel].
final class TableDemoModel implements Model {
  /// Creates the demo with the four runs.
  TableDemoModel({TableModel? table})
    : table =
          table ??
          TableModel(
            columns: [
              Column(title: 'Step', width: 16),
              Column(title: 'Status', width: 10),
              Column(title: 'Took', width: 9),
            ],
            rows: [
              for (final run in tableRuns)
                [run.step, run.status, run.took.padLeft(6)],
            ],
            focused: true,
          );

  /// Interactive table widget.
  TableModel table;

  int _width = 80;
  int _height = 24;

  /// Opened run step, or `null` before the first `enter`.
  String? openedStep;

  /// Last feedback line (opened / copied), if any.
  String? statusMessage;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case InterruptMsg():
        return (this, Cmd.quit());
      case WindowSizeMsg(:final width, :final height):
        _width = width;
        _height = height;
        table.setWidth(width);
        table.setHeight(height > 2 ? height - 2 : 1);
      case KeyMsg(key: final key) when !key.isRelease:
        if (_isQuit(key)) return (this, Cmd.quit());
        final row = table.selectedRow;
        if (key.type == KeyType.enter) {
          if (row != null) {
            openedStep = row.first;
            statusMessage = null;
          }
          return (this, null);
        }
        if (row != null && _isPlainRune(key, 0x79)) {
          // y: copy the step name to the clipboard.
          openedStep = row.first;
          statusMessage = 'Copied ${row.first}';
          return (this, Cmd.setClipboard(row.first));
        }
        final (next, cmd) = table.update(msg);
        table = next;
      case _:
        break;
    }
    return (this, null);
  }

  @override
  String view() {
    final footer = StringBuffer();
    final opened = openedStep;
    if (opened != null) {
      footer.write('Opened $opened · y copies its name · ');
    } else {
      footer.write('enter opens a run · ');
    }
    footer
      ..write(Style().foreground(const BasicColor('#3291ff')).render('docs'))
      ..write('  ↑↓ move  q quit');
    final lines = <String>[
      Style().maxWidth(_width).render(table.view()),
      Style().foreground(Colors.muted).render(_fit(footer.toString(), _width)),
      if (statusMessage != null)
        Style().foreground(Colors.muted).render('✓ $statusMessage'),
    ];
    return lines.take(_height).join('\n');
  }

  String _fit(String text, int width) {
    final clipped = Style().maxWidth(width).render(text);
    return clipped;
  }
}

bool _isQuit(Key key) => _isCtrlC(key) || _isPlainRune(key, 0x71);

bool _isCtrlC(Key key) =>
    key.ctrl && key.runes.length == 1 && key.runes.first == 0x63;

bool _isPlainRune(Key key, int rune) =>
    !key.ctrl &&
    !key.alt &&
    !key.meta &&
    !key.hyper &&
    !key.superKey &&
    key.runes.length == 1 &&
    key.runes.first == rune;
