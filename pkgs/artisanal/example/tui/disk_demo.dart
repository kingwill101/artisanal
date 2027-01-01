import 'dart:math' as math;

import 'package:artisanal/tui.dart';
import 'package:ultraviolet/ultraviolet.dart' hide Key;

/// A disk-usage explorer over a synthetic seeded filesystem tree.
///
/// Run with:
///
/// ```sh
/// dart run example/tui/disk_demo.dart
/// ```
///
/// The reference `disk.ts` example is a real-filesystem usage explorer with a
/// synchronized tree and treemap. This port keeps that product shape but swaps
/// the real `node:fs` scan for a deterministic synthetic tree (no filesystem
/// access at all): a left listing of the current directory's sorted entries
/// and a squarified treemap of proportional blocks on the right share one
/// selection. Up/Down (or `j`/`k`) move the selection, Enter/Right/L (or
/// `enter`) drills into a directory, Backspace/Left/H goes back up, `s`
/// toggles size-descending vs name-ascending sort while preserving the selected
/// node, and `q`, `esc`, or `ctrl+c` quit.
///
/// The demo follows the ember-lite/fireworks split: [DiskModel] is the headless
/// model and painter (no terminal, timer, or wall clock), while
/// [DiskDemoModel] is the thin TEA shell that forwards keys and paints through
/// a [FrameView].
///
/// ## Layout and totals
///
/// [layoutTreemap] squarifies entry sizes into a continuous partition of the
/// pane rectangle, so block area is proportional to byte size and the areas of
/// all blocks sum to the pane area. Directory totals are recomputed from the
/// synthetic children; drilling into a directory therefore shows the exact
/// total of the block that was selected in its parent.
Future<void> main() async {
  await runProgram(
    DiskDemoModel(),
    legacyOptions: const ProgramOptions(altScreen: true),
  );
}

/// TEA wrapper around the headless [DiskModel].
final class DiskDemoModel implements Model {
  /// Creates the demo, optionally wrapping an existing [disk] model.
  DiskDemoModel({DiskModel? disk}) : disk = disk ?? DiskModel();

  /// Headless disk explorer model and state.
  final DiskModel disk;

  Canvas? _buffer;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case final KeyMsg keyMsg:
        if (disk.handleKey(keyMsg)) return (this, Cmd.quit());
      case _:
        break;
    }
    return (this, null);
  }

  @override
  Object view() => FrameView(
    content: disk.fallbackText(),
    windowTitle: 'Artisanal disk usage demo',
    paint: _paint,
  );

  void _paint(Frame frame) {
    final area = frame.area;
    if (area.width <= 0 || area.height <= 0) return;
    final canvas = _buffer ??= Canvas(area.width, area.height);
    if (canvas.width() != area.width || canvas.height() != area.height) {
      canvas.resize(area.width, area.height);
    }
    canvas.clear();
    disk.paint(canvas);
    frame.write(canvas.render(trimTrailing: false), target: area, wrap: false);
  }
}

/// A synthetic filesystem node: a directory whose [size] is its children's sum,
/// or a file with a seeded [size] in bytes.
final class FsNode {
  /// Creates a file node.
  FsNode.file({required this.name, required this.path, required this.size})
    : isDirectory = false,
      children = const <FsNode>[];

  /// Creates a directory node with [size] derived from [children].
  factory FsNode.directory({
    required String name,
    required String path,
    required List<FsNode> children,
  }) {
    final list = List<FsNode>.unmodifiable(children);
    var total = 0;
    for (final child in list) {
      total += child.size;
    }
    return FsNode._directory(
      name: name,
      path: path,
      children: list,
      size: total,
    );
  }

  FsNode._directory({
    required this.name,
    required this.path,
    required this.children,
    required this.size,
  }) : isDirectory = true;

  /// Display name within its parent.
  final String name;

  /// Absolute synthetic path (`/` for the root).
  final String path;

  /// Whether this node is a directory.
  final bool isDirectory;

