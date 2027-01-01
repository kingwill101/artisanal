import 'dart:math' as math;

import 'package:artisanal/tui.dart';
import 'package:ultraviolet/ultraviolet.dart' hide Key;
import 'package:ultraviolet/unicode.dart' as uni;

/// An interactive terminal text width inspector.
///
/// Run with:
///
/// ```sh
/// dart run example/tui/unicode_demo.dart
/// ```
///
/// This is the L3 Unicode example adapted from the upstream `unicode.ts`
/// grid: it inspects the active sample string grapheme by grapheme, showing
/// each cluster, its Unicode code points, its measured display width via
/// Ultraviolet's `stringWidth`, and a structural category hint. Totals are
/// measured live.
///
/// The sample line is an editable [TextEditingBehavior] buffer, so ASCII,
/// CJK, combining marks, emoji, flags, keycaps, and ZWJ sequences can be typed
/// or edited directly. `tab` / `shift+tab` cycles pinned presets,
/// `ctrl+t` toggles `ambiguousWidth` between 1 and 2, `ctrl+y` toggles
/// `emojiPresentationWidth` between 1 and 2, and `esc` / `ctrl+c` / `ctrl+q`
/// quit (plain `q` edits the sample). Toggles call Ultraviolet's width
/// configuration setters and immediately re-measure every row and total.
///
/// [UnicodeInspectorModel] is headless and deterministic apart from the two
/// process-wide width settings it intentionally drives; [UnicodeDemoModel]
/// is the thin TEA shell that forwards keys and paints through a [FrameView].
Future<void> main() async {
  await runProgram(
    UnicodeDemoModel(),
    legacyOptions: const ProgramOptions(altScreen: true),
  );
}

/// TEA wrapper around the headless [UnicodeInspectorModel].
final class UnicodeDemoModel implements Model {
  /// Creates the demo, optionally wrapping an existing [inspector] model.
  UnicodeDemoModel({UnicodeInspectorModel? inspector})
    : inspector = inspector ?? UnicodeInspectorModel();

  /// Headless inspector model and editable buffer state.
  final UnicodeInspectorModel inspector;

  Canvas? _buffer;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case final KeyMsg keyMsg:
        if (inspector.handleKey(keyMsg)) return (this, Cmd.quit());
      case _:
        break;
    }
    return (this, null);
  }

  @override
  Object view() => FrameView(
    content: inspector.fallbackText(),
    windowTitle: 'Artisanal unicode demo',
    paint: _paint,
  );

  void _paint(Frame frame) {
    final area = frame.area;
    if (area.width <= 0 || area.height <= 0) return;
    final canvas = _buffer ??= Canvas(area.width, area.height);
    if (canvas.width() != area.width || canvas.height() != area.height) {
      canvas.resize(area.width, area.height);
    }
    canvas.clear();
    inspector.paint(canvas);
    frame.write(canvas.render(trimTrailing: false), target: area, wrap: false);
  }
}

/// One pinned sample string offered by the inspector.
final class UnicodePreset {
  /// Creates a preset with [name] and [sample].
  const UnicodePreset({required this.name, required this.sample});

  /// Short preset name shown in the HUD and footer.
  final String name;

  /// Sample text measured by the inspector.
  final String sample;
}

/// One grapheme cluster breakdown row.
final class UnicodeRow {
  /// Creates a measured row.
  const UnicodeRow({
    required this.index,
    required this.cluster,
    required this.codePoints,
    required this.width,
    required this.hint,
  });

  /// Zero-based grapheme index in the sample.
  final int index;

  /// Raw grapheme cluster text.
  final String cluster;

  /// Unicode scalar values making up [cluster].
  final List<int> codePoints;

  /// Measured terminal display width from Ultraviolet `stringWidth`.
  final int width;

  /// Structural category hint derived from the cluster code points.
  final String hint;

  /// `U+XXXX` labels for [codePoints], space separated.
  String get codePointLabel => formatCodePoints(codePoints);
}

