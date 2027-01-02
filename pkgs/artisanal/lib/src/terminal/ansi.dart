library;

import 'package:ultraviolet/ultraviolet.dart' as uv show Ansi;

/// Unified ANSI escape sequence constants and utilities.
///
/// This module provides a single source of truth for all ANSI escape sequences
/// used throughout the artisanal package, including both static components
/// and the TUI runtime.
///
/// {@category Terminal}
///
/// {@macro artisanal_terminal_ansi_sequences}
///
/// ```dart
/// import 'package:artisanal/terminal.dart';
///
/// // Use constants
/// stdout.write(Ansi.cursorHide);
/// stdout.write(Ansi.clearScreen);
/// ```
abstract final class Ansi {
  /// Non-breaking space (NBSP, U+00A0).
  ///
  static const nbsp = '\u00A0';

  /// Default tab width used by our string renderers when expanding `\t`.
  ///
  static const defaultTabWidth = 4;

  /// Expands tab characters (`\t`) to spaces.
  ///
  /// Semantics:
  /// - `tabWidth == -1`: do not expand tabs
  /// - `tabWidth == 0`: remove tabs
  /// - otherwise: replace each tab with `tabWidth` spaces
  static String expandTabs(String text, {int tabWidth = defaultTabWidth}) {
    if (tabWidth == -1) return text;
    if (!text.contains('\t')) return text;
    if (tabWidth == 0) return text.replaceAll('\t', '');
    return text.replaceAll('\t', ' ' * tabWidth);
  }

  /// If [text] contains an ANSI escape sequence starting at [index], returns
  /// the index immediately after the sequence; otherwise returns [index].
  ///
  /// This is intentionally *byte-ish* (ASCII) parsing for terminal control
  /// sequences and is independent of Unicode/grapheme helpers.
  ///
  /// Supported:
  /// - CSI: `ESC [ ... <final>`
  /// - OSC: `ESC ] ... (BEL|ST)`
  /// - DCS/APC/PM/SOS: `ESC P|_|^|X ... (BEL|ST)`
  /// - 2-byte ESC sequences (fallback)
  static int consumeEscapeSequence(String text, int index) =>
      uv.Ansi.consumeEscapeSequence(text, index);

  /// Request primary device attributes (DA1).
  ///
  /// Terminal responds with `ESC [ ? <attrs> c`.
  ///
  static const requestPrimaryDeviceAttributes = '\x1b[c';

  /// Request secondary device attributes (DA2).
  ///
  /// Terminal responds with `ESC [ > <attrs> c`.
  static const requestSecondaryDeviceAttributes = '\x1b[>c';

  /// Request tertiary device attributes (DA3).
  ///
  /// Terminal responds with `DCS ! | <text> ST`.
  static const requestTertiaryDeviceAttributes = '\x1b[=c';

  /// Request xterm name and version (XTVERSION).
  ///
  /// Terminal responds with `DCS > | <text> ST`.
  static const requestTerminalVersion = '\x1b[>0q';

  /// Requests termcap/terminfo capability strings (XTGETTCAP).
  ///
  /// Terminal responds with `DCS 1 + r ... ST` for valid requests.
  static String requestTermcapStrings(Iterable<String> names) {
    final encoded = names.map(_encodeHexBytes).join(';');
    return '\x1bP+q$encoded\x1b\\';
  }

  /// Requests the terminal foreground color (OSC 10).
  ///
  /// Terminal responds with `ESC ] 10 ; <color> (BEL|ST)`.
  static const requestForegroundColor = '\x1b]10;?\x07';

  /// Requests the terminal background color (OSC 11).
  ///
  /// Terminal responds with `ESC ] 11 ; <color> (BEL|ST)`.
  static const requestBackgroundColor = '\x1b]11;?\x07';

  /// Requests the terminal cursor color (OSC 12).
  ///
  /// Terminal responds with `ESC ] 12 ; <color> (BEL|ST)`.
  static const requestCursorColor = '\x1b]12;?\x07';