  /// Total size in bytes (sum of children for directories).
  final int size;

  /// Children in generation order (empty for files).
  final List<FsNode> children;

  /// Deterministic structural signature used by tests.
  String signature() {
    final b = StringBuffer('${isDirectory ? 'd' : 'f'}:$name:$size');
    if (children.isNotEmpty) {
      b.write('[');
      for (final child in children) {
        b.write(child.signature());
      }
      b.write(']');
    }
    return b.toString();
  }
}

/// Sort order for directory children.
enum DiskSort {
  /// Largest entry first, tie-broken by name ascending.
  sizeDesc,

  /// Name ascending.
  nameAsc,
}

/// One proportional treemap block in continuous cell coordinates.
final class TreemapTile {
  /// Creates a tile for [node] covering ([x], [y], [width], [height]).
  const TreemapTile({
    required this.node,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  /// The filesystem node represented by this block.
  final FsNode node;

  /// Left edge in cells.
  final double x;

  /// Top edge in cells.
  final double y;

  /// Width in cells.
  final double width;

  /// Height in cells.
  final double height;

  /// Continuous area in square cells.
  double get area => width * height;
}

/// Squarified treemap layout of [nodes] inside a continuous cell rectangle.
///
/// Sizes are normalized to the rectangle area, so the returned tiles partition
/// the whole rectangle (area conservation) with area proportional to
/// `node.size`. Nodes with non-positive size are skipped; an empty list or a
/// non-positive rectangle returns an empty list. Order matches [nodes].
List<TreemapTile> layoutTreemap(
  List<FsNode> nodes,
  double x,
  double y,
  double width,
  double height,
) {
  if (nodes.isEmpty || width <= 0 || height <= 0) {
    return const <TreemapTile>[];
  }
  final items = <FsNode>[];
  final weights = <double>[];
  var total = 0.0;
  for (final node in nodes) {
    final weight = node.size > 0 ? node.size.toDouble() : 0.0;
    if (weight <= 0) continue;
    items.add(node);
    weights.add(weight);
    total += weight;
  }
  if (items.isEmpty) return const <TreemapTile>[];

  final tiles = <TreemapTile>[];
  var areaLeft = width * height;
  var remainingWeight = total;
  var rx = x;
  var ry = y;
  var rw = width;
  var rh = height;
  var index = 0;
  while (index < items.length) {
    if (rw <= 1e-12 || rh <= 1e-12) break;
    final scale = areaLeft / remainingWeight;
    final side = math.min(rw, rh);
    var rowEnd = index;
    var rowArea = 0.0;
    var rowWeight = 0.0;
    var rowMin = double.infinity;
    var rowMax = 0.0;
    var bestWorst = double.infinity;
    while (rowEnd < items.length) {
      final itemArea = weights[rowEnd] * scale;
      final candidateArea = rowArea + itemArea;
      final candidateMin = math.min(rowMin, itemArea);
      final candidateMax = math.max(rowMax, itemArea);
      final worst = _worstAspect(
        candidateArea,
        side,
        candidateMin,
        candidateMax,
      );
      if (rowEnd > index && worst > bestWorst) break;
      bestWorst = worst;
      rowArea = candidateArea;
      rowWeight += weights[rowEnd];
      rowMin = candidateMin;
      rowMax = candidateMax;
      rowEnd++;
    }
    if (rowEnd == index) {
      final itemArea = weights[index] * scale;
      rowArea = itemArea;
      rowWeight = weights[index];
      rowEnd = index + 1;
    }
    final band = rowArea / side;
    if (!band.isFinite || band <= 0) break;
    if (rw >= rh) {
      var cy = ry;
      for (var k = index; k < rowEnd; k++) {
        final last = k == rowEnd - 1;
        final itemArea = weights[k] * scale;
        final tileHeight = last ? (ry + rh - cy) : itemArea / band;
        tiles.add(
          TreemapTile(
            node: items[k],
            x: rx,
            y: cy,
            width: band,
            height: tileHeight,
          ),
        );
        cy += tileHeight;
      }
      rx += band;
      rw -= band;
    } else {
      var cx = rx;
      for (var k = index; k < rowEnd; k++) {
        final last = k == rowEnd - 1;
        final itemArea = weights[k] * scale;
        final tileWidth = last ? (rx + rw - cx) : itemArea / band;
        tiles.add(
          TreemapTile(
            node: items[k],
            x: cx,
            y: ry,
            width: tileWidth,
            height: band,
          ),
        );
        cx += tileWidth;
      }
      ry += band;
      rh -= band;
    }
    areaLeft -= rowArea;
    if (areaLeft < 0 && areaLeft > -1e-9) areaLeft = 0;
    remainingWeight -= rowWeight;
    index = rowEnd;
  }
  return tiles;
}

double _worstAspect(
  double rowArea,
  double side,
  double minArea,
  double maxArea,
) {
  if (rowArea <= 0 || side <= 0 || minArea <= 0 || maxArea <= 0) {
    return double.infinity;
  }
  final row2 = rowArea * rowArea;
  final side2 = side * side;
  return math.max(row2 / (minArea * side2), maxArea * side2 / row2);
}

/// Formats a byte count with binary units (B, KiB, MiB, GiB, TiB).
String formatDiskSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  const units = <String>['KiB', 'MiB', 'GiB', 'TiB'];
  var value = bytes / 1024;
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  final digits = value >= 100 ? 0 : 1;
  return '${value.toStringAsFixed(digits)} ${units[unit]}';
}

/// Builds a deterministic synthetic filesystem tree for [seed].
FsNode buildSyntheticTree({int seed = DiskModel.defaultSeed}) {
  final rng = math.Random(seed);
  return _buildDir(rng, '/', '/', 0, 3, root: true);
}

FsNode _buildDir(
  math.Random rng,
  String name,
  String path,
  int depth,
  int maxDepth, {
  bool root = false,
}) {
  final used = <String>{};
  final children = <FsNode>[];
  final subdirCount = root
      ? 4 + rng.nextInt(4)
      : (depth < maxDepth ? rng.nextInt(3) : 0);
  final fileCount = 1 + rng.nextInt(root ? 4 : 3);
  for (var i = 0; i < subdirCount; i++) {
    final base = _dirNamePool[rng.nextInt(_dirNamePool.length)];
    final unique = _uniqueName(base, used);
    used.add(unique);
    final childPath = path == '/' ? '/$unique' : '$path/$unique';
    children.add(_buildDir(rng, unique, childPath, depth + 1, maxDepth));
  }
  for (var i = 0; i < fileCount; i++) {
    final stem = _fileStemPool[rng.nextInt(_fileStemPool.length)];
    final ext = _fileExtPool[rng.nextInt(_fileExtPool.length)];
    final unique = _uniqueName('$stem$ext', used);
    used.add(unique);
    final childPath = path == '/' ? '/$unique' : '$path/$unique';
    children.add(
      FsNode.file(
        name: unique,
        path: childPath,
        size: _syntheticFileSize(rng, ext),
      ),
    );
  }
  return FsNode.directory(name: name, path: path, children: children);
}

String _uniqueName(String base, Set<String> used) {
  if (!used.contains(base)) return base;
  final dot = base.lastIndexOf('.');
  final stem = dot > 0 ? base.substring(0, dot) : base;
  final ext = dot > 0 ? base.substring(dot) : '';
  for (var n = 2; ; n++) {
    final candidate = '$stem-$n$ext';
    if (!used.contains(candidate)) return candidate;
  }
}

int _syntheticFileSize(math.Random rng, String ext) {
  final magnitude = 3 + rng.nextDouble() * 4.2;
  final base = math.pow(10, magnitude).toDouble();
  final bias = switch (ext) {
    '.log' => 1.4,
    '.bin' || '.tar' || '.png' || '.db' => 1.6,
    '.json' || '.yaml' || '.dart' => 0.8,
    _ => 1.0,
  };
  final size = (base * bias).round();
  return size < 512 ? 512 : size;
}

/// The headless disk-usage explorer model and cell painter.
///
/// The tree is immutable; model state is the current directory stack, the
/// selection index, and the sort mode. Totals are derived from the tree, so
/// entering a directory always reports exactly the size of the selected block.
final class DiskModel {
  /// Creates a model over a synthetic tree for [seed].
  DiskModel({int seed = defaultSeed, DiskSort sort = DiskSort.sizeDesc})
    : root = buildSyntheticTree(seed: seed),
      // ignore: prefer_initializing_formals
      _sort = sort {
    _stack.add(root);
  }

