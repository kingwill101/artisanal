import 'renderer.dart' show Renderer;
import 'renderer_stub.dart' show TerminalRenderer;

Renderer createDefaultRenderer() => TerminalRenderer();