  /// Requests the terminal light/dark color-scheme preference.
  ///
  /// Terminal responds with `CSI ? 997 ; <n> n`.
  static const requestColorScheme = '\x1b[?996n';

  /// Requests the xterm ModifyOtherKeys mode.
  ///
  /// Terminals respond with `CSI > 4 ; <mode> m`.
  static const requestModifyOtherKeys = '\x1b[?4m';

  // ─────────────────────────────────────────────────────────────────────────────
  // Escape Sequences
  // ─────────────────────────────────────────────────────────────────────────────

  /// The escape character (ESC, 0x1B).
  static const escape = '\x1b';

  /// The Control Sequence Introducer (ESC [).
  static const csi = '\x1b[';

  /// The Operating System Command introducer (ESC ]).
  static const osc = '\x1b]';

  /// The Application Program Command introducer (ESC _).
  static const apc = '\x1b_';

  /// The String Terminator (ESC \).
  static const st = '\x1b\\';

  /// The Bell character (BEL, 0x07).
  static const bel = '\x07';

  // ─────────────────────────────────────────────────────────────────────────────
  // Cursor Visibility
  // ─────────────────────────────────────────────────────────────────────────────

  /// Hides the cursor.
  static const cursorHide = '\x1b[?25l';

  /// Shows the cursor.
  static const cursorShow = '\x1b[?25h';

  /// Saves the current cursor position (ANSI.SYS).
  static const cursorSave = '\x1b[s';

  /// Restores the previously saved cursor position (ANSI.SYS).
  static const cursorRestore = '\x1b[u';

  /// Saves cursor position (DEC private mode).
  static const cursorSaveDec = '\x1b7';

  /// Restores cursor position (DEC private mode).
  static const cursorRestoreDec = '\x1b8';

  // ─────────────────────────────────────────────────────────────────────────────
  // Cursor Movement - Constants
  // ─────────────────────────────────────────────────────────────────────────────

  /// Moves cursor up one line.
  static const cursorUp = '\x1b[A';

  /// Moves cursor down one line.
  static const cursorDown = '\x1b[B';

  /// Moves cursor right one column.
  static const cursorRight = '\x1b[C';

  /// Moves cursor left one column.
  static const cursorLeft = '\x1b[D';

  /// Moves cursor to home position (1, 1).
  static const cursorHome = '\x1b[H';

  /// Moves cursor to beginning of next line.
  static const cursorNextLine = '\x1b[E';

  /// Moves cursor to beginning of previous line.
  static const cursorPrevLine = '\x1b[F';

  // ─────────────────────────────────────────────────────────────────────────────
  // Cursor Movement - Functions
  // ─────────────────────────────────────────────────────────────────────────────

  /// Moves cursor up by [n] lines.
  static String cursorUpBy(int n) => '\x1b[${n}A';

  /// Moves cursor down by [n] lines.
  static String cursorDownBy(int n) => '\x1b[${n}B';

  /// Moves cursor right by [n] columns.
  static String cursorRightBy(int n) => '\x1b[${n}C';

  /// Moves cursor left by [n] columns.
  static String cursorLeftBy(int n) => '\x1b[${n}D';

  /// Moves cursor to beginning of line [n] lines down.
  static String cursorNextLineBy(int n) => '\x1b[${n}E';

  /// Moves cursor to beginning of line [n] lines up.
  static String cursorPrevLineBy(int n) => '\x1b[${n}F';

  static String _encodeHexBytes(String text) => text.codeUnits
      .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
      .join();

  /// Moves cursor to column [n] (1-based).
  static String cursorToColumn(int n) => '\x1b[${n}G';

  /// Moves cursor to [row] and [col] (1-based).
  static String cursorTo(int row, int col) => '\x1b[$row;${col}H';

  /// Alias for [cursorTo] using 'f' terminator.
  static String cursorPosition(int row, int col) => '\x1b[$row;${col}f';

