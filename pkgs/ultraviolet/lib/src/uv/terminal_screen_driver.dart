part of 'terminal_screen.dart';

const int _maxRawTailBytes = 4096;
const int _maxCsiBytes = 128;
const int _maxOscBytes = 256;
const int _maxDiagnosticKinds = 64;
const String _otherDiagnosticsKey = '<other unsupported sequences>';

enum _ParserState {
  ground,
  escape,
  charset,
  csi,
  osc,
  oscEscape,
  string,
  stringEscape,
}

final class _SavedCursor {
  const _SavedCursor({
    required this.x,
    required this.y,
    required this.style,
    required this.wrapPending,
  });

  final int x;
  final int y;
  final TerminalScreenStyle style;
  final bool wrapPending;
}

final class _ScreenState {
  _ScreenState({
    required this.grid,
    required this.cursorX,
    required this.cursorY,
    required this.style,
    required this.wrapPending,
    required this.scrollTop,
    required this.scrollBottom,
    required this.lastPrintedGrapheme,
  });

  List<List<TerminalScreenCell>> grid;
  int cursorX;
  int cursorY;
  TerminalScreenStyle style;
  bool wrapPending;
  int scrollTop;
  int scrollBottom;
  String? lastPrintedGrapheme;
}

/// Narrow virtual terminal screen driver.
///
/// Consumes exact raw output bytes in arrival order, preserving incremental
/// UTF-8, escape-sequence, and scroll state across chunk boundaries. The
/// driver intentionally supports the subset the Artisanal renderer emits:
///
/// - printable text (ASCII and UTF-8 grapheme clusters), CR, LF/VT/FF, BS, HT;
/// - deferred autowrap (DECAWM `?7`) and wide-character cells;
/// - cursor addressing and movement: CUP/HVP (`H`/`f`), CUU/CUD/CUF/CUB
///   (`A`/`B`/`C`/`D`), CNL/CPL (`E`/`F`), CHA (`G`), VPA (`d`), HPR/VPR
///   (`a`/`e`), CHT/CBT (`I`/`Z`), cursor save/restore (`ESC 7`/`ESC 8`,
///   `CSI s`/`CSI u`, `?1048`);
/// - erase: ED (`J` modes 0/1/2/3), EL (`K` modes 0/1/2), ECH (`X`);
/// - SGR styles: reset, bold/dim/italic/blink/rapid blink/reverse/conceal/
///   strike, underline `4`/`4:x`, 16-color, 256-color and 24-bit foreground,
///   background and underline colors, and attribute/color off codes;
/// - editing: insert/delete lines (`L`/`M`), insert/delete characters
///   (`@`/`P`), repeat previous character (`b`);
/// - scrolling: LF/RI/IND at margins, DECSTBM margins (`r`), SU/SD (`S`/`T`);
/// - alternate screen (`?47`, `?1047`, `?1049`) with saved primary cell,
///   cursor, style, wrap, and margin state;
/// - resize retaining top-left contents and clamping the cursor;
/// - recognized-but-ignored controls: BEL/NUL/SO/SI, keypad modes, cursor
///   visibility (`?25`), mouse tracking modes, bracketed paste (`?2004`),
///   focus reporting (`?1004`), synchronized update markers (`?2026`),
///   keyboard-enhancement probes (`CSI >...u`, etc.), device-status and
///   device-attribute queries, OSC 0/1/2 titles, OSC 8 hyperlinks, and other
///   known OSC commands listed in [_finishOsc]. Ignored sequences never
///   render as text.
///
/// Unsupported or malformed sequences are consumed or cancelled, recorded in
/// [TerminalScreenSnapshot.diagnostics] (capped at [_maxDiagnosticKinds] distinct
/// descriptions), and never rendered as text. Incomplete sequences and
/// incomplete UTF-8 byte sequences remain buffered across [feed] calls; a
/// snapshot taken mid-sequence leaves the screen unchanged for those bytes.
final class TerminalScreenDriver {
  /// Creates a blank screen with [columns] x [rows] cells.
  TerminalScreenDriver({required int columns, required int rows})
    : _columns = columns,
      _rows = rows {
    _validateScreenSize(columns: columns, rows: rows);
    _active = _blankScreen(columns, rows);
    _savedCursor = const _SavedCursor(
      x: 0,
      y: 0,
      style: TerminalScreenStyle.none,
      wrapPending: false,
    );
  }

  int _columns;
  int _rows;
  late _ScreenState _active;
  _ScreenState? _savedPrimary;
  late _SavedCursor _savedCursor;
  bool _autoWrap = true;

  _ParserState _parserState = _ParserState.ground;
  final List<int> _csiBytes = <int>[];
  bool _csiOverflow = false;
  final List<int> _oscBytes = <int>[];
  bool _oscOverflow = false;
  String _charsetPrefix = '';
  final StringBuffer _printBuffer = StringBuffer();
  final List<int> _utf8Pending = <int>[];
  int _utf8Expected = 0;

  final Uint8List _rawTailBuffer = Uint8List(_maxRawTailBytes);
  int _rawTailWriteIndex = 0;
  int _rawTailLength = 0;
  final Map<String, int> _diagnostics = <String, int>{};

  /// Current terminal width in character cells.
  int get columns => _columns;

  /// Current terminal height in character cells.
  int get rows => _rows;

  /// Consumes raw output [bytes] in order.
  ///
  /// Parser, UTF-8, and style state persist across calls, so callers may pass
  /// arbitrary chunks, including one byte at a time.
  void feed(List<int> bytes) {
    if (bytes.isEmpty) return;
    for (var i = 0; i < bytes.length; i++) {
      final byte = bytes[i] & 0xFF;
      _recordRawTailByte(byte);
      _consumeByte(byte);
    }
    _flushPrintBuffer();
  }

  /// Resizes the screen to [columns] x [rows].
  ///
  /// Existing content is anchored at the top-left: new cells are blank and
  /// cells outside the new bounds are dropped. A wide character whose
  /// continuation would be cut off is replaced with a blank cell. Scroll
  /// margins reset to the full screen and the cursor is clamped.
  void resize({required int columns, required int rows}) {
    _validateScreenSize(columns: columns, rows: rows);
    if (columns == _columns && rows == _rows) return;
    final oldColumns = _columns;
    final oldRows = _rows;
    _resizeState(_active, oldColumns, oldRows, columns, rows);
    final savedPrimary = _savedPrimary;
    if (savedPrimary != null) {
      _resizeState(savedPrimary, oldColumns, oldRows, columns, rows);
    }
    _columns = columns;
    _rows = rows;
  }

