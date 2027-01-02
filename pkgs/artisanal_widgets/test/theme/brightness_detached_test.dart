library;

import 'package:artisanal/style.dart' hide Padding, Align;
import 'package:artisanal_widgets/src/widgets/selection/selection_text_utils.dart';
import 'package:artisanal_widgets/widgets.dart';
import 'package:test/test.dart';

/// Detached rendering (no element tree) has no ambient brightness to
/// discover, so leaf widgets accept an explicit `hasDarkBackground`
/// override. With no override they fall back to dark.
void main() {
  const adaptive = AdaptiveColor(light: AnsiColor(160), dark: AnsiColor(42));

  group('detached view() brightness override', () {
    test('Text light override renders light foreground', () {
      final light = Text(
        'Hi',
        style: Style().foreground(adaptive),
        hasDarkBackground: false,
      ).view().toString();
      final dark = Text(
        'Hi',
        style: Style().foreground(adaptive),
      ).view().toString();

      expect(light, contains('38;5;160'));
      expect(light, isNot(contains('38;5;42')));
      expect(dark, contains('38;5;42'));
      expect(dark, isNot(contains('38;5;160')));
    });

    test('Icon light override renders light foreground', () {
      final light = Icon(
        Icons.check,
        color: adaptive,
        hasDarkBackground: false,
      ).view().toString();
      final dark = Icon(Icons.check, color: adaptive).view().toString();

      expect(light, contains('38;5;160'));
      expect(light, isNot(contains('38;5;42')));
      expect(dark, contains('38;5;42'));
    });

    test('RichText light override renders light foreground', () {
      final span = TextSpan(text: 'x', style: Style().foreground(adaptive));
      final light = RichText(
        text: span,
        hasDarkBackground: false,
      ).view().toString();
      final dark = RichText(text: span).view().toString();

      expect(light, contains('38;5;160'));
      expect(light, isNot(contains('38;5;42')));
      expect(dark, contains('38;5;42'));
    });

    test('Tint light override renders light tint', () {
      final light = Tint(
        color: adaptive,
        child: Text('X'),
        hasDarkBackground: false,
      ).view().toString();
      final dark = Tint(color: adaptive, child: Text('X')).view().toString();

      expect(light, contains('215;0;0'));
      expect(light, isNot(contains('0;215;135')));
      expect(dark, contains('0;215;135'));
      expect(dark, isNot(contains('215;0;0')));
    });

    test('ColoredBox light override renders light background', () {
      final light = ColoredBox(
        color: adaptive,
        child: Text('X'),
        hasDarkBackground: false,
      ).view().toString();
      final dark = ColoredBox(
        color: adaptive,
        child: Text('X'),
      ).view().toString();

      expect(light, contains('48;2;215;0;0'));
      expect(light, isNot(contains('48;2;0;215;135')));
      expect(dark, contains('48;2;0;215;135'));
      expect(dark, isNot(contains('48;2;215;0;0')));
    });

    test('Shadow light override renders light shadow color', () {
      final light = Shadow(
        child: Text('AB'),
        color: adaptive,
        shadowStyle: TerminalShadowStyle.block,
        hasDarkBackground: false,
      ).view().toString();
      final dark = Shadow(
        child: Text('AB'),
        color: adaptive,
        shadowStyle: TerminalShadowStyle.block,
      ).view().toString();

      expect(light, contains('48;2;215;0;0'));
      expect(light, isNot(contains('48;2;0;215;135')));
      expect(dark, contains('48;2;0;215;135'));
      expect(dark, isNot(contains('48;2;215;0;0')));
    });

    test('MarkdownText light override renders light syntax palette', () {
      const data = '```dart\nvar x = 1;\n```';
      final light = MarkdownText(
        data: data,
        hasDarkBackground: false,
      ).view().toString();
      final dark = MarkdownText(data: data).view().toString();

      expect(light, contains('0;102;204'));
      expect(light, isNot(contains('0;170;255')));
      expect(dark, contains('0;170;255'));
      expect(dark, isNot(contains('0;102;204')));
    });
  });

  group('selection highlight brightness', () {
    test('applySelectionHighlighting resolves light from parameter', () {
      final light = applySelectionHighlighting(
        ['hello world'],
        offset: 0,
        selectionStart: (x: 0, y: 0),
        selectionEnd: (x: 5, y: 0),
        hasDarkBackground: false,
      ).single;
      final dark = applySelectionHighlighting(
        ['hello world'],
        offset: 0,
        selectionStart: (x: 0, y: 0),
        selectionEnd: (x: 5, y: 0),
      ).single;

      expect(light, contains('48;5;153'));
      expect(light, isNot(contains('48;5;25')));
      expect(dark, contains('48;5;25'));
      expect(dark, isNot(contains('48;5;153')));
    });
  });
}
