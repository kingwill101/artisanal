import 'package:artisanal/tui.dart';

Future<void> main() async {
  await runProgram(Counter(), options: [.fullScreen()]);
}

class Counter implements Model {
  final add = KeyBinding.withHelp(['up', 'k'], '↑/k', 'add');
  final undo = KeyBinding.withHelp(['down', 'j'], '↓/j', 'subtract');
  final quit = KeyBinding.withHelp(['q', 'ctrl+c'], 'q', 'quit');
  int count = 0;

  Counter() {
    undo.disable();
  }

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is! KeyMsg || msg.key.isRelease) return (this, null);
    if (quit.matches(msg)) return (this, Cmd.quit());
    if (add.matches(msg)) count++;
    if (undo.matches(msg)) count--;
    undo.enabled = count > 0;
    return (this, null);
  }

  @override
  String view() {
    final hints = [
      for (final binding in [add, undo, quit])
        if (binding.enabled) '${binding.help.key} ${binding.help.desc}',
    ];
    return 'Count: $count\n\n${hints.join("   ")}';
  }
}
