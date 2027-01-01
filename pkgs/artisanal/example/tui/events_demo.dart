import 'dart:collection';

import 'package:artisanal/style.dart';
import 'package:artisanal/tui.dart';

/// Runtime settings shared by terminal and browser sessions.
List<ProgramOption> programOptions() => [
  .fullScreen(),
  .mouseAllMotion(),
  .bracketedPaste(),
];

/// An input/event inspector: every decoded TEA message appears in a scrolling
/// log with a type badge.
///
/// Run with:
///
/// ```sh
/// dart run example/tui/events_demo.dart
/// ```
///
/// The runtime enables bracketed paste, all-motion mouse tracking, and focus
/// reporting so terminals emit [PasteMsg], [MouseMsg], and [FocusMsg] in
/// addition to [KeyMsg] and [WindowSizeMsg]. [EventsModel] consumes messages
/// directly; tests drive it with synthetic messages without a terminal.
/// Press `q` (or `ctrl+c`) to quit.
Future<void> main() async {
  await runProgram(EventsModel(), options: programOptions());
}

/// Badge categories shown in the event log.
enum EventKind {
  /// Keyboard events.
  key('KEY'),

  /// Mouse press, release, motion, and wheel events.
  mouse('MOUSE'),

  /// Bracketed paste content.
  paste('PASTE'),

  /// Terminal resize reports.
  resize('RESIZE'),

  /// Focus gained/lost reports.
  focus('FOCUS'),

  /// Any other decoded message.
  other('OTHER');

  const EventKind(this.label);

  /// Uppercase badge label.
  final String label;
}

/// One captured event with a stable sequence number.
final class EventEntry {
  /// Creates an event entry.
  const EventEntry({
    required this.seq,
    required this.kind,
    required this.detail,
  });

  /// Monotonic sequence number starting at 1.
  final int seq;

  /// Badge category.
  final EventKind kind;

  /// Decoded details (key type/code/modifiers, mouse action/button/coords, …).
  final String detail;

  @override
  String toString() => '#$seq ${kind.label} $detail';
}

/// TEA model that records every decoded message into a bounded scrolling log.
///
/// The model updates mutable state in place (like the other example models) so
/// headless tests can feed [KeyMsg], [MouseMsg], [PasteMsg], [WindowSizeMsg],
/// and [FocusMsg] directly through [update] without a terminal.
final class EventsModel implements Model, FrameTickModel {
  /// Creates an event inspector model.
  EventsModel({
    this.maxEntries = 500,
    int initialWidth = 80,
    int initialHeight = 24,
  }) : assert(maxEntries > 0),
       _width = initialWidth,
       _height = initialHeight;

  /// Maximum entries retained in [entries].
  final int maxEntries;

  final List<EventEntry> _entries = <EventEntry>[];
  final Map<EventKind, int> _counts = <EventKind, int>{
    for (final kind in EventKind.values) kind: 0,
  };

  /// Bounded log entries, oldest first.
  late final UnmodifiableListView<EventEntry> entries =
      UnmodifiableListView<EventEntry>(_entries);

  int _nextSeq = 1;
  int _totalSeen = 0;
  int _width;
  int _height;

  /// Total messages recorded since construction, including trimmed entries.
  int get totalSeen => _totalSeen;

  /// Last reported terminal width.
  int get width => _width;

  /// Last reported terminal height.
  int get height => _height;

  /// Number of entries currently retained for [kind].
  int countOf(EventKind kind) => _counts[kind] ?? 0;