  // ─────────────────────────────────────────────────────────────────────────────
  // Screen Clearing
  // ─────────────────────────────────────────────────────────────────────────────

  /// Clears the entire screen.
  static const clearScreen = '\x1b[2J';

  /// Clears from cursor to end of screen.
  static const clearScreenToEnd = '\x1b[J';

  /// Clears from cursor to end of screen (explicit mode).
  static const clearScreenToEndExplicit = '\x1b[0J';

  /// Clears from cursor to beginning of screen.
  static const clearScreenToStart = '\x1b[1J';

  /// Clears entire screen and scrollback buffer.
  static const clearScreenAndScrollback = '\x1b[3J';

  // ─────────────────────────────────────────────────────────────────────────────
  // Line Clearing
  // ─────────────────────────────────────────────────────────────────────────────

  /// Clears the entire current line.
  static const clearLine = '\x1b[2K';

  /// Clears from cursor to end of line.
  static const clearLineToEnd = '\x1b[K';

  /// Clears from cursor to end of line (explicit mode).
  static const clearLineToEndExplicit = '\x1b[0K';

  /// Clears from cursor to beginning of line.
  static const clearLineToStart = '\x1b[1K';

  // ─────────────────────────────────────────────────────────────────────────────
  // Scrolling
  // ─────────────────────────────────────────────────────────────────────────────

  /// Scrolls screen up by one line.
  static const scrollUp = '\x1b[S';

  /// Scrolls screen down by one line.
  static const scrollDown = '\x1b[T';

  /// Scrolls screen up by [n] lines.
  static String scrollUpBy(int n) => '\x1b[${n}S';

  /// Scrolls screen down by [n] lines.
  static String scrollDownBy(int n) => '\x1b[${n}T';

  /// Sets the vertical scrolling region using DECSTBM.
  ///
  /// [top] and [bottom] are 1-based terminal rows. While a scroll region is
  /// active, line feeds at the bottom margin scroll only that region, leaving
  /// rows outside the margins untouched.
  static String setScrollRegion(int top, int bottom) => '\x1b[$top;${bottom}r';

  /// Resets the vertical scrolling region to the full terminal.
  static const resetScrollRegion = '\x1b[r';

  // ─────────────────────────────────────────────────────────────────────────────
  // Alternate Screen Buffer
  // ─────────────────────────────────────────────────────────────────────────────

  /// Enters the alternate screen buffer (fullscreen mode).
  static const altScreenEnter = '\x1b[?1049h';

  /// Exits the alternate screen buffer.
  static const altScreenExit = '\x1b[?1049l';

  // ─────────────────────────────────────────────────────────────────────────────
  // Synchronized Output (DEC private mode 2026)
  // ─────────────────────────────────────────────────────────────────────────────

  /// Begin Synchronized Update — tells the terminal to buffer all output.
  ///
  /// Wrapping a frame's output in [beginSynchronizedUpdate] /
  /// [endSynchronizedUpdate] tells the terminal to render changes atomically,
  /// preventing visible tearing or flashes. Terminals that don't recognise
  /// mode 2026 silently ignore these sequences.
  static const beginSynchronizedUpdate = '\x1b[?2026h';

  /// End Synchronized Update — tells the terminal to flush buffered output.
  static const endSynchronizedUpdate = '\x1b[?2026l';

  // ─────────────────────────────────────────────────────────────────────────────
  // Mouse Tracking
  // ─────────────────────────────────────────────────────────────────────────────

  /// Enables X10 mouse reporting (button press only).
  static const mouseEnableX10 = '\x1b[?9h';

  /// Disables X10 mouse reporting.
  static const mouseDisableX10 = '\x1b[?9l';

  /// Enables normal mouse tracking (button press and release).
  static const mouseEnableNormal = '\x1b[?1000h';

  /// Disables normal mouse tracking.
  static const mouseDisableNormal = '\x1b[?1000l';

