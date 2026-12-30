import 'package:artisanal/behaviors.dart';
import 'package:test/test.dart';

import 'fake_behavior_context.dart';

class _Row {
  const _Row(this.label, [this.keywords = const <String>[]]);

  final String label;
  final List<String> keywords;
}

List<int> _indices<T>(IncrementalFilter<T> filter) => [
  for (var i = 0; i < filter.count; i++) filter.at(i),
];

List<List<TextHighlightRange>> _ranges<T>(IncrementalFilter<T> filter) => [
  for (var i = 0; i < filter.count; i++) filter.findMatch(i),
];

int _drain<T>(IncrementalFilter<T> filter, {int chunk = 100000}) {
  var consumed = 0;
  while (!filter.done) {
    final worked = filter.step(chunk);
    if (worked == 0) break;
    consumed += worked;
  }
  return consumed;
}

void main() {
  group('IncrementalFilter matching', () {
    test('empty query is match-all without scan work or ranges', () {
      final filter = IncrementalFilter<String>()
        ..addAll(['apple', 'banana', 'cherry']);

      expect(filter.query, isEmpty);
      expect(filter.itemCount, 3);
      expect(filter.count, 3);
      expect(filter.scanned, 3);
      expect(filter.done, isTrue);
      expect(_indices(filter), [0, 1, 2]);
      expect(filter.findMatch(0), isEmpty);
      expect(filter.step(10), 0);
      expect(filter.workUnits, 0);
    });

    test('substring is case-insensitive by default with all ranges', () {
      final filter = IncrementalFilter<String>()
        ..addAll(['Banana', 'apple', 'banana bread']);

      filter.setQuery('AN');
      expect(filter.done, isFalse);
      expect(filter.count, 0);
      expect(filter.scanned, 0);

      expect(filter.step(10), 3);
      expect(filter.done, isTrue);
      expect(_indices(filter), [0, 2]);
      expect(filter.findMatch(0), [
        const TextHighlightRange(startOffset: 1, endOffset: 3),
        const TextHighlightRange(startOffset: 3, endOffset: 5),
      ]);
      expect(filter.findMatch(1), [
        const TextHighlightRange(startOffset: 1, endOffset: 3),
        const TextHighlightRange(startOffset: 3, endOffset: 5),
      ]);
      expect(filter.workUnits, 3);
    });

    test('caseSensitive option distinguishes case', () {
      final filter = IncrementalFilter<String>(caseSensitive: true)
        ..addAll(['Banana', 'banana', 'BANANA']);

      filter.setQuery('banana');
      _drain(filter);

      expect(_indices(filter), [1]);
      expect(filter.findMatch(0), [
        const TextHighlightRange(startOffset: 0, endOffset: 6),
      ]);
    });

    test('substring occurrences are non-overlapping', () {
      final filter = IncrementalFilter<String>()..addAll(['aaaa']);
      filter.setQuery('aa');
      _drain(filter);

      expect(filter.findMatch(0), [
        const TextHighlightRange(startOffset: 0, endOffset: 2),
        const TextHighlightRange(startOffset: 2, endOffset: 4),
      ]);
    });

    test('pluggable matcher replaces default matching', () {
      final filter = IncrementalFilter<String>(
        matcher: (query, text) => text.startsWith(query)
            ? [TextHighlightRange(startOffset: 0, endOffset: query.length)]
            : const <TextHighlightRange>[],
      )..addAll(['alpha', 'alps', 'beta']);

      filter.setQuery('al');
      _drain(filter);

      expect(_indices(filter), [0, 1]);
      expect(filter.findMatch(0), [
        const TextHighlightRange(startOffset: 0, endOffset: 2),
      ]);
    });

    test('matches keywords with ListSource vocabulary and no label ranges', () {
      final filter =
          IncrementalFilter<_Row>(
            labelOf: (row, _) => row.label,
            keywordsOf: (row, _) => row.keywords,
          )..addAll([
            const _Row('alpha', ['red', 'urgent']),
            const _Row('beta', ['blue']),
            const _Row('gamma', ['URGENT']),
          ]);

      filter.setQuery('urgent');
      _drain(filter);

      expect(_indices(filter), [0, 2]);
      expect(filter.findMatch(0), isEmpty);
      expect(filter.findMatch(1), isEmpty);

      filter.setQuery('ta');
      _drain(filter);

      expect(_indices(filter), [1]);
      expect(filter.findMatch(0), [
        const TextHighlightRange(startOffset: 2, endOffset: 4),
      ]);
    });

    test('defaults mirror ListSourceAdapter labels and keywords', () {
      final filter = IncrementalFilter<int>()..addAll([122, 7]);
      filter.setQuery('22');
      _drain(filter);

      expect(_indices(filter), [0]);
      expect(filter.findMatch(0), [
        const TextHighlightRange(startOffset: 1, endOffset: 3),
      ]);
    });

    test('out-of-range access throws RangeError', () {
      final filter = IncrementalFilter<String>()..addAll(['a']);
      expect(() => filter.at(1), throwsRangeError);
      expect(() => filter.findMatch(-1), throwsRangeError);
      filter.setQuery('a');
      _drain(filter);
      expect(() => filter.at(1), throwsRangeError);
      expect(() => filter.findMatch(1), throwsRangeError);
    });
  });

  group('IncrementalFilter budget', () {
    test('step consumes at most budget and reports scanned/done', () {
      final filter = IncrementalFilter<String>()
        ..addAll(['a0', 'a1', 'b0', 'a2', 'a3']);

      filter.setQuery('a');
      expect(filter.done, isFalse);
      expect(filter.step(0), 0);
      expect(filter.step(-1), 0);
      expect(filter.scanned, 0);
      expect(filter.count, 0);

      expect(filter.step(2), 2);
      expect(filter.scanned, 2);
      expect(filter.count, 2);
      expect(_indices(filter), [0, 1]);
      expect(filter.done, isFalse);

      expect(filter.step(2), 2);
      expect(filter.scanned, 4);
      expect(filter.count, 3);
      expect(_indices(filter), [0, 1, 3]);
      expect(filter.done, isFalse);

      expect(filter.step(10), 1);
      expect(filter.done, isTrue);
      expect(filter.scanned, 5);
      expect(filter.count, 4);
      expect(_indices(filter), [0, 1, 3, 4]);
      expect(filter.step(10), 0);
      expect(filter.workUnits, 5);
    });

    test('non-extension query change resets the scan', () {
      final filter = IncrementalFilter<String>()
        ..addAll(['a0', 'a1', 'b0', 'a2', 'a3']);

      filter.setQuery('a');
      _drain(filter);
      expect(filter.workUnits, 5);

      filter.setQuery('b');
      expect(filter.scanned, 0);
      expect(filter.count, 0);
      expect(filter.done, isFalse);

      expect(_drain(filter), 5);
      expect(_indices(filter), [2]);
      expect(filter.workUnits, 10);
    });

    test('setting the same query keeps progress', () {
      final filter = IncrementalFilter<String>()..addAll(['a0', 'b0', 'a1']);
      filter.setQuery('a');
      expect(filter.step(1), 1);
      filter.setQuery('a');
      expect(filter.scanned, 1);
      expect(filter.count, 1);
      expect(_drain(filter), 2);
      expect(_indices(filter), [0, 2]);
    });
  });

  group('IncrementalFilter extension reuse', () {
    test('retests only previous candidates and matches full rescan', () {
      final items = ['needle alpha', 'filler', 'needle beta', 'needle alpha 2'];
      final filter = IncrementalFilter<String>()..addAll(items);

      filter.setQuery('needle');
      _drain(filter);
      expect(_indices(filter), [0, 2, 3]);
      expect(filter.workUnits, 4);

      filter.setQuery('needle a');
      expect(filter.done, isFalse);
      expect(filter.scanned, 1); // 4 scanned minus 3 candidates
      expect(filter.count, 0);

      expect(filter.step(1), 1);
      expect(filter.scanned, 2);
      expect(filter.done, isFalse);
      expect(filter.count, 1);
      expect(filter.at(0), 0);

      expect(_drain(filter), 2);
      expect(filter.done, isTrue);
      expect(filter.scanned, 4);
      expect(_indices(filter), [0, 3]);
      expect(filter.workUnits, 7); // 4 initial + 3 candidate retests

      final fresh = IncrementalFilter<String>()..addAll(items);
      fresh.setQuery('needle a');
      _drain(fresh);
      expect(_indices(filter), _indices(fresh));
      expect(_ranges(filter), _ranges(fresh));
      expect(fresh.workUnits, 4);
    });

    test('extension from a query with no matches costs no work', () {
      final filter = IncrementalFilter<String>()
        ..addAll(['alpha', 'beta', 'gamma']);
      filter.setQuery('zzz');
      _drain(filter);
      expect(filter.count, 0);
      expect(filter.workUnits, 3);

      filter.setQuery('zzza');
      expect(filter.done, isTrue);
      expect(filter.scanned, 3);
      expect(filter.count, 0);
      expect(filter.step(10), 0);
      expect(filter.workUnits, 3);
    });

    test('extension during a partial scan skips eliminated items', () {
      final items = List<String>.generate(100, (i) {
        if (i % 10 == 0) return 'needle alpha $i';
        if (i % 10 == 1) return 'needle beta $i';
        return 'filler $i';
      });
      final filter = IncrementalFilter<String>()..addAll(items);

      filter.setQuery('needle');
      expect(filter.step(25), 25);
      expect(filter.count, 6); // indices 0, 1, 10, 11, 20, 21
      expect(filter.scanned, 25);

      filter.setQuery('needle a');
      expect(filter.scanned, 19); // 25 scanned minus 6 candidates
      expect(filter.done, isFalse);

      // 6 candidate retests + 75 unscanned items; eliminated items are skipped.
      expect(_drain(filter), 81);
      expect(filter.scanned, 100);
      expect(filter.workUnits, 25 + 81);

      final fresh = IncrementalFilter<String>()..addAll(items);
      fresh.setQuery('needle a');
      _drain(fresh);
      expect(_indices(filter), _indices(fresh));
      expect(_ranges(filter), _ranges(fresh));
      expect(_indices(filter).every((i) => i % 10 == 0), isTrue);
    });

    test('extension during a partial scan then another extension', () {
      final items = List<String>.generate(20, (i) => 'item $i needle');
      final filter = IncrementalFilter<String>()..addAll(items);

      filter.setQuery('n');
      expect(filter.step(3), 3);
      expect(filter.count, 3);
      filter.setQuery('ne');
      expect(filter.step(2), 2);
      filter.setQuery('nee');
      _drain(filter);

      final fresh = IncrementalFilter<String>()..addAll(items);
      fresh.setQuery('nee');
      _drain(fresh);
      expect(_indices(filter), _indices(fresh));
      expect(_ranges(filter), _ranges(fresh));
      expect(filter.count, 20);
    });

    test('reuseOnExtension can be disabled for non-monotone matchers', () {
      var calls = 0;
      final filter = IncrementalFilter<String>(
        reuseOnExtension: false,
        matcher: (query, text) {
          calls++;
          return text.contains(query)
              ? [
                  TextHighlightRange(
                    startOffset: text.indexOf(query),
                    endOffset: text.indexOf(query) + query.length,
                  ),
                ]
              : const <TextHighlightRange>[];
        },
      )..addAll(['abc']);

      filter.setQuery('a');
      _drain(filter);
      expect(calls, 1);
      filter.setQuery('ab');
      expect(filter.scanned, 0); // full reset instead of reuse
      _drain(filter);
      expect(calls, 2);
    });
  });

  group('IncrementalFilter append during filter', () {
    test('append during partial scan resumes without losing results', () {
      final initial = List<String>.generate(
        20,
        (i) => i.isEven ? 'match $i' : 'other $i',
      );
      final filter = IncrementalFilter<String>()..addAll(initial);

      filter.setQuery('match');
      expect(filter.step(5), 5);
      expect(filter.scanned, 5);
      expect(filter.count, 3);
      expect(_indices(filter), [0, 2, 4]);

      filter.addAll(['match 20', 'other 21', 'match 22']);
      expect(filter.itemCount, 23);
      expect(filter.scanned, 5);
      expect(filter.done, isFalse);
      expect(filter.count, 3);
      expect(_indices(filter), [0, 2, 4]);

      expect(_drain(filter), 18);
      expect(filter.scanned, 23);
      expect(filter.done, isTrue);
      expect(_indices(filter), [0, 2, 4, 6, 8, 10, 12, 14, 16, 18, 20, 22]);
      expect(filter.workUnits, 23);

      final all = [...initial, 'match 20', 'other 21', 'match 22'];
      final fresh = IncrementalFilter<String>()
        ..addAll(all)
        ..setQuery('match');
      _drain(fresh);
      expect(_indices(filter), _indices(fresh));
      expect(_ranges(filter), _ranges(fresh));
    });

    test('append after done scans only the new suffix', () {
      final filter = IncrementalFilter<String>()..addAll(['alpha']);
      filter.setQuery('a');
      _drain(filter);
      expect(filter.done, isTrue);
      expect(_indices(filter), [0]);

      filter.addAll(['beta', 'gamma']);
      expect(filter.done, isFalse);
      expect(filter.scanned, 1);
      expect(_indices(filter), [0]);

      expect(_drain(filter), 2);
      expect(filter.done, isTrue);
      expect(filter.scanned, 3);
      expect(_indices(filter), [0, 1, 2]);
    });

    test('append during extension narrowing', () {
      final filter = IncrementalFilter<String>()
        ..addAll(['needle alpha', 'filler', 'needle beta']);
      filter.setQuery('needle');
      _drain(filter);
      expect(_indices(filter), [0, 2]);

      filter.setQuery('needle a');
      expect(filter.scanned, 1); // 3 scanned minus 2 candidates
      expect(filter.step(1), 1);
      expect(filter.count, 1);
      expect(filter.at(0), 0);

      filter.addAll(['needle alpha new']);
      expect(filter.itemCount, 4);
      expect(filter.scanned, 2);
      expect(filter.count, 1);
      expect(_indices(filter), [0]);

      expect(_drain(filter), 2);
      expect(filter.done, isTrue);
      expect(filter.scanned, 4);
      expect(_indices(filter), [0, 3]);

      final fresh = IncrementalFilter<String>()
        ..addAll(['needle alpha', 'filler', 'needle beta', 'needle alpha new']);
      fresh.setQuery('needle a');
      _drain(fresh);
      expect(_indices(filter), _indices(fresh));
      expect(_ranges(filter), _ranges(fresh));
    });

    test('append while query is empty matches immediately', () {
      final filter = IncrementalFilter<String>()..addAll(['a']);
      filter.addAll(['b', 'c']);
      expect(filter.done, isTrue);
      expect(filter.itemCount, 3);
      expect(filter.count, 3);
      expect(filter.scanned, 3);
      expect(filter.step(5), 0);
    });
  });

  group('IncrementalFilter FrameAware adapter', () {
    test('converts injected frame deltas into deterministic item budgets', () {
      final filter = IncrementalFilter<String>(itemsPerSecond: 1000)
        ..addAll(List<String>.generate(10, (i) => 'item $i'));
      filter.setQuery('item');
      final context = FakeBehaviorContext();

      filter.onFrame(Duration.zero, context);
      filter.onFrame(const Duration(microseconds: -1000), context);
      expect(filter.scanned, 0);
      expect(context.rebuildRequested, isFalse);

      filter.onFrame(const Duration(milliseconds: 1), context);
      expect(filter.scanned, 1);
      expect(context.rebuildRequested, isTrue);

      context.rebuildRequested = false;
      filter.onFrame(const Duration(microseconds: 500), context);
      expect(filter.scanned, 1); // half an item stays as credit
      expect(context.rebuildRequested, isFalse);

      filter.onFrame(const Duration(microseconds: 500), context);
      expect(filter.scanned, 2);
      expect(context.rebuildRequested, isTrue);

      context.rebuildRequested = false;
      filter.onFrame(const Duration(milliseconds: 8), context);
      expect(filter.done, isTrue);
      expect(filter.scanned, 10);
      expect(context.rebuildRequested, isTrue);

      context.rebuildRequested = false;
      filter.onFrame(const Duration(seconds: 1), context);
      expect(filter.scanned, 10);
      expect(context.rebuildRequested, isFalse);

      // New query resets stale frame credit.
      filter.setQuery('other');
      filter.onFrame(const Duration(microseconds: 1), context);
      expect(filter.scanned, 0);
      expect(context.rebuildRequested, isFalse);
    });

    test('dispose makes operations inert and is idempotent', () {
      final filter = IncrementalFilter<String>()..addAll(['a', 'b']);
      filter.setQuery('a');
      expect(filter.isDisposed, isFalse);

      filter.dispose();
      filter.dispose();
      expect(filter.isDisposed, isTrue);
      expect(filter.step(10), 0);
      filter.addAll(['a']);
      expect(filter.itemCount, 2);
      filter.setQuery('b');
      expect(filter.query, 'a');
      final context = FakeBehaviorContext();
      filter.onFrame(const Duration(seconds: 1), context);
      expect(filter.scanned, 0);
      expect(context.rebuildRequested, isFalse);
    });
  });

  group('IncrementalFilter scale (200k lines)', () {
    const total = 200000;

    List<String> makeLines(int count, {int offset = 0}) {
      return List<String>.generate(count, (i) {
        final n = offset + i;
        final tag = switch (n % 2000) {
          0 => 'error alpha',
          7 => 'error beta',
          1000 => 'warn alpha',
          _ => 'info filler',
        };
        return 'log $n $tag';
      });
    }

    test('partial scan, extension reuse, and append during scan', () {
      final source = makeLines(total);
      final filter = IncrementalFilter<String>()..addAll(source);

      // Partial results during the first scan.
      filter.setQuery('error');
      expect(filter.count, 0);
      expect(filter.done, isFalse);
      expect(filter.step(1000), 1000);
      expect(filter.scanned, 1000);
      expect(filter.done, isFalse);
      expect(filter.count, 2);
      expect(_indices(filter), [0, 7]);
      expect(filter.findMatch(0), [
        const TextHighlightRange(startOffset: 6, endOffset: 11),
      ]);

      var consumed = 1000;
      while (!filter.done) {
        final worked = filter.step(4096);
        expect(worked, greaterThan(0));
        consumed += worked;
        expect(filter.count, lessThanOrEqualTo(200));
        expect(filter.scanned, lessThanOrEqualTo(total));
      }
      expect(consumed, total);
      expect(filter.scanned, total);
      expect(filter.done, isTrue);
      expect(filter.count, 200);
      expect(filter.workUnits, total);

      final errorIndices = _indices(filter);
      for (var i = 0; i < errorIndices.length; i++) {
        final index = errorIndices[i];
        expect(index % 2000 == 0 || index % 2000 == 7, isTrue);
        if (i > 0) expect(index, greaterThan(errorIndices[i - 1]));
      }

      // Extending 'error' -> 'error a' reuses 200 candidates, not 200k lines.
      final beforeExtensionWork = filter.workUnits;
      filter.setQuery('error a');
      expect(filter.done, isFalse);
      expect(filter.scanned, total - 200);
      expect(filter.count, 0);

      expect(filter.step(50), 50);
      expect(filter.scanned, total - 150);
      expect(filter.done, isFalse);
      expect(filter.count, 25);

      var reuseConsumed = 50;
      while (!filter.done) {
        final worked = filter.step(100);
        expect(worked, greaterThan(0));
        reuseConsumed += worked;
      }
      expect(reuseConsumed, 200);
      expect(filter.workUnits - beforeExtensionWork, 200);
      expect(filter.scanned, total);
      expect(filter.count, 100);
      expect(filter.findMatch(0), [
        const TextHighlightRange(startOffset: 6, endOffset: 13),
      ]);

      final expectedExtension = IncrementalFilter<String>()..addAll(source);
      expectedExtension.setQuery('error a');
      _drain(expectedExtension);
      expect(filter.workUnits, total + 200);
      expect(_indices(filter), _indices(expectedExtension));
      expect(_ranges(filter), _ranges(expectedExtension));

      // Append during a fresh filtered scan; results stay a correct prefix.
      filter.setQuery('warn');
      expect(filter.scanned, 0);
      expect(filter.done, isFalse);
      expect(filter.step(5000), 5000);
      expect(filter.scanned, 5000);
      expect(filter.count, 2);
      expect(_indices(filter), [1000, 3000]);

      final appended = makeLines(5000, offset: total);
      filter.addAll(appended);
      expect(filter.itemCount, total + 5000);
      expect(filter.scanned, 5000);
      expect(filter.count, 2);
      expect(_indices(filter), [1000, 3000]);
      expect(filter.done, isFalse);

      final remaining = _drain(filter, chunk: 8192);
      expect(remaining, total); // 205k total minus 5k already scanned
      expect(filter.scanned, total + 5000);
      expect(filter.done, isTrue);

      final allLines = [...source, ...appended];
      final expectedWarn = IncrementalFilter<String>()..addAll(allLines);
      expectedWarn.setQuery('warn');
      _drain(expectedWarn);
      expect(_indices(filter), _indices(expectedWarn));
      expect(_ranges(filter), _ranges(expectedWarn));
    });
  });
}
