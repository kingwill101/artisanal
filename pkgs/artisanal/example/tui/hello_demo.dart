import 'package:artisanal/bubbles.dart' show TextInputModel, ViewportModel;
import 'package:artisanal/tui.dart';

/// A scrollable message log with a single-line composer.
final class HelloModel implements Model {
  var input = TextInputModel(placeholder: 'Type a message', width: 36);
  var log = ViewportModel(width: 42, height: 8);
  final messages = <String>['Type a message and press Enter.'];

  @override
  Cmd? init() {
    log = log.setContent(messages.first);
    return input.focus();
  }

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg case WindowSizeMsg(:final width, :final height)) {
      log = ViewportModel(
        width: width,
        height: height > 2 ? height - 2 : 1,
      ).setContent(messages.join('\n'));
      input.width = width > 4 ? width - 4 : 1;
    }
    if (msg case KeyMsg(key: Key(type: KeyType.enter))) {
      if (input.value.trim().isNotEmpty) messages.add(input.value.trim());
      input.reset();
      log = log.setContent(messages.join('\n'));
      log = log.gotoBottom();
      return (this, null);
    }
    if (msg is MouseMsg ||
        msg is KeyMsg &&
            const {KeyType.pageUp, KeyType.pageDown}.contains(msg.key.type)) {
      final (next, cmd) = log.update(msg);
      log = next;
      return (this, cmd);
    }
    final (next, cmd) = input.update(msg);
    input = next;
    return (this, cmd);
  }

  @override
  String view() => '${log.view()}\n\n${input.view()}';
}

Future<void> main() async {
  await runProgram(HelloModel());
}
