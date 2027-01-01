/// Random tips widget — matches the real OpenCode tips display.
///
/// Shows a random tip with a bullet prefix. Keybinds in the tip
/// text are highlighted.
library;

import 'package:artisanal/style.dart' as style;
import 'package:artisanal_widgets/widgets.dart' as w;

import '../chords.dart';
import '../theme.dart';

/// A curated selection of tips (subset of the ~100 in the real app).
const _tips = [
  'Press $openCodeCommandPanelShortcut for the command panel',
  'Press $openCodeChordPrefixLabel then b to toggle the sidebar',
  'Press $openCodeChordPrefixLabel then l for the session list',
  'Press $openCodeChordPrefixLabel then m to switch models',
  'Press $openCodeChordPrefixLabel then t for themes',
  'Press $openCodeChordPrefixLabel then a for agent overview',
  'Press $openCodeChordPrefixLabel then d for diff review',
  'Press $openCodeChordPrefixLabel then n to go home / new session',
  'Type / for slash commands or @ to mention files',
  'Use tab to switch between build and plan',
  'Use up/down arrows for prompt history',
  'Press esc to dismiss dialogs and autocomplete',
];

/// Displays a random tip with a bullet prefix.
///
/// The tip changes each time the widget is rebuilt (e.g., on route change).
class TipsWidget extends w.StatelessWidget {
  TipsWidget({this.tipIndex, super.key});

  /// If provided, uses this index instead of a random one.
  final int? tipIndex;

  @override
  w.Widget build(w.BuildContext context) {
    final index =
        tipIndex ??
        (DateTime.now().millisecondsSinceEpoch ~/ 10000) % _tips.length;
    final tip = _tips[index % _tips.length];

    return w.Row(
      mainAxisAlignment: w.MainAxisAlignment.center,
      children: [
        w.Text(
          style.Circles.filled,
          style: style.Style()..foreground(OC.textMuted),
        ),
        w.SizedBox(width: 1),
        w.Text(
          'Tip',
          style: style.Style()
            ..foreground(OC.textMuted)
            ..bold(),
        ),
        w.SizedBox(width: 1),
        w.Text(tip, style: style.Style()..foreground(OC.textMuted)),
      ],
    );
  }
}
