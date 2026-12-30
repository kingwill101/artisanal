/// Character-grid game painters: sprites and tilemaps on Ultraviolet cells.
///
/// This is the drawing half of the game helpers. Sprites are character grids
/// with a palette and transparent spaces; tilemaps are character grids of
/// named tile kinds with solidity metadata. Both draw straight into a
/// [Screen] (including a [Buffer]) through `setCell`, reusing the existing
/// cell/style pipeline rather than introducing another renderer.
///
/// The tilemap data model lives here rather than in `artisanal` because both
/// layers share it: drawing needs the tile glyphs and styles, while the
/// deterministic simulation in `artisanal` needs the solid flags and
/// outside-map rule. Keeping the struct in the lower layer lets simulation
/// consume it through the public `ultraviolet/core.dart` entrypoint and keeps
/// the split free of circular dependencies.
///
/// {@category Ultraviolet}
/// {@subCategory Rendering}
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../unicode/width.dart';
import 'cell.dart';
import 'geometry.dart';
import 'screen.dart';

/// How a sprite or tilemap draws one of its characters.
///
/// [char] replaces the key with another glyph, and [style] is applied to the
/// resulting cell. When [char] is omitted the key itself is drawn. Glyphs that
/// are not exactly one cell wide are left out so a character grid cannot cover
/// or collapse neighbouring cells.
class Paint {
  /// Creates a paint entry with an optional replacement [char] and [style].
  const Paint({this.char, this.style = const UvStyle()});

  /// Glyph drawn instead of the palette key, or `null` to draw the key itself.
  final String? char;

  /// Style applied to the drawn cell.
  final UvStyle style;
}

/// One kind of tile in a [Tilemap].
///
/// Besides how the tile draws ([char] and [style], inherited from [Paint]),
/// a tile can be [solid], which makes [moveBody] and [isSolid] treat it as a
/// wall. Unnamed tilemap characters draw as themselves and are not solid.
final class Tile extends Paint {
  /// Creates a tile kind.
  const Tile({super.char, super.style, this.solid = false});

  /// Whether collision stops bodies at this tile.
  final bool solid;
}

/// The glyph drawn for [key] and [paint], or `null` when it is not one cell.
///
/// Rows are fixed character grids: a wide glyph such as an emoji would span two
/// cells, and a zero-width mark would collapse a column, so both are left out
/// (matching the reference game helpers). Only the first code point of the
/// drawn string participates, so a replacement `char` is one cell by design.
String? _cellGlyph(String key, Paint? paint) {
  final drawn = paint?.char ?? key;
  if (drawn.isEmpty) return null;
  final rune = drawn.runes.first;
  if (runeWidth(rune) != 1) return null;
  return String.fromCharCode(rune);
}

/// A picture of characters drawn by [drawSprite].
///
/// Each entry in [rows] is one row of the picture and each Unicode code point
/// is one grid cell. A cell draws its character with the matching entry from
/// [palette] (`r: Paint(char: '█', style: ...)`), or draws the character
/// itself with the default style when the palette does not name it. A space is
/// transparent, so whatever was already on the screen shows through; a
/// character that is not one cell wide is also left transparent.
///
/// Sprite positions are rounded to whole cells by [drawSprite], so fractional
/// cell coordinates from a simulation can be passed directly. Half-cell motion
/// uses pixel-art sprites built from `▀`/`▄` cells, as in the reference game
/// helpers.
///
/// {@category Ultraviolet}
/// {@subCategory Rendering}
final class Sprite {
  /// Creates a sprite from character [rows] and an optional [palette].
  factory Sprite(List<String> rows, {Map<String, Paint> palette = const {}}) {
    var columns = 0;
    for (final row in rows) {
      final width = row.runes.length;
      if (width > columns) columns = width;
    }
    final cells = List<Cell?>.filled(columns * rows.length, null);
    for (var y = 0; y < rows.length; y++) {
      var x = 0;
      for (final rune in rows[y].runes) {
        final key = String.fromCharCode(rune);
        // A literal space is always transparent, even if a palette entry
        // happens to use the space key.
        if (key != ' ') {
          final paint = palette[key];
          final glyph = _cellGlyph(key, paint);
          if (glyph != null) {
            // Templates are shared across frames; Screen.setCell clones cells
            // borrowed from callers, matching the sparkline/chart painters.
            cells[y * columns + x] = Cell(
              content: glyph,
              style: paint?.style ?? const UvStyle(),
            );
          }
        }
        x++;
      }
    }
    return Sprite._(columns, rows.length, cells);
  }