  /// Returns an immutable detached snapshot of the current screen.
  TerminalScreenSnapshot snapshot() {
    final cells = <TerminalScreenCell>[];
    for (final row in _active.grid) {
      cells.addAll(row);
    }
    return TerminalScreenSnapshot._(
      columns: _columns,
      rows: _rows,
      cells: cells,
      diagnostics: Map<String, int>.of(_diagnostics),
      rawOutputTail: _rawTailSnapshot(),
    );
  }

  // --- Parser state machine -------------------------------------------------

  void _consumeByte(int byte) {
    switch (_parserState) {
      case _ParserState.ground:
        _consumeGround(byte);
      case _ParserState.escape:
        _consumeEscape(byte);
      case _ParserState.charset:
        _consumeCharset(byte);
      case _ParserState.csi:
        _consumeCsi(byte);
      case _ParserState.osc:
        _consumeOsc(byte);
      case _ParserState.oscEscape:
        _consumeOscEscape(byte);
      case _ParserState.string:
        _consumeString(byte);
      case _ParserState.stringEscape:
        _consumeStringEscape(byte);
    }
  }

  void _consumeGround(int byte) {
    if (_utf8Expected > 0) {
      _consumeUtf8Byte(byte);
      return;
    }
    if (byte == 0x1B) {
      _flushPrintBuffer();
      _parserState = _ParserState.escape;
      return;
    }
    if (byte < 0x20) {
      _flushPrintBuffer();
      _executeControl(byte);
      return;
    }
    if (byte == 0x7F) {
      _flushPrintBuffer();
      return;
    }
    if (byte < 0x80) {
      _printBuffer.writeCharCode(byte);
      return;
    }
    _consumeUtf8Byte(byte);
  }

  void _executeControl(int byte) {
    switch (byte) {
      case 0x00: // NUL
      case 0x07: // BEL
      case 0x0E: // SO (charset shift, not modeled)
      case 0x0F: // SI
        return;
      case 0x08: // BS
        _active.cursorX = _clampInt(_active.cursorX - 1, 0, _columns - 1);
        _active.wrapPending = false;
        return;
      case 0x09: // HT
        final tabStop = ((_active.cursorX ~/ 8) + 1) * 8;
        _active.cursorX = _clampInt(tabStop, 0, _columns - 1);
        _active.wrapPending = false;
        return;
      case 0x0A: // LF
      case 0x0B: // VT
      case 0x0C: // FF
        _lineFeed();
        return;
      case 0x0D: // CR
        _active.cursorX = 0;
        _active.wrapPending = false;
        return;
      case 0x18: // CAN
      case 0x1A: // SUB
        return;
      default:
        _diagnose(
          'unsupported C0 control 0x${byte.toRadixString(16).padLeft(2, '0')}',
        );
    }
  }

  void _consumeEscape(int byte) {
    if (byte == 0x1B) {
      _diagnose('malformed escape sequence');
      return;
    }
    if (byte == 0x18 || byte == 0x1A) {
      // CAN/SUB abort the escape sequence.
      _parserState = _ParserState.ground;
      return;
    }
    if (byte < 0x20) {
      _executeControl(byte);
      return;
    }
    switch (byte) {
      case 0x5B: // ESC [
        _parserState = _ParserState.csi;
        _csiBytes.clear();
        _csiOverflow = false;
        return;
      case 0x5D: // ESC ]
        _parserState = _ParserState.osc;
        _oscBytes.clear();
        _oscOverflow = false;
        return;
      case 0x50: // ESC P
        _parserState = _ParserState.string;
        _diagnose('unsupported DCS sequence');
        return;
      case 0x58: // ESC X
        _parserState = _ParserState.string;
        _diagnose('unsupported SOS sequence');
        return;
      case 0x5E: // ESC ^
        _parserState = _ParserState.string;
        _diagnose('unsupported PM sequence');
        return;
      case 0x5F: // ESC _
        _parserState = _ParserState.string;
        _diagnose('unsupported APC sequence');
        return;
      case 0x28: // (
      case 0x29: // )
      case 0x2A: // *
      case 0x2B: // +
      case 0x2D: // -
      case 0x2E: // .
      case 0x2F: // /
      case 0x23: // #
      case 0x25: // %
        _charsetPrefix = String.fromCharCode(byte);
        _parserState = _ParserState.charset;
        return;
      case 0x37: // 7 save cursor
        _saveCursor();
        _parserState = _ParserState.ground;
        return;
      case 0x38: // 8 restore cursor
        _restoreCursor();
        _parserState = _ParserState.ground;
        return;
      case 0x4D: // M reverse index
        _reverseIndex();
        _parserState = _ParserState.ground;
        return;
      case 0x44: // D index
        _lineFeed();
        _parserState = _ParserState.ground;
        return;
      case 0x45: // E next line
        _active.cursorX = 0;
        _lineFeed();
        _parserState = _ParserState.ground;
        return;
      case 0x63: // c reset
        _reset();
        _parserState = _ParserState.ground;
        return;
      case 0x3D: // =
      case 0x3E: // >
      case 0x5C: // \ (stray ST)
      case 0x4E: // N single shift
      case 0x4F: // O single shift
      case 0x6E: // n locking shift
      case 0x6F: // o locking shift
        _parserState = _ParserState.ground;
        return;
      default:
        if (byte >= 0x20 && byte <= 0x7E) {
          _diagnose('unsupported ESC ${_escapeByte(byte)}');
          _parserState = _ParserState.ground;
          return;
        }
        _diagnose('malformed escape sequence');
        _parserState = _ParserState.ground;
        if (byte >= 0x80) {
          _consumeGround(byte);
        }
    }
  }

  void _consumeCharset(int byte) {
    final prefix = _charsetPrefix;
    _charsetPrefix = '';
    if (byte == 0x1B) {
      _diagnose('malformed escape sequence');
      _parserState = _ParserState.escape;
      return;
    }
    if (byte < 0x20) {
      _diagnose('malformed escape sequence');
      _parserState = _ParserState.ground;
      _executeControl(byte);
      return;
    }
    _parserState = _ParserState.ground;
    if (byte >= 0x80) {
      _diagnose('malformed escape sequence');
      _consumeGround(byte);
      return;
    }
    final recognized = const <String>{'(', ')', '*', '+', '-', '.', '/', '%'};
    if (!recognized.contains(prefix)) {
      _diagnose('unsupported ESC $prefix${_escapeByte(byte)}');
    }
  }

