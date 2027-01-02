import 'dart:async';

import 'package:artisanal/style.dart' show ColorProfile;
import 'package:artisanal/terminal.dart' show Terminal, RawModeGuard;

/// A minimal mock terminal for widget and Program tests that need a
/// [Terminal] without touching real stdio.
///
/// Internal to the testing harness: deliberately not exported by the public
/// `testing.dart` barrel. When [captureOperations] is false (the
/// [WidgetTester] path) the operations log stays empty so long-running
/// tests do not accumulate unbounded history.
class TestTerminal implements Terminal {
  TestTerminal({
    this.terminalWidth = 80,
    this.terminalHeight = 24,
    this.captureOperations = false,
  });

  int terminalWidth;
  int terminalHeight;

  /// Whether calls are appended to [operations].
  final bool captureOperations;

  final List<String> operations = [];
  final List<String> output = [];
  final StreamController<List<int>> _inputController =
      StreamController<List<int>>.broadcast();

  bool rawModeEnabled = false;
  bool altScreenEnabled = false;
  bool cursorHidden = false;
  bool mouseEnabled = false;
  bool bracketedPasteEnabled = false;
  bool disposed = false;

  String? _lastWrittenView;

  void _record(String operation) {
    if (captureOperations) operations.add(operation);
  }

  /// The last string written via [writeln] — the most recent rendered view.
  String get lastView => _lastWrittenView ?? '';

  /// All content written via [write]/[writeln].
  String get allOutput => output.join();

  /// Number of terminal writes captured so far.
  int get writeCount => output.length;

  /// Joins only writes at or after [offset], without copying earlier history.
  String outputSinceWrite(int offset) {
    final result = StringBuffer();
    for (var i = offset.clamp(0, output.length); i < output.length; i++) {
      result.write(output[i]);
    }
    return result.toString();
  }

  /// Drops captured terminal output.
  void clearOutput() {
    output.clear();
    _lastWrittenView = null;
  }

  @override
  int get width => terminalWidth;

  @override
  int get height => terminalHeight;

  @override
  ({int width, int height}) get size => (width: width, height: height);

  @override
  bool get isTerminal => true;

  @override
  bool get supportsAnsi => true;

  @override
  ColorProfile get colorProfile => ColorProfile.trueColor;

  @override
  Stream<List<int>> get input => _inputController.stream;

  void sendInput(List<int> bytes) {
    _inputController.add(bytes);
  }

  void sendError(Object error) {
    _inputController.addError(error);
  }

  void sendKey(int byte) {
    sendInput([byte]);
  }

  @override
  void write(String data) {
    output.add(data);
    _record('write: $data');
  }

  @override
  void writeln([String data = '']) {
    output.add('$data\n');
    _record('writeln: $data');
    _lastWrittenView = data;
  }

  @override
  Future<void> flush() async {
    _record('flush');
  }

  @override
  Future<String?> query(
    String query, {
    Duration timeout = const Duration(seconds: 2),
  }) async {
    _record('query: $query');
    return null;
  }

  @override
  RawModeGuard enableRawMode() {
    rawModeEnabled = true;
    _record('enableRawMode');
    return RawModeGuard(
      wasEchoMode: true,
      wasLineMode: true,
      restore: disableRawMode,
    );
  }

  @override
  void disableRawMode() {
    rawModeEnabled = false;
    _record('disableRawMode');
  }

  @override
  bool get isRawMode => rawModeEnabled;

  @override
  void enterAltScreen() {
    altScreenEnabled = true;
    _record('enterAltScreen');
  }

  @override
  void exitAltScreen() {
    altScreenEnabled = false;
    _record('exitAltScreen');
  }

  @override
  bool get isAltScreen => altScreenEnabled;

  @override
  void hideCursor() {
    cursorHidden = true;
    _record('hideCursor');
  }

  @override
  void showCursor() {
    cursorHidden = false;
    _record('showCursor');
  }

  @override
  void saveCursor() {
    _record('saveCursor');
  }

  @override
  void restoreCursor() {
    _record('restoreCursor');
  }

  @override
  void moveCursor(int row, int col) {
    _record('moveCursor($row, $col)');
  }

  @override
  void cursorHome() {
    _record('cursorHome');
  }

  @override
  void cursorUp([int lines = 1]) {
    _record('cursorUp($lines)');
  }

  @override
  void cursorDown([int lines = 1]) {
    _record('cursorDown($lines)');
  }

  @override
  void cursorRight([int cols = 1]) {
    _record('cursorRight($cols)');
  }

  @override
  void cursorLeft([int cols = 1]) {
    _record('cursorLeft($cols)');
  }

  @override
  void cursorToColumn(int col) {
    _record('cursorToColumn($col)');
  }

  @override
  void enableMouse() {
    mouseEnabled = true;
    _record('enableMouse');
  }

  @override
  void enableMouseCellMotion() {
    mouseEnabled = true;
    _record('enableMouseCellMotion');
  }

  @override
  void enableMouseAllMotion() {
    mouseEnabled = true;
    _record('enableMouseAllMotion');
  }

  @override
  void disableMouse() {
    mouseEnabled = false;
    _record('disableMouse');
  }

  @override
  bool get isMouseEnabled => mouseEnabled;

  @override
  void enableBracketedPaste() {
    bracketedPasteEnabled = true;
    _record('enableBracketedPaste');
  }

  @override
  void disableBracketedPaste() {
    bracketedPasteEnabled = false;
    _record('disableBracketedPaste');
  }

  @override
  bool get isBracketedPasteEnabled => bracketedPasteEnabled;

  @override
  void enableFocusReporting() {
    _record('enableFocusReporting');
  }

  @override
  void disableFocusReporting() {
    _record('disableFocusReporting');
  }

  @override
  void setTitle(String title) {
    _record('setTitle($title)');
  }

  @override
  void setProgressBar(int state, int value) {
    _record('setProgressBar($state, $value)');
  }

  @override
  void bell() {
    _record('bell');
  }

  @override
  ({bool useTabs, bool useBackspace}) optimizeMovements() =>
      (useTabs: false, useBackspace: true);

  @override
  void clearScreen() {
    _record('clearScreen');
  }

  @override
  void clearToEnd() {
    _record('clearToEnd');
  }

  @override
  void clearToStart() {
    _record('clearToStart');
  }

  @override
  void clearLine() {
    _record('clearLine');
  }

  @override
  void clearLineToEnd() {
    _record('clearLineToEnd');
  }

  @override
  void clearLineToStart() {
    _record('clearLineToStart');
  }

  @override
  void clearPreviousLines(int lines) {
    _record('clearPreviousLines($lines)');
  }

  @override
  void scrollUp([int lines = 1]) {
    _record('scrollUp($lines)');
  }

  @override
  void scrollDown([int lines = 1]) {
    _record('scrollDown($lines)');
  }

  @override
  int readByte() => -1;

  @override
  String? readLine() => null;

  @override
  void dispose() {
    disposed = true;
    _record('dispose');
    _inputController.close();
  }

  /// Checks if terminal was properly restored after a panic.
  bool get isProperlyRestored {
    return !rawModeEnabled &&
        !altScreenEnabled &&
        !cursorHidden &&
        !mouseEnabled &&
        !bracketedPasteEnabled;
  }

  /// Clears recorded operations and output (useful between test phases).
  void clearOperations() {
    operations.clear();
    clearOutput();
  }
}