  /// Enables button event tracking (press, release, motion with button).
  static const mouseEnableButton = '\x1b[?1002h';

  /// Disables button event tracking.
  static const mouseDisableButton = '\x1b[?1002l';

  /// Enables any-event tracking (all motion events).
  static const mouseEnableAny = '\x1b[?1003h';

  /// Disables any-event tracking.
  static const mouseDisableAny = '\x1b[?1003l';

  /// Enables SGR extended mouse mode (supports coordinates > 223).
  static const mouseEnableSgr = '\x1b[?1006h';

  /// Disables SGR extended mouse mode.
  static const mouseDisableSgr = '\x1b[?1006l';

  /// Enables UTF-8 mouse mode.
  static const mouseEnableUtf8 = '\x1b[?1005h';

  /// Disables UTF-8 mouse mode.
  static const mouseDisableUtf8 = '\x1b[?1005l';

  // ─────────────────────────────────────────────────────────────────────────────
  // Bracketed Paste Mode
  // ─────────────────────────────────────────────────────────────────────────────

  /// Enables bracketed paste mode.
  static const bracketedPasteEnable = '\x1b[?2004h';

  /// Disables bracketed paste mode.
  static const bracketedPasteDisable = '\x1b[?2004l';

  /// Start of bracketed paste content.
  static const bracketedPasteStart = '\x1b[200~';

  /// End of bracketed paste content.
  static const bracketedPasteEnd = '\x1b[201~';

  // ─────────────────────────────────────────────────────────────────────────────
  // Focus Reporting
  // ─────────────────────────────────────────────────────────────────────────────

  /// Enables focus reporting.
  static const focusEnable = '\x1b[?1004h';

  /// Disables focus reporting.
  static const focusDisable = '\x1b[?1004l';

  /// Focus gained sequence.
  static const focusIn = '\x1b[I';

  /// Focus lost sequence.
  static const focusOut = '\x1b[O';

  // ─────────────────────────────────────────────────────────────────────────────
  // Style/SGR (Select Graphic Rendition)
  // ─────────────────────────────────────────────────────────────────────────────

  /// Resets all attributes to default.
  static const reset = '\x1b[0m';

  /// Enables bold/bright mode.
  static const bold = '\x1b[1m';

  /// Enables dim/faint mode.
  static const dim = '\x1b[2m';

  /// Enables italic mode.
  static const italic = '\x1b[3m';

  /// Enables underline mode.
  static const underline = '\x1b[4m';

  /// Enables slow blink mode.
  static const blink = '\x1b[5m';

  /// Enables rapid blink mode.
  static const rapidBlink = '\x1b[6m';

  /// Enables reverse/inverse mode.
  static const reverse = '\x1b[7m';

  /// Enables hidden/invisible mode.
  static const hidden = '\x1b[8m';

  /// Enables strikethrough mode.
  static const strikethrough = '\x1b[9m';

  /// Disables bold mode.
  static const boldOff = '\x1b[21m';

  /// Disables bold and dim modes.
  static const normalIntensity = '\x1b[22m';

  /// Disables italic mode.
  static const italicOff = '\x1b[23m';

  /// Disables underline mode.
  static const underlineOff = '\x1b[24m';

  /// Disables blink mode.
  static const blinkOff = '\x1b[25m';

  /// Disables reverse mode.
  static const reverseOff = '\x1b[27m';

  /// Disables hidden mode.
  static const hiddenOff = '\x1b[28m';

  /// Disables strikethrough mode.
  static const strikethroughOff = '\x1b[29m';

  // ─────────────────────────────────────────────────────────────────────────────
  // Window/Terminal Control
  // ─────────────────────────────────────────────────────────────────────────────

  /// Sets the window title. Use with [bel] to terminate.
  ///
  /// Example: `Ansi.setTitle('My App')` produces `\x1b]0;My App\x07`
  static String setTitle(String title) => '\x1b]0;$title\x07';