  void _consumeCsi(int byte) {
    if (byte == 0x1B) {
      _diagnose('malformed CSI');
      _parserState = _ParserState.escape;
      return;
    }
    if (byte == 0x18 || byte == 0x1A) {
      // CAN/SUB abort the CSI sequence.
      _diagnose('malformed CSI');
      _csiBytes.clear();
      _csiOverflow = false;
      _parserState = _ParserState.ground;
      return;
    }
    if (byte < 0x20) {
      _executeControl(byte);
      return;
    }
    if (byte == 0x7F) return;
    if (byte >= 0x80) {
      _diagnose('malformed CSI');
      _parserState = _ParserState.ground;
      _consumeGround(byte);
      return;
    }
    if (byte >= 0x40 && byte <= 0x7E) {
      final body = _csiOverflow ? null : List<int>.of(_csiBytes);
      final overflow = _csiOverflow;
      _csiBytes.clear();
      _csiOverflow = false;
      _parserState = _ParserState.ground;
      if (overflow || body == null) {
        _diagnose('malformed CSI (too long)');
        return;
      }
      _handleCsi(body, byte);
      return;
    }
    // Parameter and intermediate bytes: 0x20..0x3F.
    if (_csiBytes.length < _maxCsiBytes) {
      _csiBytes.add(byte);
    } else {
      _csiOverflow = true;
    }
  }

  void _handleCsi(List<int> bodyBytes, int finalByte) {
    var index = 0;
    String? prefix;
    if (bodyBytes.isNotEmpty) {
      final first = bodyBytes[index];
      if (first >= 0x3C && first <= 0x3F) {
        prefix = String.fromCharCode(first);
        index++;
      }
    }
    final paramBytes = <int>[];
    final intermediateBytes = <int>[];
    var sawIntermediate = false;
    for (; index < bodyBytes.length; index++) {
      final byte = bodyBytes[index];
      if (byte >= 0x20 && byte <= 0x2F) {
        sawIntermediate = true;
        intermediateBytes.add(byte);
      } else if (byte >= 0x30 && byte <= 0x3F) {
        if (sawIntermediate) {
          _diagnose('malformed CSI');
          return;
        }
        paramBytes.add(byte);
      } else {
        _diagnose('malformed CSI');
        return;
      }
    }
    final intermediates = String.fromCharCodes(intermediateBytes);
    final params = _tryParseParams(paramBytes);
    if (params == null) {
      _diagnose('malformed CSI');
      return;
    }

    if (intermediates.isNotEmpty) {
      if (prefix == null && intermediates == '!' && finalByte == 0x70) {
        _softReset();
        return;
      }
      _diagnose('unsupported CSI ${_describeCsi(bodyBytes, finalByte)}');
      return;
    }

    if (prefix != null) {
      switch (prefix) {
        case '?':
          if (finalByte == 0x68 || finalByte == 0x6C) {
            _handlePrivateModes(params, enable: finalByte == 0x68);
            return;
          }
          if (finalByte == 0x63 || // DA
              finalByte == 0x6E || // DSR
              finalByte == 0x75 || // kitty query / restore
              finalByte == 0x70) {
            // DECRQM etc.; recognized query.
            return;
          }
          _diagnose('unsupported CSI ${_describeCsi(bodyBytes, finalByte)}');
          return;
        case '>':
        case '=':
        case '<':
          if (finalByte == 0x63 || // DA2/DA3
              finalByte == 0x75 || // kitty keyboard protocol
              finalByte == 0x71 || // XTVERSION query
              finalByte == 0x6E) {
            return;
          }
          _diagnose('unsupported CSI ${_describeCsi(bodyBytes, finalByte)}');
          return;
        default:
          _diagnose('unsupported CSI ${_describeCsi(bodyBytes, finalByte)}');
          return;
      }
    }

    switch (finalByte) {
      case 0x40: // @ ICH
        _insertChars(_param(params, 0, 1));
      case 0x41: // A CUU
        _cursorUp(_param(params, 0, 1));
      case 0x42: // B CUD
        _cursorDown(_param(params, 0, 1));
      case 0x43: // C CUF
        _cursorForward(_param(params, 0, 1));
      case 0x44: // D CUB
        _cursorBackward(_param(params, 0, 1));
      case 0x45: // E CNL
        _cursorDown(_param(params, 0, 1));
        _active.cursorX = 0;
      case 0x46: // F CPL
        _cursorUp(_param(params, 0, 1));
        _active.cursorX = 0;
      case 0x47: // G CHA
        _active.cursorX = _clampInt(_param(params, 0, 1) - 1, 0, _columns - 1);
        _active.wrapPending = false;
      case 0x48: // H CUP
      case 0x66: // f HVP
        _active.cursorY = _clampInt(_param(params, 0, 1) - 1, 0, _rows - 1);
        _active.cursorX = _clampInt(_param(params, 1, 1) - 1, 0, _columns - 1);
        _active.wrapPending = false;
      case 0x49: // I CHT
        _cursorForwardTab(_param(params, 0, 1));
      case 0x4A: // J ED
        _eraseDisplay(_paramRaw(params, 0));
      case 0x4B: // K EL
        _eraseLine(_paramRaw(params, 0));
      case 0x4C: // L IL
        _insertLines(_param(params, 0, 1));
      case 0x4D: // M DL
        _deleteLines(_param(params, 0, 1));
      case 0x50: // P DCH
        _deleteChars(_param(params, 0, 1));
      case 0x53: // S SU
        _scrollUp(_param(params, 0, 1));
      case 0x54: // T SD
        _scrollDown(_param(params, 0, 1));
      case 0x58: // X ECH
        _eraseChars(_param(params, 0, 1));
      case 0x5A: // Z CBT
        _cursorBackwardTab(_param(params, 0, 1));
      case 0x61: // a HPR
        _cursorForward(_param(params, 0, 1));
      case 0x62: // b REP
        _repeatPrevious(_param(params, 0, 1));
      case 0x64: // d VPA
        _active.cursorY = _clampInt(_param(params, 0, 1) - 1, 0, _rows - 1);
        _active.wrapPending = false;
      case 0x65: // e VPR
        _cursorDown(_param(params, 0, 1));
      case 0x6D: // m SGR
        _selectGraphicRendition(params);
      case 0x72: // r DECSTBM
        _setScrollRegion(_param(params, 0, 1), _param(params, 1, _rows));
      case 0x73: // s SCOSC
        if (params.isEmpty) {
          _saveCursor();
        } else {
          _diagnose('unsupported CSI ${_describeCsi(bodyBytes, finalByte)}');
        }
      case 0x75: // u SCORC
        _restoreCursor();
      case 0x63: // c DA query
      case 0x6E: // n DSR query
        return;
      default:
        _diagnose('unsupported CSI ${_describeCsi(bodyBytes, finalByte)}');
    }
  }

