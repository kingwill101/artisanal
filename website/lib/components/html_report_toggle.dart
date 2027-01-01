import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import 'html_report_stub.dart' if (dart.library.js_interop) 'html_report_web.dart';

@client
final class HtmlReportToggle extends StatefulComponent {
  const HtmlReportToggle({super.key});

  @override
  State<HtmlReportToggle> createState() => _ToggleState();
}

class _ToggleState extends State<HtmlReportToggle> {
  final report = ReportOutput();
  bool failed = false;

  @override
  Component build(BuildContext context) => button(
    type: ButtonType.button,
    onClick: () {
      report.show(!failed);
      setState(() => failed = !failed);
    },
    [Component.text(failed ? 'Show passing tests' : 'Show failing tests')],
  );

  @override
  void dispose() {
    report.dispose();
    super.dispose();
  }
}
