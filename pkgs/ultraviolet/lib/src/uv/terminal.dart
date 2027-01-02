/// Orchestrates a UV terminal’s lifecycle, capabilities, rendering, and input.
///
/// [Terminal] manages I/O, raw-mode state, resize handling, and a backing
/// [Buffer] while exposing the high-level [Screen] API for mutation and draw.
/// It adapts behavior using [TerminalCapabilities] (kitty/sixel/iTerm2, keyboard
/// enhancements, background/palette) and performs diffed output via
/// [UvTerminalRenderer]. Incoming bytes are normalized into typed events by
/// [EventDecoder] and surfaced on [Terminal.events] for application loops.
///
/// {@category Ultraviolet}
/// {@subCategory Runtime}
///
/// {@macro artisanal_uv_concept_overview}
/// {@macro artisanal_uv_renderer_overview}
/// {@macro artisanal_uv_events_overview}
/// {@macro artisanal_uv_performance_tips}
/// {@macro artisanal_uv_compatibility}
///
/// Lifecycle
/// - Start: enter raw mode, subscribe to input/resize, query capabilities.
/// - Operate: mutate the [Screen]/[Buffer], render frames, react to events.
/// - Stop: restore modes, exit alt-screen, flush, detach streams.
///
/// Example
/// ```dart
/// import 'package:artisanal/uv.dart';
///
/// Future<void> main() async {
///   final term = Terminal();
///   await term.start();          // open: raw mode, size, capability queries
///   term.enterAltScreen();       // optional: isolate UI
///   term.setCell(0, 0, Cell(content: 'Hi'));
///   term.draw();                 // render via [UvTerminalRenderer]
///   await term.stop();           // close: restore terminal
/// }
/// ```
library;

import 'dart:async';

import 'package:image/image.dart' as img;

import '../colorprofile/profile.dart' as cp;
import 'ansi.dart';
import 'buffer.dart';
import 'cancelreader.dart';
import 'capabilities.dart';
import 'cell.dart';
import 'drawable.dart';
import 'event.dart';
import 'environ.dart';
import 'geometry.dart';
import 'iterm2_drawable.dart';
import 'kitty_drawable.dart';
import 'screen.dart';
import 'sixel_drawable.dart';
import 'halfblock_drawable.dart';
import 'terminal_reader.dart';
import 'renderer/renderer.dart';
import 'terminal_renderer.dart';
import '../unicode/width.dart';
import 'winch.dart';
import 'ansi_slice.dart' as ranges;

import 'terminal_stub.dart' if (dart.library.io) 'terminal_io.dart';

export 'buffer.dart';
export 'capabilities.dart';
export 'terminal_screen.dart';
export 'cell.dart';
export 'event.dart';
export 'geometry.dart';
export 'screen.dart';
export 'drawable.dart';
export 'stdin_stream.dart';
export 'styled_string.dart';
export 'kitty_drawable.dart';
export 'iterm2_drawable.dart';
export 'sixel_drawable.dart';
export 'halfblock_drawable.dart';

