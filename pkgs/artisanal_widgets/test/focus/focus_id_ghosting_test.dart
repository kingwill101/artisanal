import 'package:artisanal_widgets/widgets.dart';
import 'package:artisanal_widgets/testing.dart';
import 'package:test/test.dart';

/// Regression tests for focus-id ghosting: when a field's effective
/// focus id changes (explicit id set/cleared, or a fallback derived
/// per build), the previous registration must be unregistered or
/// phantom stops accumulate in Tab traversal.
void main() {
  group('TextField focusId changes', () {
    Widget twoFields(FocusController fc, {String? secondId}) => Column(
      children: [
        TextField(focusController: fc, focusId: 'a', placeholder: 'A'),
        TextField(focusController: fc, focusId: secondId, placeholder: 'B'),
      ],
    );

    test('set -> set unregisters the previous id', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 10);
      addTearDown(() => tester.dispose());
      final fc = FocusController();

      await tester.pumpWidget(twoFields(fc, secondId: 'b1'));
      fc.requestFocus('a');
      fc.next();
      expect(fc.focusedId, 'b1');

      await tester.pumpWidget(twoFields(fc, secondId: 'b2'));
      fc.requestFocus('a');
      fc.next();
      // A leaked 'b1' registration would be visited first here.
      expect(fc.focusedId, 'b2');
      fc.next();
      expect(fc.focusedId, 'a');
    });

    test('null -> set unregisters the captured fallback id', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 10);
      addTearDown(() => tester.dispose());
      final fc = FocusController();

      await tester.pumpWidget(twoFields(fc));
      fc.requestFocus('a');
      fc.next();
      final fallbackId = fc.focusedId;
      expect(fallbackId, isNotNull);
      expect(fallbackId, isNot('a'));

      await tester.pumpWidget(twoFields(fc, secondId: 'x'));
      fc.requestFocus('a');
      fc.next();
      expect(fc.focusedId, 'x');
    });

    test('set -> null restores the same captured fallback id', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 10);
      addTearDown(() => tester.dispose());
      final fc = FocusController();

      await tester.pumpWidget(twoFields(fc));
      fc.requestFocus('a');
      fc.next();
      final fallbackId = fc.focusedId;

      await tester.pumpWidget(twoFields(fc, secondId: 'x'));
      await tester.pumpWidget(twoFields(fc));

      fc.requestFocus('a');
      fc.next();
      expect(fc.focusedId, fallbackId);
      fc.next();
      expect(fc.focusedId, 'a');
    });
  });

  group('TextArea focusId changes', () {
    Widget twoAreas(FocusController fc, {String? secondId}) => Column(
      children: [
        TextArea(focusController: fc, focusId: 'a', placeholder: 'A'),
        TextArea(focusController: fc, focusId: secondId, placeholder: 'B'),
      ],
    );

    test('set -> set unregisters the previous id', () async {
      final tester = WidgetTester(screenWidth: 40, screenHeight: 16);
      addTearDown(() => tester.dispose());
      final fc = FocusController();

      await tester.pumpWidget(twoAreas(fc, secondId: 'b1'));
      fc.requestFocus('a');
      fc.next();
      expect(fc.focusedId, 'b1');

      await tester.pumpWidget(twoAreas(fc, secondId: 'b2'));
      fc.requestFocus('a');
      fc.next();
      expect(fc.focusedId, 'b2');
      fc.next();
      expect(fc.focusedId, 'a');
    });
  });

  group('TextEditor fallback focus id', () {
    test('rebuilds with fresh instances keep one registration', () async {
      final tester = WidgetTester(screenWidth: 60, screenHeight: 16);
      addTearDown(() => tester.dispose());
      final fc = FocusController();

      Widget app() => Column(
        children: [
          TextField(
            focusController: fc,
            focusId: 'other',
            placeholder: 'Other',
          ),
          TextEditor(
            title: 'E',
            focusController: fc,
            focusId: null,
            height: 4,
          ),
        ],
      );

      await tester.pumpWidget(app());
      fc.requestFocus('other');
      fc.next();
      final editorId = fc.focusedId;
      expect(editorId, isNotNull);
      expect(editorId, isNot('other'));

      // Fresh TextEditor/TextArea widget instances on every rebuild
      // must not mint new fallback ids or leak registrations.
      await tester.pumpWidget(app());
      await tester.pumpWidget(app());

      fc.requestFocus('other');
      fc.next();
      expect(fc.focusedId, editorId);
      // Exactly two stops: the editor wraps straight back to 'other'.
      fc.next();
      expect(fc.focusedId, 'other');
    });
  });
}
