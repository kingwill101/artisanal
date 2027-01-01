import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

import '../../example/tui/bindings_demo.dart';

void main() {
  test('aliases and help use the same enabled state', () {
    final counter = Counter();
    const down = KeyMsg(Key(KeyType.down));
    counter.update(down);
    expect(counter.count, 0);
    expect(counter.view(), isNot(contains('subtract')));
    counter.update(const KeyMsg(Key(KeyType.runes, runes: [107])));
    expect(counter.view(), contains('subtract'));
    counter.update(down);
    expect(counter.count, 0);
    expect(counter.view(), isNot(contains('subtract')));
    expect(
      counter.update(const KeyMsg(Key(KeyType.runes, runes: [113]))).$2,
      isNotNull,
    );
  });
}
