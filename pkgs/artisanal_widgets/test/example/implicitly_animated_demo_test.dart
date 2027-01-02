import 'package:artisanal/terminal.dart' show KeyType;
import 'package:artisanal_widgets/src/widgets/core/element.dart'
    show StatefulElement;
import 'package:artisanal_widgets/testing.dart';
import 'package:artisanal_widgets/widgets.dart' as w;
import 'package:test/test.dart';

import '../../example/implicitly_animated/main.dart';

void main() {
  test('arrow keys resize height without scrolling the demo page', () async {
    // Small height: the content is taller than the viewport, so the
    // scroll view could consume arrows for scrolling. The demo
    // intercepts them for height instead (step 2, clamped 1..10).
    final tester = WidgetTester(screenWidth: 80, screenHeight: 12);
    addTearDown(tester.dispose);
    await tester.pumpWidget(ImplicitlyAnimatedDemo());
    expect(tester.view, contains('Target Height: 3'));

    tester.sendSpecialKey(KeyType.down);
    tester.pump();
    expect(tester.view, contains('Target Height: 1'));

    tester.sendSpecialKey(KeyType.down);
    tester.sendSpecialKey(KeyType.down);
    tester.pump();
    expect(tester.view, contains('Target Height: 1'));
    // No scroll happened: the title is still on screen.
    expect(tester.view, contains('ImplicitlyAnimatedWidget Demo'));

    tester.sendSpecialKey(KeyType.up);
    tester.pump();
    expect(tester.view, contains('Target Height: 3'));
    expect(tester.view, contains('ImplicitlyAnimatedWidget Demo'));
  });

  test('AnimatedBox animates width and height together', () async {
    final tester = WidgetTester(screenWidth: 60, screenHeight: 12);
    addTearDown(tester.dispose);
    await tester.pumpWidget(
      AnimatedBox(
        targetWidth: 20,
        targetHeight: 3,
        duration: const Duration(milliseconds: 800),
        child: w.Text('x'),
      ),
    );
    await tester.pumpWidget(
      AnimatedBox(
        targetWidth: 40,
        targetHeight: 7,
        duration: const Duration(milliseconds: 800),
        child: w.Text('x'),
      ),
    );

    final element =
        tester
                .elementsWhere(
                  (e) =>
                      e is StatefulElement &&
                      e.state is w.AnimatedWidgetBaseState,
                )
                .single
            as StatefulElement;
    final state = element.state as w.AnimatedWidgetBaseState;
    expect(state.controller.isAnimating, isTrue);

    final clock = ManualClock();
    tester.sendAnimationTick(state.controller.id, clock.now);
    tester.advanceAnimation(
      state.controller.id,
      clock,
      delta: const Duration(milliseconds: 400),
    );

    final box =
        tester.elementsWhere((e) => e.widget is w.SizedBox).single.widget
            as w.SizedBox;
    // Halfway through an 800ms linear tween both dimensions are midway.
    expect(box.width, 30);
    expect(box.height, 5);
  });
}
