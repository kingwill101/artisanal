import 'package:test/test.dart';
import 'package:ultraviolet/src/uv/uv.dart';

void main() {
  test('a truncated CSI cannot turn the next mouse report into text', () {
    const partial = '\x1b[<35;119;';
    const report = '\x1b[<35;116;20M';
    final input = '$partial${report}x'.codeUnits;
    for (var split = 0; split <= input.length; split++) {
      final parser = UvEventStreamParser();
      final events = [
        ...parser.parseAll(input.sublist(0, split)),
        ...parser.parseAll(input.sublist(split)),
        ...parser.flush(),
      ];
      expect(events, hasLength(3), reason: 'split at $split');
      expect((events.first as UnknownCsiEvent).value, partial);
      final mouse = (events[1] as MouseMotionEvent).mouse();
      expect((mouse.x, mouse.y), (115, 19));
      expect((events.last as KeyPressEvent).key().code, 'x'.codeUnitAt(0));
    }
  });
}
