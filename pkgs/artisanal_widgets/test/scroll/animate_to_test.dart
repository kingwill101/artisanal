import 'package:artisanal/runtime.dart' show Cmd, Msg;
import 'package:artisanal_widgets/testing.dart';
import 'package:artisanal_widgets/widgets.dart';
import 'package:test/test.dart';

import '../testing/loose_layout_host.dart';

WidgetScrollController _controllerWithRange() {
  final controller = WidgetScrollController();
  controller.updateMetrics(viewportExtent: 10, contentExtent: 210);
  return controller;
}

/// Executes the first tick [Cmd] animateTo scheduled and returns its msg.
Future<ScrollAnimateTickMsg> _firstTick(Cmd? cmd) async {
  expect(cmd, isNotNull);
  final msg = await cmd!.execute();
  expect(msg, isA<ScrollAnimateTickMsg>());
  return msg! as ScrollAnimateTickMsg;
}

class _AnimateTriggerMsg extends Msg {
  const _AnimateTriggerMsg();
}

/// Host that starts a controller animation when it receives
/// [_AnimateTriggerMsg], returning the animateTo Cmd from handleUpdate so
/// the real Cmd.tick chain drives the scroll view.
class _AnimateTrigger extends StatefulWidget {
  _AnimateTrigger({required this.controller, required this.target});

  final WidgetScrollController controller;
  final int target;

  @override
  State<_AnimateTrigger> createState() => _AnimateTriggerState();
}