  /// Event logging is input-driven; runtime frame ticks are ignored below.
  @override
  bool get wantsFrameTicks => false;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case FrameTickMsg():
        // Runtime frame ticks are not decoded input events.
        return (this, null);
      case KeyMsg(key: final key):
        _record(EventKind.key, _describeKey(key));
        if (_isQuitKey(key)) return (this, Cmd.quit());
      case MouseMsg():
        _record(EventKind.mouse, _describeMouse(msg));
      case PasteMsg(:final content):
        _record(EventKind.paste, _describePaste(content));
      case WindowSizeMsg(:final width, :final height):
        _width = width;
        _height = height;
        _record(EventKind.resize, 'cols=$width rows=$height');
      case FocusMsg(:final focused):
        _record(EventKind.focus, focused ? 'gained' : 'lost');
      case UvEventMsg(:final event):
        _record(EventKind.other, 'UvEvent ${event.runtimeType}: $event');
      case _:
        _record(EventKind.other, msg.toString());
    }
    return (this, null);
  }

  @override
  Object view() => FrameView(
    content: _fallbackText(),
    windowTitle: 'Artisanal event inspector',
    // View metadata asks the runtime to enable the modes that produce
    // PasteMsg, all-motion MouseMsg, and FocusMsg events.
    reportFocus: true,
    bracketedPaste: true,
    mouseMode: MouseMode.allMotion,
    paint: (frame) => frame.render(EventsFrame(this), frame.area),
  );

  void _record(EventKind kind, String detail) {
    final entry = EventEntry(seq: _nextSeq++, kind: kind, detail: detail);
    _entries.add(entry);
    _counts[kind] = (_counts[kind] ?? 0) + 1;
    _totalSeen++;
    if (_entries.length > maxEntries) {
      final removed = _entries.removeAt(0);
      _counts[removed.kind] = (_counts[removed.kind] ?? 1) - 1;
    }
  }

  String _fallbackText() {
    final lines = <String>[
      'EVENT INSPECTOR events=${_entries.length} total=$_totalSeen '
          'size ${_width}x$_height',
    ];
    for (final entry in _entries.reversed.take(8).toList().reversed) {
      lines.add('${entry.kind.label.padRight(7)}${entry.detail}');
    }
    return lines.join('\n');
  }
}

bool _isQuitKey(Key key) {
  if (key.type != KeyType.runes || key.runes.isEmpty) return false;
  final rune = key.runes.first;
  if (rune == 0x63 && key.ctrl) return true;
  if (rune != 0x71) return false;
  return !key.ctrl &&
      !key.alt &&
      !key.shift &&
      !key.meta &&
      !key.hyper &&
      !key.superKey;
}

String _describeKey(Key key) {
  final codes = key.runes.isEmpty
      ? '-'
      : key.runes
            .map(
              (rune) =>
                  'U+${rune.toRadixString(16).toUpperCase().padLeft(4, '0')}',
            )
            .join(',');
  final modifiers = <String>[
    if (key.ctrl) 'Ctrl',
    if (key.alt) 'Alt',
    if (key.shift) 'Shift',
    if (key.meta) 'Meta',
    if (key.hyper) 'Hyper',
    if (key.superKey) 'Super',
  ];
  final flags = <String>[
    if (key.isRelease) 'release',
    if (key.isRepeat) 'repeat',
  ];
  final buffer = StringBuffer()
    ..write('type=${key.type.name} ')
    ..write('code=$codes');
  if (key.type == KeyType.runes && key.runes.isNotEmpty) {
    final text = _escapeForLog(String.fromCharCodes(key.runes));
    buffer.write(" '$text'");
  }
  buffer.write(
    ' mods=${modifiers.isEmpty ? '[none]' : '[${modifiers.join('+')}]'}',
  );
  if (flags.isNotEmpty) {
    buffer.write(' flags=[${flags.join('+')}]');
  }
  return buffer.toString();
}

String _describeMouse(MouseMsg msg) {
  final modifiers = <String>[
    if (msg.ctrl) 'Ctrl',
    if (msg.alt) 'Alt',
    if (msg.shift) 'Shift',
  ];
  final mods = modifiers.isEmpty ? '[none]' : '[${modifiers.join('+')}]';
  return '${msg.action.name} ${msg.button.name} '
      'coords=${msg.x},${msg.y} mods=$mods';
}

String _describePaste(String content) {
  const previewLimit = 80;
  final escaped = _escapeForLog(content);
  final preview = escaped.length <= previewLimit
      ? escaped
      : '${escaped.substring(0, previewLimit - 1)}…';
  return '${content.length} chars "$preview"';
}

String _escapeForLog(String value) {
  final out = StringBuffer();
  for (final rune in value.runes) {
    switch (rune) {
      case 0x5c:
        out.write(r'\\');
      case 0x22:
        out.write(r'\"');
      case 0x0a:
        out.write(r'\n');
      case 0x0d:
        out.write(r'\r');
      case 0x09:
        out.write(r'\t');
      case 0x1b:
        out.write(r'\x1b');
      default:
        if (rune < 0x20 || rune == 0x7f) {
          out.write('\\x${rune.toRadixString(16).padLeft(2, '0')}');
        } else {
          out.write(String.fromCharCode(rune));
        }
    }
  }
  return out.toString();
}

