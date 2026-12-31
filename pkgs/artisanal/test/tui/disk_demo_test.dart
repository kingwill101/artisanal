import 'dart:math' as math;

import 'package:artisanal/tui.dart';
import 'package:test/test.dart';
import 'package:ultraviolet/core.dart' show Canvas;

import '../../example/tui/disk_demo.dart' as example;

void main() {
  group('disk explorer', () {
    test(
      'synthetic tree is deterministic and directory totals sum children',
      () {
        final a = example.buildSyntheticTree(seed: 7);
        final b = example.buildSyntheticTree(seed: 7);
        final c = example.buildSyntheticTree(seed: 8);
        expect(a.signature(), b.signature());
        expect(c.signature(), isNot(a.signature()));
        expect(a.isDirectory, isTrue);
        expect(a.name, '/');
        expect(a.path, '/');
        expect(a.children, isNotEmpty);
        expect(a.size, greaterThan(0));

        var dirs = 0;
        var files = 0;
        void walk(example.FsNode node) {
          if (node.isDirectory) {
            dirs++;
            expect(node.children, isNotEmpty);
            var total = 0;
            for (final child in node.children) {
              expect(child.name, isNotEmpty);
              expect(child.size, greaterThan(0));
              expect(
                child.path,
                node.path == '/'
                    ? '/${child.name}'
                    : '${node.path}/${child.name}',
              );
              total += child.size;
              walk(child);
            }
            expect(node.size, total);
          } else {
            files++;
            expect(node.children, isEmpty);
            expect(node.size, greaterThanOrEqualTo(512));
          }
        }

        walk(a);
        expect(dirs, greaterThan(4));
        expect(files, greaterThan(4));
        expect(dirs + files, lessThan(1500));

        expect(example.formatDiskSize(512), '512 B');
        expect(example.formatDiskSize(1536), '1.5 KiB');
        expect(example.formatDiskSize(1024 * 1024), '1.0 MiB');
        expect(example.formatDiskSize(100 * 1024), '100 KiB');
      },
    );

    test(
      'treemap layout conserves area, proportions, bounds, and non-overlap',
      () {
        final model = example.DiskModel(seed: 11);
        final entries = model.entries;
        expect(entries.length, greaterThan(2));
        final total = model.totalSize;
        const x = 5.0;
        const y = 3.0;
        const w = 62.0;
        const h = 21.0;
        final expectedArea = w * h;
        final tiles = example.layoutTreemap(entries, x, y, w, h);
        expect(tiles, hasLength(entries.length));

        var area = 0.0;
        for (final tile in tiles) {
          expect(tile.width, greaterThan(0));
          expect(tile.height, greaterThan(0));
          expect(tile.x, greaterThanOrEqualTo(x - 1e-9));
          expect(tile.y, greaterThanOrEqualTo(y - 1e-9));
          expect(tile.x + tile.width, lessThanOrEqualTo(x + w + 1e-9));
          expect(tile.y + tile.height, lessThanOrEqualTo(y + h + 1e-9));
          expect(
            tile.area / expectedArea,
            closeTo(tile.node.size / total, 1e-6),
          );
          area += tile.area;
        }
        expect(area, closeTo(expectedArea, 1e-6));

        for (var i = 0; i < tiles.length; i++) {
          for (var j = i + 1; j < tiles.length; j++) {
            final a = tiles[i];
            final b = tiles[j];
            final overlapW =
                math.min(a.x + a.width, b.x + b.width) - math.max(a.x, b.x);
            final overlapH =
                math.min(a.y + a.height, b.y + b.height) - math.max(a.y, b.y);
            expect(
              overlapW > 1e-9 && overlapH > 1e-9,
              isFalse,
              reason: '${a.node.path} overlaps ${b.node.path}',
            );
          }
        }

        expect(example.layoutTreemap(const [], 0, 0, 10, 10), isEmpty);
        expect(example.layoutTreemap(entries, 0, 0, 0, 10), isEmpty);
        final single = example.layoutTreemap(
          [example.FsNode.file(name: 'x', path: '/x', size: 100)],
          2,
          4,
          10,
          5,
        );
        expect(single, hasLength(1));
        expect(single.single.x, 2);
        expect(single.single.y, 4);
        expect(single.single.width, 10);
        expect(single.single.height, 5);
      },
    );

    test(
      'drill-down totals equal the selected block and goUp restores parent',
      () {
        final model = example.DiskModel(seed: 23);
        final rootTotal = model.totalSize;
        expect(rootTotal, model.current.size);
        expect(
          model.entries.fold<int>(0, (sum, node) => sum + node.size),
          rootTotal,
        );

        final dirIndex = model.entries.indexWhere((node) => node.isDirectory);
        expect(dirIndex, greaterThanOrEqualTo(0));
        model.select(dirIndex);
        final dir = model.selected!;
        final dirSize = dir.size;
        final dirPath = dir.path;
        expect(model.enterSelected(), isTrue);
        expect(model.current.path, dirPath);
        expect(model.totalSize, dirSize);
        expect(
          model.entries.fold<int>(0, (sum, node) => sum + node.size),
          dirSize,
        );
        expect(model.depth, 1);

        final nestedIndex = model.entries.indexWhere(
          (node) => node.isDirectory,
        );
        if (nestedIndex >= 0) {
          model.select(nestedIndex);
          final nested = model.selected!;
          final nestedSize = nested.size;
          expect(model.enterSelected(), isTrue);
          expect(model.current.path, nested.path);
          expect(model.totalSize, nestedSize);
          expect(
            model.entries.fold<int>(0, (sum, node) => sum + node.size),
            nestedSize,
          );
          expect(model.goUp(), isTrue);
          expect(model.current.path, dirPath);
          expect(model.selected?.path, nested.path);
        }

        expect(model.goUp(), isTrue);
        expect(model.current.path, '/');
        expect(model.totalSize, rootTotal);
        expect(model.selected?.path, dirPath);
        expect(model.goUp(), isFalse);

        final fileIndex = model.entries.indexWhere((node) => !node.isDirectory);
        expect(fileIndex, greaterThanOrEqualTo(0));
        model.select(fileIndex);
        final depthBefore = model.depth;
        expect(model.enterSelected(), isFalse);
        expect(model.depth, depthBefore);
        expect(model.current.path, '/');
      },
    );

    test('sort toggle preserves selection and key navigation works', () {
      final model = example.DiskModel(seed: 31);
      expect(model.sort, example.DiskSort.sizeDesc);
      final bySize = model.entries;
      for (var i = 0; i + 1 < bySize.length; i++) {
        expect(bySize[i].size, greaterThanOrEqualTo(bySize[i + 1].size));
      }
      final first = model.selected!;
      model.toggleSort();
      expect(model.sort, example.DiskSort.nameAsc);
      expect(model.selected?.path, first.path);
      final byName = model.entries;
      for (var i = 0; i + 1 < byName.length; i++) {
        expect(
          byName[i].name.compareTo(byName[i + 1].name),
          lessThanOrEqualTo(0),
        );
      }

      model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x73])));
      expect(model.sort, example.DiskSort.sizeDesc);
      expect(model.selected?.path, first.path);

      model.select(0);
      model.handleKey(const KeyMsg(Key(KeyType.down)));
      expect(model.selectedIndex, 1);
      model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x6b])));
      expect(model.selectedIndex, 0);

      final dirIndex = model.entries.indexWhere((node) => node.isDirectory);
      model.select(dirIndex);
      final chosen = model.selected!;
      model.handleKey(const KeyMsg(Key(KeyType.enter)));
      expect(model.current.path, chosen.path);
      model.handleKey(const KeyMsg(Key(KeyType.backspace)));
      expect(model.current.path, '/');
      expect(model.selected?.path, chosen.path);

      expect(
        model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x71]))),
        isTrue,
      );
      expect(model.handleKey(const KeyMsg(Key(KeyType.escape))), isTrue);
      expect(
        model.handleKey(
          const KeyMsg(Key(KeyType.runes, runes: [0x63], ctrl: true)),
        ),
        isTrue,
      );
      model.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x73])));
      expect(model.handleKey(const KeyMsg(Key(KeyType.space))), isFalse);
    });

    test('renders header, sync meter, treemap blocks, and footer at sizes', () {
      final model = example.DiskModel(seed: 5);
      final canvas = Canvas(90, 28);
      model.paint(canvas);
      final text = _rows(canvas, 90, 28);
      expect(text, contains('DISK USAGE'));
      expect(text, contains('/'));
      expect(text, contains(example.formatDiskSize(model.totalSize)));
      expect(text, contains('${model.entries.length} items'));
      expect(text, contains('sort:size'));
      expect(text, contains('SEL'));
      expect(text, contains(model.selected!.name));
      expect(text, contains('s sort'));
      expect(text, contains('q quit'));
      expect(model.entries.any((node) => text.contains(node.name)), isTrue);

      final backgrounds = <Object?>{};
      for (var y = 2; y < 27; y++) {
        for (var x = 40; x < 90; x++) {
          final cell = canvas.cellAt(x, y);
          if (cell != null) backgrounds.add(cell.style.bg);
        }
      }
      expect(backgrounds.length, greaterThan(2));

      model.toggleSort();
      final sorted = Canvas(90, 28);
      model.paint(sorted);
      expect(_rows(sorted, 90, 28), contains('sort:name'));

      final dirIndex = model.entries.indexWhere((node) => node.isDirectory);
      model.select(dirIndex);
      final dir = model.selected!;
      expect(model.enterSelected(), isTrue);
      final drilled = Canvas(90, 28);
      model.paint(drilled);
      final drilledText = _rows(drilled, 90, 28);
      expect(drilledText, contains(dir.path));
      expect(drilledText, contains(example.formatDiskSize(dir.size)));

      for (final size in [
        (width: 40, height: 12),
        (width: 20, height: 6),
        (width: 8, height: 3),
      ]) {
        final small = Canvas(size.width, size.height);
        model.paint(small);
        expect(_rows(small, size.width, size.height).trim(), isNotEmpty);
      }
    });

    test('TEA frame view renders explorer through the renderer', () async {
      final disk = example.DiskModel(seed: 5);
      final demo = example.DiskDemoModel(disk: disk);
      for (final size in [(width: 90, height: 28), (width: 40, height: 12)]) {
        final renderer = await _render(
          demo.view(),
          width: size.width,
          height: size.height,
        );
        final text = _screenText(renderer);
        expect(text.trim(), isNotEmpty);
        expect(text, contains('DISK USAGE'));
        expect(text, contains(disk.selected!.name));
        renderer.dispose();
      }
      final wide = await _render(demo.view(), width: 90, height: 28);
      final wideText = _screenText(wide);
      expect(wideText, contains('s sort'));
      expect(wideText, contains('q quit'));
      wide.dispose();
    });

    test('TEA wrapper forwards sort keys and quit', () {
      final disk = example.DiskModel(seed: 9);
      final demo = example.DiskDemoModel(disk: disk);
      expect(demo.init(), isNull);
      expect(demo.view(), isA<FrameView>());
      demo.update(const KeyMsg(Key(KeyType.runes, runes: [0x73])));
      expect(disk.sort, example.DiskSort.nameAsc);
      final (_, cmd) = demo.update(
        const KeyMsg(Key(KeyType.runes, runes: [0x71])),
      );
      expect(cmd, isNotNull);
    });
  });
}

String _rows(Canvas canvas, int width, int height) {
  final buffer = StringBuffer();
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      buffer.write(canvas.cellAt(x, y)?.content ?? ' ');
    }
    if (y < height - 1) buffer.write('\n');
  }
  return buffer.toString();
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