  /// Default seed for the synthetic filesystem.
  static const int defaultSeed = 20260402;

  /// Cap on visible list entries before a remainder row appears.
  static const int maxListing = 24;

  /// Root directory of the synthetic tree.
  final FsNode root;

  final List<FsNode> _stack = <FsNode>[];
  DiskSort _sort;
  int _selectedIndex = 0;
  List<FsNode>? _entriesCache;

  /// Current directory.
  FsNode get current => _stack.last;

  /// Current navigation depth (0 at the root).
  int get depth => _stack.length - 1;

  /// Active sort order.
  DiskSort get sort => _sort;

  /// Sorted entries of [current]; the same order drives the list and treemap.
  List<FsNode> get entries {
    final cached = _entriesCache;
    if (cached != null) return cached;
    final list = List<FsNode>.of(current.children);
    switch (_sort) {
      case DiskSort.sizeDesc:
        list.sort((a, b) {
          final bySize = b.size.compareTo(a.size);
          return bySize != 0 ? bySize : a.name.compareTo(b.name);
        });
      case DiskSort.nameAsc:
        list.sort((a, b) => a.name.compareTo(b.name));
    }
    final view = List<FsNode>.unmodifiable(list);
    _entriesCache = view;
    return view;
  }

  /// Selected entry index in [entries].
  int get selectedIndex => _selectedIndex;

