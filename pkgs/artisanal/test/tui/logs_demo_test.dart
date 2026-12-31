import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

import '../../example/tui/logs_demo.dart' as example;

const _tick = Duration(milliseconds: 16);

void main() {
  group('logs demo model', () {
    test('lazy backlog generates in batches and pages through rows', () {
      final model = example.LogModel(
        seed: 5,
        backlogTarget: 250,
        backlogBatchSize: 50,
        streamBatchSize: 3,
        streamInterval: const Duration(milliseconds: 100),
        filterBudgetPerTick: 500,
        viewportRows: 4,
      );

      // Startup is instant: nothing is generated in the constructor.
      expect(model.totalEntries, 0);
      expect(model.backlogComplete, isFalse);
      expect(model.visibleCount, 0);
      expect(model.selectedEntry, isNull);

      model.advance(_tick);
      expect(model.totalEntries, 50);
      expect(model.backlogGenerated, 50);
      expect(model.visibleCount, 50);
      expect(model.selectedVisibleIndex, 49);
      expect(model.scrollTop, 46);

      for (var i = 0; i < 4; i++) {
        model.advance(_tick);
      }
      expect(model.totalEntries, 250);
      expect(model.backlogGenerated, 250);
      expect(model.backlogComplete, isTrue);
      expect(model.totalEntries, 250, reason: 'no streaming before interval');

      model.advance(const Duration(milliseconds: 100));
      expect(model.totalEntries, 253);

      // Home detaches and reveals the first page.
      model.handleKey(const KeyMsg(Key(KeyType.home)));
      expect(model.follow, isFalse);
      expect(model.selectedVisibleIndex, 0);
      expect(model.scrollTop, 0);

      // PageDown moves by viewportRows and shifts scroll just enough.
      model.handleKey(const KeyMsg(Key(KeyType.pageDown)));
      expect(model.selectedVisibleIndex, 4);
      expect(model.scrollTop, 1);

      // PageUp returns to the first page.
      model.handleKey(const KeyMsg(Key(KeyType.pageUp)));
      expect(model.selectedVisibleIndex, 0);
      expect(model.scrollTop, 0);

      // End re-engages follow and shows the last page.
      model.handleKey(const KeyMsg(Key(KeyType.end)));
      expect(model.follow, isTrue);
      expect(model.selectedVisibleIndex, 252);
      expect(model.scrollTop, 249);
      expect(model.entryAt(252).id, 253);
    });

    test('default 50k backlog loads lazily within bounded ticks', () {
      final model = example.LogModel(viewportRows: 10);
      expect(model.backlogTarget, example.LogModel.defaultBacklogSize);
      expect(model.backlogTarget, 50000);
      expect(model.totalEntries, 0);
      expect(model.filterTotal, 0);

      for (var i = 0; i < 49; i++) {
        model.advance(_tick);
      }
      expect(model.totalEntries, 49000);
      expect(model.backlogComplete, isFalse);
      model.advance(_tick);
      expect(model.totalEntries, 50000);
      expect(model.backlogComplete, isTrue);
      expect(model.visibleCount, 50000);

      model.setQuery('level:error');
      expect(model.scanned, 0, reason: 'setQuery never scans inline');
      expect(model.visibleCount, 0);
      model.advance(_tick);
      expect(model.scanned, example.LogModel.defaultFilterBudgetPerTick);
      expect(model.visibleCount, greaterThan(0));
      expect(model.filterDone, isFalse);
    });

    test('deterministic generator matches across seeds and restarts', () {
      final first = example.LogModel(
        seed: 77,
        backlogTarget: 40,
        backlogBatchSize: 20,
        streamInterval: const Duration(hours: 1),
        filterBudgetPerTick: 1000,
        viewportRows: 4,
      );
      final second = example.LogModel(
        seed: 77,
        backlogTarget: 40,
        backlogBatchSize: 20,
        streamInterval: const Duration(hours: 1),
        filterBudgetPerTick: 1000,
        viewportRows: 4,
      );
      _loadBacklog(first);
      _loadBacklog(second);
      for (var i = 0; i < first.totalEntries; i++) {
        expect(first.entryAt(i).line, second.entryAt(i).line);
        expect(first.entryAt(i).id, second.entryAt(i).id);
      }
      expect(first.entryAt(0).line, contains('INFO'));
      expect(first.entryAt(0).line, isNot(contains('\n')));
      expect(first.entryAt(0).isoTimestamp, startsWith('2024-01-01T12:00:'));
    });

    test('filter results match brute force for plain and level queries', () {
      final model = example.LogModel(
        seed: 42,
        backlogTarget: 800,
        backlogBatchSize: 400,
        streamInterval: const Duration(hours: 1),
        filterBudgetPerTick: 1000,
        viewportRows: 8,
      );
      _loadBacklog(model);
      final entries = [
        for (var i = 0; i < model.totalEntries; i++) model.entryAt(i),
      ];

      const queries = [
        'timeout',
        'request',
        'level:error',
        'level:err',
        'level:warn retry',
        'level:error timeout',
        'level:debug',
        'level:info',
        'api-gateway',
        'level:',
        'level:e',
        'level:x',
        '   ',
        'level:error gateway',
      ];
      for (final query in queries) {
        model.setQuery(query);
        _drainFilter(model);
        final actual = [
          for (var i = 0; i < model.visibleCount; i++)
            model.visibleEntryAt(i).id,
        ];
        final expected = [
          for (final entry in entries)
            if (_bruteMatches(entry, query)) entry.id,
        ];
        expect(actual, expected, reason: 'query "$query"');
      }

      model.setQuery('level:error');
      _drainFilter(model);
      for (var i = 0; i < model.visibleCount; i++) {
        expect(model.visibleEntryAt(i).level, example.LogLevel.error);
      }
      expect(model.visibleCount, greaterThan(0));
    });

    test('query scan is budgeted per tick and reports progress', () {
      final model = example.LogModel(
        seed: 9,
        backlogTarget: 400,
        backlogBatchSize: 400,
        streamInterval: const Duration(hours: 1),
        filterBudgetPerTick: 30,
        viewportRows: 5,
      );
      _loadBacklog(model);
      final workBefore = model.filterWorkUnits;

      model.setQuery('level:error');
      // setQuery resets the scan without evaluating any item inline.
      expect(model.filterWorkUnits, workBefore);
      expect(model.scanned, 0);
      expect(model.visibleCount, 0);
      expect(model.filterDone, isFalse);

      model.advance(_tick);
      expect(model.scanned, 30);
      expect(model.visibleCount, greaterThan(0));
      expect(model.filterDone, isFalse);

      model.advance(_tick);
      expect(model.scanned, 60);
      expect(model.visibleCount, lessThan(400));

      _drainFilter(model);
      expect(model.filterDone, isTrue);
      expect(model.scanned, 400);
    });

    test('query extension reuses previous candidates', () {
      final model = example.LogModel(
        seed: 19,
        backlogTarget: 2000,
        backlogBatchSize: 500,
        streamInterval: const Duration(hours: 1),
        filterBudgetPerTick: 500,
        viewportRows: 6,
      );
      _loadBacklog(model);
      expect(model.filterWorkUnits, 0);

      model.setQuery('level:er');
      _drainFilter(model);
      final firstMatches = model.visibleCount;
      expect(firstMatches, greaterThan(0));
      expect(model.filterWorkUnits, 2000);

      model.setQuery('level:error');
      // Eliminated rows stay finalized; previous candidates are pending again.
      expect(model.scanned, 2000 - firstMatches);
      expect(model.visibleCount, 0);

      _drainFilter(model);
      expect(model.filterWorkUnits, 2000 + firstMatches);
      expect(model.visibleCount, firstMatches);

      final extended = [
        for (var i = 0; i < model.visibleCount; i++) model.visibleEntryAt(i).id,
      ];

      // A fresh scan of the extended query costs all 2000 items and agrees.
      final fresh = example.LogModel(
        seed: 19,
        backlogTarget: 2000,
        backlogBatchSize: 2000,
        streamInterval: const Duration(hours: 1),
        filterBudgetPerTick: 500,
        viewportRows: 6,
      );
      _loadBacklog(fresh);
      fresh.setQuery('level:error');
      _drainFilter(fresh);
      expect(fresh.filterWorkUnits, 2000);
      expect(
        [
          for (var i = 0; i < fresh.visibleCount; i++)
            fresh.visibleEntryAt(i).id,
        ],
        extended,
      );
    });

    test('streaming append during an active filter equals a fresh scan', () {
      final model = example.LogModel(
        seed: 7,
        backlogTarget: 300,
        backlogBatchSize: 100,
        streamBatchSize: 10,
        streamInterval: const Duration(milliseconds: 50),
        filterBudgetPerTick: 40,
        viewportRows: 6,
      );
      model.setQuery('level:warn');
      for (var i = 0; i < 3; i++) {
        model.advance(const Duration(milliseconds: 50));
      }
      expect(model.totalEntries, 300);
      expect(model.filterDone, isFalse);

      // Stream batches arrive while the query scan is still catching up.
      for (var i = 0; i < 4; i++) {
        model.advance(const Duration(milliseconds: 50));
      }
      expect(model.totalEntries, 340);
      expect(model.filterDone, isFalse);
      expect(model.scanned, 280);

      // Pause ingestion and let the filter finish on the appended entries.
      model.setPaused(true);
      _drainFilter(model);
      expect(model.filterDone, isTrue);
      expect(model.totalEntries, 340);
      expect(model.filterTotal, 340);
      final streamedIds = [
        for (var i = 0; i < model.visibleCount; i++) model.visibleEntryAt(i).id,
      ];
      expect(streamedIds, isNotEmpty);

      final fresh = example.LogModel(
        seed: 7,
        backlogTarget: 340,
        backlogBatchSize: 340,
        streamInterval: const Duration(hours: 1),
        filterBudgetPerTick: 1000,
        viewportRows: 6,
      );
      _loadBacklog(fresh);
      fresh.setQuery('level:warn');
      _drainFilter(fresh);
      expect(
        [
          for (var i = 0; i < fresh.visibleCount; i++)
            fresh.visibleEntryAt(i).id,
        ],
        streamedIds,
      );
      expect(fresh.totalEntries, 340);
    });

    test('selection, detail metadata, and filter input stay in sync', () {
      final model = example.LogModel(
        seed: 31,
        backlogTarget: 200,
        backlogBatchSize: 200,
        streamInterval: const Duration(hours: 1),
        filterBudgetPerTick: 500,
        viewportRows: 8,
      );
      _loadBacklog(model);
      expect(model.follow, isTrue);
      expect(model.selectedVisibleIndex, 199);
      expect(model.selectedEntry!.id, model.visibleEntryAt(199).id);

      model.handleKey(const KeyMsg(Key(KeyType.home)));
      expect(model.selectedVisibleIndex, 0);
      expect(model.selectedEntry!.id, model.visibleEntryAt(0).id);

      model.handleKey(const KeyMsg(Key(KeyType.down)));
      expect(model.selectedVisibleIndex, 1);
      expect(model.selectedEntry!.id, model.visibleEntryAt(1).id);

      model.handleKey(const KeyMsg(Key(KeyType.pageDown)));
      expect(model.selectedVisibleIndex, 9);
      expect(model.selectedEntry!.id, model.visibleEntryAt(9).id);

      model.handleKey(const KeyMsg(Key(KeyType.enter)));
      expect(model.detailOpen, isTrue);
      model.handleKey(const KeyMsg(Key(KeyType.escape)));
      expect(model.detailOpen, isFalse);

      // Typing edits the query live; enter commits, escape restores.
      _typeKey(model, 0x2f); // '/'
      expect(model.filterEditing, isTrue);
      for (final rune in 'level:error'.runes) {
        _typeKey(model, rune);
      }
      expect(model.query, 'level:error');
      expect(model.filterEditing, isTrue);
      model.handleKey(const KeyMsg(Key(KeyType.enter)));
      expect(model.filterEditing, isFalse);
      _drainFilter(model);
      expect(model.visibleCount, greaterThan(0));
      final selected = model.selectedEntry!;
      expect(selected.level, example.LogLevel.error);
      expect(selected.id, model.visibleEntryAt(model.selectedVisibleIndex).id);

      // Cancel edit restores the query that was active before '/'.'
      _typeKey(model, 0x2f);
      _typeKey(model, 0x74); // 't' - would search differently if committed
      expect(model.query, 'level:errort');
      model.handleKey(const KeyMsg(Key(KeyType.escape)));
      expect(model.filterEditing, isFalse);
      expect(model.query, 'level:error');

      // Backspace edits the query in edit mode.
      _typeKey(model, 0x2f);
      model.handleKey(const KeyMsg(Key(KeyType.backspace)));
      expect(model.query, 'level:erro');
      model.handleKey(const KeyMsg(Key(KeyType.escape)));
      expect(model.query, 'level:error');

      // q is a query character while editing, quit only outside filter mode.
      _typeKey(model, 0x2f);
      expect(model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x71]))), isFalse);
      expect(model.query, 'level:errorq');
      model.handleKey(const KeyMsg(Key(KeyType.escape)));
      expect(model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x71]))), isTrue);
    });

    test('stick-to-end follows bursts while detached scroll stays put', () {
      final model = example.LogModel(
        seed: 11,
        backlogTarget: 100,
        backlogBatchSize: 100,
        streamBatchSize: 5,
        streamInterval: const Duration(milliseconds: 100),
        filterBudgetPerTick: 1000,
        viewportRows: 5,
      );
      model.advance(_tick);
      expect(model.totalEntries, 100);
      expect(model.follow, isTrue);
      expect(model.selectedVisibleIndex, 99);
      expect(model.scrollTop, 95);

      model.advance(const Duration(milliseconds: 100));
      expect(model.totalEntries, 105);
      expect(model.selectedVisibleIndex, 104);
      expect(model.scrollTop, 100);

      // Moving up detaches: streaming no longer moves selection or scroll.
      model.handleKey(const KeyMsg(Key(KeyType.up)));
      expect(model.follow, isFalse);
      expect(model.selectedVisibleIndex, 103);
      final detachedId = model.selectedEntry!.id;
      final detachedScroll = model.scrollTop;

      model.advance(const Duration(milliseconds: 100));
      expect(model.totalEntries, 110);
      expect(model.selectedEntry!.id, detachedId);
      expect(model.selectedVisibleIndex, 103);
      expect(model.scrollTop, detachedScroll);
      expect(model.scrollTop, lessThanOrEqualTo(model.selectedVisibleIndex));
      expect(
        model.selectedVisibleIndex,
        lessThan(model.scrollTop + model.viewportRows),
      );

      // Scrolling back down to the last row re-engages follow.
      for (var i = 0; i < 6; i++) {
        model.handleKey(const KeyMsg(Key(KeyType.down)));
      }
      expect(model.selectedVisibleIndex, 109);
      expect(model.follow, isTrue);

      // Explicit toggle off/on and Home keep expectations clear.
      _typeKey(model, 0x66); // 'f'
      expect(model.follow, isFalse);
      model.handleKey(const KeyMsg(Key(KeyType.home)));
      expect(model.selectedVisibleIndex, 0);
      _typeKey(model, 0x66);
      expect(model.follow, isTrue);
      expect(model.selectedVisibleIndex, 109);
      expect(model.scrollTop, 105);

      // Mouse wheel moves by rows and follows the same detach rule.
      model.scrollBy(-3);
      expect(model.selectedVisibleIndex, 106);
      expect(model.follow, isFalse);
      model.scrollBy(3);
      expect(model.selectedVisibleIndex, 109);
      expect(model.follow, isTrue);
    });

    test('pause halts ingestion while filter scanning continues', () {
      final model = example.LogModel(
        seed: 3,
        backlogTarget: 200,
        backlogBatchSize: 100,
        streamBatchSize: 4,
        streamInterval: const Duration(milliseconds: 50),
        filterBudgetPerTick: 25,
        viewportRows: 4,
      );
      model.advance(_tick);
      expect(model.totalEntries, 100);
      expect(model.backlogComplete, isFalse);

      _typeKey(model, 0x20); // space toggles pause
      expect(model.paused, isTrue);
      model.advance(const Duration(seconds: 1));
      model.advance(const Duration(seconds: 1));
      expect(model.totalEntries, 100);
      expect(model.backlogComplete, isFalse);

      // Space as a special key also resumes the backlog.
      model.handleKey(const KeyMsg(Key(KeyType.space)));
      expect(model.paused, isFalse);
      model.advance(_tick);
      expect(model.totalEntries, 200);
      expect(model.backlogComplete, isTrue);

      model.setQuery('level:error');
      model.advance(_tick);
      expect(model.scanned, 25);

      model.handleKey(const KeyMsg(Key(KeyType.space)));
      expect(model.paused, isTrue);
      model.advance(const Duration(seconds: 1));
      expect(model.totalEntries, 200, reason: 'no lines ingested while paused');
      expect(model.scanned, 50, reason: 'filter scan still advances');

      model.handleKey(const KeyMsg(Key(KeyType.space)));
      expect(model.paused, isFalse);
      model.advance(const Duration(milliseconds: 50));
      expect(model.totalEntries, 204);
      for (var id = 201; id <= 204; id++) {
        expect(model.entryAt(id - 1).id, id);
      }

      // Constructor-configured pause also starts halted.
      final frozen = example.LogModel(
        seed: 3,
        backlogTarget: 100,
        paused: true,
        viewportRows: 4,
      );
      frozen.advance(const Duration(seconds: 1));
      expect(frozen.totalEntries, 0);
    });

    test('renders table, detail pane, scan progress, and detail overlay', () async {
      final model = example.LogModel(
        seed: 13,
        backlogTarget: 120,
        backlogBatchSize: 120,
        streamInterval: const Duration(hours: 1),
        filterBudgetPerTick: 1000,
        viewportRows: 10,
      );
      _loadBacklog(model);
      model.setQuery('level:error');
      _drainFilter(model);
      final demo = example.LogDemoModel(log: model);

      final renderer = await _render(demo, width: 96, height: 24);
      final screen = _screenText(renderer);
      expect(screen, contains('LOG STREAM'));
      expect(screen, contains('filter: level:error'));
      expect(screen, contains('scan ${model.filterTotal}/${model.filterTotal}'));
      expect(screen, contains('FOLLOW'));
      expect(screen, contains('DETAIL'));
      expect(screen, contains('id: ${model.selectedEntry!.id}'));
      expect(screen, contains('enter: detail'));
      expect(screen, contains('space: pause'));
      renderer.dispose();

      model.toggleDetail();
      final overlay = await _render(demo, width: 96, height: 24);
      final overlayText = _screenText(overlay);
      expect(overlayText, contains('LOG ENTRY'));
      expect(overlayText, contains('enter/esc: close'));
      overlay.dispose();
    });
  });
}

