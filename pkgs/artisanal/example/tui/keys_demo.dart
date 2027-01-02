// A key inspector: every key is described in a scrolling list above
// the line being typed, including bracketed paste.
import 'package:artisanal/style.dart';
import 'package:artisanal/tui.dart';

/// Runtime settings shared by terminal and browser sessions.
List<ProgramOption> programOptions() => [.fullScreen(), .bracketedPaste()];

/// Every key you press, described, above a draft line you are typing.
///
/// Run with:
///
/// ```sh
/// dart run pkgs/artisanal/example/tui/keys_demo.dart
/// ```
///
/// Controls: type to append to the draft · paste appends its text with
/// whitespace collapsed · `backspace` deletes a rune · `enter` clears
/// the draft · `ctrl+c` quits. There is no `q` shortcut — `q` is typed
/// into the draft like any other character.
Future<void> main() async {
  await runProgram(KeysDemoModel(), options: programOptions());
}

/// Describes [key] with its modifiers prefixed to the character, or
/// to the special key name.
String describeKey(Key key) {
  final modifiers =
      '${key.ctrl ? 'ctrl+' : ''}'
      '${key.alt ? 'alt+' : ''}'
      '${key.shift && key.type == KeyType.runes ? 'shift+' : ''}';
  if (key.type == KeyType.runes && key.runes.isNotEmpty) {
    return '$modifiers${String.fromCharCodes(key.runes)}';
  }
  if (key.type == KeyType.space) return '${modifiers}space';
  return '$modifiers${key.type.name}';
}

/// TEA model for the key inspector.
final class KeysDemoModel implements Model {
  /// Creates the inspector.
  KeysDemoModel();

  /// Text typed so far (enter clears it).
  String draft = '';

  /// Descriptions of recent keys, oldest first.
  final List<String> keys = <String>[];

  int _width = 80;
  int _height = 24;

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
      case PasteMsg(:final content):
        keys.add('paste (${content.length} characters)');
        draft += content.replaceAll(RegExp(r'\s+'), ' ');
      case KeyMsg(key: final key) when !key.isRelease:
        if (key.ctrl && key.runes.length == 1 && key.runes.first == 0x63) {
          return (this, Cmd.quit());
        }
        keys.add(describeKey(key));
        if (key.type == KeyType.runes &&
            !key.ctrl &&
            !key.alt &&
            !key.meta &&
            !key.hyper &&
            !key.superKey) {
          draft += String.fromCharCodes(key.runes);
        } else if (key.type == KeyType.space) {
          draft += ' ';
        } else if (key.type == KeyType.backspace) {
          if (draft.isNotEmpty) {
            draft = String.fromCharCodes(draft.runes.toList()..removeLast());
          }
        } else if (key.type == KeyType.enter) {
          draft = '';
        }
      case _:
        break;
    }
    return (this, null);
  }

  @override
  String view() {
    final width = _width < 10 ? 10 : _width;
    final height = _height < 6 ? 6 : _height;
    final innerWidth = width - 2;
    final innerHeight = height - 2;
    final muted = Style().foreground(Colors.muted);
    final accent = Style().foreground(const BasicColor('#3291ff')).bold();

    final recent = keys.length > innerHeight - 3
        ? keys.sublist(keys.length - (innerHeight - 3))
        : keys;
    // Last wrapped draft line, shown on the bottom row.
    final lastLine = _wrap(draft, innerWidth - 4).last;

    final lines = <String>[
      'Type anything. Every key shows below.',
      '',
      for (final name in recent) _fit(name, innerWidth - 2),
      for (var i = recent.length; i < innerHeight - 3; i++) '',
      '${accent.render('❯')} ${_fit(lastLine, innerWidth - 4)}',
    ];
    // The title row also carries the quit hint at the right.
    final hint = 'ctrl+c quits';
    lines[0] =
        '${muted.render(_fit('Type anything. Every key shows below.', innerWidth - hint.length - 1).padRight(innerWidth - hint.length - 1))}'
        '${muted.render(hint)}';

    return Style()
        .border(Border.rounded)
        .borderForeground(Colors.muted)
        .width(innerWidth)
        .render(lines.take(innerHeight).join('\n'));
  }

  List<String> _wrap(String text, int width) {
    if (text.isEmpty || width <= 0) return const <String>[''];
    final runes = text.runes.toList();
    final out = <String>[];
    for (var i = 0; i < runes.length; i += width) {
      out.add(String.fromCharCodes(runes.skip(i).take(width)));
    }
    return out.isEmpty ? const <String>[''] : out;
  }

  String _fit(String text, int width) {
    if (width <= 0) return '';
    return Style().maxWidth(width).render(text);
  }
}
