import 'package:artisanal/artisanal.dart' as hosts;
import 'package:artisanal/bubbles.dart' as bubbles;
import 'package:artisanal/terminal.dart' as terminal;
import 'package:artisanal/tui.dart' as runtime;
import 'package:artisanal/uv.dart' as uv;
import 'package:test/test.dart';

class _DemoModel implements runtime.Model {
  const _DemoModel();

  @override
  runtime.Cmd? init() => null;

  @override
  (runtime.Model, runtime.Cmd?) update(runtime.Msg msg) => (this, null);

  @override
  String view() => 'demo';
}

void main() {
  test('stable runtime entrypoint exposes the core TUI surface', () {
    const model = _DemoModel();
    final options = runtime.ProgramConfig.resolve();
    final noSuspendSignal = runtime.ProgramConfig.resolve(
      options: [.sendSuspendSignal(false)],
    );
    final replay = runtime.ProgramReplay.script(
      const <runtime.ProgramReplayStep>[],
    );
    final terminal = runtime.StringTerminal();

    expect(model, isA<runtime.Model>());
    expect(options, isA<runtime.ProgramConfig>());
    expect(noSuspendSignal.sendSuspendSignal, isFalse);
    expect(terminal, isA<runtime.StringTerminal>());
    expect(replay.toStream(), isA<Stream<runtime.Msg>>());
    expect(runtime.runProgram, isA<Function>());
    expect(runtime.Cmd.quit, isA<Function>());
    expect(runtime.Cmd.suspend, isA<Function>());
    expect(runtime.SuspendMsg, isA<Type>());
    expect(runtime.ZoneInBoundsMsg, isA<Type>());
    expect(runtime.TuiTrace.log, isA<Function>());
    expect(runtime.CommandPaletteItem, isA<Type>());
    expect(runtime.CommandPaletteController, isA<Type>());
    expect(runtime.matchCommandPaletteItems, isA<Function>());
    expect(runtime.renderCommandPaletteBody, isA<Function>());
    expect(
      runtime.FrameLayout.vertical(const runtime.FrameArea(0, 0, 10, 4), const [
        runtime.FrameLength(1),
        runtime.FrameFill(),
      ]),
      const [runtime.FrameArea(0, 0, 10, 1), runtime.FrameArea(0, 1, 10, 3)],
    );
  });

  test('stable hosts entrypoint exposes backend and host helpers', () {
    final bridge = hosts.TerminalBridge();
    final backend = hosts.EmbeddedTerminalBackend(output: (_) {});
    final host = hosts.ProgramHost.bridge(bridge);
    const message = hosts.TerminalBridgeMessage.output('hi');
    const animationResult = hosts.InlineAnimationResult<int>(
      value: 1,
      duration: Duration(milliseconds: 10),
    );
    // ignore: deprecated_member_use_from_same_package
    final animation = hosts.InlineAnimation(
      terminal: hosts.StringTerminal(),
      renderConfig: const bubbles.RenderConfig(),
    );

    expect(bridge, isA<hosts.TerminalBridge>());
    expect(backend, isA<hosts.TerminalBackend>());
    expect(host, isA<hosts.ProgramHost>());
    expect(message.type, hosts.TerminalBridgeMessageType.output);
    expect(animationResult.success, isTrue);
    expect(animation, isA<hosts.InlineAnimation>());
    expect(hosts.BrowserTerminalHostServer.defaultPageHtml, isA<Function>());
    expect(
      hosts.SocketTerminalHostServer.resizeControlSequence,
      isA<Function>(),
    );
  });

  test('stable UV entrypoint exposes effects primitives', () {
    final filter = uv.ColorMatrixFilter.tint(const uv.UvRgb(255, 0, 0));
    final color = filter.matrix.transformColor(const uv.UvRgb(0, 0, 255));

    expect(color, const uv.UvRgb(128, 0, 128));
    expect(uv.TerminalRenderer, isA<Type>());
    expect(uv.cutAnsiByCells('hello', 1, 4), 'ell');
    expect(uv.truncateLeftAnsiByCells('hello', 2), 'llo');
    expect(uv.parsePrimaryDevAttrs, isA<Function>());
    expect(uv.parseTermcap, isA<Function>());
    expect(uv.Win32ControlKeyState, isA<Type>());
    expect(uv.parseWin32InputKeyEvent, isA<Function>());
    expect(uv.BufferFilter, isA<Type>());
    expect(uv.BufferRenderSink, isA<Type>());
    expect(uv.ScanlineFilter, isA<Type>());
  });

  test('stable terminal entrypoint exposes image protocol encoders', () {
    expect(terminal.KittyImage, isA<Type>());
    expect(terminal.ITerm2Image, isA<Type>());
    expect(terminal.SixelImage, isA<Type>());
  });
}
