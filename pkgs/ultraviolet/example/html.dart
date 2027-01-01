import 'package:ultraviolet/rendering.dart';

/// Builds a selectable status report without a browser or terminal session.
Canvas buildReport({bool failed = false}) {
  final tests = failed ? '\x1b[31m✗ Tests failed' : '\x1b[32m✓ Tests passed';
  final report = StyledString(
    '\x1b[1mBuild report\x1b[0m\n'
    '\x1b[32m✓\x1b[0m Compile     1.4s\n'
    '$tests\x1b[0m   2.8s\n'
    '\x1b[36m▁▃▆█▅▂▃▇\x1b[0m    Load',
  );
  final area = report.bounds();
  final canvas = Canvas(area.width, area.height);
  report.draw(canvas, area);
  return canvas;
}

void main() {
  final canvas = buildReport();
  print(renderHtml(canvas.buffer));
  canvas.dispose();
}