  /// Selected entry, or `null` for an empty directory.
  FsNode? get selected {
    final list = entries;
    if (list.isEmpty) return null;
    final index = _selectedIndex.clamp(0, list.length - 1).toInt();
    return list[index];
  }

  /// Total bytes in the current directory.
  int get totalSize => current.size;

  /// Selected entry's share of [totalSize] in `[0, 1]`.
  double get selectedShare {
    final node = selected;
    if (node == null || current.size <= 0) return 0;
    return node.size / current.size;
  }

  /// Selects [index], clamped to the current entry range.
  void select(int index) {
    final list = entries;
    if (list.isEmpty) {
      _selectedIndex = 0;
      return;
    }
    _selectedIndex = index.clamp(0, list.length - 1).toInt();
  }

  /// Moves selection to the next entry (clamped at the end).
  bool selectNext() {
    final list = entries;
    if (list.isEmpty) return false;
    final next = _selectedIndex + 1 >= list.length
        ? list.length - 1
        : _selectedIndex + 1;
    final changed = next != _selectedIndex;
    _selectedIndex = next;
    return changed;
  }

  /// Moves selection to the previous entry (clamped at the start).
  bool selectPrevious() {
    final list = entries;
    if (list.isEmpty) return false;
    final next = _selectedIndex <= 0 ? 0 : _selectedIndex - 1;
    final changed = next != _selectedIndex;
    _selectedIndex = next;
    return changed;
  }

  /// Drills into the selected directory; returns `false` for files.
  bool enterSelected() {
    final node = selected;
    if (node == null || !node.isDirectory) return false;
    _stack.add(node);
    _selectedIndex = 0;
    _entriesCache = null;
    return true;
  }

