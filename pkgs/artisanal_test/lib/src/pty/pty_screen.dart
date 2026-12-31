/// Backward-compatible facade over the terminal screen interpreter promoted
/// to `package:ultraviolet/terminal.dart`.
///
/// The PTY harness, matchers, traces, and tests keep their `Pty*` names via
/// type aliases; the implementation and driver live in Ultraviolet.
library;

import 'package:ultraviolet/terminal.dart'
    show
        TerminalScreenColor,
        TerminalBasicColor,
        TerminalIndexedColor,
        TerminalRgbColor,
        TerminalUnderlineStyle,
        TerminalScreenStyle,
        TerminalScreenCell,
        TerminalTextMatch,
        TerminalScreenMatch,
        TerminalCellMatch,
        TerminalScreenSnapshot,
        TerminalScreenDriver;

typedef PtyScreenColor = TerminalScreenColor;
typedef PtyBasicColor = TerminalBasicColor;
typedef PtyIndexedColor = TerminalIndexedColor;
typedef PtyRgbColor = TerminalRgbColor;
typedef PtyUnderlineStyle = TerminalUnderlineStyle;
typedef PtyScreenStyle = TerminalScreenStyle;
typedef PtyScreenCell = TerminalScreenCell;
typedef PtyTextMatch = TerminalTextMatch;
typedef PtyScreenMatch = TerminalScreenMatch;
typedef PtyCellMatch = TerminalCellMatch;
typedef PtyScreenSnapshot = TerminalScreenSnapshot;
typedef PtyScreenDriver = TerminalScreenDriver;