  void _handlePrivateModes(List<List<int>> params, {required bool enable}) {
    if (params.isEmpty) {
      _diagnose('unsupported CSI ?${enable ? 'h' : 'l'}');
      return;
    }
    for (final param in params) {
      if (param.isEmpty) continue;
      final mode = param[0];
      switch (mode) {
        case 1: // application cursor keys
        case 12: // cursor blink
        case 25: // cursor visibility (not part of screen snapshots)
        case 1000: // mouse button tracking
        case 1002: // mouse drag tracking
        case 1003: // mouse any-event tracking
        case 1004: // focus reporting
        case 1005: // UTF-8 mouse coordinates
        case 1006: // SGR mouse coordinates
        case 1015: // urxvt mouse coordinates
        case 2004: // bracketed paste
        case 2026: // synchronized update markers
          break;
        case 7:
          _autoWrap = enable;
        case 47:
        case 1047:
        case 1049:
          _setAlternateScreen(enable);
        case 1048:
          if (enable) {
            _saveCursor();
          } else {
            _restoreCursor();
          }
        default:
          _diagnose('unsupported DEC private mode $mode');
      }
    }
  }

  List<List<int>>? _tryParseParams(List<int> bytes) {
    if (bytes.isEmpty) return const <List<int>>[];
    final tokens = <List<int>>[];
    var subparams = <int>[];
    var value = 0;
    var hasDigit = false;
    void endSubparam() {
      subparams.add(hasDigit ? value : 0);
      value = 0;
      hasDigit = false;
    }

    void endToken() {
      endSubparam();
      tokens.add(subparams);
      subparams = <int>[];
    }

    for (final byte in bytes) {
      if (byte >= 0x30 && byte <= 0x39) {
        hasDigit = true;
        value = value * 10 + (byte - 0x30);
        if (value > 0x7FFFFFFF) value = 0x7FFFFFFF;
      } else if (byte == 0x3A) {
        endSubparam();
      } else if (byte == 0x3B) {
        endToken();
      } else {
        return null;
      }
    }
    endToken();
    return tokens;
  }

  int _param(List<List<int>> params, int index, int fallback) {
    if (index >= params.length || params[index].isEmpty) return fallback;
    final value = params[index][0];
    return value == 0 ? fallback : value;
  }

  int _paramRaw(List<List<int>> params, int index) {
    if (index >= params.length || params[index].isEmpty) return 0;
    return params[index][0];
  }

  // --- OSC / string states --------------------------------------------------

  void _consumeOsc(int byte) {
    if (byte == 0x07) {
      _parserState = _ParserState.ground;
      _finishOsc();
      return;
    }
    if (byte == 0x1B) {
      _parserState = _ParserState.oscEscape;
      return;
    }
    if (_oscBytes.length < _maxOscBytes) {
      _oscBytes.add(byte);
    } else {
      _oscOverflow = true;
    }
  }

  void _consumeOscEscape(int byte) {
    if (byte == 0x5C) {
      _parserState = _ParserState.ground;
      _finishOsc();
      return;
    }
    _finishOsc();
    _parserState = _ParserState.escape;
    _consumeEscape(byte);
  }

  void _finishOsc() {
    final bytes = List<int>.of(_oscBytes);
    final overflow = _oscOverflow;
    _oscBytes.clear();
    _oscOverflow = false;
    if (overflow) {
      _diagnose('unsupported OSC (payload too long)');
      return;
    }
    if (bytes.isEmpty) {
      _diagnose('malformed OSC');
      return;
    }
    final payload = utf8.decode(bytes, allowMalformed: true);
    final semicolon = payload.indexOf(';');
    final command = semicolon < 0 ? payload : payload.substring(0, semicolon);
    const knownOsc = <String>{
      '0', // icon name + title
      '1', // icon name
      '2', // window title
      '4', // color palette query/set
      '7', // current directory
      '8', // hyperlinks (parsed as ignored; cells do not retain links)
      '9', // desktop notifications / progress
      '10', // foreground color query
      '11', // background color query
      '12', // cursor color query
      '52', // clipboard
      '104', // reset color
      '133', // shell integration marks
      '7501', // Artisanal program status records
    };
    if (knownOsc.contains(command)) return;
    _diagnose('unsupported OSC ${_escapeText(command)}');
  }

  void _consumeString(int byte) {
    if (byte == 0x1B) {
      _parserState = _ParserState.stringEscape;
    }
  }

  void _consumeStringEscape(int byte) {
    if (byte == 0x5C) {
      _parserState = _ParserState.ground;
      return;
    }
    _parserState = _ParserState.escape;
    _consumeEscape(byte);
  }

  // --- UTF-8 decoding and printable text ------------------------------------

  void _consumeUtf8Byte(int byte) {
    if (_utf8Expected == 0) {
      if (byte >= 0xC2 && byte <= 0xDF) {
        _utf8Pending
          ..clear()
          ..add(byte);
        _utf8Expected = 2;
        return;
      }
      if (byte >= 0xE0 && byte <= 0xEF) {
        _utf8Pending
          ..clear()
          ..add(byte);
        _utf8Expected = 3;
        return;
      }
      if (byte >= 0xF0 && byte <= 0xF4) {
        _utf8Pending
          ..clear()
          ..add(byte);
        _utf8Expected = 4;
        return;
      }
      _diagnose('malformed UTF-8');
      _printBuffer.write('\uFFFD');
      return;
    }
    if (byte >= 0x80 && byte <= 0xBF) {
      _utf8Pending.add(byte);
      if (_utf8Pending.length == _utf8Expected) {
        final decoded = utf8.decode(_utf8Pending, allowMalformed: true);
        _utf8Pending.clear();
        _utf8Expected = 0;
        if (decoded == '\uFFFD') {
          _diagnose('malformed UTF-8');
        }
        _printBuffer.write(decoded);
      }
      return;
    }
    _utf8Pending.clear();
    _utf8Expected = 0;
    _diagnose('malformed UTF-8');
    _printBuffer.write('\uFFFD');
    if (byte == 0x1B) {
      _flushPrintBuffer();
      _parserState = _ParserState.escape;
      return;
    }
    if (byte < 0x20) {
      _flushPrintBuffer();
      _executeControl(byte);
      return;
    }
    if (byte == 0x7F) {
      _flushPrintBuffer();
      return;
    }
    if (byte < 0x80) {
      _printBuffer.writeCharCode(byte);
      return;
    }
    _consumeUtf8Byte(byte);
  }

