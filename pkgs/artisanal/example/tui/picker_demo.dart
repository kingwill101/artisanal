import 'package:artisanal/bubbles.dart' show TextInputModel;
import 'package:artisanal/tui.dart';
import 'package:artisanal/style.dart';

/// Filter the collection, pick several entries or create a new item.
final class PickerModel implements Model {
  final items = [
    'Apple',
    'Apricot',
    'Banana',
    'Blueberry',
    'Cherry',
    'Fig',
    'Grape',
    'Kiwi',
    'Lemon',
  ];
  final picked = <String>{};
  var input = TextInputModel(placeholder: 'Filter fruit', width: 25);
  int index = 0;
  bool adding = false;

  List<String> get results => items
      .where((item) => item.toLowerCase().contains(input.value.toLowerCase()))
      .toList();

  @override
  Cmd? init() => input.focus();

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg case KeyMsg(:final key) when !key.isRelease) {
      final matches = results;
      if (key.type == KeyType.tab || key.type == KeyType.escape) {
        adding = key.type == KeyType.tab && !adding;
        input.reset();
        index = 0;
      } else if (key.type == KeyType.enter) {
        if (adding) {
          final value = input.value.trim();
          if (value.isNotEmpty && !items.contains(value)) items.add(value);
          input.reset();
          adding = false;
          index = items.length - 1;
        } else if (matches.isNotEmpty) {
          final item = matches[index];
          if (!picked.add(item)) picked.remove(item);
        }
      } else if (key.type == KeyType.down || key.type == KeyType.up) {
        if (matches.isNotEmpty) {
          index =
              (index + (key.type == KeyType.down ? 1 : -1)) % matches.length;
        }
      } else {
        index = 0;
        final (next, cmd) = input.update(msg);
        input = next;
        return (this, cmd);
      }
      return (this, null);
    }
    final (next, cmd) = input.update(msg);
    input = next;
    index = results.isEmpty ? 0 : index.clamp(0, results.length - 1);
    return (this, cmd);
  }

  @override
  String view() {
    if (adding) {
      return 'Add fruit\n\n${input.view()}\n\nEnter to save · Esc to cancel';
    }
    final visible = results;
    return [
      input.view(),
      '',
      for (final (i, item) in visible.indexed)
        Style()
            .bold(i == index)
            .foreground(AnsiColor(i == index ? 81 : 250))
            .render(
              '${i == index ? "›" : " "} ${picked.contains(item) ? "●" : "○"} $item',
            ),
      if (visible.isEmpty) 'No matches',
      '',
      'Picked  ${picked.join(", ")}',
      '',
      '↑ ↓ move · Enter toggle · Tab add',
    ].join('\n');
  }
}

Future<void> main() async {
  await runProgram(PickerModel());
}