class _AnimateTriggerState extends State<_AnimateTrigger> {
  @override
  Cmd? handleUpdate(Msg msg) {
    if (msg is _AnimateTriggerMsg) {
      return widget.controller.animateTo(
        widget.target,
        duration: const Duration(milliseconds: 96),
      );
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

/// Same trigger pattern as [_AnimateTrigger], hosting a [ListView] so its
/// tick forwarding is exercised end to end.
class _ListViewAnimateTrigger extends StatefulWidget {
  _ListViewAnimateTrigger({required this.controller, required this.target});

  final WidgetScrollController controller;
  final int target;

  @override
  State<_ListViewAnimateTrigger> createState() =>
      _ListViewAnimateTriggerState();
}

class _ListViewAnimateTriggerState extends State<_ListViewAnimateTrigger> {
  @override
  Cmd? handleUpdate(Msg msg) {
    if (msg is _AnimateTriggerMsg) {
      return widget.controller.animateTo(
        widget.target,
        duration: const Duration(milliseconds: 96),
      );
    }
    return super.handleUpdate(msg);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 30,
      height: 5,
      child: ListView(
        controller: widget.controller,
        children: List.generate(30, (i) => Text('Line $i')),
      ),
    );
  }
}

void main() {
  group('WidgetScrollController.animateTo', () {
    test('progresses monotonically and lands exactly on target', () async {
      final controller = _controllerWithRange();
      final cmd = controller.animateTo(
        100,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
      );
      expect(controller.offset, 0);

      final first = await _firstTick(cmd);
      expect(first.controller, same(controller));
      final t0 = first.time;

      var next = controller.handleAnimateTick(first);
      expect(controller.offset, 0);
      expect(next, isNotNull);
      final offsets = [controller.offset];

      for (final millis in [50, 100]) {
        next = controller.handleAnimateTick(
          ScrollAnimateTickMsg(
            controller,
            t0.add(Duration(milliseconds: millis)),
            generation: first.generation,
          ),
        );
        expect(next, isNotNull);
        offsets.add(controller.offset);
        expect(controller.offset, greaterThan(0));
        expect(controller.offset, lessThan(100));
      }

      next = controller.handleAnimateTick(
        ScrollAnimateTickMsg(
          controller,
          t0.add(const Duration(milliseconds: 200)),
          generation: first.generation,
        ),
      );
      expect(next, isNull);
      offsets.add(controller.offset);
      expect(controller.offset, 100);

      for (var i = 1; i < offsets.length; i++) {
        expect(offsets[i], greaterThanOrEqualTo(offsets[i - 1]));
      }
    });

    test('snaps instantly when animations are disabled', () {
      final controller = _controllerWithRange()..disableAnimations = true;
      final cmd = controller.animateTo(50);
      expect(cmd, isNull);
      expect(controller.offset, 50);
    });

    test('snaps instantly for zero duration', () {
      final controller = _controllerWithRange();
      final cmd = controller.animateTo(50, duration: Duration.zero);
      expect(cmd, isNull);
      expect(controller.offset, 50);
    });

    test('jumpTo cancels an in-flight animation', () async {
      final controller = _controllerWithRange();
      final first = await _firstTick(
        controller.animateTo(100, duration: const Duration(milliseconds: 200)),
      );

      controller.jumpTo(42);
      final result = controller.handleAnimateTick(
        ScrollAnimateTickMsg(
          controller,
          first.time.add(const Duration(milliseconds: 100)),
          generation: first.generation,
        ),
      );
      expect(result, isNull);
      expect(controller.offset, 42);
    });

    test('scrollBy cancels an in-flight animation', () async {
      final controller = _controllerWithRange();
      controller.jumpTo(42);
      final first = await _firstTick(
        controller.animateTo(100, duration: const Duration(milliseconds: 200)),
      );

      controller.scrollBy(1);
      final result = controller.handleAnimateTick(
        ScrollAnimateTickMsg(
          controller,
          first.time.add(const Duration(milliseconds: 100)),
          generation: first.generation,
        ),
      );
      expect(result, isNull);
      expect(controller.offset, 43);
    });

    test('clamps the target to the scroll range', () async {
      final controller = _controllerWithRange();
      final first = await _firstTick(
        controller.animateTo(9999, duration: const Duration(milliseconds: 200)),
      );

      expect(controller.handleAnimateTick(first), isNotNull);
      final result = controller.handleAnimateTick(
        ScrollAnimateTickMsg(
          controller,
          first.time.add(const Duration(milliseconds: 200)),
          generation: first.generation,
        ),
      );
      expect(result, isNull);
      expect(controller.offset, controller.maxOffset);
    });
  });

  group('ScrollController.animateTo through the abstract type', () {
    test(
      'animates a WidgetScrollController held as ScrollController',
      () async {
        final widgetController = _controllerWithRange();
        final ScrollController controller = widgetController;

        final cmd = controller.animateTo(
          100,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOut,
        );
        expect(cmd, isNotNull);
        expect(controller.offset, 0);

        final first = await _firstTick(cmd);
        expect(first.controller, same(widgetController));

        expect(widgetController.handleAnimateTick(first), isNotNull);
        expect(controller.offset, 0);

        final result = widgetController.handleAnimateTick(
          ScrollAnimateTickMsg(
            widgetController,
            first.time.add(const Duration(milliseconds: 200)),
            generation: first.generation,
          ),
        );
        expect(result, isNull);
        expect(controller.offset, 100);
      },
    );

    test('snaps instantly when animations are disabled', () {
      final ScrollController controller = _controllerWithRange()
        ..disableAnimations = true;
      final cmd = controller.animateTo(50);
      expect(cmd, isNull);
      expect(controller.offset, 50);
    });

    test('snaps instantly for a controller using the default member', () {
      final ScrollController controller = ListViewController()
        ..setViewportHeight(10)
        ..setContentHeight(210);
      final cmd = controller.animateTo(60);
      expect(cmd, isNull);
      expect(controller.offset, 60);
    });
  });

  group('ListView integration', () {
    test('drives the offset to target through the tick chain', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      final controller = WidgetScrollController();
      await tester.pumpWidget(
        LooseLayoutHost(
          child: _ListViewAnimateTrigger(controller: controller, target: 20),
        ),
      );
      expect(controller.offset, 0);
      expect(controller.maxOffset, greaterThan(20));

      tester.sendMsg(const _AnimateTriggerMsg());
      await tester.pumpAndSettle();

      expect(controller.offset, 20);
    });
  });

  group('SingleChildScrollView integration', () {
    test('drives the offset to target through the tick chain', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      final controller = WidgetScrollController();
      await tester.pumpWidget(
        LooseLayoutHost(
          child: _AnimateTrigger(controller: controller, target: 20),
        ),
      );
      expect(controller.offset, 0);
      expect(controller.maxOffset, greaterThan(20));

      tester.sendMsg(const _AnimateTriggerMsg());
      await tester.pumpAndSettle();

      expect(controller.offset, 20);
    });
  });
}