  void _flushPrintBuffer() {
    if (_printBuffer.isEmpty) return;
    final text = _printBuffer.toString();
    _printBuffer.clear();
    for (final grapheme in graphemes(text)) {
      final firstRune = grapheme.runes.first;
      if (firstRune < 0x20 || (firstRune >= 0x7F && firstRune < 0xA0)) {
        _diagnose(
          'unsupported control character '
          'U+${firstRune.toRadixString(16).padLeft(4, '0').toUpperCase()}',
        );
        continue;
      }
      var width = stringWidth(grapheme);
      if (width <= 0) {
        _attachZeroWidth(grapheme);
        continue;
      }
      if (width > 2) {
        _diagnose('unsupported grapheme width $width');
        width = 2;
      }
      _printGrapheme(grapheme, width);
    }
  }

  void _printGrapheme(String grapheme, int width) {
    final active = _active;
    if (active.wrapPending) {
      if (_autoWrap) {
        active.cursorX = 0;
        _lineFeed();
      }
      active.wrapPending = false;
    }
    if (width >= 2) {
      if (_columns < 2) {
        _diagnose('wide character does not fit');
        return;
      }
      if (active.cursorX == _columns - 1) {
        if (_autoWrap) {
          active.cursorX = 0;
          _lineFeed();
        } else {
          _diagnose('wide character does not fit');
          return;
        }
      }
    }
    active.cursorX = _clampInt(active.cursorX, 0, _columns - 1);
    final x = active.cursorX;
    final y = active.cursorY;
    final style = active.style;
    final row = active.grid[y];
    _clearWideOverlap(x, y);
    if (width >= 2) {
      _clearWideOverlap(x + 1, y);
    }
    row[x] = TerminalScreenCell(char: grapheme, width: width, style: style);
    if (width >= 2) {
      row[x + 1] = TerminalScreenCell(char: '', width: 0, style: style);
    }
    active.lastPrintedGrapheme = grapheme;
    if (width >= 2) {
      final next = x + 2;
      if (next >= _columns) {
        active.cursorX = _columns - 1;
        active.wrapPending = _autoWrap;
      } else {
        active.cursorX = next;
      }
    } else if (x == _columns - 1) {
      active.cursorX = x;
      active.wrapPending = _autoWrap;
    } else {
      active.cursorX = x + 1;
    }
  }

  void _clearWideOverlap(int x, int y) {
    if (x < 0 || x >= _columns) return;
    final row = _active.grid[y];
    final cell = row[x];
    if (cell.width == 0 && x > 0 && row[x - 1].width == 2) {
      row[x - 1] = TerminalScreenCell.blank;
    }
    if (cell.width == 2 && x + 1 < _columns) {
      row[x + 1] = TerminalScreenCell.blank;
    }
  }

  void _attachZeroWidth(String grapheme) {
    final active = _active;
    var x = active.cursorX;
    if (active.wrapPending) {
      x = active.cursorX;
    } else {
      x = active.cursorX - 1;
    }
    if (x < 0) {
      _diagnose('combining mark without base cell');
      return;
    }
    x = _clampInt(x, 0, _columns - 1);
    final row = active.grid[active.cursorY];
    while (x > 0 && row[x].width == 0) {
      x--;
    }
    final cell = row[x];
    if (cell.char.isEmpty) {
      _diagnose('combining mark without base cell');
      return;
    }
    row[x] = TerminalScreenCell(
      char: cell.char + grapheme,
      width: cell.width,
      style: cell.style,
    );
    active.lastPrintedGrapheme = row[x].char;
  }

  // --- Cursor, erase, scroll ------------------------------------------------

  void _cursorUp(int count) {
    _active.cursorY = _clampInt(_active.cursorY - count, 0, _rows - 1);
    _active.wrapPending = false;
  }

  void _cursorDown(int count) {
    _active.cursorY = _clampInt(_active.cursorY + count, 0, _rows - 1);
    _active.wrapPending = false;
  }

  void _cursorForward(int count) {
    _active.cursorX = _clampInt(_active.cursorX + count, 0, _columns - 1);
    _active.wrapPending = false;
  }

  void _cursorBackward(int count) {
    _active.cursorX = _clampInt(_active.cursorX - count, 0, _columns - 1);
    _active.wrapPending = false;
  }

  void _cursorForwardTab(int count) {
    var x = _active.cursorX;
    for (var i = 0; i < count; i++) {
      x = ((x ~/ 8) + 1) * 8;
      if (x >= _columns) {
        x = _columns - 1;
        break;
      }
    }
    _active.cursorX = x;
    _active.wrapPending = false;
  }

  void _cursorBackwardTab(int count) {
    var x = _active.cursorX;
    for (var i = 0; i < count; i++) {
      x = ((x - 1) ~/ 8) * 8;
      if (x < 0) {
        x = 0;
        break;
      }
    }
    _active.cursorX = x;
    _active.wrapPending = false;
  }

  void _saveCursor() {
    _savedCursor = _SavedCursor(
      x: _active.cursorX,
      y: _active.cursorY,
      style: _active.style,
      wrapPending: _active.wrapPending,
    );
  }

  void _restoreCursor() {
    _active.cursorX = _clampInt(_savedCursor.x, 0, _columns - 1);
    _active.cursorY = _clampInt(_savedCursor.y, 0, _rows - 1);
    _active.style = _savedCursor.style;
    _active.wrapPending = _savedCursor.wrapPending;
  }

  void _lineFeed() {
    final active = _active;
    active.wrapPending = false;
    if (active.cursorY == active.scrollBottom) {
      _scrollUp(1);
    } else if (active.cursorY < _rows - 1) {
      active.cursorY++;
    }
  }

  void _reverseIndex() {
    final active = _active;
    active.wrapPending = false;
    if (active.cursorY == active.scrollTop) {
      _scrollDown(1);
    } else if (active.cursorY > 0) {
      active.cursorY--;
    }
  }

