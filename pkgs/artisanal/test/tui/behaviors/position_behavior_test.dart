import 'package:artisanal/behaviors.dart';
import 'package:test/test.dart';

void main() {
  group('PopupRect', () {
    test('uses inclusive-exclusive cell bounds', () {
      const rect = PopupRect.fromLTRB(left: 2, top: 3, right: 7, bottom: 6);
      expect(rect.x, 2);
      expect(rect.y, 3);
      expect(rect.width, 5);
      expect(rect.height, 3);
      expect(rect.contains(2, 3), isTrue);
      expect(rect.contains(6, 5), isTrue);
      expect(rect.contains(7, 5), isFalse);
      expect(rect.contains(6, 6), isFalse);
      expect(rect, const PopupRect(x: 2, y: 3, width: 5, height: 3));
    });
  });

  group('PositionBehavior', () {
    const bounds = PopupRect(x: 0, y: 0, width: 80, height: 24);
    const anchor = PopupRect(x: 10, y: 5, width: 10, height: 2);

    test('places below the anchor with offset and start alignment', () {
      const behavior = PositionBehavior(offset: 1);
      final result = behavior.place(
        anchor: anchor,
        width: 20,
        height: 6,
        bounds: bounds,
      );

      expect(result.rect, const PopupRect(x: 10, y: 8, width: 20, height: 6));
      expect(result.side, PopupSide.below);
      expect(result.align, PopupAlign.start);
      expect(result.flipped, isFalse);
      expect(result.clamped, isFalse);
      expect(result.fitted, isFalse);
    });

    test('applies center and end cross-axis alignment', () {
      final center = const PositionBehavior(alignment: PopupAlign.center)
          .place(anchor: anchor, width: 4, height: 3, bounds: bounds);
      expect(center.rect.x, 13);
      expect(center.rect.y, 7);
      expect(center.align, PopupAlign.center);

      final end = const PositionBehavior(alignment: PopupAlign.end)
          .place(anchor: anchor, width: 4, height: 3, bounds: bounds);
      expect(end.rect.x, 16);
      expect(end.rect.y, 7);
    });

    test('flips above when below would overflow the bottom edge', () {
      const bottomAnchor = PopupRect(x: 10, y: 20, width: 10, height: 2);
      final result = const PositionBehavior().place(
        anchor: bottomAnchor,
        width: 20,
        height: 6,
        bounds: bounds,
      );

      expect(result.side, PopupSide.above);
      expect(result.flipped, isTrue);
      expect(result.clamped, isFalse);
      expect(result.rect, const PopupRect(x: 10, y: 14, width: 20, height: 6));
    });

    test('falls through side preference to the right and left', () {
      const tallAnchor = PopupRect(x: 0, y: 0, width: 10, height: 8);
      final right =
          const PositionBehavior(
            sidePreference: <PopupSide>[
              PopupSide.below,
              PopupSide.above,
              PopupSide.right,
            ],
          ).place(
            anchor: tallAnchor,
            width: 10,
            height: 4,
            bounds: const PopupRect(x: 0, y: 0, width: 30, height: 8),
          );
      expect(right.side, PopupSide.right);
      expect(right.flipped, isTrue);
      expect(right.rect, const PopupRect(x: 10, y: 0, width: 10, height: 4));

      final left =
          const PositionBehavior(sidePreference: <PopupSide>[PopupSide.left])
              .place(
                anchor: const PopupRect(x: 20, y: 0, width: 10, height: 8),
                width: 10,
                height: 4,
                bounds: const PopupRect(x: 0, y: 0, width: 30, height: 8),
              );
      expect(left.side, PopupSide.left);
      expect(left.flipped, isFalse);
      expect(left.rect, const PopupRect(x: 10, y: 0, width: 10, height: 4));
    });

    test('shrinks to bounds with fit and clamps when no side fits', () {
      const smallBounds = PopupRect(x: 0, y: 0, width: 20, height: 10);
      const middleAnchor = PopupRect(x: 5, y: 4, width: 10, height: 2);
      final result = const PositionBehavior().place(
        anchor: middleAnchor,
        width: 15,
        height: 20,
        bounds: smallBounds,
      );

      expect(result.fitted, isTrue);
      expect(result.clamped, isTrue);
      expect(result.side, PopupSide.below);
      expect(result.flipped, isFalse);
      expect(result.rect, const PopupRect(x: 5, y: 0, width: 15, height: 10));
    });

    test('fit shrinks width independently of height', () {
      final result = const PositionBehavior().place(
        anchor: const PopupRect(x: 0, y: 0, width: 2, height: 2),
        width: 20,
        height: 4,
        bounds: const PopupRect(x: 0, y: 0, width: 10, height: 10),
      );

      expect(result.fitted, isTrue);
      expect(result.rect, const PopupRect(x: 0, y: 2, width: 10, height: 4));
    });

    test('fit false and clamp false preserves desired size and overflow', () {
      final result = const PositionBehavior(fit: false, clamp: false).place(
        anchor: const PopupRect(x: 5, y: 4, width: 10, height: 2),
        width: 15,
        height: 20,
        bounds: const PopupRect(x: 0, y: 0, width: 20, height: 10),
      );

      expect(result.fitted, isFalse);
      expect(result.clamped, isFalse);
      expect(result.rect, const PopupRect(x: 5, y: 6, width: 15, height: 20));
    });

    test('fit false with clamp true clamps at bounds origin', () {
      final result = const PositionBehavior(fit: false).place(
        anchor: const PopupRect(x: 5, y: 4, width: 10, height: 2),
        width: 15,
        height: 20,
        bounds: const PopupRect(x: 0, y: 0, width: 20, height: 10),
      );

      expect(result.fitted, isFalse);
      expect(result.clamped, isTrue);
      expect(result.rect, const PopupRect(x: 5, y: 0, width: 15, height: 20));
    });

    test('centers vertical alignment for side placement', () {
      final result =
          const PositionBehavior(
            sidePreference: <PopupSide>[PopupSide.right],
            alignment: PopupAlign.center,
          ).place(
            anchor: const PopupRect(x: 10, y: 5, width: 10, height: 10),
            width: 8,
            height: 4,
            bounds: const PopupRect(x: 0, y: 0, width: 80, height: 20),
          );

      expect(result.rect, const PopupRect(x: 20, y: 8, width: 8, height: 4));
      expect(result.side, PopupSide.right);
    });
  });
}
