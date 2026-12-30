import 'package:test/test.dart';
import 'package:ultraviolet/core.dart' show Canvas;

import '../../example/tui/game_room_demo.dart' as example;

void main() {
  group('game room demo', () {
    test('walks by fixed-step ticks, collects an ember, and stops flush', () {
      final room = example.GameRoom();
      final startX = room.player.x;
      final embers = room.embersLeft;
      expect(embers, greaterThan(0));

      room.setInput(1, 0);
      for (var frame = 0; frame < 30; frame++) {
        room.advance(const Duration(milliseconds: 50));
      }

      // The ember at column 15 is picked up and the wall at column 19 stops
      // the one-cell body flush at column 18.
      expect(room.player.x, greaterThan(startX));
      expect(room.player.x, closeTo(18, 1e-9));
      expect(room.embersLeft, embers - 1);
      expect(
        room.map.isSolid(room.player.x.floor(), room.player.y.floor()),
        isFalse,
      );
      expect(room.map.tileAt(15, 6), '.');
    });

    test('paints the tilemap, player sprite, and a camera-following view', () {
      final room = example.GameRoom();
      final canvas = Canvas(24, 10);
      room.paint(canvas);
      final text = [for (var y = 0; y < 10; y++) _row(canvas, 24, y)]
          .join('\n');
      expect(text, contains('█'));
      expect(text, contains('@'));
      expect(text, contains('*'));
      expect(text, contains('Embers left:'));

      // A smaller view forces the camera to follow and clamp inside the map.
      final small = Canvas(12, 8);
      room.paint(small);
      expect(room.camera.x, greaterThan(0));
      expect(room.camera.y, greaterThan(0));
      final smallText = [for (var y = 0; y < 8; y++) _row(small, 12, y)]
          .join('\n');
      expect(smallText, contains('@'));
    });
  });
}

String _row(Canvas canvas, int width, int y) {
  final buffer = StringBuffer();
  for (var x = 0; x < width; x++) {
    buffer.write(canvas.cellAt(x, y)?.content ?? ' ');
  }
  return buffer.toString();
}
