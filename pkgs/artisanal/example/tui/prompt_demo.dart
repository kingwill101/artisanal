import 'package:artisanal/bubbles.dart';
import 'package:artisanal/terminal.dart';

/// Interactive prompts share one terminal and its input stream.
Future<void> main() async {
  final terminal = StdioTerminal();
  final project = await runTextInputPrompt(
    TextInputModel(prompt: 'Project: ', placeholder: 'my-app'),
    terminal,
  );
  if (project == null) return;
  final environment = await runSelectPrompt(
    SelectModel<String>(
      items: ['development', 'staging', 'production'],
      title: 'Environment',
    ),
    terminal,
  );
  if (environment == null) return;
  final features = await runMultiSelectPrompt(
    MultiSelectModel<String>(
      items: ['metrics', 'backups', 'alerts'],
      title: 'Features',
    ),
    terminal,
  );
  terminal.writeln(
    'Project: $project\nEnvironment: $environment\nFeatures: ${features?.join(", ")}',
  );
}