/// Formats [codePoints] as space-separated `U+XXXX` labels.
String formatCodePoints(Iterable<int> codePoints) => codePoints
    .map((cp) => 'U+${cp.toRadixString(16).toUpperCase().padLeft(4, '0')}')
    .join(' ');

/// Headless grapheme/width inspector and painter.
final class UnicodeInspectorModel {
  /// Creates an inspector.
  ///
  /// The initial text defaults to the sample of [presetIndex]. The width
  /// settings are applied to Ultraviolet's process-wide configuration in the
  /// constructor so live measurements match the displayed toggles; callers
  /// should restore the previous values when done if they share a process.
  UnicodeInspectorModel({
    String? initialText,
    int presetIndex = 0,
    int ambiguousWidth = 1,
    int emojiPresentationWidth = 2,
  }) : _presetIndex =
           ((presetIndex % presets.length) + presets.length) % presets.length,
       _ambiguousWidth = ambiguousWidth == 2 ? 2 : 1,
       _emojiPresentationWidth = emojiPresentationWidth == 1 ? 1 : 2 {
    uni.setAmbiguousWidth(_ambiguousWidth);
    uni.setEmojiPresentationWidth(_emojiPresentationWidth);
    final text = initialText ?? presets[_presetIndex].sample;
    _text = text;
    _editing = TextEditingBehavior(text: text);
  }

  /// Pinned preset samples covering flags, ZWJ, keycaps, combining, CJK,
  /// East Asian ambiguous characters, and a mixed sample.
  static const List<UnicodePreset> presets = [
    UnicodePreset(name: 'flags', sample: '🇺🇸 🇯🇵 🇫🇷'),
    UnicodePreset(name: 'zwj', sample: '👨‍👩‍👧‍👦 👩‍💻'),
    UnicodePreset(
      name: 'keycaps',
      sample: '1\uFE0F\u20E3 #\uFE0F\u20E3 *\uFE0F\u20E3',
    ),
    UnicodePreset(name: 'combining', sample: 'e\u0301 a\u0308 n\u0303'),
    UnicodePreset(name: 'cjk', sample: '漢字かなカナ'),
    UnicodePreset(name: 'ambiguous', sample: '· → ★ α ±'),
    UnicodePreset(name: 'mixed', sample: '\u2702\uFE0F 🍕 漢字 e\u0301'),
  ];

  /// Common East Asian Ambiguous probe code points used by the sample set.
  ///
  /// Ultraviolet exposes width configuration but not a public EAW predicate;
  /// these hints identify the ambiguous sample characters locally.
  static const Set<int> _ambiguousProbeRunes = {
    0x00B7,
    0x00B1,
    0x00D7,
    0x00F7,
    0x03B1,
    0x2026,
    0x2190,
    0x2191,
    0x2192,
    0x2193,
    0x2500,
    0x2502,
    0x2605,
  };

  late final TextEditingBehavior _editing;
  String _text = '';
  int _presetIndex;
  int _ambiguousWidth;
  int _emojiPresentationWidth;

  /// Committed sample text.
  String get text => _text;

  /// Cursor position in grapheme indices.
  int get cursor => _editing.cursor;

  /// Active selection range in grapheme indices, or `null` when collapsed.
  ({int start, int end})? get selectionRange => _editing.selectionRange;

  /// Editable grapheme clusters for the sample line.
  List<String> get graphemes => _editing.graphemes;

  /// Active preset index.
  int get presetIndex => _presetIndex;

  /// Active preset.
  UnicodePreset get preset => presets[_presetIndex];

  /// Active East Asian ambiguous width (`1` or `2`).
  int get ambiguousWidth => _ambiguousWidth;

  /// Active emoji presentation width (`1` or `2`).
  int get emojiPresentationWidth => _emojiPresentationWidth;

  /// Measured grapheme breakdown rows for [text].
  List<UnicodeRow> get rows {
    final result = <UnicodeRow>[];
    var index = 0;
    for (final cluster in uni.graphemes(_text)) {
      final width = uni.stringWidth(cluster);
      result.add(
        UnicodeRow(
          index: index,
          cluster: cluster,
          codePoints: cluster.runes.toList(growable: false),
          width: width,
          hint: _hintFor(cluster, width),
        ),
      );
      index++;
    }
    return result;
  }