void _typeKey(example.LogModel model, int rune) {
  model.handleKey(KeyMsg(Key(KeyType.runes, runes: [rune])));
}

void _loadBacklog(example.LogModel model) {
  var guard = 0;
  while (!model.backlogComplete) {
    model.advance(_tick);
    if (++guard > 100000) fail('backlog did not complete');
  }
}

void _drainFilter(example.LogModel model) {
  var guard = 0;
  while (!model.filterDone) {
    final before = model.scanned;
    model.advance(_tick);
    if (!model.filterDone && model.scanned == before) {
      fail('filter made no progress');
    }
    if (++guard > 1000000) fail('filter did not complete');
  }
}

bool _bruteMatches(example.LogEntry entry, String query) {
  const keywordPrefixes = {'l', 'le', 'lev', 'leve', 'level', 'level:'};
  final tokens = query
      .toLowerCase()
      .trim()
      .split(RegExp(r'\s+'))
      .where((token) => token.isNotEmpty);
  for (final token in tokens) {
    if (keywordPrefixes.contains(token)) continue;
    if (token.startsWith('level:')) {
      final prefix = token.substring('level:'.length);
      if (!entry.level.label.toLowerCase().startsWith(prefix)) return false;
    } else if (!entry.line.toLowerCase().contains(token)) {
      return false;
    }
  }
  return true;
}

Future<UltravioletTuiRenderer> _render(
  example.LogDemoModel model, {
  required int width,
  required int height,
}) async {
  final terminal = StringTerminal(terminalWidth: width, terminalHeight: height);
  final renderer = UltravioletTuiRenderer(
    terminal: terminal,
    options: const TuiRendererOptions(altScreen: false),
  );
  renderer.render(model.view());
  await renderer.flush();
  return renderer;
}

String _screenText(UltravioletTuiRenderer renderer) {
  final screen = renderer.screenBuffer!;
  final lines = <String>[];
  for (var y = 0; y < screen.height(); y++) {
    final line = StringBuffer();
    for (var x = 0; x < screen.width(); x++) {
      line.write(screen.cellAt(x, y)?.content ?? ' ');
    }
    lines.add(line.toString());
  }
  return lines.join('\n');
}
