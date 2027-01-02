# Games


A game in the terminal is a grid of characters that changes many times a
second. Artisanal has the parts most games need, split across two packages:
drawing (`Sprite`, `Tilemap`, `drawSprite`, `drawTilemap`) lives in
`package:ultraviolet/ultraviolet.dart`, and the deterministic simulation
(`Body`, `Camera`, `FixedStep`, `moveBody`, `Hit`, `overlaps`, `touches`,
`lerp`) lives in `package:artisanal/tui.dart`. They draw into the same
`FrameView` as everything else, so a game can have a header, a table of
scores, or a dialog over it.

The ported demo is
[ember_lite_demo.dart](../../pkgs/artisanal/example/tui/ember_lite_demo.dart):
fly a ship through a cave, light every ember, and shoot the drones before
they lunge. [shooter_demo.dart](../../pkgs/artisanal/example/tui/shooter_demo.dart)
is a top-down arena shooter on the same helpers, and
[maze_demo.dart](../../pkgs/artisanal/example/tui/maze_demo.dart) walks
Ultraviolet's raycast maze. Run any of them with:

```sh
dart run example/tui/ember_lite_demo.dart
```

## Sprites

A sprite is a picture of characters, one string per row. Each character
draws as itself, or as its palette says, with a replacement character and a
`UvStyle`. A space is transparent, so whatever is under it shows through. A
character that is not one cell wide, such as an emoji, is left out.

```dart
import 'package:ultraviolet/ultraviolet.dart';

final ship = Sprite(
  const [' ^ ', '<r>'],
  palette: {
    'r': Paint(char: '█', style: UvStyle(fg: UvRgb(255, 95, 95))),
    '^': Paint(style: UvStyle(fg: UvRgb(255, 215, 95))),
  },
);
```

`drawSprite(screen, ship, x, y, clip: area)` puts the sprite's top left at
a cell, rounded from the numbers you give it, so a thing can move in
fractions of a cell. Drawing is clipped to the screen and to an optional
clip rect, so pass the part of the screen your game is in to keep sprites
out of the header.

### Pixel art

A cell holds two pixels, one above the other, when it draws `▀` in the
upper pixel's color on a background of the lower's. `▄` or `▀` without a
background draws one pixel and leaves the other empty. The ember-lite ship
is drawn this way: its palette maps letters to half-block cells in two
styles, so the ship reads at half-cell resolution and moves a pixel at a
time in both directions.

## Tilemaps and the camera

A tilemap is the world, one string per row and one character per tile. The
`Tile` you name for each character says how it draws and whether it is
`solid`. A character you do not name draws as itself and is not solid.
Everything outside the map counts as solid, so nothing walks off its edge.

```dart run main id=game_tilemap
import 'package:artisanal/tui.dart';
import 'package:ultraviolet/ultraviolet.dart';

void main() {
  final map = Tilemap(
    const [
      '##################',
      '#....#...........#',
      '#....#....*......#',
      '#.........####...#',
      '##################',
    ],
    tiles: {
      '#': Tile(char: '█', style: UvStyle(fg: UvRgb(69, 69, 69)), solid: true),
      '.': Tile(char: ' '),
      '*': Tile(char: '▄', style: UvStyle(fg: UvRgb(245, 166, 35))),
    },
  );
  final camera = Camera();
  camera.follow(10, 2, 20, 5, map);
  print('camera at ${camera.x},${camera.y}; embers at ${map.find('*')}');
}
```

The map's own characters can mark where things start. `map.find('@')` lists
each cell that holds an `@`, from top to bottom. `map.tileAt(x, y)` reads a
tile and `map.setTile(x, y, '.')` changes one, so a gem the player picks up
turns back into floor. The ember demo marks its embers and drones this way,
and changes the rock tiles near an ember when the ship lights it.