  /// Returns to the parent directory, reselecting the directory exited.
  bool goUp() {
    if (_stack.length <= 1) return false;
    final exited = _stack.removeLast();
    _entriesCache = null;
    final list = entries;
    final index = list.indexWhere((node) => node.path == exited.path);
    _selectedIndex = index >= 0 ? index : 0;
    return true;
  }

  /// Toggles between size-descending and name-ascending order, keeping the
  /// selected node selected when possible.
  void toggleSort() {
    final path = selected?.path;
    _sort = _sort == DiskSort.sizeDesc ? DiskSort.nameAsc : DiskSort.sizeDesc;
    _entriesCache = null;
    final list = entries;
    if (path != null) {
      final index = list.indexWhere((node) => node.path == path);
      if (index >= 0) _selectedIndex = index;
    }
    if (_selectedIndex >= list.length) {
      _selectedIndex = list.isEmpty ? 0 : list.length - 1;
    }
  }

  /// Handles one key event; returns `true` when the app should quit.
  bool handleKey(KeyMsg msg) {
    final key = msg.key;
    if (key.isRelease) return false;
    if (_isCtrlC(key)) return true;
    if (key.type == KeyType.escape) return true;
    if (_isPlainRune(key, 0x71)) return true; // q
    if (key.type == KeyType.up || _isPlainRune(key, 0x6b)) {
      selectPrevious();
      return false;
    }
    if (key.type == KeyType.down || _isPlainRune(key, 0x6a)) {
      selectNext();
      return false;
    }
    if (key.type == KeyType.enter ||
        key.type == KeyType.right ||
        _isPlainRune(key, 0x6c)) {
      enterSelected();
      return false;
    }
    if (key.type == KeyType.backspace ||
        key.type == KeyType.left ||
        _isPlainRune(key, 0x68)) {
      goUp();
      return false;
    }
    if (_isPlainRune(key, 0x73)) {
      toggleSort();
      return false;
    }
    return false;
  }

  /// Plain-text fallback for non-frame renderers.
  String fallbackText() =>
      'DISK USAGE ${current.path} ${formatDiskSize(current.size)} '
      '${entries.length} items\n'
      '↑↓ select, enter drill, backspace up, s sort, q quit';

  /// Paints the header, sync meter, listing, treemap, and footer into [screen].
  void paint(Screen screen) {
    final bounds = screen.bounds();
    if (bounds.isEmpty) return;
    _fillRect(screen, bounds, _bgStyle);
    final showSync = bounds.height >= 5;
    final headerRows = 1 + (showSync ? 1 : 0);
    _drawHeader(screen, bounds);
    if (showSync) _drawSync(screen, bounds, bounds.minY + 1);
    final footerY = bounds.height >= 2 ? bounds.maxY - 1 : -1;
    if (footerY >= 0) _drawFooter(screen, bounds, footerY);
    final contentMinY = bounds.minY + headerRows;
    final contentMaxY = footerY >= 0 ? footerY : bounds.maxY;
    if (contentMaxY > contentMinY) {
      _paintContent(
        screen,
        Rectangle(
          minX: bounds.minX,
          minY: contentMinY,
          maxX: bounds.maxX,
          maxY: contentMaxY,
        ),
      );
    }
  }

  void _drawHeader(Screen screen, Rectangle bounds) {
    final sortLabel = _sort == DiskSort.sizeDesc ? 'size↓' : 'name↑';
    final text =
        'DISK USAGE  ${current.path}  ${formatDiskSize(current.size)}  '
        '${entries.length} items  sort:$sortLabel';
    _writeText(
      screen,
      bounds.minX,
      bounds.minY,
      text,
      bounds.width,
      _headerStyle,
    );
  }

