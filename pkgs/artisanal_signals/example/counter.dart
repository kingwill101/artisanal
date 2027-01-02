// Counter example: signals + hooks in an Artisanal Widgets app.
//
// Run with: dart run example/counter.dart
// Press Enter on the focused button to increment; Ctrl+C quits.

import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/app.dart' as app;
import 'package:artisanal_widgets/widgets.dart' as w;
import 'package:artisanal_signals/artisanal_signals.dart';

void main() async {
  final shell = app.ArtisanalApp(
    title: 'Artisanal Signals Counter',
    theme: w.Theme.adaptive(),
    home: _QuitShell(child: Counter()),
  );
  await app.runWidgetApp(shell);
}

/// Quits on Ctrl+C / q / SIGINT. Demo-local shell: [SignalWidget] has no
/// message hook, and in raw mode Ctrl+C arrives as a key message that
/// bubbles up from the focused button to this state's [handleUpdate].
class _QuitShell extends w.StatefulWidget {
  _QuitShell({required this.child});

  final w.Widget child;

  @override
  w.State<_QuitShell> createState() => _QuitShellState();
}

class _QuitShellState extends w.State<_QuitShell> {
  @override
  w.Widget build(w.BuildContext context) => widget.child;

  @override
  tui.Cmd? handleUpdate(tui.Msg msg) {
    if (msg is tui.InterruptMsg) return tui.Cmd.quit();
    if (msg is tui.KeyMsg) {
      final key = msg.key;
      final ctrlC =
          key.runes.length == 1 && key.runes.single == 0x03 ||
          (key.ctrl && key.char == 'c');
      if (ctrlC || key.char == 'q') return tui.Cmd.quit();
    }
    return null;
  }
}

final class Counter extends SignalWidget {
  Counter({super.key});

  @override
  w.Widget build(w.BuildContext context) {
    final theme = w.ThemeScope.of(context);
    final count = useSignal(0);
    final doubled = useComputed(() => count.value * 2);
    final label = theme.labelSmall.copy().foreground(theme.onBackground);

    return w.Container(
      padding: const w.EdgeInsets.all(2),
      color: theme.background,
      child: w.Column(
        crossAxisAlignment: w.CrossAxisAlignment.start,
        gap: 1,
        children: [
          w.Text('Signals Counter', style: theme.titleLarge),
          w.Text('count = ${count.value}', style: label),
          w.Text('doubled = ${doubled.value}', style: label),
          w.Button(
            label: 'Increment',
            autofocus: true,
            onPressed: () {
              count.value++;
              return null;
            },
          ),
          w.Text('Enter presses the focused button', style: label),
          w.Text('Ctrl+C (or q) quits', style: label),
        ],
      ),
    );
  }
}