  void _setScrollRegion(int top, int bottom) {
    final newTop = _clampInt(top - 1, 0, _rows - 1);
    final newBottom = _clampInt(bottom - 1, 0, _rows - 1);
    if (newTop >= newBottom) {
      return;
    }
    _active.scrollTop = newTop;
    _active.scrollBottom = newBottom;
    _active.cursorX = 0;
    _active.cursorY = 0;
    _active.wrapPending = false;
  }

  void _scrollUp(int count) {
    final active = _active;
    final top = active.scrollTop;
    final bottom = active.scrollBottom;
    final height = bottom - top + 1;
    if (height <= 0) return;
    final n = _clampInt(count, 1, height);
    final blankRow = List<TerminalScreenCell>.filled(
      _columns,
      _blankCellForStyle(),
      growable: true,
    );
    for (var i = 0; i < n; i++) {
      active.grid.removeAt(top);
      active.grid.insert(bottom, List<TerminalScreenCell>.of(blankRow));
    }
  }

  void _scrollDown(int count) {
    final active = _active;
    final top = active.scrollTop;
    final bottom = active.scrollBottom;
    final height = bottom - top + 1;
    if (height <= 0) return;
    final n = _clampInt(count, 1, height);
    final blankRow = List<TerminalScreenCell>.filled(
      _columns,
      _blankCellForStyle(),
      growable: true,
    );
    for (var i = 0; i < n; i++) {
      active.grid.removeAt(bottom);
      active.grid.insert(top, List<TerminalScreenCell>.of(blankRow));
    }
  }

  void _insertLines(int count) {
    final active = _active;
    final top = active.scrollTop;
    final bottom = active.scrollBottom;
    if (active.cursorY < top || active.cursorY > bottom) return;
    final n = _clampInt(count, 1, bottom - active.cursorY + 1);
    final blankRow = List<TerminalScreenCell>.filled(
      _columns,
      _blankCellForStyle(),
      growable: true,
    );
    for (var i = 0; i < n; i++) {
      active.grid.removeAt(bottom);
      active.grid.insert(active.cursorY, List<TerminalScreenCell>.of(blankRow));
    }
    active.wrapPending = false;
  }

  void _deleteLines(int count) {
    final active = _active;
    final top = active.scrollTop;
    final bottom = active.scrollBottom;
    if (active.cursorY < top || active.cursorY > bottom) return;
    final n = _clampInt(count, 1, bottom - active.cursorY + 1);
    final blankRow = List<TerminalScreenCell>.filled(
      _columns,
      _blankCellForStyle(),
      growable: true,
    );
    for (var i = 0; i < n; i++) {
      active.grid.removeAt(active.cursorY);
      active.grid.insert(bottom, List<TerminalScreenCell>.of(blankRow));
    }
    active.wrapPending = false;
  }

  void _insertChars(int count) {
    final active = _active;
    final n = _clampInt(count, 1, _columns - active.cursorX);
    final row = active.grid[active.cursorY];
    final blank = _blankCellForStyle();
    row.insertAll(active.cursorX, List<TerminalScreenCell>.filled(n, blank));
    row.removeRange(_columns, row.length);
    _normalizeRow(row);
    active.wrapPending = false;
  }

  void _deleteChars(int count) {
    final active = _active;
    final n = _clampInt(count, 1, _columns - active.cursorX);
    final row = active.grid[active.cursorY];
    row.removeRange(active.cursorX, active.cursorX + n);
    row.addAll(List<TerminalScreenCell>.filled(n, _blankCellForStyle()));
    _normalizeRow(row);
    active.wrapPending = false;
  }

  void _eraseChars(int count) {
    final active = _active;
    final start = active.cursorX;
    final end = _clampInt(start + count, start, _columns);
    _eraseRowRange(active.cursorY, start, end);
    active.wrapPending = false;
  }

  void _normalizeRow(List<TerminalScreenCell> row) {
    for (var x = 0; x < row.length; x++) {
      final cell = row[x];
      if (cell.width == 2) {
        if (x + 1 >= row.length || row[x + 1].width != 0) {
          row[x] = TerminalScreenCell.blank;
        }
      } else if (cell.width == 0) {
        if (x == 0 || row[x - 1].width != 2) {
          row[x] = TerminalScreenCell.blank;
        }
      }
    }
  }

  void _eraseDisplay(int mode) {
    final active = _active;
    active.wrapPending = false;
    switch (mode) {
      case 0:
        _eraseRowRange(active.cursorY, active.cursorX, _columns);
        for (var y = active.cursorY + 1; y < _rows; y++) {
          _clearRow(y);
        }
      case 1:
        for (var y = 0; y < active.cursorY; y++) {
          _clearRow(y);
        }
        _eraseRowRange(active.cursorY, 0, active.cursorX + 1);
      case 2:
      case 3:
        for (var y = 0; y < _rows; y++) {
          _clearRow(y);
        }
      default:
        _diagnose('unsupported ED mode $mode');
    }
  }

  void _eraseLine(int mode) {
    final active = _active;
    active.wrapPending = false;
    switch (mode) {
      case 0:
        _eraseRowRange(active.cursorY, active.cursorX, _columns);
      case 1:
        _eraseRowRange(active.cursorY, 0, active.cursorX + 1);
      case 2:
        _clearRow(active.cursorY);
      default:
        _diagnose('unsupported EL mode $mode');
    }
  }

  void _clearRow(int y) {
    final blank = _blankCellForStyle();
    final row = _active.grid[y];
    for (var x = 0; x < _columns; x++) {
      row[x] = blank;
    }
  }

  void _eraseRowRange(int y, int start, int end) {
    final blank = _blankCellForStyle();
    final row = _active.grid[y];
    final from = _clampInt(start, 0, _columns);
    final to = _clampInt(end, 0, _columns);
    for (var x = from; x < to; x++) {
      final cell = row[x];
      if (cell.width == 2 && x + 1 < _columns) {
        row[x + 1] = blank;
      } else if (cell.width == 0 && x > 0 && row[x - 1].width == 2) {
        row[x - 1] = blank;
      }
      row[x] = blank;
    }
  }

  TerminalScreenCell _blankCellForStyle() {
    final background = _active.style.background;
    if (background == null) return TerminalScreenCell.blank;
    return TerminalScreenCell(
      char: ' ',
      width: 1,
      style: TerminalScreenStyle(background: background),
    );
  }

  void _repeatPrevious(int count) {
    final previous = _active.lastPrintedGrapheme;
    if (previous == null) return;
    final width = stringWidth(previous) <= 0 ? 1 : stringWidth(previous);
    final n = _clampInt(count, 1, _columns * _rows);
    for (var i = 0; i < n; i++) {
      _printGrapheme(previous, width > 2 ? 2 : width);
    }
  }

