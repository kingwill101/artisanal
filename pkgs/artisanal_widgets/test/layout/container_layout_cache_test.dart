import 'package:artisanal/style.dart' show Border;
import 'package:artisanal_widgets/src/widgets/layout/container.dart';
import 'package:artisanal_widgets/src/widgets/layout/geometry.dart';
import 'package:artisanal_widgets/src/widgets/layout/spacing.dart';
import 'package:artisanal_widgets/src/widgets/rendering/render_object.dart';
import 'package:test/test.dart';

void main() {
  group('RenderContainer layout cache', () {
    test('same constraints and clean child reuse layout', () {
      final child = _CountingBox();
      final container = RenderContainer(padding: const EdgeInsets.all(1))
        ..attach(child);
      final constraints = BoxConstraints(maxWidth: 20, maxHeight: 10);

      container.layout(constraints);
      expect(child.layoutCount, 1);
      expect(container.size, const Size(5, 3));
      expect(child.offset, const Offset(1, 1));

      // A painted frame clears paint dirty; a scroll-only frame then
      // relayouts the container with identical inputs.
      child.clearPaintDirty();
      // Equal-valued but newly built padding must still hit: EdgeInsets
      // has no == of its own.
      container.padding = const EdgeInsets.all(1);
      container.layout(BoxConstraints(maxWidth: 20, maxHeight: 10));

      expect(child.layoutCount, 1);
      expect(container.size, const Size(5, 3));
      expect(child.offset, const Offset(1, 1));
    });

    test('changed constraints relayout', () {
      final child = _CountingBox();
      final container = RenderContainer(padding: const EdgeInsets.all(1))
        ..attach(child);

      container.layout(BoxConstraints(maxWidth: 20, maxHeight: 10));
      child.clearPaintDirty();
      container.layout(BoxConstraints(maxWidth: 4, maxHeight: 10));

      expect(child.layoutCount, 2);
      expect(container.size, const Size(4, 3));
      expect(child.offset, const Offset(1, 1));
    });

    test('changed padding relayouts', () {
      final child = _CountingBox();
      final container = RenderContainer(padding: const EdgeInsets.all(1))
        ..attach(child);
      final constraints = BoxConstraints(maxWidth: 20, maxHeight: 10);

      container.layout(constraints);
      child.clearPaintDirty();
      container.padding = const EdgeInsets.all(2);
      container.layout(constraints);

      expect(child.layoutCount, 2);
      expect(container.size, const Size(7, 5));
      expect(child.offset, const Offset(2, 2));
    });

    test('border change relayouts; same-border decoration hits', () {
      final child = _CountingBox();
      final container = RenderContainer(padding: const EdgeInsets.all(1))
        ..attach(child);
      final constraints = BoxConstraints(maxWidth: 20, maxHeight: 10);

      container.layout(constraints);
      child.clearPaintDirty();
      container.decoration = const BoxDecoration(border: Border.normal);
      container.layout(constraints);

      expect(child.layoutCount, 2);
      expect(container.size, const Size(7, 5));
      expect(child.offset, const Offset(2, 2));

      // New decoration object with an equal border is paint-only here.
      child.clearPaintDirty();
      container.decoration = const BoxDecoration(border: Border.normal);
      container.layout(constraints);
      expect(child.layoutCount, 2);
    });

    test('paint-only changes and paint-dirty child semantics', () {
      final child = _CountingBox();
      final container = RenderContainer()..attach(child);
      final constraints = BoxConstraints(maxWidth: 20, maxHeight: 10);

      container.layout(constraints);
      child.clearPaintDirty();
      container.hasDarkBackground = false;
      container.layout(constraints);
      expect(child.layoutCount, 1);

      child.markDescendantNeedsPaint();
      container.layout(constraints);
      expect(child.layoutCount, 2);

      child.clearPaintDirty();
      container.layout(constraints);
      expect(child.layoutCount, 2);
    });

    test('replaced child relayouts', () {
      final first = _CountingBox();
      final container = RenderContainer()..attach(first);
      final constraints = BoxConstraints(maxWidth: 20, maxHeight: 10);

      container.layout(constraints);
      first.clearPaintDirty();
      final second = _CountingBox();
      container.detach(first);
      container.attach(second);
      container.layout(constraints);

      expect(first.layoutCount, 1);
      expect(second.layoutCount, 1);
    });
  });
}

final class _CountingBox extends RenderBox {
  int layoutCount = 0;

  @override
  void layout(BoxConstraints constraints) {
    layoutCount++;
    super.layout(constraints);
    size = constraints.constrain(const Size(3, 1));
  }

  @override
  String paint() => 'xxx';
}