A map can be bigger than the screen. `camera.follow(x, y, columns, rows,
map)` centers a point — usually the player — in a view of the size you give
it, and keeps that view inside the map. `drawTilemap(screen, map, area,
cameraX: camera.x, cameraY: camera.y)` draws what the camera sees. Draw the
map first, then each sprite at `area.minX + x - camera.x` and
`area.minY + y - camera.y`.

## Collision

A body is a box measured in cells: a `Body` whose numbers can be fractions
of a cell. `moveBody(map, body, dx, dy)` moves a body across and then down,
and stops it flush against any solid tile it runs into. It returns the
sides it hit as `Hit` bit flags, and 0 when it hit nothing, so
`hit & Hit.bottom != 0` means the body is standing on something. It moves
at most half a cell at a time, so a fast body cannot pass through a thin
wall.

```dart
final player = Body(x: 1, y: 1, width: 1, height: 1);
final drone = Body(x: 5, y: 1, width: 1, height: 1);

final hit = moveBody(map, player, 10, 0);
if (hit & Hit.right != 0) {
  // Flush against the wall, wherever it stopped the body.
}
if (touches(map, player, '*') || overlaps(player, drone)) {
  // On a gem, or caught.
}
```

`touches` says whether a box is on any tile of a given character, such as a
gem or a spike. `overlaps` says whether two boxes share any area, such as
the player and an enemy. Boxes that only touch at an edge do not overlap.

Give each body a `Body` of its own, and keep its speed and other state
beside it, as in a small class holding `{body, vy}`, rather than in the
body itself. `moveBody` changes only the body's `x` and `y`.

## A fixed step

Frames do not come at an even rate. If a game moves things by each frame's
delta, it plays differently on a slow machine, and a jump can go through a
floor after a stall. `FixedStep` runs your game's tick at a fixed rate
instead, 60 times a second by default. Call `advance(delta)` once per
frame; it runs as many ticks as the time since the last frame holds and
returns `(steps, alpha)`, where `alpha` is how far along it is to the next
tick, from 0 to 1. Draw each thing at `lerp(from, to, alpha)`, between
where it was at the last tick and where it is now, and motion looks smooth
at any frame rate. `FixedStep` never reads a clock — the caller supplies
every duration — so tests drive an exact frame sequence.

```dart
final state = _Ball(x: 0, from: 0, speed: 20);

// 60 times a second, whatever the frame rate.
final fixed = FixedStep((seconds) {
  state.from = state.x;
  state.x += state.speed * seconds;
  if (state.x > 40 || state.x < 0) state.speed = -state.speed;
});

// In the model's update, on each FrameTickMsg:
final result = fixed.advance(delta);
final drawX = lerp(state.from, state.x, result.alpha);
```

After a stall, `advance` catches up at most 250 ms (pass `maxCatchUp` to
change that), so the game slows down for a moment instead of running
hundreds of ticks at once. When a game pauses, stop calling `advance`, and
call `reset()` before it starts again so the paused time is not caught up.

In a TEA model, drive the step from `FrameTickMsg`: implement `FrameTickModel`
and return `true` from `wantsFrameTicks` while the game runs, so the runtime
sends ticks only on demand. The demos wrap this pattern once in a small
`GameModel` (see `game_model.dart` in the examples) that also tracks held
movement keys — keyboard repeat renews the hold for terminals that do not
send key releases — and paints through a `FrameView`.

## Testing a game

Because `FixedStep` and the collision helpers take time and state as plain
values, a test simulates frames directly and asserts positions, with no
terminal involved:

```dart
import 'package:artisanal/tui.dart';

void main() {
  var x = 0.0;
  final fixed = FixedStep((seconds) => x += 10 * seconds);
  // A second, a frame at a time: one advance catches up at most 250 ms.
  for (var frame = 0; frame < 20; frame++) {
    fixed.advance(const Duration(milliseconds: 50));
  }
  assert(x == 10);
}
```

For the full-screen side of a game — keys, mouse, and what was actually
drawn — use the harnesses in [Testing](testing.md).