  void _drawSync(Screen screen, Rectangle bounds, int y) {
    _fillRect(screen, rect(bounds.minX, y, bounds.width, 1), _panelStyle);
    final node = selected;
    if (node == null) {
      _writeText(
        screen,
        bounds.minX + 1,
        y,
        'SEL (empty)',
        bounds.width - 1,
        _syncStyle,
      );
      return;
    }
    final share = current.size <= 0 ? 0.0 : node.size / current.size;
    final pct = (share * 100).round();
    final barWidth = math.min(16, math.max(4, bounds.width ~/ 4));
    final filled = (share * barWidth).round().clamp(0, barWidth).toInt();
    final bar =
        '${List<String>.filled(filled, '█').join()}'
        '${List<String>.filled(barWidth - filled, '░').join()}';
    final kind = node.isDirectory ? 'dir' : 'file';
    final text =
        'SEL $kind ${node.name}  ${formatDiskSize(node.size)}  '
        '$pct%  $bar';
    _writeText(screen, bounds.minX + 1, y, text, bounds.width - 1, _syncStyle);
  }

  void _drawFooter(Screen screen, Rectangle bounds, int y) {
    const text = '↑↓ select  enter/→ drill  ←/backspace up  s sort  q quit';
    _writeText(
      screen,
      bounds.minX + 1,
      y,
      text,
      bounds.width - 1,
      _footerStyle,
    );
  }

  void _paintContent(Screen screen, Rectangle content) {
    var listWidth = 0;
    if (content.width >= 30) {
      listWidth = math.min(32, math.max(12, content.width * 36 ~/ 100));
      if (content.width - listWidth - 1 < 8) listWidth = 0;
    }
    if (listWidth <= 0) {
      _paintTreemap(screen, content);
      return;
    }
    final listArea = rect(
      content.minX,
      content.minY,
      listWidth,
      content.height,
    );
    final dividerX = content.minX + listWidth;
    final treemapArea = rect(
      dividerX + 1,
      content.minY,
      content.maxX - dividerX - 1,
      content.height,
    );
    _paintList(screen, listArea);
    final dividerCell = Cell(
      content: '│',
      style: const UvStyle(fg: _divider, bg: _diskBg),
    );
    for (var y = content.minY; y < content.maxY; y++) {
      screen.setCell(dividerX, y, dividerCell);
    }
    _paintTreemap(screen, treemapArea);
  }

  void _paintList(Screen screen, Rectangle area) {
    _fillRect(screen, area, _panelStyle);
    if (area.isEmpty) return;
    final list = entries;
    if (list.isEmpty) {
      _writeText(
        screen,
        area.minX + 1,
        area.minY,
        'empty',
        area.width - 1,
        _mutedStyle,
      );
      return;
    }
    final total = list.length;
    final rows = area.height;
    final rowBudget = math.min(rows, maxListing);
    final overflow = total > rowBudget;
    final visibleRows = overflow
        ? math.max(1, math.min(rows - 1, maxListing))
        : total;
    var start = 0;
    if (total > visibleRows) {
      start = _selectedIndex - visibleRows ~/ 2;
      if (start < 0) start = 0;
      if (start > total - visibleRows) start = total - visibleRows;
    }
    for (var row = 0; row < visibleRows; row++) {
      final index = start + row;
      if (index >= total) break;
      final node = list[index];
      final selected = index == _selectedIndex;
      final y = area.minY + row;
      final rowStyle = selected ? _listSelectedStyle : _listTextStyle;
      _fillRect(screen, rect(area.minX, y, area.width, 1), rowStyle);
      final sizeText = formatDiskSize(node.size);
      final marker = node.isDirectory ? '▸ ' : '  ';
      final nameWidth = math.max(
        0,
        area.width - marker.length - sizeText.length - 1,
      );
      final name = _truncate(node.name, nameWidth).padRight(nameWidth);
      final text = '$marker$name $sizeText';
      _writeText(screen, area.minX, y, text, area.width, rowStyle);
    }
    if (overflow && visibleRows < rows) {
      final hidden = total - visibleRows;
      final y = area.minY + visibleRows;
      _fillRect(screen, rect(area.minX, y, area.width, 1), _panelStyle);
      _writeText(
        screen,
        area.minX,
        y,
        '… +$hidden more',
        area.width,
        _mutedStyle,
      );
    }
  }