  // --- SGR ------------------------------------------------------------------

  void _selectGraphicRendition(List<List<int>> params) {
    final tokens = params.isEmpty
        ? const <List<int>>[
            <int>[0],
          ]
        : params;
    var i = 0;
    while (i < tokens.length) {
      final sub = tokens[i];
      if (sub.isEmpty) {
        i++;
        continue;
      }
      final code = sub[0];
      switch (code) {
        case 0:
          _setStyle(TerminalScreenStyle.none);
        case 1:
          _setStyle(_styleWith(bold: true));
        case 2:
          _setStyle(_styleWith(dim: true));
        case 3:
          _setStyle(_styleWith(italic: true));
        case 4:
          final underline = sub.length > 1
              ? _underlineFromCode(sub[1])
              : TerminalUnderlineStyle.single;
          _setStyle(_styleWith(underline: underline));
        case 5:
          _setStyle(_styleWith(blink: true));
        case 6:
          _setStyle(_styleWith(rapidBlink: true));
        case 7:
          _setStyle(_styleWith(reverse: true));
        case 8:
          _setStyle(_styleWith(hidden: true));
        case 9:
          _setStyle(_styleWith(strikethrough: true));
        case 21:
          _setStyle(_styleWith(underline: TerminalUnderlineStyle.double));
        case 22:
          _setStyle(_styleWith(bold: false, dim: false));
        case 23:
          _setStyle(_styleWith(italic: false));
        case 24:
          _setStyle(_styleWith(underline: TerminalUnderlineStyle.none));
        case 25:
          _setStyle(_styleWith(blink: false, rapidBlink: false));
        case 27:
          _setStyle(_styleWith(reverse: false));
        case 28:
          _setStyle(_styleWith(hidden: false));
        case 29:
          _setStyle(_styleWith(strikethrough: false));
        case 30:
        case 31:
        case 32:
        case 33:
        case 34:
        case 35:
        case 36:
        case 37:
          _setStyle(_styleWith(foreground: TerminalBasicColor(code - 30)));
        case 39:
          _setStyle(_styleWith(foreground: null));
        case 40:
        case 41:
        case 42:
        case 43:
        case 44:
        case 45:
        case 46:
        case 47:
          _setStyle(_styleWith(background: TerminalBasicColor(code - 40)));
        case 49:
          _setStyle(_styleWith(background: null));
        case 59:
          _setStyle(_styleWith(underlineColor: null));
        case 90:
        case 91:
        case 92:
        case 93:
        case 94:
        case 95:
        case 96:
        case 97:
          _setStyle(
            _styleWith(foreground: TerminalBasicColor(code - 90, bright: true)),
          );
        case 100:
        case 101:
        case 102:
        case 103:
        case 104:
        case 105:
        case 106:
        case 107:
          _setStyle(
            _styleWith(background: TerminalBasicColor(code - 100, bright: true)),
          );
        case 38:
        case 48:
        case 58:
          final parsed = _parseExtendedColor(tokens, i, sub);
          if (parsed == null) {
            _diagnose('malformed SGR color');
            return;
          }
          i = parsed.nextIndex;
          final color = parsed.color;
          if (code == 38) {
            _setStyle(_styleWith(foreground: color));
          } else if (code == 48) {
            _setStyle(_styleWith(background: color));
          } else {
            _setStyle(_styleWith(underlineColor: color));
          }
        default:
          _diagnose('unsupported SGR $code');
      }
      i++;
    }
  }

  ({TerminalScreenColor color, int nextIndex})? _parseExtendedColor(
    List<List<int>> tokens,
    int tokenIndex,
    List<int> sub,
  ) {
    if (sub.length > 1) {
      final kind = sub[1];
      if (kind == 5) {
        if (sub.length < 3) return null;
        return (
          color: TerminalIndexedColor(_clampInt(sub[2], 0, 255)),
          nextIndex: tokenIndex,
        );
      }
      if (kind == 2) {
        if (sub.length >= 6) {
          return (
            color: TerminalRgbColor(
              _clampInt(sub[3], 0, 255),
              _clampInt(sub[4], 0, 255),
              _clampInt(sub[5], 0, 255),
            ),
            nextIndex: tokenIndex,
          );
        }
        if (sub.length == 5) {
          return (
            color: TerminalRgbColor(
              _clampInt(sub[2], 0, 255),
              _clampInt(sub[3], 0, 255),
              _clampInt(sub[4], 0, 255),
            ),
            nextIndex: tokenIndex,
          );
        }
        return null;
      }
      return null;
    }
    if (tokenIndex + 1 >= tokens.length) return null;
    final kind = tokens[tokenIndex + 1].isEmpty
        ? -1
        : tokens[tokenIndex + 1][0];
    if (kind == 5) {
      if (tokenIndex + 2 >= tokens.length) return null;
      final index = tokens[tokenIndex + 2].isEmpty
          ? 0
          : tokens[tokenIndex + 2][0];
      return (
        color: TerminalIndexedColor(_clampInt(index, 0, 255)),
        nextIndex: tokenIndex + 2,
      );
    }
    if (kind == 2) {
      if (tokenIndex + 4 >= tokens.length) return null;
      int channel(int offset) {
        final token = tokens[tokenIndex + offset];
        return token.isEmpty ? 0 : token[0];
      }

      return (
        color: TerminalRgbColor(
          _clampInt(channel(2), 0, 255),
          _clampInt(channel(3), 0, 255),
          _clampInt(channel(4), 0, 255),
        ),
        nextIndex: tokenIndex + 4,
      );
    }
    return null;
  }

  TerminalUnderlineStyle _underlineFromCode(int code) {
    return switch (code) {
      0 => TerminalUnderlineStyle.none,
      1 => TerminalUnderlineStyle.single,
      2 => TerminalUnderlineStyle.double,
      3 => TerminalUnderlineStyle.curly,
      4 => TerminalUnderlineStyle.dotted,
      5 => TerminalUnderlineStyle.dashed,
      _ => TerminalUnderlineStyle.single,
    };
  }