  /// Total measured width of [text] via Ultraviolet `stringWidth`.
  int get totalWidth => uni.stringWidth(_text);

  /// Number of grapheme clusters in [text].
  int get graphemeCount => uni.graphemes(_text).length;

  /// Number of Unicode scalar values in [text].
  int get codePointCount => _text.runes.length;

  /// Selects preset [index], wrapping around [presets], and resets editing.
  void selectPreset(int index) {
    _presetIndex = ((index % presets.length) + presets.length) % presets.length;
    final sample = presets[_presetIndex].sample;
    _text = sample;
    _editing.setText(sample);
  }

  /// Cycles to the next (or previous) preset sample.
  void cyclePreset({bool reverse = false}) {
    selectPreset(_presetIndex + (reverse ? -1 : 1));
  }

  /// Sets the East Asian ambiguous display width (`1` or `2`) live.
  void setAmbiguousWidth(int width) {
    if (width != 1 && width != 2) return;
    _ambiguousWidth = width;
    uni.setAmbiguousWidth(width);
  }

  /// Toggles `ambiguousWidth` between 1 and 2 and re-measures live.
  void toggleAmbiguousWidth() {
    setAmbiguousWidth(_ambiguousWidth == 2 ? 1 : 2);
  }

  /// Sets the emoji presentation display width (`1` or `2`) live.
  void setEmojiPresentationWidth(int width) {
    if (width != 1 && width != 2) return;
    _emojiPresentationWidth = width;
    uni.setEmojiPresentationWidth(width);
  }

  /// Toggles `emojiPresentationWidth` between 1 and 2 and re-measures live.
  void toggleEmojiPresentationWidth() {
    setEmojiPresentationWidth(_emojiPresentationWidth == 1 ? 2 : 1);
  }

  /// Applies the model's current width toggles to Ultraviolet.
  void applyWidthSettings() {
    uni.setAmbiguousWidth(_ambiguousWidth);
    uni.setEmojiPresentationWidth(_emojiPresentationWidth);
  }

  /// Handles one key event and returns `true` when the app should quit.
  bool handleKey(KeyMsg msg) {
    final key = msg.key;
    if (key.isRelease) return false;
    if (_isCtrlRune(key, 0x63)) return true; // ctrl+c
    if (_isCtrlRune(key, 0x71)) return true; // ctrl+q
    if (key.type == KeyType.escape) return true;
    if (key.type == KeyType.tab) {
      cyclePreset(reverse: key.shift);
      return false;
    }
    if (_isCtrlRune(key, 0x74)) {
      toggleAmbiguousWidth();
      return false;
    }
    if (_isCtrlRune(key, 0x79)) {
      toggleEmojiPresentationWidth();
      return false;
    }
    final context = ModelBehaviorContext(ownerId: 'unicode-demo');
    final result = _editing.onKey(msg, context);
    if (result is Handled) {
      for (final effect in result.effects) {
        if (effect is! Emit) continue;
        final message = effect.message;
        if (message is TextChangedMsg) _text = message.text;
      }
    }
    return false;
  }

  /// Plain-text fallback for non-frame renderers.
  String fallbackText() =>
      'UNICODE INSPECTOR preset ${preset.name} "$_text"\n'
      'graphemes $graphemeCount  codepoints $codePointCount  '
      'width $totalWidth  ambiguousWidth $_ambiguousWidth  '
      'emojiPresentationWidth $_emojiPresentationWidth\n'
      'tab preset, ctrl+t ambiguous, ctrl+y emoji, esc quit';

