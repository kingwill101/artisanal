import 'package:artisanal/artisanal.dart';
import 'package:artisanal/terminal.dart' as terminal_keys;
import 'package:artisanal_widgets/widgets.dart';
import 'package:test/test.dart';
import 'package:artisanal_widgets/testing.dart';

void main() {
  group('Slider', () {
    test('tap emits a new value', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      double? changed;

      await tester.pumpWidget(
        Slider(
          value: 0.0,
          width: 11,
          onChanged: (value) {
            changed = value;
            return null;
          },
        ),
      );

      tester.tapAt(10, 0);
      expect(changed, isNotNull);
      expect(changed!, greaterThan(0.8));
    });

    test('keyboard arrows, Home, and End emit stepped values', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      final changes = <double>[];

      await tester.pumpWidget(
        Slider(
          value: 0.5,
          divisions: 10,
          autofocus: true,
          onChanged: (value) {
            changes.add(value);
            return null;
          },
        ),
      );

      tester.sendSpecialKey(terminal_keys.KeyType.right);
      tester.sendSpecialKey(terminal_keys.KeyType.left);
      tester.sendSpecialKey(terminal_keys.KeyType.home);
      tester.sendSpecialKey(terminal_keys.KeyType.end);
      expect(changes, [closeTo(0.6, 1e-9), closeTo(0.4, 1e-9), 0.0, 1.0]);
    });

    test('format controls the displayed value label', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(
        Slider(
          value: 0.5,
          onChanged: (_) => null,
          format: (value) => '${(value * 100).round()}%',
        ),
      );

      expect(tester.find.text('50%'), isTrue);
    });

    test('disabled slider does not register a focus stop', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      final focus = FocusController();

      await tester.pumpWidget(
        FocusScope(
          controller: focus,
          child: Column(
            children: [
              Slider(
                value: 0.5,
                enabled: false,
                focusController: focus,
                focusId: 'disabled-slider',
                onChanged: (_) => null,
              ),
              Focusable(
                controller: focus,
                focusId: 'enabled-other',
                child: Text('other'),
              ),
            ],
          ),
        ),
      );

      focus.next();
      expect(focus.focusedId, 'enabled-other');
    });
  });

  group('RangeSlider', () {
    test('tap updates nearest thumb', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      RangeValues? changed;

      await tester.pumpWidget(
        RangeSlider(
          values: RangeValues(0.3, 0.7),
          width: 11,
          onChanged: (values) {
            changed = values;
            return null;
          },
        ),
      );

      tester.tapAt(0, 0);
      expect(changed, isNotNull);
      expect(changed!.start, lessThan(0.3));
      expect(changed!.end, closeTo(0.7, 1e-6));
    });

    test('keyboard controls active thumb', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      RangeValues? changed;

      await tester.pumpWidget(
        RangeSlider(
          autofocus: true,
          values: RangeValues(0.2, 0.8),
          divisions: 10,
          onChanged: (values) {
            changed = values;
            return null;
          },
        ),
      );

      tester.sendSpecialKey(KeyType.right);
      expect(changed, isNotNull);
      expect(changed!.start, greaterThan(0.2));
    });

    test('external value change glides to the new range', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      Widget slider(RangeValues values) =>
          RangeSlider(values: values, width: 11, onChanged: (_) => null);

      await tester.pumpWidget(slider(RangeValues(0.0, 1.0)));
      expect(tester.find.text('o${'=' * 9}o'), isTrue);

      await tester.pumpWidget(slider(RangeValues(0.5, 1.0)));
      // Glide in flight: thumbs still at the old positions.
      expect(tester.find.text('o${'=' * 9}o'), isTrue);
      expect(tester.find.text('${'-' * 5}o${'=' * 4}o'), isFalse);

      await tester.pumpAndSettle();
      expect(tester.find.text('${'-' * 5}o${'=' * 4}o'), isTrue);
    });
  });
}