/// Frame renderer for [EventsModel].
final class EventsFrame implements FrameRenderable {
  /// Creates a frame renderer for [model].
  const EventsFrame(this.model);

  /// Event inspector state.
  final EventsModel model;

  @override
  void render(Frame frame, FrameArea area) {
    if (area.width <= 0 || area.height <= 0) return;
    final sections = FrameLayout.vertical(area, const [
      FrameLength(1),
      FrameLength(1),
      FrameFill(),
      FrameLength(1),
    ]);
    frame.write(_header(sections[0]), target: sections[0], wrap: false);
    frame.write(_status(sections[1]), target: sections[1], wrap: false);
    _paintLog(frame, sections[2]);
    frame.write(_footer(sections[3]), target: sections[3], wrap: false);
  }

  String _header(FrameArea area) {
    if (area.width <= 0) return '';
    const left = ' EVENT INSPECTOR';
    const right = 'mouse=allMotion  paste=bracketed  focus=on ';
    final gap = area.width - left.length - right.length;
    if (gap >= 0) {
      return '${Style().foreground(Colors.cyan).bold().render(left)}'
          '${' ' * gap}'
          '${Style().foreground(Colors.green).render(right)}';
    }
    return Style()
        .foreground(Colors.cyan)
        .bold()
        .render(_fit('$left $right', area.width));
  }

  String _status(FrameArea area) {
    if (area.width <= 0) return '';
    final counts =
        'KEY ${model.countOf(EventKind.key)}  '
        'MOUSE ${model.countOf(EventKind.mouse)}  '
        'PASTE ${model.countOf(EventKind.paste)}  '
        'RESIZE ${model.countOf(EventKind.resize)}  '
        'FOCUS ${model.countOf(EventKind.focus)}';
    final text =
        ' events ${model.totalSeen}  logged ${model.entries.length}/'
        '${model.maxEntries}  size ${model.width}x${model.height}  $counts';
    return Style().foreground(Colors.gray).render(_fit(text, area.width));
  }

  String _footer(FrameArea area) {
    if (area.width <= 0) return '';
    return Style()
        .foreground(Colors.gray)
        .render(
          _fit(
            ' q / ctrl+c: quit   ·   every decoded event appears with its type badge',
            area.width,
          ),
        );
  }

  void _paintLog(Frame frame, FrameArea area) {
    if (area.width < 2 || area.height < 2) return;
    final innerWidth = area.width - 2;
    final innerHeight = area.height - 2;
    final rows = <String>[];
    if (model.entries.isEmpty) {
      rows.add(
        Style()
            .foreground(Colors.gray)
            .render(
              _fit(
                'waiting for events — press keys, click, wheel, paste, resize or '
                'focus the terminal',
                innerWidth,
              ),
            ),
      );
    } else {
      final entries = model.entries;
      final visible = entries.length > innerHeight
          ? entries.sublist(entries.length - innerHeight)
          : entries;
      for (final entry in visible) {
        rows.add(_entryRow(entry, innerWidth));
      }
    }
    while (rows.length < innerHeight) {
      rows.add('');
    }
    final box = Style()
        .border(Border.rounded)
        .borderForeground(Colors.gray)
        .width(innerWidth)
        .render(rows.join('\n'));
    frame.write(box, target: area, wrap: false);
  }

  String _entryRow(EventEntry entry, int innerWidth) {
    final badge = Style()
        .foreground(_badgeColor(entry.kind))
        .bold()
        .render('[${entry.kind.label.padRight(6)}]');
    final detail = Style().foreground(Colors.white).render(entry.detail);
    return _fit('$badge $detail', innerWidth);
  }

  Color _badgeColor(EventKind kind) => switch (kind) {
    EventKind.key => Colors.cyan,
    EventKind.mouse => Colors.magenta,
    EventKind.paste => Colors.yellow,
    EventKind.resize => Colors.blue,
    EventKind.focus => Colors.green,
    EventKind.other => Colors.gray,
  };
}

String _fit(String text, int width) {
  if (width <= 0) return '';
  final clipped = Style().maxWidth(width).render(text);
  final visible = Style.visibleLength(clipped);
  return visible >= width ? clipped : '$clipped${' ' * (width - visible)}';
}