/// Terminal represents a terminal screen that can be manipulated and drawn to.
///
/// It manages a [Buffer] representing the screen state, handles input event
/// decoding, and provides methods for drawing text, shapes, and images.
///
class Terminal
    implements
        Screen,
        OwnedCellScreen,
        FillableScreen,
        FillAreaScreen,
        ClearableScreen,
        CloneableScreen,
        CloneAreaScreen {
  Terminal({
    Stream<List<int>>? input,
    StringSink? output,
    List<String>? env,
    bool? isWindows,
    bool? isTty,
  }) : _input = input ?? defaultInput,
       _output = output ?? defaultOutput,
       _env = env ?? defaultEnv,
       _isWindows = isWindows ?? defaultIsWindows,
       _isTty = isTty ?? defaultIsTty,
       _buf = Buffer.create(0, 0),
       capabilities = TerminalCapabilities(env: env ?? defaultEnv) {
    _renderer = UvTerminalRenderer(
      _output,
      env: _env,
      isTty: _isTty,
      isWindows: _isWindows,
    );
    _reader = TerminalReader(
      CancelReader(_input),
      term: Environ(_env).getenv('TERM'),
    );
    _winch = SizeNotifier();
  }

  final Stream<List<int>> _input;
  final StringSink _output;
  final List<String> _env;
  final bool _isWindows;
  final bool _isTty;

  late final TerminalRenderer _renderer;
  late final TerminalReader _reader;
  late final SizeNotifier _winch;

  final Buffer _buf;
  final TerminalCapabilities capabilities;
  bool _running = false;
  bool _stopped = false;
  bool _inAltScreen = false;
  bool _mouseEnabled = false;
  bool _bracketedPasteEnabled = false;
  bool _focusReportingEnabled = false;
  bool _cursorHidden = false;
  int _keyboardEnhancements = 0;
  final List<String> _prepend = [];

  final _eventController = StreamController<Event>.broadcast();
  StreamSubscription? _readerSubscription;
  StreamSubscription? _winchSubscription;
  StreamSubscription<Object?>? _sigintSubscription;

  /// A stream of decoded terminal [Event]s.
  Stream<Event> get events => _eventController.stream;

  /// Starts the terminal session.
  ///
  /// This enters raw mode, initializes the renderer, starts listening for
  /// input and resize events, and queries terminal capabilities.
  ///
  /// If [handleSignals] is true (default), installs a SIGINT handler that
  /// restores terminal state and exits the process.
  ///
  /// A [Terminal] is single-use: after [stop] completes, create a new
  /// instance instead of calling [start] again.
  Future<void> start({bool handleSignals = true}) async {
    if (_running) return;
    if (_stopped) {
      throw StateError(
        'Terminal cannot be restarted after stop(); create a new instance.',
      );
    }
    _running = true;

    // Enter raw mode.
    if (isStdin(_input)) {
      try {
        if (stdinHasTerminal) {
          enterRawMode();
        }
      } catch (_) {
        // Terminal mode changes may fail if stdin is not a TTY or has been
        // closed. This is expected when running in non-interactive contexts
        // (e.g., piped input, CI environments).
      }
    }

    // Handle SIGINT to ensure terminal state is restored.
    if (handleSignals) {
      _sigintSubscription = watchSigint(() async {
        await stop();
        exitProcess();
      });
    }

    _reader.start();
    _readerSubscription = _reader.events.listen((event) {
      if (event is WindowSizeEvent) {
        resize(event.width, event.height);
      }
      capabilities.updateFromEvent(event);
      _eventController.add(event);
    });

    _winch.start();
    _winchSubscription = _winch.stream.listen((_) async {
      final size = _winch.getWindowSize();
      _eventController.add(
        WindowSizeEvent(
          width: size.cells.width,
          height: size.cells.height,
          widthPx: size.pixels.width,
          heightPx: size.pixels.height,
        ),
      );
    });

    // Initial size.
    final size = _winch.getWindowSize();
    _buf.resize(size.cells.width, size.cells.height);
    _renderer.resize(size.cells.width, size.cells.height);
    _eventController.add(
      WindowSizeEvent(
        width: size.cells.width,
        height: size.cells.height,
        widthPx: size.pixels.width,
        heightPx: size.pixels.height,
      ),
    );

    // Query capabilities.
    queryCapabilities();
  }

  /// Stops the terminal session and restores the original state.
  ///
  /// This restores terminal modes, exits the alternate screen if active,
  /// cleans up event subscriptions, and (when input is the default/shared
  /// stdin) shuts shared input down so the process can exit. On POSIX,
  /// dart:io stdin cannot be re-listened to after that shutdown, so a
  /// later Terminal with default input throws; on Windows a fresh native
  /// reader is spawned.
  Future<void> stop() async {
    if (!_running) return;
    _running = false;
    _stopped = true;

    // Restore terminal state in reverse order.
    if (_keyboardEnhancements != 0) disableKeyboardEnhancements();
    if (_mouseEnabled) disableMouse();
    if (_bracketedPasteEnabled) disableBracketedPaste();
    if (_focusReportingEnabled) disableFocusReporting();
    if (_cursorHidden) showCursor();

    if (_inAltScreen) {
      exitAltScreen();
    } else {
      // Go to the bottom of the screen.
      _renderer.moveTo(0, _buf.height() - 1);
      _renderer.writeString('\r${UvAnsi.eraseScreenBelow}');
      _renderer.flush();
    }

    // Restore terminal mode.
    if (isStdin(_input)) {
      try {
        if (stdinHasTerminal) {
          exitRawMode();
        }
      } catch (_) {
        // Best-effort cleanup: terminal may already be closed or in an
        // inconsistent state during shutdown.
      }
    }

    await _readerSubscription?.cancel();
    _readerSubscription = null;
    await _winchSubscription?.cancel();
    _winchSubscription = null;
    await _sigintSubscription?.cancel();
    _sigintSubscription = null;
    await _winch.stop();
    await _reader.close();

    // Release process stdin / the Windows CONIN$ worker so the process
    // can exit and a later Terminal does not inherit a dead input.
    if (isStdin(_input)) {
      try {
        await shutdownInput();
      } catch (_) {}
    }

    // Close the event controller to release any listeners.
    if (!_eventController.isClosed) {
      await _eventController.close();
    }
  }

  /// Returns the current size of the terminal.
  Future<Size> getSize() async {
    final size = _winch.getWindowSize();
    return Size(
      width: size.cells.width,
      height: size.cells.height,
      widthPx: size.pixels.width,
      heightPx: size.pixels.height,
    );
  }

  /// Resizes the terminal buffer and renderer.
  void resize(int width, int height) {
    _buf.resize(width, height);
    _renderer.resize(width, height);
  }

  /// Moves the cursor to the given [x] and [y] position.
  void moveTo(int x, int y) {
    _renderer.moveTo(x, y);
  }

  /// Hides the terminal cursor.
  void hideCursor() {
    if (_cursorHidden) return;
    _cursorHidden = true;
    _renderer.hideCursor();
    _renderer.flush();
  }

  /// Shows the terminal cursor.
  void showCursor() {
    if (!_cursorHidden) return;
    _cursorHidden = false;
    _renderer.showCursor();
    _renderer.flush();
  }

  /// Enables mouse tracking.
  void enableMouse() {
    if (_mouseEnabled) return;
    _mouseEnabled = true;
    _renderer.enableMouseAllEvents();
    _renderer.flush();
  }

  /// Disables mouse tracking.
  void disableMouse() {
    if (!_mouseEnabled) return;
    _mouseEnabled = false;
    _renderer.disableMouseAllEvents();
    _renderer.flush();
  }

  /// Enables bracketed paste mode.
  void enableBracketedPaste() {
    if (_bracketedPasteEnabled) return;
    _bracketedPasteEnabled = true;
    _renderer.enableBracketedPaste();
    _renderer.flush();
  }

  /// Disables bracketed paste mode.
  void disableBracketedPaste() {
    if (!_bracketedPasteEnabled) return;
    _bracketedPasteEnabled = false;
    _renderer.disableBracketedPaste();
    _renderer.flush();
  }

  /// Enables focus reporting.
  void enableFocusReporting() {
    if (_focusReportingEnabled) return;
    _focusReportingEnabled = true;
    _renderer.enableFocusReporting();
    _renderer.flush();
  }

  /// Disables focus reporting.
  void disableFocusReporting() {
    if (!_focusReportingEnabled) return;
    _focusReportingEnabled = false;
    _renderer.disableFocusReporting();
    _renderer.flush();
  }

  /// Enables keyboard enhancements (Kitty Keyboard Protocol) with the specified [flags].
  void enableKeyboardEnhancements(int flags) {
    if (_keyboardEnhancements == flags) return;
    if (_keyboardEnhancements != 0) {
      _renderer.popKeyboardEnhancements();
    }
    _keyboardEnhancements = flags;
    if (flags != 0) {
      _renderer.pushKeyboardEnhancements(flags);
    }
    _renderer.flush();
  }

  /// Disables keyboard enhancements (Kitty Keyboard Protocol).
  void disableKeyboardEnhancements() {
    if (_keyboardEnhancements == 0) return;
    _keyboardEnhancements = 0;
    _renderer.popKeyboardEnhancements();
    _renderer.flush();
  }

  /// Queries the terminal for its capabilities.
  void queryCapabilities() {
    _renderer.queryPrimaryDeviceAttributes();
    _renderer.querySecondaryDeviceAttributes();
    _renderer.queryTertiaryDeviceAttributes();
    _renderer.queryTerminalVersion();
    _renderer.queryKittyGraphics();
    _renderer.queryKeyboardEnhancements();
    if (_isTty) {
      _renderer.queryForegroundColor();
      _renderer.queryBackgroundColor();
      _renderer.queryCursorColor();
      _renderer.queryColorScheme();
    }
    _renderer.flush();
  }

  /// Clears the physical screen on the next draw.
  void clearScreen() {
    _renderer.erase();
  }

  /// Flushes any pending output to the terminal.
  void flush() {
    _renderer.flush();
  }

  /// The exact ANSI/content string emitted by the most recent [draw] or [flush].
  String get lastDrawOutput => _renderer.lastFlushedOutput;

  /// Draws the current buffer state to the terminal.
  void draw() {
    _renderer.render(_buf);
    if (_prepend.isNotEmpty) {
      for (final s in _prepend) {
        _prependLine(s);
      }
      _prepend.clear();
    }
    _renderer.flush();
  }

  void _prependLine(String line) {
    final lines = line.split('\n');
    final width = _buf.width();
    for (var i = 0; i < lines.length; i++) {
      // Use ANSI-aware truncation to preserve escape sequences and handle
      // wide characters correctly. cutAnsiByCells measures by visible cell
      // width (not byte length) and properly terminates any open SGR/OSC 8
      // sequences.
      if (width > 0) {
        lines[i] = ranges.cutAnsiByCells(lines[i], 0, width);
      }
    }
    _renderer.prependString(_buf, lines.join('\n'));
  }

  /// Adds the given string to the top of the terminal screen.
  ///
  void prependString(String s) {
    _prepend.add(s);
  }

  /// Sets whether to use backspace as a movement optimization.
  void setBackspace(bool v) {
    _renderer.setBackspace(v);
  }

  /// Sets whether to use hard tabs as a movement optimization.
  void setHasTab(bool v) {
    _renderer.setHasTab(v);
  }

  /// Sets the tab stops for the terminal and enables hard tabs movement optimizations.
  void setTabStops(int width) {
    _renderer.setTabStops(width);
  }

  /// Sets the color profile to use for downsampling colors.
  void setColorProfile(cp.Profile profile) {
    _renderer.setColorProfile(profile);
  }

  /// Sets whether the terminal is in fullscreen mode.
  void setFullscreen(bool v) {
    _renderer.setFullscreen(v);
  }

  /// Sets whether to use relative cursor movements.
  void setRelativeCursor(bool v) {
    _renderer.setRelativeCursor(v);
  }

  /// Sets whether to use scroll optimizations.
  void setScrollOptim(bool v) {
    _renderer.setScrollOptim(v);
  }

  /// Sets whether rendered frames should use synchronized terminal updates.
  ///
  /// When enabled, compatible terminals buffer a frame and present it
  /// atomically, which can reduce visible tearing during rapid redraws.
  void setSynchronizedOutput(bool v) {
    _renderer.setSynchronizedOutput(v);
  }

  /// Sets the escape sequence timeout.
  void setEscTimeout(Duration d) {
    _reader.escTimeout = d;
  }

  /// The backing [Buffer] for this terminal.
  Buffer get buffer => _buf;

  /// The bounding rectangle of the terminal screen.
  @override
  Rectangle bounds() => _buf.bounds();

  /// Returns the [Cell] at the given [x] and [y] coordinates.
  @override
  Cell? cellAt(int x, int y) => _buf.cellAt(x, y);

  /// Sets the [cell] at the given [x] and [y] coordinates.
  @override
  void setCell(int x, int y, Cell? cell) {
    _buf.setCell(x, y, cell);
  }

  @override
  void setCellOwned(int x, int y, Cell? cell) {
    _buf.setCellOwned(x, y, cell);
  }

  /// Fills the entire terminal screen with the given [cell].
  @override
  void fill(Cell? cell) {
    _buf.fill(cell);
  }

  /// Fills the specified [area] with the given [cell].
  @override
  void fillArea(Cell? cell, Rectangle area) {
    _buf.fillArea(cell, area);
  }

  /// Clears the terminal buffer.
  @override
  void clear() {
    _buf.clear();
  }

  /// Returns a clone of the current terminal buffer.
  @override
  Buffer clone() => _buf.clone();

  /// Returns a clone of the specified [area] of the terminal buffer.
  @override
  Buffer? cloneArea(Rectangle area) => _buf.cloneArea(area);

  /// The method used to calculate character widths.
  @override
  WidthMethod widthMethod() => WidthMethod.wcwidth;

  /// Enters the alternate screen buffer.
  void enterAltScreen() {
    if (_inAltScreen) return;
    _inAltScreen = true;
    _renderer.enterAltScreen();
    _renderer.flush();
  }

  /// Exits the alternate screen buffer.
  void exitAltScreen() {
    if (!_inAltScreen) return;
    _inAltScreen = false;
    _renderer.exitAltScreen();
    _renderer.flush();
  }

  /// Returns the best [Drawable] for the given [image] based on terminal [capabilities].
  ///
  /// This selects between Kitty, iTerm2, Sixel, or half-block rendering
  /// depending on what the terminal supports.
  static Drawable bestImageDrawable(
    img.Image image, {
    required TerminalCapabilities capabilities,
    int? columns,
    int? rows,
  }) {
    if (capabilities.hasKittyGraphics) {
      return KittyImageDrawable(image, columns: columns, rows: rows);
    }
    if (capabilities.hasITerm2) {
      return ITerm2ImageDrawable(image, columns: columns, rows: rows);
    }
    if (capabilities.hasSixel) {
      return SixelImageDrawable(image, columns: columns, rows: rows);
    }
    // Fallback to half-block rendering.
    return HalfBlockImageDrawable(image, columns: columns, rows: rows);
  }

  /// Returns the best [Drawable] for the given [image] based on this terminal's capabilities.
  Drawable bestImageDrawableForTerminal(
    img.Image image, {
    int? columns,
    int? rows,
  }) {
    return bestImageDrawable(
      image,
      capabilities: capabilities,
      columns: columns,
      rows: rows,
    );
  }

  // NOTE: environment variable lookups are handled by [Environ].
}
