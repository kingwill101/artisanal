import 'package:artisanal/src/tui/bubbles/select.dart';
import 'package:test/test.dart';

String _plain(String s) => s.replaceAll(RegExp(r'\x1B\[[0-9;]*m'), '');

void _expectFits(String view, int width) {
  for (final line in _plain(view).split('\n')) {
    expect(line.length, lessThanOrEqualTo(width), reason: line);
  }
}

void main() {
  group('SelectModel width', () {
    test('setWidth ellipsizes title, items, and help', () {
      final model = SelectModel<String>(
        items: ['A very long option text here', 'Short'],
        title: 'Choose something wisely:',
      )..setWidth(20);
      final view = model.view();
      _expectFits(view, 20);
      expect(_plain(view), contains('A very long optio…'));
      expect(_plain(view), contains('Short'));
    });

    test('unbounded by default', () {
      final model = SelectModel<String>(
        items: ['A very long option text here'],
        title: 'Choose something wisely:',
      );
      expect(model.width, 0);
      expect(_plain(model.view()), contains('A very long option text here'));
    });
  });

  group('MultiSelectModel width', () {
    test('setWidth ellipsizes title, hint, items, and help', () {
      final model = MultiSelectModel<String>(
        items: ['A very long option text here', 'Short'],
        title: 'Choose several options wisely:',
      )..setWidth(20);
      final view = model.view();
      _expectFits(view, 20);
      expect(_plain(view), contains('A very long o…'));
      expect(_plain(view), contains('Short'));
    });
  });
}