  TerminalScreenStyle _styleWith({
    Object? foreground = _unset,
    Object? background = _unset,
    Object? underlineColor = _unset,
    TerminalUnderlineStyle? underline,
    bool? bold,
    bool? dim,
    bool? italic,
    bool? blink,
    bool? rapidBlink,
    bool? reverse,
    bool? hidden,
    bool? strikethrough,
  }) {
    final current = _active.style;
    return TerminalScreenStyle(
      foreground: identical(foreground, _unset)
          ? current.foreground
          : foreground as TerminalScreenColor?,
      background: identical(background, _unset)
          ? current.background
          : background as TerminalScreenColor?,
      underlineColor: identical(underlineColor, _unset)
          ? current.underlineColor
          : underlineColor as TerminalScreenColor?,
      underline: underline ?? current.underline,
      bold: bold ?? current.bold,
      dim: dim ?? current.dim,
      italic: italic ?? current.italic,
      blink: blink ?? current.blink,
      rapidBlink: rapidBlink ?? current.rapidBlink,
      reverse: reverse ?? current.reverse,
      hidden: hidden ?? current.hidden,
      strikethrough: strikethrough ?? current.strikethrough,
    );
  }

  void _setStyle(TerminalScreenStyle style) {
    _active.style = style;
  }

  // --- Resize, alternate screen, reset --------------------------------------

  void _resizeState(
    _ScreenState state,
    int oldColumns,
    int oldRows,
    int newColumns,
    int newRows,
  ) {
    final newGrid = <List<TerminalScreenCell>>[];
    for (var y = 0; y < newRows; y++) {
      final row = List<TerminalScreenCell>.filled(
        newColumns,
        TerminalScreenCell.blank,
        growable: true,
      );
      if (y < oldRows) {
        final oldRow = state.grid[y];
        final limit = newColumns < oldColumns ? newColumns : oldColumns;
        for (var x = 0; x < limit; x++) {
          row[x] = oldRow[x];
        }
        if (limit > 0 && row[limit - 1].width == 2) {
          row[limit - 1] = TerminalScreenCell.blank;
        }
        _normalizeRow(row);
      }
      newGrid.add(row);
    }
    state.grid = newGrid;
    state.cursorX = _clampInt(state.cursorX, 0, newColumns - 1);
    state.cursorY = _clampInt(state.cursorY, 0, newRows - 1);
    state.scrollTop = 0;
    state.scrollBottom = newRows - 1;
    state.wrapPending = false;
  }

  void _setAlternateScreen(bool enable) {
    if (enable) {
      if (_savedPrimary != null) return;
      _savedPrimary = _active;
      _active = _blankScreen(_columns, _rows);
      return;
    }
    final primary = _savedPrimary;
    if (primary == null) return;
    _savedPrimary = null;
    primary.cursorX = _clampInt(primary.cursorX, 0, _columns - 1);
    primary.cursorY = _clampInt(primary.cursorY, 0, _rows - 1);
    primary.wrapPending = false;
    _active = primary;
  }

  void _softReset() {
    _active.style = TerminalScreenStyle.none;
    _active.wrapPending = false;
    _active.scrollTop = 0;
    _active.scrollBottom = _rows - 1;
    _autoWrap = true;
  }

  void _reset() {
    _active = _blankScreen(_columns, _rows);
    _savedPrimary = null;
    _savedCursor = const _SavedCursor(
      x: 0,
      y: 0,
      style: TerminalScreenStyle.none,
      wrapPending: false,
    );
    _autoWrap = true;
  }

  // --- Helpers --------------------------------------------------------------

  _ScreenState _blankScreen(int columns, int rows) {
    return _ScreenState(
      grid: List.generate(
        rows,
        (_) => List<TerminalScreenCell>.filled(
          columns,
          TerminalScreenCell.blank,
          growable: true,
        ),
      ),
      cursorX: 0,
      cursorY: 0,
      style: TerminalScreenStyle.none,
      wrapPending: false,
      scrollTop: 0,
      scrollBottom: rows - 1,
      lastPrintedGrapheme: null,
    );
  }

  void _recordRawTailByte(int byte) {
    _rawTailBuffer[_rawTailWriteIndex] = byte;
    _rawTailWriteIndex = (_rawTailWriteIndex + 1) % _maxRawTailBytes;
    if (_rawTailLength < _maxRawTailBytes) {
      _rawTailLength++;
    }
  }

  List<int> _rawTailSnapshot() {
    if (_rawTailLength == 0) return const <int>[];
    final output = <int>[];
    final start = _rawTailLength == _maxRawTailBytes ? _rawTailWriteIndex : 0;
    for (var i = 0; i < _rawTailLength; i++) {
      output.add(_rawTailBuffer[(start + i) % _maxRawTailBytes]);
    }
    return output;
  }

  void _diagnose(String description) {
    if (_diagnostics.length >= _maxDiagnosticKinds &&
        !_diagnostics.containsKey(description)) {
      _diagnostics[_otherDiagnosticsKey] =
          (_diagnostics[_otherDiagnosticsKey] ?? 0) + 1;
      return;
    }
    _diagnostics[description] = (_diagnostics[description] ?? 0) + 1;
  }

  String _describeCsi(List<int> bodyBytes, int finalByte) {
    final buffer = StringBuffer();
    for (final byte in bodyBytes) {
      buffer.write(_escapeByte(byte));
    }
    buffer.write(_escapeByte(finalByte));
    return buffer.toString();
  }

  String _escapeByte(int byte) {
    if (byte == 0x1B) return r'\x1b';
    if (byte == 0x07) return r'\x07';
    if (byte == 0x0D) return r'\r';
    if (byte == 0x0A) return r'\n';
    if (byte == 0x09) return r'\t';
    if (byte >= 0x20 && byte <= 0x7E) {
      if (byte == 0x5C) return r'\\';
      return String.fromCharCode(byte);
    }
    return '\\x${byte.toRadixString(16).padLeft(2, '0')}';
  }

  String _escapeText(String text) {
    final buffer = StringBuffer();
    for (final rune in text.runes) {
      if (rune >= 0x20 && rune <= 0x7E) {
        if (rune == 0x5C) {
          buffer.write(r'\\');
        } else {
          buffer.writeCharCode(rune);
        }
      } else if (rune == 0x1B) {
        buffer.write(r'\x1b');
      } else {
        buffer.write('\\u${rune.toRadixString(16).padLeft(4, '0')}');
      }
    }
    return buffer.toString();
  }

  static int _clampInt(int value, int min, int max) {
    if (value < min) return min;
    if (value > max) return max;
    return value;
  }
}

const Object _unset = Object();

void _validateScreenSize({required int columns, required int rows}) {
  if (columns <= 0) {
    throw RangeError.range(columns, 1, null, 'columns');
  }
  if (rows <= 0) {
    throw RangeError.range(rows, 1, null, 'rows');
  }
}
