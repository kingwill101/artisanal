import 'package:artisanal/terminal.dart' show KeyType;
import 'package:artisanal/tui.dart' show Cmd, KeyMsg, Msg;
import 'package:artisanal_widgets/src/widgets/components/_picker_scroll_controller.dart';
import 'package:artisanal_widgets/testing.dart';
import 'package:artisanal_widgets/widgets.dart';
import 'package:test/test.dart';

import '../testing/loose_layout_host.dart';

/// Hosts a picker-style scroll view whose selected row the test moves.
///
/// 'a' starts an [animateTo] toward the bottom; 'b' moves the selection
/// to the last row and requests a reveal — the two must not fight: the
/// reveal waits for the in-flight animation instead of jumping, which
/// would cancel it, and applies once the animation settles.
class _PickerHost extends StatefulWidget {
  _PickerHost({required this.controller});

  final PickerScrollController controller;

  @override
  State<_PickerHost> createState() => _PickerHostState();
}

class _PickerHostState extends State<_PickerHost> {
  int _selected = 2;

  @override
  Cmd? handleIntercept(Msg msg) {
    if (msg is! KeyMsg || msg.key.type != KeyType.runes) return null;
    final char = String.fromCharCodes(msg.key.runes);
    if (char == 'a') {
      return widget.controller.animateTo(
        10,
        duration: const Duration(milliseconds: 200),
      );
    }
    if (char == 'b') {
      setState(() => _selected = 28);
      widget.controller.revealSelection();
      return null;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final rows = List.generate(30, (i) => Text('Item $i'));
    widget.controller.selectedRow = rows[_selected];
    return Container(
      width: 30,
      height: 5,
      child: SingleChildScrollView(
        controller: widget.controller,
        child: Column(children: rows),
      ),
    );
  }
}

void main() {
  group('PickerScrollController reveal vs animateTo', () {
    test('reveal does not jump while animateTo is in flight', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      final controller = PickerScrollController();

      await tester.pumpWidget(
        LooseLayoutHost(child: _PickerHost(controller: controller)),
      );
      expect(controller.offset, 0);
      expect(controller.maxOffset, 25);

      // Start the animation, then (synchronously, before any tick can
      // fire) move the selection and request a reveal. The reveal
      // target (24) must not be jumped to yet: that would cancel the
      // in-flight animation.
      tester.sendKey('a');
      tester.sendKey('b');
      expect(controller.offset, 0, reason: tester.view);

      // The animation runs to its target (10, where row 28 is not yet
      // visible) in real time — pumpAndSettle false-settles during the
      // eased tail — then the pending reveal applies on the next layout.
      final sw = Stopwatch()..start();
      while (controller.offset < 10 &&
          sw.elapsed < const Duration(seconds: 3)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        tester.pump();
      }
      await Future<void>.delayed(const Duration(milliseconds: 400));
      tester.pump();
      expect(controller.offset, 24, reason: tester.view);
    });
  });
}
