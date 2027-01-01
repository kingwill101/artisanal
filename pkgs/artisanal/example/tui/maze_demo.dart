import 'package:artisanal/tui.dart';

import '../../../ultraviolet/example/raycast_maze.dart' show RaycastMaze;
import 'game_model.dart';

/// Walk through Ultraviolet's maze with WASD. Press M for the map.
Model createBrowserModel() {
  final maze = RaycastMaze();
  return GameModel(
    advance: maze.advance,
    onKey: maze.handle,
    paint: maze.paint,
  );
}

Future<void> main() async {
  await runProgram(
    createBrowserModel(),
    legacyOptions: const ProgramOptions(altScreen: true, frameTick: true),
  );
}
