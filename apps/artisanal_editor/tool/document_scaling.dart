import 'dart:convert';
import 'dart:io';

import 'package:artisanal/editor_core.dart';

import '../fixtures/document.dart' show fixtureRow;

/// Measures document edits and visual row counts separately from editor I/O.
/// Pass logical line counts as arguments. Each output line is a JSON object.
void main(List<String> args) {
  final sizes = args.isEmpty
      ? [100000, 100001, 250000, 1000000]
      : args.map(int.parse).toList();
  if (sizes.any((n) => n < 2)) {
    throw ArgumentError('Each fixture needs at least two lines.');
  }
  _measure(100001);
  for (final lines in sizes) {
    stdout.writeln(jsonEncode(_measure(lines)));
  }
}

Map<String, Object> _measure(int lines) {
  const row = fixtureRow;
  final text = '$row\n' * (lines - 1) + row;
  final timer = Stopwatch()..start();
  final document = TextDocument(text: text);
  final buildUs = timer.elapsedMicroseconds;
  final plain = TextView(width: 120, height: 40, softWrap: false);
  final wrapped = TextView(width: 120, height: 40, softWrap: true);

  int countRows(TextView view) {
    timer.reset();
    final count = view.totalVisualRows(document);
    final elapsed = timer.elapsedMicroseconds;
    if (count != lines) throw StateError('Expected $lines rows, got $count');
    return elapsed;
  }

  final coldPlain = countRows(plain);
  final coldWrapped = countRows(wrapped);
  final samples = <Map<String, Object>>[];
  for (final line in {0, lines ~/ 2, lines - 1}) {
    final offset = line * (row.length + 1) + 1;
    for (var i = 0; i < 6; i++) {
      final insert = i.isEven;
      timer.reset();
      document.replaceTextRange(
        startOffset: offset,
        endOffset: offset + (insert ? 0 : 1),
        replacement: insert ? '!' : '',
      );
      final editUs = timer.elapsedMicroseconds;
      samples.add({
        'line': line,
        'op': insert ? 'insert' : 'delete',
        'editUs': editUs,
        'plainUs': countRows(plain),
        'wrappedUs': countRows(wrapped),
        'wrappedHitUs': countRows(wrapped),
      });
      if (document.length != text.length + (insert ? 1 : 0) ||
          document.lineAt(line) !=
              (insert ? row.replaceRange(1, 1, '!') : row)) {
        throw StateError('Unexpected edit at line $line');
      }
    }
  }
  return {
    'lines': lines,
    'buildUs': buildUs,
    'coldPlainUs': coldPlain,
    'coldWrappedUs': coldWrapped,
    'samples': samples,
  };
}
