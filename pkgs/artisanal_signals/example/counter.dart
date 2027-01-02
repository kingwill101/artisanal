// Counter example: signals + hooks in an Artisanal Widgets app.
//
// Run with: dart run example/counter.dart
// Press Enter on the focused button to increment; Ctrl+C quits.

import 'package:artisanal_widgets/app.dart' as app;
import 'package:artisanal_widgets/widgets.dart' as w;
import 'package:artisanal_signals/artisanal_signals.dart';

void main() async {
  final shell = app.ArtisanalApp(
    title: 'Artisanal Signals Counter',
    theme: w.Theme.adaptive(),
    home: Counter(),
  );
  await app.runWidgetApp(shell);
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
          w.Text('Ctrl+C quits', style: label),
        ],
      ),
    );
  }
}
