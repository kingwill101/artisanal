import 'dart:io';

import 'package:artisanal/src/terminal/terminal.dart';
import 'package:artisanal/src/tui/program.dart' show ScreenMode, FixedViewport;
import 'package:artisanal/src/tui/renderer.dart';
import 'package:test/test.dart';

class _Terminal extends StringTerminal {
  @override
  int width = 24;
  @override
  int height = 8;
  @override
  ({int width, int height}) get size => (width: width, height: height);
}

void main() {
  for (final mode in [
    ScreenMode.fullScreen,
    ScreenMode.inline,
    ScreenMode.fixed,
  ]) {
    test('only exact alternate-screen shifts scroll in ${mode.name}', () {
      final terminal = _Terminal();
      final full = mode == ScreenMode.fullScreen;
      final renderer = UltravioletTuiRenderer(
        terminal: terminal,
        options: TuiRendererOptions(
          screenMode: mode,
          altScreen: full,
          inlineHeight: 5,
          fixedViewport: mode == ScreenMode.fixed
              ? const FixedViewport(x: 3, y: 1, width: 16, height: 5)
              : null,
        ),
      );
      String paint(String keys) {
        terminal.clear();
        renderer.render(keys.split('').map((s) => '$s--line--$s').join('\n'));
        return terminal.output;
      }

      paint(full ? 'ABCDEFGH' : 'ABCDE');
      final up = paint(full ? 'BCDEFGHI' : 'BCDEF');
      final down = paint(full ? 'ABCDEFGH' : 'ABCDE');
      if (!full || Platform.isWindows) {
        expect(down, isNot(contains('\x1bM')));
        expect(up, contains('B--line--B'));
        return;
      }
      expect(up, contains('\nI--line--I'));
      expect(up, isNot(contains('B--line--B')));
      expect(down, contains('\x1bMA--line--A'));
      expect(paint('ABCDEFGH'), isNot(contains('--line--')));
      expect(paint('HBCDEFGA'), isNot(contains(RegExp(r'\x1b\[\d+[ST]'))));
      paint('ABCDEFGH');
      terminal.width = 15;
      expect(paint('BCDEFGHI'), contains('\x1b[2J'));
      expect(paint('CDEFGHIJ'), contains('\nJ--line--J'));
      terminal.height = 5;
      expect(paint('DEFGH'), contains('\x1b[2J'));
      expect(paint('EFGHI'), contains('\nI--line--I'));
      expect(paint('FGHJI'), contains('F--line--F'));
    });
  }
}
