import '../../../style/style.dart';
import 'base.dart';
import 'label_tables.dart';

/// Task status values.
enum TaskStatus { success, failure, skipped, running }

/// A task status component (Laravel-style).
///
/// ```dart
/// TaskComponent(
///   description: 'Running migrations',
///   status: TaskStatus.success,
/// ).render();
/// ```
class TaskComponent extends DisplayComponent {
  const TaskComponent({
    required this.description,
    required this.status,
    this.fillChar = '.',
    this.indent = 2,
    this.renderConfig = const RenderConfig(),
  });

  final String description;
  final TaskStatus status;
  final String fillChar;
  final int indent;
  final RenderConfig renderConfig;

  @override
  String render() {
    final style = renderConfig.configureStyle(Style());
    final (:color, :label, role: _) = taskStatusPresentation(
      status.name,
      skippedLabel: 'SKIP',
    );
    final statusText = style.foreground(color).bold().render(label);

    final descLen = Style.visibleLength(description);
    final statusLen = 4; // DONE/FAIL/SKIP
    final available =
        renderConfig.terminalWidth - indent - descLen - statusLen - 2;
    final fill = available > 0 ? ' ${fillChar * available} ' : ' ';

    return '${' ' * indent}$description$fill$statusText';
  }
}
