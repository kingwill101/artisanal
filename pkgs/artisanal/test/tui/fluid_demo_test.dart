import 'package:artisanal/tui.dart';
import 'package:test/test.dart';
import 'package:ultraviolet/core.dart' show ditherRgb555;

import '../../example/tui/fluid_demo.dart';

void main() {
  test(
    'matches Vercel Fluid RGB frames before and after stirring and clearing',
    () {
      // Row-major packed RGB checksums from vercel-labs/tui 908ff8e, before
      // terminal palette quantization. Use identical timing and pointer events.
      const reference = {
        0: 1555944120,
        9: 3406860918,
        11: 3628679923,
        29: 561221390,
        40: 979663990,
        59: 1795160956,
      };
      const displayed = {
        0: 3651616956,
        9: 1933152779,
        11: 3298505511,
        29: 789076046,
        40: 804358790,
        59: 3363960412,
      };
      final demo = FluidDemoModel();
      final grid = demo.fluid..resize(64, 36);
      for (var i = 0; i < 60; i++) {
        if (i == 10) grid.move(10, 6);
        if (i == 11) grid.move(42, 14);
        if (i == 40) demo.update(const KeyMsg(Key(KeyType.space)));
        grid.advance(const [16.7, 5.0, 31.0, 80.0][i % 4]);
        if (!reference.containsKey(i)) continue;
        var hash = 0, output = 0;
        for (var y = 0; y < grid.height; y++) {
          for (var x = 0; x < grid.width; x++) {
            final color = grid.shade(x, y);
            final pixel = ditherRgb555(color, x, y);
            output = (output * 31 + (pixel.r << 16) + (pixel.g << 8) + pixel.b)
                .toUnsigned(32);
            hash = (hash * 31 + (color.r << 16) + (color.g << 8) + color.b)
                .toUnsigned(32);
          }
        }
        expect(output, displayed[i], reason: 'dithered frame $i');
        expect(hash, reference[i], reason: 'frame $i');
      }
    },
  );

  test('resize clears the grid and tiny stages tolerate movement', () {
    final grid = FluidGrid()
      ..resize(60, 20)
      ..advance(16);
    expect(grid.red.any((v) => v > 0), isTrue);
    grid
      ..resize(1, 2)
      ..move(0, 1)
      ..advance(16)
      ..move(1, 2)
      ..advance(16);
    expect(grid.red, [0, 0]);
  });
}
