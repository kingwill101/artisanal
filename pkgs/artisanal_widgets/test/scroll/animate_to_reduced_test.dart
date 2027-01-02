import 'package:artisanal/runtime.dart' show Cmd, Msg;
import 'package:artisanal_widgets/testing.dart';
import 'package:artisanal_widgets/widgets.dart';
import 'package:test/test.dart';

import '../testing/loose_layout_host.dart';

class _AnimateTriggerMsg extends Msg {
  const _AnimateTriggerMsg();
}

/// Host that starts a controller animation when it receives
/// [_AnimateTriggerMsg], recording the animateTo [Cmd] so tests can assert
/// whether an animated or snapped move was scheduled.
class _AnimateTrigger extends StatefulWidget {
  _AnimateTrigger({
    required this.controller,
    required this.target,
    required this.results,
  });

  final WidgetScrollController controller;
  final int target;
  final List<Cmd?> results;

  @override
  State<_AnimateTrigger> createState() => _AnimateTriggerState();
}

class _AnimateTriggerState extends State<_AnimateTrigger> {
  @override
  Cmd? handleUpdate(Msg msg) {
    if (msg is _AnimateTriggerMsg) {
      final cmd = widget.controller.animateTo(
        widget.target,
        duration: const Duration(milliseconds: 96),
      );
      widget.results.add(cmd);
      return cmd;
    }
    return super.handleUpdate(msg);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 30,
      height: 5,
      child: SingleChildScrollView(
        controller: widget.controller,
        child: Column(children: List.generate(30, (i) => Text('Line $i'))),
      ),
    );
  }
}

Widget _scrollView(WidgetScrollController controller) {
  return Container(
    width: 30,
    height: 5,
    child: SingleChildScrollView(
      controller: controller,
      child: Column(children: List.generate(30, (i) => Text('Line $i'))),
    ),
  );
}

void main() {
  group('SingleChildScrollView animateTo motion policy', () {
    test('reduced motion host snaps animateTo with no tick Cmd', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      final controller = WidgetScrollController();
      await tester.pumpWidget(
        MotionScope(
          enabled: false,
          child: LooseLayoutHost(child: _scrollView(controller)),
        ),
      );

      expect(controller.disableAnimations, isTrue);
      expect(controller.maxOffset, greaterThan(20));

      final cmd = controller.animateTo(
        20,
        duration: const Duration(milliseconds: 96),
      );

      expect(cmd, isNull);
      expect(controller.offset, 20);
    });

    test(
      'reduced motion host snaps ListView animateTo with no tick Cmd',
      () async {
        final tester = WidgetTester();
        addTearDown(() => tester.dispose());

        final controller = WidgetScrollController();
        await tester.pumpWidget(
          MotionScope(
            enabled: false,
            child: LooseLayoutHost(
              child: Container(
                width: 30,
                height: 5,
                child: ListView(
                  controller: controller,
                  children: List.generate(30, (i) => Text('Line $i')),
                ),
              ),
            ),
          ),
        );

        expect(controller.disableAnimations, isTrue);
        expect(controller.maxOffset, greaterThan(20));

        final cmd = controller.animateTo(
          20,
          duration: const Duration(milliseconds: 96),
        );

        expect(cmd, isNull);
        expect(controller.offset, 20);
      },
    );

    test('enabled motion host animates animateTo to the target', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      final controller = WidgetScrollController();
      final results = <Cmd?>[];
      await tester.pumpWidget(
        MotionScope(
          enabled: true,
          child: LooseLayoutHost(
            child: _AnimateTrigger(
              controller: controller,
              target: 20,
              results: results,
            ),
          ),
        ),
      );

      expect(controller.disableAnimations, isFalse);
      expect(controller.offset, 0);
      expect(controller.maxOffset, greaterThan(20));

      tester.sendMsg(const _AnimateTriggerMsg());
      expect(results, hasLength(1));
      expect(results.single, isNotNull);

      await tester.pumpAndSettle();

      expect(controller.offset, 20);
    });
  });
}
