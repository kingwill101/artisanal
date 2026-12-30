import 'package:artisanal/artisanal.dart';
import 'package:artisanal/src/style/properties.dart' show HorizontalAlign;
import 'package:test/test.dart';

void main() {
  test('horizontal placement uses cell widths and preserves escape bytes', () {
    const styled = '\x1b[31m界\x1b[0m';
    expect(
      Layout.placeHorizontal(5, HorizontalAlign.center, styled),
      ' $styled  ',
    );
    expect(
      Layout.placeHorizontal(5, HorizontalAlign.right, 'a\n$styled\n'),
      '    a\n   $styled\n     ',
    );
    expect(
      Layout.placeHorizontal(2, HorizontalAlign.left, 'a\n$styled'),
      'a\n$styled',
    );
    expect(
      Layout.placeHorizontal(
        5,
        HorizontalAlign.center,
        'ab',
        whitespace: const WhitespaceOptions(chars: '.-'),
      ),
      '.ab.-',
    );
  });

  group('WhitespaceOptions.render', () {
    test('renders without hanging on zero-width graphemes', () async {
      final opts = WhitespaceOptions(
        chars: '\u0301',
      ); // combining acute, width 0

      final result = await _withTimeout(() => opts.render(5));

      expect(result.length, greaterThanOrEqualTo(5));
    });

    test(
      'renders without hanging on mixed zero-width and normal graphemes',
      () async {
        final opts = WhitespaceOptions(
          chars: 'a\u0301',
        ); // 'a' + combining acute

        final result = await _withTimeout(() => opts.render(5));

        expect(result.length, greaterThanOrEqualTo(5));
      },
    );
  });
}

Future<T> _withTimeout<T>(T Function() fn) {
  return Future(fn).timeout(const Duration(seconds: 2));
}
