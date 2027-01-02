import 'package:artisanal/tui.dart';
import 'package:artisanal_widgets/widgets.dart';
import 'package:test/test.dart';

void main() {
  group('Widget degradation policies', () {
    test('Widget.shouldRenderAt follows priority rules by level', () {
      final essential = Budgeted(
        priority: WidgetDegradationPriority.essential,
        child: Text('essential'),
      );
      final standard = Budgeted(
        priority: WidgetDegradationPriority.standard,
        child: Text('standard'),
      );
      final low = Budgeted(
        priority: WidgetDegradationPriority.low,
        child: Text('low'),
      );
      final decorative = Budgeted(
        priority: WidgetDegradationPriority.decorative,
        child: Text('decorative'),
      );
      final staleStandard = Budgeted(
        priority: WidgetDegradationPriority.standard,
        stale: true,
        child: Text('stale-standard'),
      );

      expect(
        essential.shouldRenderAt(
          DegradationLevel.skeleton,
          subtreeHasFocusedWidget: false,
        ),
        isTrue,
      );
      expect(
        standard.shouldRenderAt(
          DegradationLevel.noStyling,
          subtreeHasFocusedWidget: false,
        ),
        isTrue,
      );
      expect(
        standard.shouldRenderAt(
          DegradationLevel.essentialOnly,
          subtreeHasFocusedWidget: false,
        ),
        isFalse,
      );
      expect(
        low.shouldRenderAt(
          DegradationLevel.noStyling,
          subtreeHasFocusedWidget: false,
        ),
        isFalse,
      );
      expect(
        decorative.shouldRenderAt(
          DegradationLevel.full,
          subtreeHasFocusedWidget: false,
        ),
        isTrue,
      );
      expect(
        staleStandard.shouldRenderAt(
          DegradationLevel.noStyling,
          subtreeHasFocusedWidget: false,
        ),
        isFalse,
      );
      expect(
        staleStandard.shouldRenderAt(
          DegradationLevel.simpleBorders,
          subtreeHasFocusedWidget: false,
        ),
        isTrue,
      );
    });

    test('stale decorative still renders at full fidelity', () {
      final app = WidgetApp(
        Budgeted(
          priority: WidgetDegradationPriority.decorative,
          stale: true,
          child: Text('stale-decorative'),
        ),
      );

      app.update(RenderBudgetMsg(_budgetState(DegradationLevel.full)));
      expect(app.view(), contains('stale-decorative'));

      app.update(RenderBudgetMsg(_budgetState(DegradationLevel.simpleBorders)));
      expect(app.view(), isNot(contains('stale-decorative')));
    });

    test('RenderBudgetMsg updates tree degradation level without restart', () {
      final app = WidgetApp(
        Column(
          children: [
            Budgeted(
              priority: WidgetDegradationPriority.decorative,
              child: Text('decorative'),
            ),
            Budgeted(
              priority: WidgetDegradationPriority.standard,
              child: Text('standard'),
            ),
            Budgeted(
              priority: WidgetDegradationPriority.low,
              child: Text('low'),
            ),
            Budgeted(
              priority: WidgetDegradationPriority.essential,
              child: Text('essential'),
            ),
            Budgeted(
              priority: WidgetDegradationPriority.standard,
              stale: true,
              child: Text('stale-standard'),
            ),
          ],
        ),
      );

      String renderAt(DegradationLevel level) {
        app.update(RenderBudgetMsg(_budgetState(level)));
        final view = app.view();
        expect(
          view,
          isA<String>(),
          reason: 'WidgetApp without background uses String view',
        );
        return view as String;
      }

      expect(
        renderAt(DegradationLevel.full),
        allOf(
          contains('decorative'),
          contains('standard'),
          contains('low'),
          contains('essential'),
          contains('stale-standard'),
        ),
      );

      expect(
        renderAt(DegradationLevel.noStyling),
        allOf(
          isNot(contains('decorative')),
          contains('standard'),
          isNot(contains('low')),
          contains('essential'),
          isNot(contains('stale-standard')),
        ),
      );

      expect(
        renderAt(DegradationLevel.essentialOnly),
        allOf(
          isNot(contains('decorative')),
          isNot(contains('standard')),
          isNot(contains('low')),
          contains('essential'),
          isNot(contains('stale-standard')),
        ),
      );
    });
  });
}

RenderBudgetState _budgetState(DegradationLevel level) {
  return RenderBudgetState(
    level: level,
    frameBudget: const Duration(milliseconds: 16),
    lastRenderDuration: Duration.zero,
    overBudgetStreak: 0,
    recoveryStreak: 0,
  );
}
