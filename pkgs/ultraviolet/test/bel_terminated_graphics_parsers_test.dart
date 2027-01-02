// BEL must terminate DCS/SOS/PM/APC spans in the graphics parsers
// exactly like ST, matching Ansi.visibleLength/stripAnsi.
import 'package:test/test.dart';
import 'package:ultraviolet/ultraviolet.dart';
import 'package:ultraviolet/src/uv/terminal_graphics.dart' as tg;

// Cell contents may embed the raw control sequence, terminator byte
// included; normalize that byte away so BEL and ST forms compare.
String _norm(String c) => c
    .replaceAll('\x07', '\u0001')
    .replaceAll('\x1b\\', '\u0001')
    .replaceAll('\x9c', '\u0001');

List<String> _drawnContents(String s) {
  final ss = StyledString(s);
  final scr = ScreenBuffer(40, 2);
  ss.draw(scr, scr.bounds());
  return [
    for (var y = 0; y < 2; y++)
      for (var x = 0; x < 40; x++) _norm(scr.cellAt(x, y)?.content ?? ''),
  ];
}

void main() {
  group('BEL-terminated Kitty APC in terminal_graphics parsers', () {
    for (final (name, bel, st) in [
      ('7-bit', '\x1b_Ga=T,c=3;DATA\x07', '\x1b_Ga=T,c=3;DATA\x1b\\'),
      ('8-bit', '\x9fGa=T,c=3;DATA\x07', '\x9fGa=T,c=3;DATA\x9c'),
    ]) {
      test('$name BEL parses like ST', () {
        final belControls = tg.parseTerminalGraphicsControls(bel).toList();
        final stControls = tg.parseTerminalGraphicsControls(st).toList();
        expect(belControls, hasLength(1));
        expect(belControls.single.displaysImage,
            equals(stControls.single.displaysImage));
        expect(belControls.single.displayColumns,
            equals(stControls.single.displayColumns));
        expect(tg.terminalGraphicsCellWidth(bel),
            equals(tg.terminalGraphicsCellWidth(st)));
        expect(tg.containsTerminalGraphicsDisplay(bel), isTrue);
      });
    }
  });

  group('BEL-terminated control strings in StyledString', () {
    test('Kitty APC BEL draws like ST (payload not printed)', () {
      expect(_drawnContents('\x1b_Ga=T,c=3;DATA\x07'),
          equals(_drawnContents('\x1b_Ga=T,c=3;DATA\x1b\\')));
      expect(StyledString('\x1b_Ga=T,c=3;DATA\x07').bounds().width, equals(3));
    });

    test('Sixel DCS BEL draws like ST', () {
      expect(_drawnContents('\x1bPq#1;2x\x07X'),
          equals(_drawnContents('\x1bPq#1;2x\x1b\\X')));
    });

    test('plain APC BEL draws like ST (payload not printed)', () {
      expect(_drawnContents('\x1b_pay\x07X'),
          equals(_drawnContents('\x1b_pay\x1b\\X')));
    });

    test('8-bit APC BEL draws like ST', () {
      expect(_drawnContents('\x9fpay\x07X'),
          equals(_drawnContents('\x9fpay\x9cX')));
    });
  });
}