  Sprite._(this.columns, this.rows, this._cells);

  /// Width in cells (the longest row, counted in code points).
  final int columns;

  /// Height in cells (one per row).
  final int rows;

  final List<Cell?> _cells;
}

/// Draws [sprite] with its top-left at ([x], [y]) rounded to a cell.
///
/// Transparent cells (spaces, wide glyphs, and cells outside a shorter row)
/// are skipped so existing destination content shows through. Drawing is
/// clipped to [clip] (the whole screen when omitted) and to the screen bounds,
/// so a game area can keep sprites out of headers or HUD rows.
void drawSprite(Screen screen, Sprite sprite, num x, num y, {Rectangle? clip}) {
  if (!x.isFinite || !y.isFinite) return;
  final bounds = clip == null
      ? screen.bounds()
      : clip.intersect(screen.bounds());
  if (bounds.isEmpty) return;
  final left = x.round();
  final top = y.round();
  final firstColumn = math.max(0, bounds.minX - left);
  final lastColumn = math.min(sprite.columns, bounds.maxX - left);
  final firstRow = math.max(0, bounds.minY - top);
  final lastRow = math.min(sprite.rows, bounds.maxY - top);
  if (firstColumn >= lastColumn || firstRow >= lastRow) return;
  final columns = sprite.columns;
  for (var row = firstRow; row < lastRow; row++) {
    final rowOffset = row * columns;
    for (var column = firstColumn; column < lastColumn; column++) {
      final cell = sprite._cells[rowOffset + column];
      if (cell != null) {
        screen.setCell(left + column, top + row, cell);
      }
    }
  }
}

/// A grid of tiles, one character per cell, used by [drawTilemap] and by the
/// collision helpers in `artisanal`.
///
/// Each row of [rows] is a string; every Unicode code point is one tile. The
/// [tiles] map names tile kinds and says how they draw and whether they are
/// [Tile.solid]. A character not named in [tiles] draws as itself and is not
/// solid. Outside the map is solid so bodies cannot walk off the edge.
///
/// Floor tiles normally map to `Paint(char: ' ')` (an opaque space that clears
/// the cell beneath it), while wide replacement glyphs are skipped by the
/// same one-cell rule as sprites.
///
/// {@category Ultraviolet}
/// {@subCategory Rendering}
final class Tilemap {
  /// Creates a tilemap from character [rows] and tile [tiles] definitions.
  factory Tilemap(List<String> rows, {Map<String, Tile> tiles = const {}}) {
    var columns = 0;
    for (final row in rows) {
      final width = row.runes.length;
      if (width > columns) columns = width;
    }
    return Tilemap._(columns, rows, Map<String, Tile>.of(tiles));
  }

  Tilemap._(this.columns, List<String> source, this._tiles)
    : rows = source.length,
      _cells = Int32List(columns * source.length) {
    // Index 0 is the blank tile so shorter rows and untouched cells default to
    // transparent floor-like space instead of the first declared tile.
    _register(' ');
    for (final key in _tiles.keys) {
      _register(key);
    }
    for (var y = 0; y < source.length; y++) {
      var x = 0;
      for (final rune in source[y].runes) {
        _cells[y * columns + x] = _indexOf(String.fromCharCode(rune));
        x++;
      }
    }
  }

  /// Width in tiles (the longest row, counted in code points).
  final int columns;

  /// Height in tiles (one per row).
  final int rows;

  final Map<String, Tile> _tiles;
  final Int32List _cells;
  final Map<String, int> _indexByKey = <String, int>{};
  final List<String> _keys = <String>[];
  final List<Cell?> _drawCells = <Cell?>[];
  final List<bool> _solid = <bool>[];