  /// Sets the terminal progress bar (OSC 9;4).
  ///
  /// [state]: 0=none, 1=default, 2=error, 3=indeterminate, 4=warning
  /// [value]: 0-100
  static String setProgressBar(int state, int value) =>
      '\x1b]9;4;$state;$value\x07';

  /// Resets the terminal progress bar (OSC 9;4).
  static const resetProgressBar = '\x1b]9;4;0;0\x07';

  // ─────────────────────────────────────────────────────────────────────────────
  // Program Status Protocol (OSC 7501)
  // ─────────────────────────────────────────────────────────────────────────────

  /// Requests OSC 7501 Program Status Protocol feature detection.
  ///
  /// Supporting terminals respond with
  /// `ESC ] 7501 ; ? : states=... : kinds=... ST`.
  static const requestProgramStatusSupport = '\x1b]7501;?\x1b\\';

  // ─────────────────────────────────────────────────────────────────────────────
  // Kitty Keyboard Protocol
  // ─────────────────────────────────────────────────────────────────────────────

  /// Requests the current Kitty keyboard protocol flags.
  ///
  /// Terminal responds with `ESC [ ? <flags> u`.
  static const requestKittyKeyboard = '\x1b[?u';

  /// Sets the Kitty keyboard protocol flags.
  ///
  /// [flags] is a bitmask of features to enable.
  /// [mode] is the operation mode: 0 (set), 1 (push), 2 (pop).
  static String kittyKeyboard(int flags, {int mode = 0}) {
    if (mode == 0) {
      return '\x1b[>$flags u';
    }
    return '\x1b[>$flags;$mode u';
  }

  /// Resets the Kitty keyboard protocol flags to 0.
  static const resetKittyKeyboard = '\x1b[>0u';

  /// Kitty keyboard protocol flags.
  static const kittyDisambiguateEscapeCodes = 1;
  static const kittyReportEventTypes = 2;
  static const kittyReportAlternateKeys = 4;
  static const kittyReportAllKeysAsEscapeCodes = 8;
  static const kittyReportAssociatedText = 16;

  /// Rings the terminal bell.
  static const bell = '\x07';

  /// Requests cursor position report. Terminal responds with `\x1b[{row};{col}R`.
  static const requestCursorPosition = '\x1b[6n';

  /// Requests extended cursor position report (DECXCPR).
  ///
  /// Terminals respond with `\x1b[?{row};{col}R`, which is unambiguous vs
  /// `CSI 1 ; <mod> R` (modified F3) when the cursor is on row 1.
  static const requestExtendedCursorPosition = '\x1b[?6n';

  /// Requests device attributes.
  static const requestDeviceAttributes = '\x1b[c';

  // ─────────────────────────────────────────────────────────────────────────────
  // Line Drawing
  // ─────────────────────────────────────────────────────────────────────────────

  /// Enables line drawing character set.
  static const lineDrawingEnable = '\x1b(0';

  /// Disables line drawing character set (return to ASCII).
  static const lineDrawingDisable = '\x1b(B';

  // ─────────────────────────────────────────────────────────────────────────────
  // Color Helpers
  // ─────────────────────────────────────────────────────────────────────────────

  /// Sets foreground color using ANSI 16-color palette (0-15).
  static String fg16(int color) {
    if (color < 8) {
      return '\x1b[${30 + color}m';
    } else {
      return '\x1b[${90 + color - 8}m';
    }
  }

  /// Sets background color using ANSI 16-color palette (0-15).
  static String bg16(int color) {
    if (color < 8) {
      return '\x1b[${40 + color}m';
    } else {
      return '\x1b[${100 + color - 8}m';
    }
  }

  /// Sets foreground color using 256-color palette.
  static String fg256(int color) => '\x1b[38;5;${color}m';

  /// Sets background color using 256-color palette.
  static String bg256(int color) => '\x1b[48;5;${color}m';

  /// Sets foreground color using RGB true color.
  static String fgRgb(int r, int g, int b) => '\x1b[38;2;$r;$g;${b}m';