  /// Paints the inspector into [screen].
  void paint(Screen screen) {
    final bounds = screen.bounds();
    if (bounds.isEmpty) return;
    final rows = this.rows;
    final ox = bounds.minX;
    final oy = bounds.minY;
    final header =
        'UNICODE  preset ${_presetIndex + 1}/${presets.length}:'
        '${preset.name}  g:${rows.length}  cp:${_text.runes.length}  '
        'w:$totalWidth  amb:$_ambiguousWidth  emoji:$_emojiPresentationWidth';
    _writeText(screen, ox, oy, header, _headerStyle, maxX: bounds.maxX);
    if (bounds.height >= 2) {
      _paintSample(screen, bounds, oy + 1);
    }
    if (bounds.height >= 4) {
      final columnsY = oy + 2;
      _writeText(screen, ox, columnsY, '#', _dimStyle, maxX: bounds.maxX);
      _writeText(
        screen,
        ox + 3,
        columnsY,
        'char',
        _dimStyle,
        maxX: bounds.maxX,
      );
      _writeText(screen, ox + 8, columnsY, 'w', _dimStyle, maxX: bounds.maxX);
      _writeText(
        screen,
        ox + 12,
        columnsY,
        'category',
        _dimStyle,
        maxX: bounds.maxX,
      );
      _writeText(
        screen,
        ox + 23,
        columnsY,
        'codepoints',
        _dimStyle,
        maxX: bounds.maxX,
      );
      final footerY = bounds.maxY - 1;
      final rowsTop = oy + 3;
      final available = math.max(0, footerY - rowsTop);
      for (var i = 0; i < rows.length && i < available; i++) {
        _paintRow(screen, bounds, rowsTop + i, rows[i]);
      }
      if (rows.isEmpty && available > 0) {
        _writeText(
          screen,
          ox,
          rowsTop,
          '(empty sample)',
          _dimStyle,
          maxX: bounds.maxX,
        );
      }
    }
    if (bounds.height >= 3) {
      _writeText(
        screen,
        ox,
        bounds.maxY - 1,
        _footerText(bounds.width),
        _footerStyle,
        maxX: bounds.maxX,
      );
    }
  }

  void _paintSample(Screen screen, Rectangle bounds, int y) {
    final ox = bounds.minX;
    var x = _writeText(screen, ox, y, 'text> ', _labelStyle, maxX: bounds.maxX);
    final graphemes = _editing.graphemes;
    final selection = _editing.selectionRange;
    final cursor = _editing.cursor;
    for (var i = 0; i < graphemes.length; i++) {
      final cluster = graphemes[i];
      final cell = Cell.newCell(uni.WidthMethod.grapheme, cluster);
      final width = cell.width;
      if (width <= 0) continue;
      if (x + width > bounds.maxX) break;
      final selected =
          selection != null && i >= selection.start && i < selection.end;
      final isCursor = selection == null && i == cursor;
      final style = selected
          ? _selectionStyle
          : isCursor
          ? _cursorStyle
          : _sampleStyle;
      cell.style = style;
      screen.setCell(x, y, cell);
      x += width;
    }
    final cursorAtEnd =
        (selection == null && cursor >= graphemes.length) || graphemes.isEmpty;
    if (cursorAtEnd && x < bounds.maxX) {
      screen.setCell(x, y, Cell(content: ' ', style: _cursorStyle));
    }
  }

  void _paintRow(Screen screen, Rectangle bounds, int y, UnicodeRow row) {
    final ox = bounds.minX;
    _writeText(
      screen,
      ox,
      y,
      row.index.toString().padLeft(2),
      _dimStyle,
      maxX: ox + 2,
    );
    _writeText(screen, ox + 3, y, row.cluster, _clusterStyle, maxX: ox + 8);
    _writeText(screen, ox + 8, y, 'w=${row.width}', _widthStyle, maxX: ox + 11);
    _writeText(screen, ox + 12, y, row.hint, _hintStyle, maxX: ox + 22);
    _writeText(
      screen,
      ox + 23,
      y,
      row.codePointLabel,
      _codeStyle,
      maxX: bounds.maxX,
    );
  }

