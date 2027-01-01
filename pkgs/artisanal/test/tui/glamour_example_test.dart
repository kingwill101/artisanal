import 'package:artisanal/style.dart' show Layout;
import 'package:artisanal/tui.dart' as tui;
import 'package:test/test.dart';

import '../../example/tui/examples/glamour/main.dart' show GlamourExample;

void main() {
  test('the framed menu fits the terminal and scrolls after a resize', () {
    var model = GlamourExample.initial();
    for (final width in [86, 44, 20, 110, 86]) {
      final (next, _) = model.update(tui.WindowSizeMsg(width, 28));
      model = next as GlamourExample;
      final lines = Layout.stripAnsi(model.view()).split('\n');
      expect(lines, hasLength(28));
      for (final line in lines.take(27)) {
        expect(Layout.getWidth(line), width, reason: line);
      }
      expect(lines.last, contains('↑/↓'));
      expect(model.view(), contains('Menu'));
    }
    final (scrolled, _) = model.update(
      const tui.KeyMsg(tui.Key(tui.KeyType.down)),
    );
    expect((scrolled as GlamourExample).viewport.yOffset, greaterThan(0));
  });
}