  /// Sets background color using RGB true color.
  static String bgRgb(int r, int g, int b) => '\x1b[48;2;$r;$g;${b}m';

  /// Resets foreground color to default.
  static const fgDefault = '\x1b[39m';

  /// Resets background color to default.
  static const bgDefault = '\x1b[49m';

  // ─────────────────────────────────────────────────────────────────────────────
  // Canonical builders shared with Ultraviolet
  // ─────────────────────────────────────────────────────────────────────────────

  /// The Device Control String introducer (ESC P).
  static const dcs = uv.Ansi.dcs;

  /// The Sixel DCS introducer (`ESC P q`).
  static const sixelIntroducer = uv.Ansi.sixelIntroducer;

  /// Private-prefixed primary device attributes query (DA1).
  static const requestPrimaryDeviceAttributesPrivate =
      uv.Ansi.requestPrimaryDeviceAttributesPrivate;

  /// Requests the terminal foreground color using an ST terminator.
  static const requestForegroundColorSt = uv.Ansi.requestForegroundColorSt;

  /// Requests the terminal background color using an ST terminator.
  static const requestBackgroundColorSt = uv.Ansi.requestBackgroundColorSt;

  /// Requests the terminal cursor color using an ST terminator.
  static const requestCursorColorSt = uv.Ansi.requestCursorColorSt;

  /// Requests palette color [index] (OSC 4).
  static String requestColorPalette(int index, {bool useSt = false}) =>
      uv.Ansi.requestColorPalette(index, useSt: useSt);

  /// Requests the terminal window size in characters (CSI 18 t).
  static const requestWindowSize = uv.Ansi.requestWindowSize;

  /// Requests the terminal window size in pixels (CSI 14 t).
  static const requestWindowPixelSize = uv.Ansi.requestWindowPixelSize;

  /// Requests the terminal cell size in pixels (CSI 16 t).
  static const requestCellSize = uv.Ansi.requestCellSize;

  /// Requests the current state of a terminal [mode] (DECRQM).
  static String requestMode(int mode, {bool private = true}) =>
      uv.Ansi.requestMode(mode, private: private);

  /// Returns an OSC 52 clipboard set sequence for [selection] and [payload].
  static String setClipboard(String selection, String payload) =>
      uv.Ansi.setClipboard(selection, payload);

  /// Returns an OSC 52 clipboard read request for [selection].
  static String requestClipboard(String selection) =>
      uv.Ansi.requestClipboard(selection);

  /// Returns a DCS sequence carrying [payload], terminated by ST.
  static String dcsSequence(String payload) => uv.Ansi.dcsSequence(payload);

  /// Returns an OSC sequence carrying [payload].
  static String oscSequence(String payload, {bool useSt = false}) =>
      uv.Ansi.oscSequence(payload, useSt: useSt);

  /// Returns a CSI SGR sequence for the raw [params] string.
  static String sgr(String params) => uv.Ansi.sgr(params);

  /// Returns a CSI SGR sequence joining [params] with `;`.
  static String sgrParams(Iterable<Object> params) => uv.Ansi.sgrParams(params);

  /// Returns a CSI sequence with raw [params] and [finalByte].
  static String csiSequence(String params, String finalByte) =>
      uv.Ansi.csiSequence(params, finalByte);

  /// Returns an SS3 sequence with [finalByte].
  static String ss3Sequence(String finalByte) => uv.Ansi.ss3Sequence(finalByte);

  /// Enables double underline (SGR 21).
  static const doubleUnderline = uv.Ansi.doubleUnderline;

  /// Enables curly underline (SGR 4:3).
  static const curlyUnderline = uv.Ansi.curlyUnderline;

  /// Enables dotted underline (SGR 4:4).
  static const dottedUnderline = uv.Ansi.dottedUnderline;

  /// Enables dashed underline (SGR 4:5).
  static const dashedUnderline = uv.Ansi.dashedUnderline;

