library;

import 'package:characters/characters.dart';

import 'unicode/width.dart';

/// Unified ANSI escape sequence constants and utilities.
///
/// This module provides a single source of truth for all ANSI escape sequences
/// used throughout the artisanal package, including both static components
/// and the TUI runtime.
///
/// {@category Terminal}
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
  static int consumeEscapeSequence(String text, int index) {
    if (index < 0 || index >= text.length) return index;
    if (text.codeUnitAt(index) != 0x1b) return index;
    if (index + 1 >= text.length) return index + 1;

    final next = text.codeUnitAt(index + 1);

    // Dispatch on the byte after ESC — the VM compiles switch-on-int to a
    // jump table, which is faster than linear if/else cascades.
    switch (next) {
      case 0x5b: // CSI: ESC [
        var j = index + 2;
        while (j < text.length) {
          final cu = text.codeUnitAt(j);
          if (cu >= 0x40 && cu <= 0x7e) return j + 1;
          j++;
        }
        return text.length;

      case 0x5d: // OSC: ESC ] ... (BEL or ST terminator)
        var j = index + 2;
        while (j < text.length) {
          final cu = text.codeUnitAt(j);
          if (cu == 0x07) return j + 1; // BEL
          if (cu == 0x1b &&
              j + 1 < text.length &&
              text.codeUnitAt(j + 1) == 0x5c) {
            return j + 2; // ST (ESC \)
          }
          j++;
        }
        return text.length;

      case 0x50: // DCS: ESC P ... (BEL|ST)
      case 0x5f: // APC: ESC _ ... (BEL|ST)
      case 0x5e: // PM:  ESC ^ ... (BEL|ST)
      case 0x58: // SOS: ESC X ... (BEL|ST)
        var j = index + 2;
        while (j < text.length) {
          final cu = text.codeUnitAt(j);
          if (cu == 0x07) return j + 1; // BEL
          if (cu == 0x1b &&
              j + 1 < text.length &&
              text.codeUnitAt(j + 1) == 0x5c) {
            return j + 2; // ST
          }
          j++;
        }
        return text.length;

      default: // Simple 2-byte ESC sequences
        return (index + 2).clamp(0, text.length);
    }
  }

  /// Request primary device attributes (DA1).
  ///
  /// Terminal responds with `ESC [ ? <attrs> c`.
  ///
  static const requestPrimaryDeviceAttributes = '\x1b[c';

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

  /// Requests secondary device attributes (DA2).
  ///
  /// Terminal responds with `ESC [ > <attrs> c`.
  static const requestSecondaryDeviceAttributes = '\x1b[>c';

  /// Requests tertiary device attributes (DA3).
  ///
  /// Terminal responds with `DCS ! | <text> ST`.
  static const requestTertiaryDeviceAttributes = '\x1b[=c';

  /// Requests the terminal name and version (XTVERSION).
  ///
  /// Terminal responds with `DCS > | <text> ST`.
  static const requestTerminalVersion = '\x1b[>0q';

  /// Requests the terminal light/dark color-scheme preference.
  ///
  /// Terminal responds with `CSI ? 997 ; <n> n`.
  static const requestColorScheme = '\x1b[?996n';

  /// Requests the xterm ModifyOtherKeys mode.
  ///
  /// Terminals respond with `CSI > 4 ; <mode> m`.
  static const requestModifyOtherKeys = '\x1b[?4m';

  /// Private-prefixed primary device attributes query (DA1).
  ///
  /// Terminals respond with `CSI ? <attrs> c`. The Ultraviolet renderer sends
  /// this `?`-prefixed form.
  static const requestPrimaryDeviceAttributesPrivate = '\x1b[?c';

  /// Requests the terminal foreground color using an ST terminator.
  ///
  /// Terminal responds with `ESC ] 10 ; <color> (BEL|ST)`.
  static const requestForegroundColorSt = '\x1b]10;?\x1b\\';

  /// Requests the terminal background color using an ST terminator.
  ///
  /// Terminal responds with `ESC ] 11 ; <color> (BEL|ST)`.
  static const requestBackgroundColorSt = '\x1b]11;?\x1b\\';

  /// Requests the terminal cursor color using an ST terminator.
  ///
  /// Terminal responds with `ESC ] 12 ; <color> (BEL|ST)`.
  static const requestCursorColorSt = '\x1b]12;?\x1b\\';

  /// Requests palette color [index] (OSC 4).
  ///
  /// Terminated by BEL by default, or by ST when [useSt] is true.
  static String requestColorPalette(int index, {bool useSt = false}) =>
      '\x1b]4;$index;?${useSt ? st : bel}';

  /// Requests the terminal window size in characters (CSI 18 t).
  static const requestWindowSize = '\x1b[18t';

  /// Requests the terminal window size in pixels (CSI 14 t).
  static const requestWindowPixelSize = '\x1b[14t';

  /// Requests the terminal cell size in pixels (CSI 16 t).
  static const requestCellSize = '\x1b[16t';

  /// Requests the current state of a terminal [mode] (DECRQM).
  ///
  /// Terminals reply with `CSI [ ? ] <mode> ; <state> $ y`. When [private] is
  /// true the private-mode form (`CSI ? mode $ p`) is sent.
  static String requestMode(int mode, {bool private = true}) =>
      '\x1b[${private ? '?' : ''}$mode\$p';

  /// Returns an OSC 52 clipboard set sequence for [selection] and [payload].
  ///
  /// [selection] is the clipboard selection character (typically `c`).
  /// [payload] is the already-encoded clipboard payload.
  static String setClipboard(String selection, String payload) =>
      '\x1b]52;$selection;$payload\x07';

  /// Returns an OSC 52 clipboard read request for [selection].
  static String requestClipboard(String selection) =>
      '\x1b]52;$selection;?\x07';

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

  /// The Device Control String introducer (ESC P).
  static const dcs = '\x1bP';

  /// The Sixel DCS introducer (`ESC P q`).
  static const sixelIntroducer = '\x1bPq';

  /// Returns a DCS sequence carrying [payload], terminated by ST.
  static String dcsSequence(String payload) => '\x1bP$payload$st';

  /// Returns an OSC sequence carrying [payload].
  ///
  /// Terminated by BEL by default, or by ST when [useSt] is true.
  static String oscSequence(String payload, {bool useSt = false}) =>
      '\x1b]$payload${useSt ? st : bel}';

  /// Returns a CSI SGR sequence for the raw [params] string.
  ///
  /// Example: `Ansi.sgr('1;31')` produces `ESC [ 1 ; 31 m`. An empty string
  /// produces the compact reset `ESC [ m`.
  static String sgr(String params) => '\x1b[${params}m';

  /// Returns a CSI SGR sequence joining [params] with `;`.
  static String sgrParams(Iterable<Object> params) => sgr(params.join(';'));

  /// Returns a CSI sequence with raw [params] and [finalByte].
  static String csiSequence(String params, String finalByte) =>
      '\x1b[$params$finalByte';

  /// Returns an SS3 sequence with [finalByte].
  static String ss3Sequence(String finalByte) => '\x1bO$finalByte';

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

  /// Enables double underline (SGR 21).
  ///
  /// SGR 21 is ambiguous: ECMA-48 defines it as doubly underlined, while older
  /// xterm versions treat it as bold off. Artisanal styles use it as the
  /// historical double-underline sequence; [boldOff] shares these bytes.
  static const doubleUnderline = '\x1b[21m';

  /// Enables curly underline (SGR 4:3).
  static const curlyUnderline = '\x1b[4:3m';

  /// Enables dotted underline (SGR 4:4).
  static const dottedUnderline = '\x1b[4:4m';

  /// Enables dashed underline (SGR 4:5).
  static const dashedUnderline = '\x1b[4:5m';

  /// Resets the underline color to the terminal default (SGR 59).
  static const underlineColorDefault = '\x1b[59m';

  /// Sets the underline color from the 256-color palette using colon
  /// parameters (SGR `58:5:<index>`).
  static String underlineColor256(int index) => '\x1b[58:5:${index}m';

  /// Sets the underline color using true color with colon parameters
  /// (SGR `58:2::<r>:<g>:<b>`).
  static String underlineColorRgb(int r, int g, int b) =>
      '\x1b[58:2::$r:$g:${b}m';

  /// Sets the underline color from the 256-color palette using semicolon
  /// parameters (SGR `58;5;<index>`).
  static String underlineColor256Semicolon(int index) => '\x1b[58;5;${index}m';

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

  /// Sets the terminal foreground color (OSC 10) to [color].
  static String setForegroundColor(String color) => '\x1b]10;$color\x07';

  /// Sets the terminal background color (OSC 11) to [color].
  static String setBackgroundColor(String color) => '\x1b]11;$color\x07';

  /// Sets the terminal cursor color (OSC 12) to [color].
  static String setCursorColor(String color) => '\x1b]12;$color\x07';

  /// Resets the terminal foreground color to its default (OSC 110).
  static const resetForegroundColor = '\x1b]110\x07';

  /// Resets the terminal background color to its default (OSC 111).
  static const resetBackgroundColor = '\x1b]111\x07';

  /// Resets the terminal cursor color to its default (OSC 112).
  static const resetCursorColor = '\x1b]112\x07';

  /// Returns a DECSCUSR cursor-style sequence for [code].
  ///
  /// [code] is the numeric shape code from `CursorShape.encode` (for example
  /// `1` for a blinking block). Note the space before the final `q`.
  static String cursorStyle(int code) => '\x1b[$code q';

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

  /// Pushes Kitty keyboard protocol [flags] (CSI > flags u).
  ///
  /// Unlike [kittyKeyboard] this form has no separator before `u`, matching the
  /// Ultraviolet renderer's keyboard-enhancement push sequence.
  static String pushKittyKeyboard(int flags) => '\x1b[>${flags}u';

  /// Pops the most recent Kitty keyboard protocol flags (CSI < u).
  static const popKittyKeyboard = '\x1b[<u';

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

  /// Returns an SGR (1006) mouse report for [button] at 1-based
  /// [column]/[row].
  ///
  /// Set [release] for the `m` final byte; otherwise the `M` press/motion form
  /// is emitted.
  static String mouseSgr(
    int button,
    int column,
    int row, {
    bool release = false,
  }) => '\x1b[<$button;$column;$row${release ? 'm' : 'M'}';

  /// Returns a URXVT (1015) mouse report for [button] at 1-based
  /// [column]/[row].
  static String mouseUrxvt(int button, int column, int row) =>
      '\x1b[$button;$column;${row}M';

  // ─────────────────────────────────────────────────────────────────────────────
  // Utility Methods
  // ─────────────────────────────────────────────────────────────────────────────

  /// Pattern matching all ANSI escape sequences.
  ///
  /// Supports CSI, OSC, DCS, and common control sequences.
  static final ansiPattern = RegExp(
    r'(?:'
    // 7-bit CSI: ESC [ ... <final>. The span ends at the first final
    // byte (0x40-0x7E), matching consumeEscapeSequence, so private-mode
    // prefixes (? < = >) and every other parameter/intermediate byte are
    // consumed; an unterminated CSI (no final byte) never matches and
    // stays text.
    r'\x1b\[.*?[@-~]'
    r'|'
    // 8-bit CSI: CSI ... <final> (0x9B), same final-byte rule.
    r'\x9b.*?[@-~]'
    r'|'
    // 7-bit OSC: ESC ] ... (BEL | ST)
    r'\x1b\].*?(?:\x07|\x1b\\)'
    r'|'
    // 8-bit OSC: OSC ... (BEL | ST) (0x9D ... 0x9C)
    r'\x9d.*?(?:\x07|\x9c)'
    r'|'
    // 7-bit DCS/SOS/PM/APC: ESC (P|X|^|_) ... (BEL | ST)
    r'\x1b(?:P|X|\^|_).*?(?:\x07|\x1b\\)'
    r'|'
    // 8-bit DCS/SOS/PM/APC: (0x90|0x98|0x9E|0x9F) ... (BEL | ST) (0x9C)
    r'[\x90\x98\x9e\x9f].*?(?:\x07|\x9c)'
    r'|'
    // Character set selection (ESC ( or ESC ) ...)
    r'\x1b[()][AB012]'
    r'|'
    // DEC cursor save/restore (ESC 7 / ESC 8)
    r'\x1b[78]'
    r')',
    dotAll: true,
  );

  /// Strips all ANSI escape sequences from a string.
  static String stripAnsi(String text) {
    // Fast path: the pattern only matches ESC- or C1-started
    // sequences, so strings with neither (the common case in
    // render-hot measurement loops) skip the regex entirely.
    var needsStrip = false;
    for (var i = 0; i < text.length; i++) {
      final cu = text.codeUnitAt(i);
      if (cu == 0x1b || (cu >= 0x80 && cu <= 0x9f)) {
        needsStrip = true;
        break;
      }
    }
    if (!needsStrip) return text;
    return text.replaceAll(ansiPattern, '');
  }

  /// Calculates the visible width of a string (excluding ANSI sequences).
  static int visibleLength(String text) {
    // Fast path: every ansiPattern alternative starts with ESC or a C1
    // introducer, so with neither present the regex replacement below is
    // the identity (Kitty/Sixel display widths also start with ESC/C1).
    // Pure ASCII then reduces to counting printable units per line:
    // stringWidth counts 0x20-0x7E as 1 and all other ASCII (tab, CR,
    // BEL, DEL, ...) as 0, and maxLineWidth only splits on '\n' (a lone
    // '\r' stays in its line at width 0, so CRLF normalization cannot
    // change the maximum). Non-ASCII without ESC/C1 delegates to the
    // same maxLineWidth the regex path feeds, preserving grapheme
    // widths (CJK, ZWJ emoji, combining marks) exactly.
    var maxWidth = 0;
    var lineWidth = 0;
    var isAscii = true;
    var pieceStart = 0;
    for (var i = 0; i < text.length; i++) {
      final cu = text.codeUnitAt(i);
      if (cu == 0x1b || (cu >= 0x80 && cu <= 0x9f)) {
        // Pure-ASCII prefix: ASCII units never hit a grapheme-fallback
        // trigger or spacing block, so [lineWidth] is already the exact
        // in-progress piece width and the span scanner can seed from it
        // instead of rescanning the prefix. A non-ASCII prefix rescans
        // from 0 in the fused pass below; keeping the gatekeeper loop
        // free of runeWidth work preserves the maxLineWidth delegation
        // (and its string-width cache) for ESC-free non-ASCII inputs.
        if (isAscii) {
          return _visibleLengthWithSpans(
            text,
            seedMaxWidth: maxWidth,
            seedPieceWidth: lineWidth,
            seedPieceStart: pieceStart,
            seedScan: i,
          );
        }
        return _visibleLengthWithSpans(text);
      }
      if (cu >= 0x80) {
        isAscii = false;
        continue;
      }
      if (cu == 0x0a) {
        if (lineWidth > maxWidth) maxWidth = lineWidth;
        lineWidth = 0;
        pieceStart = i + 1;
      } else if (cu >= 0x20 && cu < 0x7f) {
        lineWidth++;
      }
    }
    if (!isAscii) return maxLineWidth(text);
    return lineWidth > maxWidth ? lineWidth : maxWidth;
  }

  static String _stringForVisibleMeasurement(String text) {
    return text.replaceAllMapped(ansiPattern, (match) {
      final sequence = match.group(0);
      if (sequence == null || sequence.isEmpty) return '';
      final displayWidth = _displayControlWidth(sequence);
      return displayWidth > 0 ? ' ' * displayWidth : '';
    });
  }

  // Single fused ESC/C1 measurement pass: one index walk over [text]
  // that finds [ansiPattern]-equivalent spans (see [_ansiPatternSpanEnd]),
  // splits plain pieces on '\n' outside spans, and accumulates each
  // piece's width as it goes, instead of rescanning every plain range
  // once to find spans, again to split lines, and again to measure. A
  // newline inside a consumed span does not split lines, matching the
  // old replace-then-measure semantics. Pieces with no grapheme-fallback
  // trigger sum [runeWidth] in place exactly like the simple path in
  // stringWidth; a piece with a trigger falls back to stringWidth on
  // that piece's substring only. The seed parameters carry a pure-ASCII
  // prefix already measured by [visibleLength] (its width, start index,
  // and scan position); ASCII units never trigger or spacing-block, so
  // the seeded piece state is complete, and any later trigger in the
  // same piece still measures the whole piece substring from its start.
  //
  // Two boundary cases can make per-piece measurement differ from
  // measuring the stripped string as a whole, and both fall back to the
  // legacy stripped measurement for the whole input (values identical,
  // rare in practice): a grapheme cluster stranded across a span
  // boundary (see [_isRiskySpanBoundary]), and a line mixing a
  // grapheme-trigger piece with a spacing-mark piece (stringWidth picks
  // its measurement mode per whole line, so the simple per-piece sum
  // would not match the grapheme mode the stripped line would use).
  static int _visibleLengthWithSpans(
    String text, {
    int seedMaxWidth = 0,
    int seedPieceWidth = 0,
    int seedPieceStart = 0,
    int seedScan = 0,
  }) {
    final length = text.length;
    var maxWidth = seedMaxWidth;
    var lineWidth = 0;
    int? linePrevRune;
    var sawTrigger = false;
    var sawSpacingBlock = false;
    var pieceStart = seedPieceStart;
    var pieceWidth = seedPieceWidth;
    var pieceTrigger = false;
    var pieceSpacingBlock = false;
    var pieceCheckBoundary = false;
    int? pieceBoundaryPrevRune;

    var i = seedScan;
    while (true) {
      // Printable-ASCII run: every terminator (newline, ESC, controls,
      // DEL, non-ASCII) falls outside 0x20-0x7E, so this tight loop
      // absorbs the editor-majority plain text in the fused pass. A
      // trigger piece still scans the run, just without counting.
      if (!pieceTrigger) {
        while (i < length) {
          final cu = text.codeUnitAt(i);
          if (cu < 0x20 || cu >= 0x7f) break;
          pieceWidth++;
          i++;
        }
      } else {
        while (i < length) {
          final cu = text.codeUnitAt(i);
          if (cu < 0x20 || cu >= 0x7f) break;
          i++;
        }
      }
      if (i >= length) break;
      final cu = text.codeUnitAt(i);
      if (cu == 0x0a) {
        if (i > pieceStart) {
          final boundaryPrevRune = pieceBoundaryPrevRune;
          if (pieceCheckBoundary &&
              boundaryPrevRune != null &&
              _isRiskySpanBoundary(
                boundaryPrevRune,
                _firstRune(text, pieceStart, i),
              )) {
            return maxLineWidth(_stringForVisibleMeasurement(text));
          }
          final int width;
          if (pieceTrigger) {
            sawTrigger = true;
            width = stringWidth(text.substring(pieceStart, i));
          } else {
            if (pieceSpacingBlock) sawSpacingBlock = true;
            width = pieceWidth;
          }
          if (sawTrigger && sawSpacingBlock) {
            return maxLineWidth(_stringForVisibleMeasurement(text));
          }
          lineWidth += width;
          linePrevRune = _lastRune(text, pieceStart, i);
        }
        if (lineWidth > maxWidth) maxWidth = lineWidth;
        lineWidth = 0;
        linePrevRune = null;
        pieceStart = i + 1;
        pieceWidth = 0;
        pieceTrigger = false;
        pieceSpacingBlock = false;
        pieceCheckBoundary = false;
        pieceBoundaryPrevRune = null;
        i++;
        continue;
      }
      if (cu == 0x1b || (cu >= 0x80 && cu <= 0x9f)) {
        final end = _ansiPatternSpanEnd(text, i);
        if (end > 0) {
          if (i > pieceStart) {
            final boundaryPrevRune = pieceBoundaryPrevRune;
            if (pieceCheckBoundary &&
                boundaryPrevRune != null &&
                _isRiskySpanBoundary(
                  boundaryPrevRune,
                  _firstRune(text, pieceStart, i),
                )) {
              return maxLineWidth(_stringForVisibleMeasurement(text));
            }
            final int width;
            if (pieceTrigger) {
              sawTrigger = true;
              width = stringWidth(text.substring(pieceStart, i));
            } else {
              if (pieceSpacingBlock) sawSpacingBlock = true;
              width = pieceWidth;
            }
            if (sawTrigger && sawSpacingBlock) {
              return maxLineWidth(_stringForVisibleMeasurement(text));
            }
            lineWidth += width;
            linePrevRune = _lastRune(text, pieceStart, i);
          }
          final displayWidth = _spanDisplayWidth(text, i, end);
          if (displayWidth > 0) {
            final prevRune = linePrevRune;
            if (prevRune != null && _isRiskySpanBoundary(prevRune, 0x20)) {
              return maxLineWidth(_stringForVisibleMeasurement(text));
            }
            lineWidth += displayWidth;
            linePrevRune = 0x20;
          }
          pieceStart = end;
          pieceWidth = 0;
          pieceTrigger = false;
          pieceSpacingBlock = false;
          pieceCheckBoundary = true;
          pieceBoundaryPrevRune = linePrevRune;
          i = end;
          continue;
        }
        // Unmatched ESC/C1 stays plain text and counts 0 either way
        // (ESC is an ASCII control; a C1 has runeWidth 0, no trigger).
        i++;
        continue;
      }
      if (cu >= 0x80 && !pieceTrigger) {
        if (_needsGraphemeFallback(cu)) {
          pieceTrigger = true;
        } else {
          pieceWidth += runeWidth(cu);
          if (_isSpacingMarkBlock(cu)) pieceSpacingBlock = true;
        }
      }
      // Remaining units here are ASCII controls and DEL: width 0.
      i++;
    }
    if (length > pieceStart) {
      final boundaryPrevRune = pieceBoundaryPrevRune;
      if (pieceCheckBoundary &&
          boundaryPrevRune != null &&
          _isRiskySpanBoundary(
            boundaryPrevRune,
            _firstRune(text, pieceStart, length),
          )) {
        return maxLineWidth(_stringForVisibleMeasurement(text));
      }
      final int width;
      if (pieceTrigger) {
        sawTrigger = true;
        width = stringWidth(text.substring(pieceStart, length));
      } else {
        if (pieceSpacingBlock) sawSpacingBlock = true;
        width = pieceWidth;
      }
      if (sawTrigger && sawSpacingBlock) {
        return maxLineWidth(_stringForVisibleMeasurement(text));
      }
      lineWidth += width;
    }
    return lineWidth > maxWidth ? lineWidth : maxWidth;
  }

  /// End (exclusive) of the [ansiPattern] span starting at [index], or -1
  /// when no alternative matches there. This deliberately mirrors the
  /// pattern rather than [consumeEscapeSequence], whose semantics diverge:
  /// unterminated CSI/OSC/DCS spans consume to end-of-text there but never
  /// match here (the text stays visible), generic 2-byte ESC sequences and
  /// SS3 are consumed there but stay text here, charset selection is 2
  /// units there but 3 here, and C1 introducers match here but not there.
  static int _ansiPatternSpanEnd(String text, int index) {
    final cu = text.codeUnitAt(index);
    if (cu == 0x9b) return _scanCsiEnd(text, index + 1);
    if (cu == 0x9d) return _scanStringEnd8(text, index + 1);
    if (cu == 0x90 || cu == 0x98 || cu == 0x9e || cu == 0x9f) {
      return _scanStringEnd8(text, index + 1);
    }
    if (cu != 0x1b || index + 1 >= text.length) return -1;
    final next = text.codeUnitAt(index + 1);
    switch (next) {
      case 0x5b: // ESC [
        return _scanCsiEnd(text, index + 2);
      case 0x5d: // ESC ]
      case 0x50: // ESC P
      case 0x58: // ESC X
      case 0x5e: // ESC ^
      case 0x5f: // ESC _
        return _scanStringEnd7(text, index + 2);
      case 0x28: // ESC (
      case 0x29: // ESC )
        if (index + 2 < text.length) {
          final third = text.codeUnitAt(index + 2);
          if (third == 0x41 ||
              third == 0x42 ||
              (third >= 0x30 && third <= 0x32)) {
            return index + 3;
          }
        }
        return -1;
      case 0x37: // ESC 7
      case 0x38: // ESC 8
        return index + 2;
      default:
        return -1;
    }
  }

  static int _scanCsiEnd(String text, int j) {
    while (j < text.length) {
      final cu = text.codeUnitAt(j);
      if (cu >= 0x40 && cu <= 0x7e) return j + 1;
      j++;
    }
    return -1;
  }

  static int _scanStringEnd7(String text, int j) {
    while (j < text.length) {
      final cu = text.codeUnitAt(j);
      if (cu == 0x07) return j + 1;
      if (cu == 0x1b &&
          j + 1 < text.length &&
          text.codeUnitAt(j + 1) == 0x5c) {
        return j + 2;
      }
      j++;
    }
    return -1;
  }

  static int _scanStringEnd8(String text, int j) {
    while (j < text.length) {
      final cu = text.codeUnitAt(j);
      if (cu == 0x07 || cu == 0x9c) return j + 1;
      j++;
    }
    return -1;
  }

  static int _spanDisplayWidth(String text, int start, int end) {
    final first = text.codeUnitAt(start);
    if (first == 0x1b && end > start + 2) {
      final second = text.codeUnitAt(start + 1);
      if (second == 0x5f && text.codeUnitAt(start + 2) == 0x47) {
        // Kitty APC: parse via the existing helper on this span only.
        return _displayControlWidth(text.substring(start, end));
      }
      if (second == 0x50 && text.codeUnitAt(start + 2) == 0x71) {
        // Sixel DCS: a matched span always ends BEL/ST here, and the
        // kitty check cannot match this prefix, so the width is 1
        // exactly as _sixelDisplayWidth on the span would report.
        return 1;
      }
    } else if (first == 0x9f && end > start + 1) {
      if (text.codeUnitAt(start + 1) == 0x47) {
        return _displayControlWidth(text.substring(start, end));
      }
    } else if (first == 0x90 && end > start + 1) {
      if (text.codeUnitAt(start + 1) == 0x71) return 1;
    }
    return 0;
  }

  static int _firstRune(String text, int start, int end) {
    final cu = text.codeUnitAt(start);
    if (cu >= 0xd800 && cu <= 0xdbff && start + 1 < end) {
      final lo = text.codeUnitAt(start + 1);
      if (lo >= 0xdc00 && lo <= 0xdfff) {
        return 0x10000 + ((cu - 0xd800) << 10) + (lo - 0xdc00);
      }
    }
    return cu;
  }

  static int _lastRune(String text, int start, int end) {
    final cu = text.codeUnitAt(end - 1);
    if (cu >= 0xdc00 && cu <= 0xdfff && end - 2 >= start) {
      final hi = text.codeUnitAt(end - 2);
      if (hi >= 0xd800 && hi <= 0xdbff) {
        return 0x10000 + ((hi - 0xd800) << 10) + (cu - 0xdc00);
      }
    }
    return cu;
  }

  // Mirrors the private trigger check in unicode/width.dart so the
  // per-piece [runeWidth] sum matches stringWidth's simple path exactly;
  // pieces hitting a trigger are measured by stringWidth instead.
  static bool _needsGraphemeFallback(int cu) {
    return (cu >= 0xd800 && cu <= 0xdfff) ||
        cu == 0x200c ||
        cu == 0x200d ||
        (cu >= 0xfe00 && cu <= 0xfe0f) ||
        cu == 0x20e3;
  }

  /// True when a grapheme cluster could continue across a span boundary
  /// between virtual runes [before] and [after] in the stripped string
  /// (combining/extend/ZWJ/variation/ modifier followers, a Prepend
  /// before-rune, regional-indicator pairing, Hangul jamo sequences, or
  /// spacing-mark/Indic blocks). Callers fall back to the legacy stripped
  /// measurement when this reports true.
  static bool _isRiskySpanBoundary(int before, int after) {
    if (after == 0x0a || before == 0x0a) return false;
    if (_isPrependRune(before)) return true;
    if (_isRegionalIndicatorRune(before) &&
        _isRegionalIndicatorRune(after)) {
      return true;
    }
    if (after == 0x200c || after == 0x200d) return true;
    if (before == 0x200d && after >= 0x80) return true;
    if (after < 0x80) return false;
    if (after == 0x20e3 ||
        (after >= 0xfe00 && after <= 0xfe0f) ||
        (after >= 0xe0100 && after <= 0xe01ef) ||
        (after >= 0x1f3fb && after <= 0x1f3ff) ||
        (after >= 0xe0020 && after <= 0xe007f)) {
      return true;
    }
    if (runeWidth(after) == 0) return true;
    if (_isHangulJamoRune(after)) return true;
    if (_isSpacingMarkBlock(after)) return true;
    return false;
  }

  static bool _isRegionalIndicatorRune(int r) =>
      r >= 0x1f1e6 && r <= 0x1f1ff;

  static bool _isHangulJamoRune(int r) =>
      (r >= 0x1100 && r <= 0x11ff) ||
      (r >= 0xa960 && r <= 0xa97f) ||
      (r >= 0xd7b0 && r <= 0xd7ff);

  // Prepend code points never break before the following rune (GB9b).
  // Common ranges only; an unlisted prepend rune at a span boundary is
  // the one known residual gap in the boundary guard above.
  static bool _isPrependRune(int r) =>
      (r >= 0x0600 && r <= 0x0605) ||
      r == 0x06dd ||
      r == 0x070f ||
      (r >= 0x0890 && r <= 0x0891) ||
      r == 0x08e2 ||
      r == 0x0b01 ||
      r == 0x110bd ||
      (r >= 0x111c2 && r <= 0x111c5) ||
      (r >= 0x114b0 && r <= 0x114b2) ||
      (r >= 0x16af0 && r <= 0x16af4) ||
      (r >= 0x16b30 && r <= 0x16b36);

  // Blocks whose runes include spacing marks (Mc) and Indic linkers:
  // clusters there can absorb a following rune's width, so a span
  // boundary before one is risky, and a trigger elsewhere in the input
  // makes the simple per-piece sum suspect for such pieces.
  static bool _isSpacingMarkBlock(int r) =>
      (r >= 0x0900 && r <= 0x0dff) ||
      (r >= 0x0f00 && r <= 0x0fff) ||
      (r >= 0x1000 && r <= 0x109f) ||
      (r >= 0x1780 && r <= 0x17ff) ||
      (r >= 0x1800 && r <= 0x18af) ||
      (r >= 0x1a00 && r <= 0x1aff) ||
      (r >= 0x1b00 && r <= 0x1bff) ||
      (r >= 0xa800 && r <= 0xafff) ||
      (r >= 0x11000 && r <= 0x11fff) ||
      (r >= 0x16f00 && r <= 0x16f9f);

  static int _displayControlWidth(String sequence) {
    final kittyWidth = _kittyGraphicsDisplayWidth(sequence);
    if (kittyWidth > 0) return kittyWidth;
    final sixelWidth = _sixelDisplayWidth(sequence);
    if (sixelWidth > 0) return sixelWidth;
    return 0;
  }

  static int _kittyGraphicsDisplayWidth(String sequence) {
    final parameters = _kittyGraphicsParameters(sequence);
    if (parameters == null || parameters.isEmpty) return 0;

    String? action;
    int? columns;
    for (final parameter in parameters.split(',')) {
      if (parameter.isEmpty) continue;
      final equals = parameter.indexOf('=');
      if (equals <= 0) continue;
      final key = parameter.substring(0, equals);
      final value = parameter.substring(equals + 1);
      switch (key) {
        case 'a':
          action = value;
        case 'c':
          columns = int.tryParse(value);
      }
    }

    final displaysImage = action == 'T' || action == 'p';
    return displaysImage ? (columns ?? 0) : 0;
  }

  static String? _kittyGraphicsParameters(String sequence) {
    late final int start;
    late final int end;

    if (sequence.startsWith('\x1b_G') && sequence.endsWith('\x1b\\')) {
      start = 3;
      end = sequence.length - 2;
    } else if (sequence.startsWith('\x1b_G') && sequence.endsWith('\x07')) {
      start = 3;
      end = sequence.length - 1;
    } else if (sequence.startsWith('\x9fG') && sequence.endsWith('\x9c')) {
      start = 2;
      end = sequence.length - 1;
    } else if (sequence.startsWith('\x9fG') && sequence.endsWith('\x07')) {
      start = 2;
      end = sequence.length - 1;
    } else {
      return null;
    }

    if (end <= start) return null;
    final body = sequence.substring(start, end);
    final parameterEnd = body.indexOf(';');
    return parameterEnd == -1 ? body : body.substring(0, parameterEnd);
  }

  static int _sixelDisplayWidth(String sequence) {
    if (sequence.startsWith('\x1bPq') &&
        (sequence.endsWith('\x1b\\') || sequence.endsWith('\x07'))) {
      return 1;
    }
    if (sequence.startsWith('\x90q') &&
        (sequence.endsWith('\x9c') || sequence.endsWith('\x07'))) {
      return 1;
    }
    return 0;
  }

  /// Wraps text in ANSI sequences that will be stripped by [stripAnsi].
  ///
  /// Useful for applying styles that can be conditionally removed.
  static String wrap(String text, String startSeq, String endSeq) {
    return '$startSeq$text$endSeq';
  }

  /// Cuts a string at given character indices, preserving ANSI state.
  ///
  /// [start] and [end] are indices into the *stripped* version of the string.
  ///
  static String cut(String text, int start, int end) {
    if (start < 0) start = 0;
    final stripped = stripAnsi(text);
    final strippedChars = stripped.characters;
    if (start >= strippedChars.length) return '';
    if (end > strippedChars.length) end = strippedChars.length;
    if (start >= end) return '';

    final result = StringBuffer();
    final matches = ansiPattern.allMatches(text).toList();

    var currentVisibleIdx = 0;
    var lastTextIdx = 0;

    // Track active ANSI sequences to prepend them if we start in the middle.
    final activeAnsi = <String>[];

    for (final match in matches) {
      final textBefore = text.substring(lastTextIdx, match.start);
      final charsBefore = textBefore.characters;

      for (final char in charsBefore) {
        if (currentVisibleIdx >= start && currentVisibleIdx < end) {
          if (currentVisibleIdx == start) {
            for (final seq in activeAnsi) {
              result.write(seq);
            }
          }
          result.write(char);
        }
        currentVisibleIdx++;
      }

      final ansiSeq = match.group(0)!;
      if (currentVisibleIdx >= start && currentVisibleIdx < end) {
        result.write(ansiSeq);
      } else if (currentVisibleIdx < start) {
        // Track stateful sequences (SGR, OSC 8, etc.)
        if (ansiSeq.startsWith('\x1b[') || ansiSeq.startsWith('\x1b]')) {
          activeAnsi.add(ansiSeq);
        }
      }

      lastTextIdx = match.end;
    }

    final remainingText = text.substring(lastTextIdx);
    final remainingChars = remainingText.characters;
    for (final char in remainingChars) {
      if (currentVisibleIdx >= start && currentVisibleIdx < end) {
        if (currentVisibleIdx == start) {
          for (final seq in activeAnsi) {
            result.write(seq);
          }
        }
        result.write(char);
      }
      currentVisibleIdx++;
    }

    return result.toString();
  }

  /// Truncates a string from the left by [n] characters, preserving ANSI state.
  ///
  static String truncateLeft(String text, int n, [String replacement = '']) {
    final stripped = stripAnsi(text);
    final strippedChars = stripped.characters;
    if (n <= 0) return text;
    if (n >= strippedChars.length) return replacement;

    return replacement + cut(text, n, strippedChars.length);
  }
}
