import 'package:ultraviolet/web.dart';
import 'package:web/web.dart' as web;

import '../native_demos_src/html_report.dart' show buildReport;

class ReportOutput {
  DomTerminalRenderer? _renderer;

  void show(bool failed) {
    if (_renderer == null) {
      final target = web.document.getElementById('html-report-output')!;
      target.textContent = '';
      _renderer = DomTerminalRenderer(target);
    }
    final canvas = buildReport(failed: failed);
    try {
      _renderer!.render(canvas.buffer);
    } finally {
      canvas.dispose();
    }
  }

  void dispose() => _renderer?.dispose();
}