  void _paintTreemap(Screen screen, Rectangle area) {
    _fillRect(screen, area, _treemapStyle);
    if (area.isEmpty) return;
    final list = entries;
    if (list.isEmpty) return;
    final tiles = layoutTreemap(
      list,
      area.minX.toDouble(),
      area.minY.toDouble(),
      area.width.toDouble(),
      area.height.toDouble(),
    );
    final selectedPath = selected?.path;
    for (final tile in tiles) {
      final node = tile.node;
      final selected = node.path == selectedPath;
      final left = tile.x.round().clamp(area.minX, area.maxX).toInt();
      final top = tile.y.round().clamp(area.minY, area.maxY).toInt();
      final right = (tile.x + tile.width)
          .round()
          .clamp(area.minX, area.maxX)
          .toInt();
      final bottom = (tile.y + tile.height)
          .round()
          .clamp(area.minY, area.maxY)
          .toInt();
      if (right <= left || bottom <= top) continue;
      final base = _tileColor(node);
      final bg = selected ? _lighten(base, 0.35) : base;
      _fillRect(
        screen,
        Rectangle(minX: left, minY: top, maxX: right, maxY: bottom),
        UvStyle(bg: bg),
      );
      final width = right - left;
      final height = bottom - top;
      if (width >= 3 && height >= 1) {
        final label = selected ? '▸${node.name}' : node.name;
        final labelStyle = UvStyle(
          fg: UvRgb(238, 244, 252),
          bg: bg,
          attrs: selected ? Attr.bold : 0,
        );
        _writeText(
          screen,
          left + 1,
          top,
          _truncate(label, width - 2),
          width - 2,
          labelStyle,
        );
        if (height >= 2 && width >= 7) {
          final share = current.size <= 0 ? 0.0 : node.size / current.size;
          final sub = '${formatDiskSize(node.size)} ${(share * 100).round()}%';
          final subStyle = UvStyle(fg: UvRgb(214, 224, 238), bg: bg);
          _writeText(
            screen,
            left + 1,
            top + 1,
            _truncate(sub, width - 2),
            width - 2,
            subStyle,
          );
        }
      }
    }
  }
}

UvRgb _tileColor(FsNode node) {
  if (node.isDirectory) {
    return _dirTones[_stableHash(node.path) % _dirTones.length];
  }
  final dot = node.name.lastIndexOf('.');
  if (dot >= 0) {
    final color = _extColors[node.name.substring(dot)];
    if (color != null) return color;
  }
  return _fallbackTileColor;
}

UvRgb _lighten(UvRgb color, double amount) {
  final t = amount.clamp(0.0, 1.0);
  return UvRgb(
    (color.r + (255 - color.r) * t).round().clamp(0, 255).toInt(),
    (color.g + (255 - color.g) * t).round().clamp(0, 255).toInt(),
    (color.b + (255 - color.b) * t).round().clamp(0, 255).toInt(),
  );
}

int _stableHash(String text) {
  var hash = 0x811c9dc5;
  for (final unit in text.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xFFFFFFFF;
  }
  return hash;
}

String _truncate(String text, int maxWidth) {
  if (maxWidth <= 0) return '';
  final runes = text.runes.toList(growable: false);
  if (runes.length <= maxWidth) return text;
  if (maxWidth == 1) return '…';
  return '${String.fromCharCodes(runes.take(maxWidth - 1))}…';
}

void _fillRect(Screen screen, Rectangle area, UvStyle style) {
  if (area.isEmpty) return;
  final cell = Cell(content: ' ', style: style);
  for (var y = area.minY; y < area.maxY; y++) {
    for (var x = area.minX; x < area.maxX; x++) {
      screen.setCell(x, y, cell);
    }
  }
}

void _writeText(
  Screen screen,
  int x,
  int y,
  String text,
  int maxWidth,
  UvStyle style,
) {
  if (maxWidth <= 0) return;
  var column = x;
  var written = 0;
  for (final rune in text.runes) {
    if (written >= maxWidth) break;
    screen.setCell(
      column,
      y,
      Cell(content: String.fromCharCode(rune), style: style),
    );
    column++;
    written++;
  }
}

const List<String> _dirNamePool = <String>[
  'home',
  'var',
  'usr',
  'opt',
  'etc',
  'srv',
  'data',
  'tmp',
  'build',
  'cache',
  'logs',
  'lib',
  'src',
  'assets',
  'models',
  'packages',
  'tools',
  'config',
  'share',
  'run',
];

const List<String> _fileStemPool = <String>[
  'main',
  'index',
  'render',
  'scene',
  'texture',
  'archive',
  'config',
  'notes',
  'core',
  'worker',
  'packet',
  'frame',
  'sprite',
  'atlas',
  'catalog',
  'session',
  'report',
  'snapshot',
  'buffer',
  'manifest',
  'styles',
  'theme',
];

const List<String> _fileExtPool = <String>[
  '.dart',
  '.json',
  '.log',
  '.png',
  '.bin',
  '.md',
  '.tar',
  '.yaml',
  '.txt',
  '.so',
  '.db',
  '.lock',
];

const Map<String, UvRgb> _extColors = <String, UvRgb>{
  '.dart': UvRgb(32, 88, 112),
  '.json': UvRgb(40, 88, 62),
  '.yaml': UvRgb(44, 82, 68),
  '.log': UvRgb(96, 76, 40),
  '.png': UvRgb(92, 48, 84),
  '.bin': UvRgb(66, 68, 80),
  '.tar': UvRgb(60, 74, 48),
  '.md': UvRgb(84, 72, 44),
  '.txt': UvRgb(58, 70, 88),
  '.so': UvRgb(74, 56, 82),
  '.db': UvRgb(76, 62, 44),
  '.lock': UvRgb(60, 60, 66),
};

const List<UvRgb> _dirTones = <UvRgb>[
  UvRgb(34, 72, 108),
  UvRgb(38, 80, 92),
  UvRgb(52, 68, 112),
  UvRgb(40, 74, 86),
];

const UvRgb _fallbackTileColor = UvRgb(54, 62, 84);
const UvRgb _diskBg = UvRgb(11, 14, 20);
const UvRgb _panelBg = UvRgb(17, 22, 31);
const UvRgb _treemapBg = UvRgb(13, 17, 25);
const UvRgb _divider = UvRgb(46, 56, 74);
const UvRgb _muted = UvRgb(128, 142, 164);
const UvRgb _text = UvRgb(224, 232, 244);
const UvRgb _accentBg = UvRgb(32, 66, 112);

const UvStyle _bgStyle = UvStyle(bg: _diskBg);
const UvStyle _panelStyle = UvStyle(bg: _panelBg);
const UvStyle _treemapStyle = UvStyle(bg: _treemapBg);
const UvStyle _headerStyle = UvStyle(
  fg: UvRgb(255, 214, 130),
  bg: _diskBg,
  attrs: Attr.bold,
);
const UvStyle _syncStyle = UvStyle(fg: _text, bg: _panelBg);
const UvStyle _footerStyle = UvStyle(fg: _muted, bg: _diskBg);
const UvStyle _mutedStyle = UvStyle(fg: _muted, bg: _panelBg);
const UvStyle _listTextStyle = UvStyle(fg: _text, bg: _panelBg);
const UvStyle _listSelectedStyle = UvStyle(
  fg: UvRgb(245, 250, 255),
  bg: _accentBg,
  attrs: Attr.bold,
);

bool _isCtrlC(Key key) =>
    key.ctrl && key.runes.length == 1 && key.runes.first == 0x63;

bool _isPlainRune(Key key, int rune) =>
    !key.ctrl &&
    !key.alt &&
    !key.meta &&
    !key.hyper &&
    !key.superKey &&
    key.runes.length == 1 &&
    key.runes.first == rune;
