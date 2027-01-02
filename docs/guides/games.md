# Games

Draw sprites and tilemaps, follow the player with a camera, stop bodies at
walls, and run the simulation at a fixed step. The drawing half —
`Sprite`, `Tilemap`, `drawSprite`, `drawTilemap` — lives in
`package:ultraviolet/ultraviolet.dart`; the simulation half — `Body`,
`Camera`, `FixedStep`, `moveBody`, `Hit`, `overlaps`, `touches`, `lerp` —
lives in `package:artisanal/tui.dart`. Both paint into the same `FrameView`
as everything else, so a header or a dialog can sit over the game.

Fly the cave shooter below:

1. Arrow keys or `W`/`A`/`S`/`D` move the ship. Hold `Space` (or `F`) to
   fire bolts in your last-moved direction.
2. Light every ember orb (`*`) to win. Chasers (`e`, one hit) and brutes
   (`E`, two hits) only add score.
3. Touch an enemy and you respawn at the start with a short invulnerable
   window (the ship brightens while it lasts).
4. Leave the keys alone and the ship plays by itself; grab a key any time
   to take over. `q`, `Esc`, or `Ctrl+C` quits.

<ExampleEmbed category="tui" slug="ember-lite" />

From the repo root: `dart run pkgs/artisanal/example/tui/ember_lite_demo.dart`.
Two siblings use the same helpers: `shooter_demo.dart` (WASD + `Space`, `r`
restarts) and `maze_demo.dart` (W/S walk, A/D turn, `M` for the map), under
the same `pkgs/artisanal/example/tui/` directory.

## Sprites

A sprite is one string per row. Each character draws as itself or as its
palette says, with a replacement glyph and a `UvStyle`. A space is
transparent — whatever is underneath shows through — and a character that
is not one cell wide is left out.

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

`drawSprite(screen, ship, x, y)` rounds the top-left position to a cell, so
positions can be fractional while drawing stays cell-aligned. Pass
`clip:` with your game area to keep sprites out of a header row. For
half-cell resolution, map letters to half-block glyphs — `▀` in the upper
pixel's color on the lower pixel as background — which is how the ember
ship and drones are drawn.

## Tilemaps and the camera

A tilemap is one string per row, one character per tile. Each named `Tile`
says how its character draws and whether it is `solid`; unnamed characters
draw as themselves and are not solid, and outside the map is always solid,
so nothing walks off the edge.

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
  final canvas = Canvas(20, 5);
  drawTilemap(
    canvas,
    map,
    rect(0, 0, 20, 5),
    cameraX: camera.x,
    cameraY: camera.y,
  );
  print(canvas.render(trimTrailing: false));
}
```

Run it: you get the rendered 20×5 view through the camera — walls as `█`,
the ember as `▄` — instead of coordinates. Mark spawn points
in the map itself (`@` for the player, `e` for chasers): `map.find('@')`
gives you the starts, `map.tileAt(x, y)` reads a tile, and
`map.setTile(x, y, '.')` turns a collected gem back into floor.

A map bigger than the screen needs the camera. Each frame:
`camera.follow(playerX, playerY, areaWidth, areaHeight, map)`, then
`drawTilemap(screen, map, area, cameraX: camera.x, cameraY: camera.y)`.
Draw sprites afterwards at `area.minX + x - camera.x`,
`area.minY + y - camera.y`.

## Collision

A `Body` is a fractional box measured in cells. `moveBody(map, body, dx,
dy)` moves across, then down, stopping flush against solid tiles and
returning the sides hit as `Hit` bit flags (`Hit.right`, `Hit.bottom`, …),
0 when nothing was hit. Movement is sub-stepped at half a cell, so a fast
body cannot tunnel through a thin wall.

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

`touches` tests whether a box covers a tile character (gems, spikes);
`overlaps` tests whether two boxes share area (player and enemy). Boxes
meeting only at an edge do not overlap. Keep each body's velocity and other
state beside the `Body` in your own entity class — `moveBody` only changes
`x` and `y`.

## A fixed step

Frame rates vary; a simulation stepped by each frame's delta plays
differently on a slow machine, and a stall can tunnel a jump through a
floor. `FixedStep` ticks your simulation at a fixed rate (60 Hz by default)
no matter how frames arrive. It never reads a clock — you supply every
duration — so tests drive exact frame sequences.

```dart
final fixed = FixedStep((seconds) {
  state.from = state.x;
  state.x += state.speed * seconds;
  if (state.x > 40 || state.x < 0) state.speed = -state.speed;
});

// In update, on each FrameTickMsg:
final result = fixed.advance(delta);
final drawX = lerp(state.from, state.x, result.alpha);
```

`advance` returns `(steps, alpha)`: how many ticks ran, and how far toward
the next tick you are. Draw at `lerp(previous, current, alpha)` and motion
is smooth at any frame rate. After a stall it catches up at most 250 ms
(`maxCatchUp:` changes that), so the game briefly slows instead of firing
hundreds of ticks. Pause by not calling `advance`; call `reset()` before
resuming so the paused time is not caught up.

Wire it into a model with `FrameTickModel`: return `true` from
`wantsFrameTicks` while the game runs and advance on each `FrameTickMsg`.
The demos use a small shared shell for this (`game_model.dart` in the
examples) that also tracks held movement keys — keyboard repeat renews a
short hold on terminals that never report key releases — and paints through
a `FrameView`. Rocketing the player through the ember cave in the embed
above is this exact loop.

## Testing a game

Because the step and collision helpers take plain values, simulate frames
in a test and assert positions — no terminal involved:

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

For the full-screen side — keys, mouse, and what was actually drawn — use
the harnesses in [Testing](testing.md).