  void _register(String key) => _indexOf(key);

  int _indexOf(String key) {
    final existing = _indexByKey[key];
    if (existing != null) return existing;
    final index = _keys.length;
    _indexByKey[key] = index;
    _keys.add(key);
    final tile = _tiles[key];
    final glyph = _cellGlyph(key, tile);
    _drawCells.add(
      glyph == null
          ? null
          : Cell(content: glyph, style: tile?.style ?? const UvStyle()),
    );
    _solid.add(tile?.solid ?? false);
    return index;
  }

  /// The tile key at cell ([x], [y]), or `''` outside the map.
  String tileAt(int x, int y) {
    if (x < 0 || y < 0 || x >= columns || y >= rows) return '';
    return _keys[_cells[y * columns + x]];
  }

  /// Replaces the tile at cell ([x], [y]) with [key].
  ///
  /// Outside the map this does nothing. The new key is registered on demand
  /// using its [tiles] definition, if any.
  void setTile(int x, int y, String key) {
    if (x < 0 || y < 0 || x >= columns || y >= rows) return;
    _cells[y * columns + x] = _indexOf(key);
  }

  /// Whether cell ([x], [y]) blocks bodies.
  ///
  /// Outside the map is always solid, matching the collision convention that
  /// the map edge stops movement like a wall.
  bool isSolid(int x, int y) {
    if (x < 0 || y < 0 || x >= columns || y >= rows) return true;
    return _solid[_cells[y * columns + x]];
  }

  /// Every cell holding [key], ordered top to bottom, then left to right.
  List<Position> find(String key) {
    final index = _indexByKey[key];
    if (index == null) return <Position>[];
    final out = <Position>[];
    for (var at = 0; at < _cells.length; at++) {
      if (_cells[at] == index) {
        out.add(Position(at % columns, at ~/ columns));
      }
    }
    return out;
  }

  Cell? _cellAt(int x, int y) => _drawCells[_cells[y * columns + x]];
}

/// Draws the part of [map] visible through a camera into [area].
///
/// [cameraX] and [cameraY] are the map cell shown at the top-left of [area], so
/// after drawing the map a sprite at map cell (`x`, `y`) belongs at
/// `area.minX + x - cameraX`, `area.minY + y - cameraY`. Tiles outside the map
/// or [area] are skipped; drawing is also clipped to the screen bounds. Each
/// tile occupies one cell (pixel-art tiles use half-block characters, as in
/// the reference helpers).
void drawTilemap(
  Screen screen,
  Tilemap map,
  Rectangle area, {
  int cameraX = 0,
  int cameraY = 0,
}) {
  if (area.isEmpty || map.columns == 0 || map.rows == 0) return;
  final visible = area.intersect(screen.bounds());
  if (visible.isEmpty) return;

  // Map coordinates under the visible part of `area`, given
  // `screen = area.origin + (map - camera)`. Clamp each axis to the map; the
  // screen-space origin advances by the same clamped offset so a camera that
  // sits partly outside the map leaves the uncovered cells untouched.
  final mapMinX = cameraX + (visible.minX - area.minX);
  final mapMaxX = cameraX + (visible.maxX - area.minX);
  final mapMinY = cameraY + (visible.minY - area.minY);
  final mapMaxY = cameraY + (visible.maxY - area.minY);
  final startX = math.max(0, mapMinX);
  final endX = math.min(map.columns, mapMaxX);
  final startY = math.max(0, mapMinY);
  final endY = math.min(map.rows, mapMaxY);
  if (startX >= endX || startY >= endY) return;

  final screenOriginX = area.minX + startX - cameraX;
  final screenOriginY = area.minY + startY - cameraY;
  for (var mapY = startY; mapY < endY; mapY++) {
    final screenY = screenOriginY + (mapY - startY);
    for (var mapX = startX; mapX < endX; mapX++) {
      final cell = map._cellAt(mapX, mapY);
      if (cell != null) {
        screen.setCell(screenOriginX + (mapX - startX), screenY, cell);
      }
    }
  }
}
