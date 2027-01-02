import 'package:artisanal/style.dart' show Layout;
import 'package:artisanal/terminal.dart' show KeyType;
import 'package:artisanal_widgets/widgets.dart';
import 'package:test/test.dart';

import '../../example/motion_glide/main.dart' as example;
import 'package:artisanal_widgets/src/widgets/core/element.dart';
import 'package:artisanal_widgets/testing.dart';

void main() {
  test('selection springs highlight and count-up metric to rest', () async {
    final tester = WidgetTester(screenWidth: 80, screenHeight: 24);
    try {
      await tester.pumpWidget(example.MotionGlideDemo());
      expect(Layout.stripAnsi(tester.view), contains('Motion & Glide'));
      expect(tester.find.text('highlight 0.00'), isTrue);
      expect(tester.find.text('total 420'), isTrue);
      expect(tester.find.text('spring 1.00'), isTrue);
      expect(tester.find.text('DETAIL'), isTrue);
      // UV painters emitted meter fills/tracks and chart content.
      expect(Layout.stripAnsi(tester.view), contains('█'));
      expect(Layout.stripAnsi(tester.view), contains('░'));

      tester.sendSpecialKey(KeyType.down);
      final demo = _demoState(tester);
      final highlight = _highlightState(tester);
      expect(demo.selectedIndex, 1);
      expect(demo.metricTarget, 680);
      expect(demo.metricController.isAnimating, isTrue);
      expect(highlight.controller.isAnimating, isTrue);
      expect(highlight.animatedRow, 0.0);

      final clock = ManualClock();
      tester.sendAnimationTick(highlight.controller.id, clock.now);
      tester.sendAnimationTick(
        example.MotionGlideDemo.metricControllerId,
        clock.now,
      );
      var sawHighlightBetween = false;
      var sawCountBetween = false;
      var ticks = 0;
      while ((highlight.controller.isAnimating ||
              demo.metricController.isAnimating) &&
          ticks < 400) {
        clock.advance(const Duration(milliseconds: 16));
        if (highlight.controller.isAnimating) {
          tester.sendAnimationTick(highlight.controller.id, clock.now);
        }
        if (demo.metricController.isAnimating) {
          tester.sendAnimationTick(
            example.MotionGlideDemo.metricControllerId,
            clock.now,
          );
        }
        final row = highlight.animatedRow;
        final count = demo.metricController.value;
        if (row > 0 && row < 1) sawHighlightBetween = true;
        if (count > 420 && count < 680) sawCountBetween = true;
        ticks++;
      }

      expect(ticks, lessThan(400));
      expect(sawHighlightBetween, isTrue);
      expect(sawCountBetween, isTrue);
      expect(highlight.controller.isAnimating, isFalse);
      expect(demo.metricController.isAnimating, isFalse);
      expect(highlight.animatedRow, 1.0);
      expect(demo.metricController.value, 680.0);
      expect(tester.find.text('highlight 1.00'), isTrue);
      expect(tester.find.text('total 680'), isTrue);
      expect(tester.find.text('count 680.00'), isTrue);

      // A tick after rest is ignored.
      tester.sendAnimationTick(
        highlight.controller.id,
        clock.advance(const Duration(milliseconds: 16)),
      );
      expect(highlight.animatedRow, 1.0);
    } finally {
      await tester.dispose();
    }
  });

  test('sliding panel closes and reopens with SpringMotion', () async {
    final tester = WidgetTester(screenWidth: 80, screenHeight: 24);
    try {
      await tester.pumpWidget(example.MotionGlideDemo());
      final demo = _demoState(tester);
      expect(tester.find.text('DETAIL'), isTrue);

      tester.sendSpecialKey(KeyType.enter);
      expect(demo.panelOpen, isFalse);
      expect(demo.panelController.isAnimating, isTrue);
      final closeClock = ManualClock();
      final closedSamples = _drivePanel(tester, demo, closeClock);
      expect(closedSamples.any((value) => value > 0 && value < 1), isTrue);
      expect(demo.panelController.isAnimating, isFalse);
      expect(demo.panelController.value, 0.0);
      expect(tester.find.text('spring 0.00'), isTrue);
      expect(tester.find.text('DETAIL'), isFalse);

      tester.sendSpecialKey(KeyType.enter);
      expect(demo.panelOpen, isTrue);
      expect(demo.panelController.isAnimating, isTrue);
      final openClock = ManualClock();
      final openSamples = _drivePanel(tester, demo, openClock);
      expect(openSamples.any((value) => value > 0 && value < 1), isTrue);
      expect(demo.panelController.isAnimating, isFalse);
      expect(demo.panelController.value, 1.0);
      expect(tester.find.text('spring 1.00'), isTrue);
      expect(tester.find.text('DETAIL'), isTrue);
    } finally {
      await tester.dispose();
    }
  });

  test(
    'MotionScope reduced motion snaps selection, metric and panel',
    () async {
      final tester = WidgetTester(screenWidth: 80, screenHeight: 24);
      try {
        await tester.pumpWidget(
          MotionScope(enabled: false, child: example.MotionGlideDemo()),
        );
        final demo = _demoState(tester);
        final highlight = _highlightState(tester);
        expect(highlight.controller.disableAnimations, isTrue);
        expect(demo.panelController.disableAnimations, isTrue);
        expect(demo.metricController.disableAnimations, isTrue);

        tester.sendSpecialKey(KeyType.down);
        expect(highlight.controller.isAnimating, isFalse);
        expect(highlight.animatedRow, 1.0);
        expect(demo.metricController.isAnimating, isFalse);
        expect(demo.metricController.value, 680.0);
        expect(tester.find.text('highlight 1.00'), isTrue);
        expect(tester.find.text('total 680'), isTrue);
        expect(tester.find.text('count 680.00'), isTrue);

        tester.sendSpecialKey(KeyType.enter);
        expect(demo.panelController.isAnimating, isFalse);
        expect(demo.panelController.value, 0.0);
        expect(tester.find.text('spring 0.00'), isTrue);
        expect(tester.find.text('DETAIL'), isFalse);
      } finally {
        await tester.dispose();
      }
    },
  );
}

example.MotionGlideDemoState _demoState(WidgetTester tester) {
  final element = tester
      .elementsWhere(
        (element) =>
            element is StatefulElement &&
            element.state is example.MotionGlideDemoState,
      )
      .single;
  return (element as StatefulElement).state as example.MotionGlideDemoState;
}

example.GlideSelectionHighlightState _highlightState(WidgetTester tester) {
  final element = tester
      .elementsWhere(
        (element) =>
            element is StatefulElement &&
            element.state is example.GlideSelectionHighlightState,
      )
      .single;
  return (element as StatefulElement).state
      as example.GlideSelectionHighlightState;
}

List<double> _drivePanel(
  WidgetTester tester,
  example.MotionGlideDemoState demo,
  ManualClock clock,
) {
  tester.sendAnimationTick(
    example.MotionGlideDemo.panelControllerId,
    clock.now,
  );
  final samples = <double>[];
  var ticks = 0;
  while (demo.panelController.isAnimating && ticks < 400) {
    clock.advance(const Duration(milliseconds: 16));
    tester.sendAnimationTick(
      example.MotionGlideDemo.panelControllerId,
      clock.now,
    );
    samples.add(demo.panelController.value);
    ticks++;
  }
  expect(ticks, lessThan(400));
  return samples;
}
