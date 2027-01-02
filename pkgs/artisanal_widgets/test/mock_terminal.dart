import 'package:artisanal_widgets/src/widgets/testing/test_terminal.dart';

export 'package:artisanal_widgets/src/widgets/testing/test_terminal.dart'
    show TestTerminal;

/// Backwards-compatible name for the shared [TestTerminal].
///
/// Program-level tests capture operations; the widget tester uses
/// [TestTerminal] directly with capture off. (`export ... show TestTerminal
/// as MockTerminal` is not valid Dart, hence the subclass.)
class MockTerminal extends TestTerminal {
  MockTerminal({
    super.terminalWidth = 80,
    super.terminalHeight = 24,
    super.captureOperations = true,
  });
}
