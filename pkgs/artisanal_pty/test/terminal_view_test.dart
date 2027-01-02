import 'package:artisanal_pty/widgets.dart';
import 'package:artisanal_widgets/testing.dart';
import 'package:artisanal_widgets/widgets.dart';
import 'package:test/test.dart';

VirtualTerminal _terminalWithScrollback() {
  final terminal = VirtualTerminal(width: 10, height: 2);
  terminal.writeText('one\r\ntwo\r\nthree\r\nfour\r\nfive');
  return terminal;
}

ScrollController _scrollbarController(WidgetTester tester) {
  final scrollbar =
      tester.elementsWhere((e) => e.widget is Scrollbar).first.widget
          as Scrollbar;
  return scrollbar.controller;
}

void main() {
  test('animateTo lands on target through host tick interception', () async {
    final terminal = _terminalWithScrollback();
    final tester = WidgetTester(screenWidth: 20, screenHeight: 10);
    addTearDown(tester.dispose);
    await tester.pumpWidget(TerminalView(terminal: terminal));

    final controller = _scrollbarController(tester);
    expect(controller.maxOffset, 3);
    expect(controller.offset, 3);

    final cmd = controller.animateTo(
      0,
      duration: const Duration(milliseconds: 96),
    );
    expect(cmd, isNotNull);
    expect(controller.offset, 3, reason: 'animateTo schedules, not snaps');

    final tick = await cmd!.execute();
    expect(tick, isNotNull);
    tester.sendMsg(tick!);

    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (controller.offset != 0 && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      tester.pump();
    }

    expect(controller.offset, 0);
    expect(terminal.scrollOffset, terminal.scrollbackLength);
  });

  test('animateTo snaps when motion is disabled', () async {
    final terminal = _terminalWithScrollback();
    final tester = WidgetTester(screenWidth: 20, screenHeight: 10);
    addTearDown(tester.dispose);
    await tester.pumpWidget(
      MotionScope(enabled: false, child: TerminalView(terminal: terminal)),
    );

    final controller = _scrollbarController(tester);
    expect(controller.offset, 3);

    final cmd = controller.animateTo(0);

    expect(cmd, isNull);
    expect(controller.offset, 0);
  });

  test('jumpTo cancels an in-flight animation', () async {
    final terminal = _terminalWithScrollback();
    final tester = WidgetTester(screenWidth: 20, screenHeight: 10);
    addTearDown(tester.dispose);
    await tester.pumpWidget(TerminalView(terminal: terminal));

    final controller = _scrollbarController(tester);
    final cmd = controller.animateTo(
      0,
      duration: const Duration(milliseconds: 96),
    );
    final tick = await cmd!.execute();

    controller.jumpTo(2);
    expect(controller.offset, 2);

    tester.sendMsg(tick!);
    expect(
      controller.offset,
      2,
      reason: 'stale tick from the cancelled animation must not move',
    );
  });
}
