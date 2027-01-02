library;

import 'package:artisanal/runtime.dart' show BackgroundColorMsg;
import 'package:artisanal/style.dart' hide Padding, Align;
import 'package:artisanal_widgets/src/widgets/core/element.dart' show Element;
import 'package:artisanal_widgets/testing.dart';
import 'package:artisanal_widgets/widgets.dart';
import 'package:test/test.dart';

/// Spike (kept as regression): at first paint, a deeply nested render
/// object can walk its element parent chain to find ambient brightness.
class _Probe extends LeafRenderObjectWidget {
  _Probe();

  @override
  RenderObject createRenderObject() => _RenderProbe();

  @override
  void updateRenderObject(RenderObject renderObject) {}

  @override
  Object view() => 'x';
}

class _RenderProbe extends RenderBox {
  static bool? seenDarkAtFirstPaint;
  static int paintCount = 0;

  @override
  String paint() {
    paintCount++;
    if (seenDarkAtFirstPaint == null) {
      Object? el = element;
      while (el is Element) {
        final w = el.widget;
        if (w is MediaQuery) {
          seenDarkAtFirstPaint = w.data.hasDarkBackground;
          break;
        }
        el = el.parent;
      }
      seenDarkAtFirstPaint ??= true;
    }
    return 'x';
  }
}

void main() {
  group('paint-time brightness lookup (spike)', () {
    test(
      'nested render object sees MediaQuery brightness at first paint',
      () async {
        _RenderProbe.seenDarkAtFirstPaint = null;
        _RenderProbe.paintCount = 0;
        final tester = WidgetTester(initialHasDarkBackground: false);
        addTearDown(tester.dispose);
        await tester.pumpWidget(
          ThemeScope(
            theme: Theme.light(),
            child: Column(
              children: [
                Text('above'),
                Row(children: [_Probe()]),
              ],
            ),
          ),
        );
        expect(_RenderProbe.paintCount, greaterThan(0));
        expect(_RenderProbe.seenDarkAtFirstPaint, isFalse);
      },
    );

    test('Text adaptive foreground follows app brightness flip', () async {
      final tester = WidgetTester(initialHasDarkBackground: false);
      addTearDown(tester.dispose);
      final style = Style().foreground(
        const AdaptiveColor(light: AnsiColor(160), dark: AnsiColor(42)),
      );
      await tester.pumpWidget(_probeTree(Text('Hi', style: style)));
      expect(tester.view, contains('160'));
      expect(tester.view, isNot(contains('42')));

      tester.sendMsg(const BackgroundColorMsg(hex: '#101010'));
      expect(tester.view, contains('42'));
      expect(tester.view, isNot(contains('160')));
    });

    test('Tint adaptive color follows app brightness flip', () async {
      final tester = WidgetTester(initialHasDarkBackground: false);
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        _probeTree(
          Tint(
            color: const AdaptiveColor(
              light: AnsiColor(160),
              dark: AnsiColor(42),
            ),
            child: Text('X'),
          ),
        ),
      );
      expect(tester.view, contains('215;0;0'));

      tester.sendMsg(const BackgroundColorMsg(hex: '#101010'));
      expect(tester.view, contains('0;215;135'));
      expect(tester.view, isNot(contains('215;0;0')));
    });
  });
}

Widget _probeTree(Widget child) {
  return ThemeScope(
    theme: Theme.adaptive(),
    child: Column(children: [Text('above'), child]),
  );
}
