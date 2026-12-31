import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

import '../../example/tui/regions_demo.dart' as example;

void main() {
  group('regions demo model', () {
    test('seeded Voronoi assignment is stable and matches nearest seed', () {
      final model = example.RegionsModel(seed: 42);
      expect(model.regions, hasLength(example.RegionsModel.regionCount));
      const columns = example.RegionsModel.gridColumns;
      const rows = example.RegionsModel.gridRows;
      const regionCount = example.RegionsModel.regionCount;
      for (var id = 0; id < regionCount; id++) {
        final region = model.region(id);
        expect(region.id, id);
        expect(region.label, String.fromCharCode(0x41 + id));
        expect(region.seedU, inInclusiveRange(0, 1));
        expect(region.seedV, inInclusiveRange(0, 1));
        expect(region.metric, inInclusiveRange(0, 1));
        expect(model.cellCount(id), greaterThan(0));
        expect(model.neighborCount(id), greaterThan(0));
      }

      final assignment = List<int>.generate(
        columns * rows,
        (index) => model.regionAt(index % columns, index ~/ columns),
      );
      for (var row = 0; row < rows; row++) {
        for (var column = 0; column < columns; column++) {
          final expected = model.regionAtNormalized(
            (column + 0.5) / columns,
            (row + 0.5) / rows,
          );
          expect(
            model.regionAt(column, row),
            expected,
            reason: 'cell ($column, $row)',
          );
        }
      }

      final twin = example.RegionsModel(seed: 42);
      for (var row = 0; row < rows; row++) {
        for (var column = 0; column < columns; column++) {
          expect(
            twin.regionAt(column, row),
            assignment[row * columns + column],
          );
        }
      }

      // Assignment is independent of metric ticks.
      model.advance(const Duration(seconds: 5));
      for (var row = 0; row < rows; row++) {
        for (var column = 0; column < columns; column++) {
          expect(
            model.regionAt(column, row),
            assignment[row * columns + column],
          );
        }
      }

      final other = example.RegionsModel(seed: 43);
      var differs = false;
      for (var row = 0; row < rows && !differs; row++) {
        for (var column = 0; column < columns; column++) {
          if (other.regionAt(column, row) !=
              assignment[row * columns + column]) {
            differs = true;
            break;
          }
        }
      }
      expect(differs, isTrue);

      // Neighbor counts and cell counts match the grid directly.
      final adjacency = List<Set<int>>.generate(regionCount, (_) => <int>{});
      final counts = List<int>.filled(regionCount, 0);
      for (var row = 0; row < rows; row++) {
        for (var column = 0; column < columns; column++) {
          final id = model.regionAt(column, row);
          counts[id]++;
          if (column + 1 < columns) {
            final right = model.regionAt(column + 1, row);
            if (right != id) {
              adjacency[id].add(right);
              adjacency[right].add(id);
            }
          }
          if (row + 1 < rows) {
            final below = model.regionAt(column, row + 1);
            if (below != id) {
              adjacency[id].add(below);
              adjacency[below].add(id);
            }
          }
        }
      }
      for (var id = 0; id < regionCount; id++) {
        expect(model.cellCount(id), counts[id]);
        expect(model.neighborCount(id), adjacency[id].length);
      }
    });

    test('metric evolution is seeded, bounded, and freezes when paused', () {
      final a = example.RegionsModel(seed: 7);
      final b = example.RegionsModel(seed: 7);
      expect(a.sampleCount, 0);
      final initial = a.regions
          .map((region) => region.metric)
          .toList(growable: false);

      const half = Duration(milliseconds: 300);
      a.advance(half);
      expect(a.sampleCount, 0, reason: 'partial interval does not evolve');
      a.advance(half);
      b.advance(const Duration(milliseconds: 600));
      expect(a.sampleCount, 1);
      expect(b.sampleCount, 1);
      var changed = false;
      for (var id = 0; id < example.RegionsModel.regionCount; id++) {
        expect(a.region(id).metric, inInclusiveRange(0, 1));
        expect(a.region(id).metric, b.region(id).metric);
        if (a.region(id).metric != initial[id]) changed = true;
      }
      expect(changed, isTrue);

      var samples = a.sampleCount;
      for (var i = 0; i < 120; i++) {
        a.advance(const Duration(milliseconds: 250));
        for (final region in a.regions) {
          expect(region.metric.isFinite, isTrue);
          expect(region.metric, inInclusiveRange(0, 1));
        }
      }
      expect(a.sampleCount, greaterThan(samples));
      samples = a.sampleCount;

      a.togglePause();
      expect(a.paused, isTrue);
      final frozen = a.regions
          .map((region) => region.metric)
          .toList(growable: false);
      a.advance(const Duration(seconds: 10));
      expect(a.sampleCount, samples);
      for (var id = 0; id < example.RegionsModel.regionCount; id++) {
        expect(a.region(id).metric, frozen[id]);
      }
      a.togglePause();
      expect(a.paused, isFalse);
      a.advance(const Duration(milliseconds: 600));
      expect(a.sampleCount, samples + 1);

      final capped = example.RegionsModel(seed: 3);
      capped.advance(const Duration(minutes: 5));
      expect(capped.sampleCount, example.RegionsModel.maxSamplesPerTick);
      capped.advance(const Duration(milliseconds: 600));
      expect(capped.sampleCount, example.RegionsModel.maxSamplesPerTick + 1);

      final other = example.RegionsModel(seed: 8);
      other.advance(const Duration(milliseconds: 600));
      final otherSeed = example.RegionsModel(seed: 7);
      otherSeed.advance(const Duration(milliseconds: 600));
      var differs = false;
      for (var id = 0; id < example.RegionsModel.regionCount; id++) {
        if (other.region(id).metric != otherSeed.region(id).metric) {
          differs = true;
          break;
        }
      }
      expect(differs, isTrue);
    });

    test('cursor moves clamp and detail stays in sync with the cell', () {
      final model = example.RegionsModel(seed: 19);

      void expectSynced() {
        final regionId = model.regionAt(model.cursorColumn, model.cursorRow);
        final region = model.region(regionId);
        expect(model.selectedRegion, regionId);
        expect(model.selectedRegionInfo.id, regionId);
        expect(model.selectedMetric, region.metric);
        expect(model.selectedNeighborCount, model.neighborCount(regionId));
      }

      expectSynced();
      final startColumn = model.cursorColumn;
      final startRow = model.cursorRow;
      expect(model.handleKey(const KeyMsg(Key(KeyType.right))), isFalse);
      expect(model.cursorColumn, startColumn + 1);
      expectSynced();
      model.handleKey(const KeyMsg(Key(KeyType.down)));
      expect(model.cursorRow, startRow + 1);
      expectSynced();
      model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x6b]))); // k
      expect(model.cursorRow, startRow);
      model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x6a]))); // j
      expect(model.cursorRow, startRow + 1);
      model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x68]))); // h
      expect(model.cursorColumn, startColumn);
      model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x6c]))); // l
      expect(model.cursorColumn, startColumn + 1);
      expectSynced();

      for (var i = 0; i < 100; i++) {
        model.handleKey(const KeyMsg(Key(KeyType.left)));
      }
      expect(model.cursorColumn, 0);
      expectSynced();
      for (var i = 0; i < 100; i++) {
        model.handleKey(const KeyMsg(Key(KeyType.up)));
      }
      expect(model.cursorRow, 0);
      expectSynced();
      for (var i = 0; i < 100; i++) {
        model.handleKey(const KeyMsg(Key(KeyType.right)));
      }
      expect(model.cursorColumn, example.RegionsModel.gridColumns - 1);
      expectSynced();
      for (var i = 0; i < 100; i++) {
        model.handleKey(const KeyMsg(Key(KeyType.down)));
      }
      expect(model.cursorRow, example.RegionsModel.gridRows - 1);
      expectSynced();

      expect(model.handleKey(const KeyMsg(Key(KeyType.space))), isFalse);
      expect(model.paused, isTrue);
      final frozen = model.regions
          .map((region) => region.metric)
          .toList(growable: false);
      model.advance(const Duration(seconds: 5));
      expect(model.sampleCount, 0);
      for (var id = 0; id < example.RegionsModel.regionCount; id++) {
        expect(model.region(id).metric, frozen[id]);
      }
      expect(model.handleKey(const KeyMsg(Key(KeyType.space))), isFalse);
      expect(model.paused, isFalse);
      model.advance(const Duration(milliseconds: 600));
      expect(model.sampleCount, 1);

      expect(
        model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x71]))),
        isTrue,
      );
      expect(
        model.handleKey(
          const KeyMsg(Key(KeyType.runes, runes: [0x63], ctrl: true)),
        ),
        isTrue,
      );
      expect(model.handleKey(const KeyMsg(Key(KeyType.escape))), isTrue);
    });

    test('TEA wrapper forwards frame ticks and keys', () {
      final demo = example.RegionsDemoModel(
        regions: example.RegionsModel(seed: 19),
      );
      final column = demo.regions.cursorColumn;
      demo.update(const KeyMsg(Key(KeyType.right)));
      expect(demo.regions.cursorColumn, column + 1);
      demo.update(
        FrameTickMsg(
          time: DateTime(2026),
          frameNumber: 1,
          delta: const Duration(milliseconds: 600),
        ),
      );
      expect(demo.regions.sampleCount, 1);
      demo.update(const KeyMsg(Key(KeyType.space)));
      expect(demo.regions.paused, isTrue);
      final (_, cmd) = demo.update(
        const KeyMsg(Key(KeyType.runes, runes: [0x71])),
      );
      expect(cmd, isNotNull);
      expect(demo.view(), isA<FrameView>());
    });

    test(
      'renders map cells, legend, sidebar detail, and cursor highlight',
      () async {
        final model = example.RegionsModel(seed: 42);
        final demo = example.RegionsDemoModel(regions: model);

        final wide = await _render(demo.view(), width: 80, height: 24);
        final wideText = _screenText(wide);
        expect(wideText.trim(), isNotEmpty);
        expect(wideText, contains('REGIONS'));
        expect(wideText, contains('REGION DETAIL'));
        final selected = model.selectedRegionInfo;
        expect(wideText, contains('region ${selected.label}'));
        expect(wideText, contains('neighbors ${model.selectedNeighborCount}'));
        expect(wideText, contains('LOW'));
        expect(wideText, contains('HIGH'));
        expect(wideText, contains('+'));
        expect(wideText, anyOf(contains('space'), contains('q quit')));
        expect(_nonBlankRows(wideText), greaterThanOrEqualTo(4));
        expect(_bgCells(wide), greaterThan(80 * 4));
        wide.dispose();

        final small = await _render(demo.view(), width: 48, height: 14);
        final smallText = _screenText(small);
        expect(smallText.trim(), isNotEmpty);
        expect(smallText, contains('REGIONS'));
        expect(smallText, contains('LOW'));
        expect(smallText, contains('HIGH'));
        expect(smallText, anyOf(contains('space'), contains('q quit')));
        expect(_nonBlankRows(smallText), greaterThanOrEqualTo(4));
        expect(_bgCells(small), greaterThan(48 * 4));
        small.dispose();
      },
    );
  });
}

Future<UltravioletTuiRenderer> _render(
  Object view, {
  required int width,
  required int height,
}) async {
  final terminal = StringTerminal(terminalWidth: width, terminalHeight: height);
  final renderer = UltravioletTuiRenderer(
    terminal: terminal,
    options: const TuiRendererOptions(altScreen: false),
  );
  renderer.render(view);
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

int _nonBlankRows(String text) =>
    text.split('\n').where((line) => line.trim().isNotEmpty).length;

int _bgCells(UltravioletTuiRenderer renderer) {
  final screen = renderer.screenBuffer!;
  var count = 0;
  for (var y = 0; y < screen.height(); y++) {
    for (var x = 0; x < screen.width(); x++) {
      if (screen.cellAt(x, y)?.style.bg != null) count++;
    }
  }
  return count;
}
