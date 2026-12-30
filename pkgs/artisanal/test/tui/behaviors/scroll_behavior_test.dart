import 'package:artisanal/behaviors.dart';
import 'package:test/test.dart';

void main() {
  group('ScrollBehavior', () {
    test('clamps jumps, relative scrolls, and reports percent', () {
      final behavior = ScrollBehavior(viewportExtent: 10, contentExtent: 50);

      expect(behavior.maxOffset, 40);
      expect(behavior.offset, 0);
      expect(behavior.atTop, isTrue);
      expect(behavior.atBottom, isFalse);
      expect(behavior.scrollPercent, 0.0);

      expect(behavior.jumpTo(100), isTrue);
      expect(behavior.offset, 40);
      expect(behavior.atBottom, isTrue);
      expect(behavior.scrollPercent, 1.0);
      expect(behavior.jumpTo(40), isFalse);

      expect(behavior.scrollBy(-100), isTrue);
      expect(behavior.offset, 0);
      expect(behavior.scrollBy(-1), isFalse);
      expect(behavior.scrollBy(0), isFalse);
      expect(behavior.scrollBy(15), isTrue);
      expect(behavior.offset, 15);
      expect(behavior.scrollPercent, closeTo(0.375, 1e-9));
      expect(behavior.scrollToEnd(), isTrue);
      expect(behavior.offset, 40);
      expect(behavior.scrollToStart(), isTrue);
      expect(behavior.offset, 0);
    });

    test('updateMetrics clamps shrink and treats negative extents as zero', () {
      final behavior = ScrollBehavior(
        offset: 30,
        viewportExtent: 10,
        contentExtent: 50,
      );
      expect(behavior.offset, 30);
      expect(
        behavior.updateMetrics(viewportExtent: 10, contentExtent: 20),
        isTrue,
      );
      expect(behavior.offset, 10);
      expect(behavior.maxOffset, 10);

      expect(
        behavior.updateMetrics(viewportExtent: -5, contentExtent: -10),
        isTrue,
      );
      expect(behavior.viewportExtent, 0);
      expect(behavior.contentExtent, 0);
      expect(behavior.offset, 0);
      expect(behavior.scrollPercent, 0.0);
    });

    test(
      'stickToEnd follows growth while at end and releases on scroll up',
      () {
        final behavior = ScrollBehavior(stickToEnd: true);

        expect(
          behavior.updateMetrics(viewportExtent: 5, contentExtent: 20),
          isTrue,
        );
        expect(behavior.offset, 15, reason: 'initial empty view was at end');
        expect(
          behavior.updateMetrics(viewportExtent: 5, contentExtent: 30),
          isTrue,
        );
        expect(behavior.offset, 25);

        behavior.jumpTo(2);
        expect(
          behavior.updateMetrics(viewportExtent: 5, contentExtent: 40),
          isFalse,
        );
        expect(
          behavior.offset,
          2,
          reason: 'user scrolled away; growth stays put',
        );

        behavior.scrollToEnd();
        expect(behavior.offset, 35);
        expect(
          behavior.updateMetrics(viewportExtent: 5, contentExtent: 45),
          isTrue,
        );
        expect(behavior.offset, 40);

        behavior.stickToEnd = false;
        expect(
          behavior.updateMetrics(viewportExtent: 5, contentExtent: 60),
          isFalse,
        );
        expect(behavior.offset, 40);
      },
    );

    test('stickToEnd pins when the viewport shrinks while at the end', () {
      final behavior = ScrollBehavior(
        offset: 20,
        viewportExtent: 10,
        contentExtent: 30,
        stickToEnd: true,
      );
      expect(behavior.atBottom, isTrue);

      expect(
        behavior.updateMetrics(viewportExtent: 15, contentExtent: 30),
        isTrue,
      );
      expect(behavior.maxOffset, 15);
      expect(behavior.offset, 15);
    });

    test('wheelBy applies bounded steps and stops at edges', () {
      final behavior = ScrollBehavior(
        viewportExtent: 5,
        contentExtent: 20,
        wheelStep: 3,
      );

      expect(behavior.wheelBy(1), isTrue);
      expect(behavior.offset, 3);
      expect(behavior.wheelBy(1, step: 2), isTrue);
      expect(behavior.offset, 5);
      expect(behavior.wheelMovement(1), 3);
      expect(behavior.wheelBy(1), isTrue);
      expect(behavior.offset, 8);
      expect(behavior.wheelBy(1), isTrue);
      expect(behavior.offset, 11);
      expect(behavior.wheelBy(1), isTrue);
      expect(behavior.offset, 14);
      expect(behavior.wheelBy(1), isTrue);
      expect(behavior.offset, 15, reason: 'bounded at max');
      expect(behavior.wheelBy(1), isFalse);
      expect(behavior.offset, 15);
      expect(behavior.wheelBy(-1, step: 100), isTrue);
      expect(behavior.offset, 0);
      expect(behavior.wheelBy(-1), isFalse);
    });
  });
}