  /// Resets the underline color to the terminal default (SGR 59).
  static const underlineColorDefault = uv.Ansi.underlineColorDefault;

  /// Sets the underline color from the 256-color palette (colon form).
  static String underlineColor256(int index) =>
      uv.Ansi.underlineColor256(index);

  /// Sets the underline color using true color (colon form).
  static String underlineColorRgb(int r, int g, int b) =>
      uv.Ansi.underlineColorRgb(r, g, b);

  /// Sets the underline color from the 256-color palette (semicolon form).
  static String underlineColor256Semicolon(int index) =>
      uv.Ansi.underlineColor256Semicolon(index);

  /// Sets the terminal foreground color (OSC 10) to [color].
  static String setForegroundColor(String color) =>
      uv.Ansi.setForegroundColor(color);

  /// Sets the terminal background color (OSC 11) to [color].
  static String setBackgroundColor(String color) =>
      uv.Ansi.setBackgroundColor(color);

  /// Sets the terminal cursor color (OSC 12) to [color].
  static String setCursorColor(String color) => uv.Ansi.setCursorColor(color);

  /// Resets the terminal foreground color to its default (OSC 110).
  static const resetForegroundColor = uv.Ansi.resetForegroundColor;

  /// Resets the terminal background color to its default (OSC 111).
  static const resetBackgroundColor = uv.Ansi.resetBackgroundColor;

  /// Resets the terminal cursor color to its default (OSC 112).
  static const resetCursorColor = uv.Ansi.resetCursorColor;

  /// Returns a DECSCUSR cursor-style sequence for [code].
  static String cursorStyle(int code) => uv.Ansi.cursorStyle(code);

  /// Pushes Kitty keyboard protocol [flags] (CSI > flags u).
  static String pushKittyKeyboard(int flags) =>
      uv.Ansi.pushKittyKeyboard(flags);

  /// Pops the most recent Kitty keyboard protocol flags (CSI < u).
  static const popKittyKeyboard = uv.Ansi.popKittyKeyboard;

  /// Returns an SGR (1006) mouse report.
  static String mouseSgr(
    int button,
    int column,
    int row, {
    bool release = false,
  }) => uv.Ansi.mouseSgr(button, column, row, release: release);

  /// Returns a URXVT (1015) mouse report.
  static String mouseUrxvt(int button, int column, int row) =>
      uv.Ansi.mouseUrxvt(button, column, row);

  // ─────────────────────────────────────────────────────────────────────────────
  // Utility Methods
  // ─────────────────────────────────────────────────────────────────────────────

  /// Pattern matching all ANSI escape sequences.
  ///
  /// Supports CSI, OSC, DCS, and common control sequences. Delegates to
  /// Ultraviolet's pattern, which consumes CSI spans (including
  /// private-mode prefixes) to the first final byte.
  static final ansiPattern = uv.Ansi.ansiPattern;

  /// Strips all ANSI escape sequences from a string.
  static String stripAnsi(String text) => uv.Ansi.stripAnsi(text);

  /// Calculates the visible width of a string (excluding ANSI sequences).
  static int visibleLength(String text) => uv.Ansi.visibleLength(text);

  /// Wraps text in ANSI sequences that will be stripped by [stripAnsi].
  ///
  /// Useful for applying styles that can be conditionally removed.
  static String wrap(String text, String startSeq, String endSeq) =>
      uv.Ansi.wrap(text, startSeq, endSeq);

  /// Cuts a string at given character indices, preserving ANSI state.
  ///
  /// [start] and [end] are indices into the *stripped* version of the string.
  ///
  static String cut(String text, int start, int end) =>
      uv.Ansi.cut(text, start, end);

  /// Truncates a string from the left by [n] characters, preserving ANSI state.
  ///
  static String truncateLeft(String text, int n, [String replacement = '']) =>
      uv.Ansi.truncateLeft(text, n, replacement);
}
