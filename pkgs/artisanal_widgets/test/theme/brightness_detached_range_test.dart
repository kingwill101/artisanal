library;

import 'package:artisanal/style.dart' hide Padding, Align;
import 'package:artisanal_widgets/widgets.dart';
import 'package:test/test.dart';

/// Detached rendering (no element tree) has no ambient brightness to
/// discover, so range widgets accept an explicit `hasDarkBackground`
/// override. With no override they fall back to dark.
void main() {
  const adaptive = AdaptiveColor(light: AnsiColor(160), dark: AnsiColor(42));

  group('detached view() brightness override', () {
    test('Frame light override renders light background and border', () {
      final light = Frame(
        background: adaptive,
        border: Border.normal,
        borderColor: adaptive,
        hasDarkBackground: false,
        child: Text('X'),
      ).view().toString();
      final dark = Frame(
        background: adaptive,
        border: Border.normal,
        borderColor: adaptive,
        child: Text('X'),
      ).view().toString();

      expect(light, contains('48;2;215;0;0'));
      expect(light, contains('38;2;215;0;0'));
      expect(light, isNot(contains('0;215;135')));
      expect(dark, contains('48;2;0;215;135'));
      expect(dark, contains('38;2;0;215;135'));
      expect(dark, isNot(contains('215;0;0')));
    });

    test('Container light override renders light decoration background', () {
      final light = Container(
        decoration: BoxDecoration(color: adaptive),
        hasDarkBackground: false,
        child: Text('X'),
      ).view().toString();
      final dark = Container(
        decoration: BoxDecoration(color: adaptive),
        child: Text('X'),
      ).view().toString();

      expect(light, contains('48;2;215;0;0'));
      expect(light, isNot(contains('48;2;0;215;135')));
      expect(dark, contains('48;2;0;215;135'));
      expect(dark, isNot(contains('48;2;215;0;0')));
    });
  });
}
