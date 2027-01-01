import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';
import 'package:ultraviolet/rendering.dart' show renderHtml;

import '../native_demos_src/html_report.dart' show buildReport;
import '../server/repo_files.dart';
import 'html_report_toggle.dart';
import 'run_snippet.dart';

Component htmlReport() {
  final canvas = buildReport();
  try {
    return DemoWindow.html(
      title: 'Selectable HTML',
      viewId: 'html-report',
      source: readRepoText('pkgs/ultraviolet/example/html.dart'),
      split: true,
      preview: div(classes: 'live-demo html-report', [
        div(id: 'html-report-output', attributes: {'aria-live': 'polite'}, [
          RawText(renderHtml(canvas.buffer)),
        ]),
        const HtmlReportToggle(),
      ]),
    );
  } finally {
    canvas.dispose();
  }
}