  String _hintFor(String cluster, int width) {
    final cps = cluster.runes.toList(growable: false);
    if (cps.isEmpty) return 'empty';
    if (cps.contains(0x200D)) return 'ZWJ';
    if (cps.contains(0x20E3)) return 'keycap';
    if (cps.length >= 2 &&
        _isRegionalIndicator(cps[0]) &&
        _isRegionalIndicator(cps[1])) {
      return 'flag';
    }
    if (cps.any(_isSkinTone)) return 'skin tone';
    if (cps.contains(0xFE0F)) return 'VS16';
    if (cps.contains(0xFE0E)) return 'VS15';
    if (cps.any(_ambiguousProbeRunes.contains)) return 'ambiguous';
    if (cps.length > 1) return width == 0 ? 'zero-width' : 'combining';
    final cp = cps.first;
    if (cp < 0x20 || cp == 0x7F) return 'control';
    if (width == 0) return 'zero-width';
    if (cp >= 0x20 && cp <= 0x7E) return 'ASCII';
    if (_isCjk(cp)) return 'CJK wide';
    if (cp >= 0x1F000) return 'emoji';
    if (width == 2) return 'wide';
    return 'narrow';
  }

  String _footerText(int width) {
    if (width >= 76) {
      return 'tab:preset  ctrl+t:ambiguousWidth=$_ambiguousWidth  '
          'ctrl+y:emojiWidth=$_emojiPresentationWidth  type to edit  esc:quit';
    }
    if (width >= 48) {
      return 'tab:preset  ctrl+t:amb=$_ambiguousWidth  '
          'ctrl+y:emoji=$_emojiPresentationWidth  esc:quit';
    }
    return 'tab  ctrl+t  ctrl+y  esc';
  }
}

const UvStyle _headerStyle = UvStyle(
  fg: UvRgb(140, 230, 255),
  attrs: Attr.bold,
);
const UvStyle _labelStyle = UvStyle(fg: UvRgb(255, 214, 102), attrs: Attr.bold);
const UvStyle _sampleStyle = UvStyle(fg: UvRgb(236, 242, 250));
const UvStyle _cursorStyle = UvStyle(
  fg: UvRgb(18, 22, 28),
  bg: UvRgb(240, 200, 90),
);
const UvStyle _selectionStyle = UvStyle(
  fg: UvRgb(250, 252, 255),
  bg: UvRgb(38, 110, 168),
);
const UvStyle _dimStyle = UvStyle(fg: UvRgb(112, 128, 150));
const UvStyle _clusterStyle = UvStyle(fg: UvRgb(236, 242, 250));
const UvStyle _widthStyle = UvStyle(fg: UvRgb(255, 214, 102), attrs: Attr.bold);
const UvStyle _hintStyle = UvStyle(fg: UvRgb(130, 200, 230));
const UvStyle _codeStyle = UvStyle(fg: UvRgb(160, 178, 200));
const UvStyle _footerStyle = UvStyle(fg: UvRgb(130, 146, 168));

int _writeText(
  Screen screen,
  int x,
  int y,
  String text,
  UvStyle style, {
  required int maxX,
}) {
  var cx = x;
  for (final cluster in uni.graphemes(text)) {
    final cell = Cell.newCell(uni.WidthMethod.grapheme, cluster);
    final width = cell.width;
    if (width <= 0) continue;
    if (cx + width > maxX) break;
    cell.style = style;
    screen.setCell(cx, y, cell);
    cx += width;
  }
  return cx;
}

bool _isRegionalIndicator(int cp) => cp >= 0x1F1E6 && cp <= 0x1F1FF;

bool _isSkinTone(int cp) => cp >= 0x1F3FB && cp <= 0x1F3FF;

bool _isCjk(int cp) =>
    (cp >= 0x3041 && cp <= 0x309F) ||
    (cp >= 0x30A1 && cp <= 0x30FF) ||
    (cp >= 0x4E00 && cp <= 0x9FFF) ||
    (cp >= 0x3400 && cp <= 0x4DBF) ||
    (cp >= 0xAC00 && cp <= 0xD7AF) ||
    (cp >= 0xF900 && cp <= 0xFAFF);

bool _isCtrlRune(Key key, int rune) =>
    key.ctrl &&
    !key.alt &&
    !key.meta &&
    !key.hyper &&
    !key.superKey &&
    key.runes.length == 1 &&
    key.runes.first == rune;
