import 'dart:io' show exitCode;

import 'package:artisanal/artisanal.dart';

/// Console prompt showcase for text, select, confirm, secret, number, and
/// multi-select prompts.
///
/// Run with:
///
/// ```sh
/// dart run example/tui/prompts_demo.dart
/// ```
///
/// On a TTY the prompts use Artisanal's cursor-driven inline prompt UIs. When
/// stdin is piped (or stdout is not an ANSI terminal) the same calls fall back
/// to plain line mode: questions and numbered options are printed as plain
/// lines and answers are read with `readLine` without ANSI escapes. The demo
/// therefore runs both interactively and from a piped script:
///
/// ```sh
/// printf 'demo\n1\ny\ns3cr3t\n5\n0, 2\n' | \
///   dart run example/tui/prompts_demo.dart
/// ```
///
/// Answers are printed as a summary; the secret value is never echoed or
/// printed, only its length.
Future<void> main() async {
  final console = Console();
  try {
    final answers = await PromptsShowcase(console).run();
    console.newLine();
    console.success('Prompt answers');
    for (final line in answers.summaryLines()) {
      console.writeln('  $line');
    }
  } on StateError catch (error) {
    console.writelnErr('Error: ${error.message}');
    exitCode = 1;
  } finally {
    console.dispose();
  }
}

/// Answers collected by [PromptsShowcase.run].
final class PromptAnswers {
  /// Creates collected answers.
  const PromptAnswers({
    required this.project,
    required this.environment,
    required this.confirmed,
    required this.registryToken,
    required this.replicas,
    required this.features,
  });

  /// Project name from the validated text prompt.
  final String project;

  /// Selected target environment.
  final String environment;

  /// Confirmation answer.
  final bool confirmed;

  /// Secret token entered without echo.
  final String registryToken;

  /// Replica count from the numeric prompt.
  final num replicas;

  /// Selected feature names.
  final List<String> features;

  /// JSON representation; the secret value is represented by its length only.
  Map<String, Object?> toJson() => <String, Object?>{
    'project': project,
    'environment': environment,
    'confirmed': confirmed,
    'registryTokenLength': registryToken.length,
    'replicas': replicas,
    'features': features,
  };

  /// Printable summary lines; never includes the secret value itself.
  List<String> summaryLines() => <String>[
    'project: $project',
    'environment: $environment',
    'confirmed: $confirmed',
    'registry token: ${registryToken.isEmpty ? '(empty)' : '${registryToken.length} chars (hidden)'}',
    'replicas: $replicas',
    'features: ${features.isEmpty ? '(none)' : features.join(', ')}',
  ];
}

/// Headless prompt sequence driven through a [Console] host.
final class PromptsShowcase {
  /// Creates a showcase over [io].
  const PromptsShowcase(this.io);

  /// Console prompt host (real TTY or line-mode fixture).
  final Console io;

  /// Environments offered by the select prompt.
  static const List<String> environments = <String>['staging', 'production'];

  /// Features offered by the multi-select prompt.
  static const List<String> features = <String>[
    'metrics',
    'tracing',
    'backups',
  ];

  /// Runs the prompt sequence in display order and returns the answers.
  ///
  /// Prompt order: text (`ask`), single select (`selectChoice`), confirm,
  /// secret, number, and multi-select (`multiSelectChoice`). On EOF `ask` and
  /// `number` use their defaults, `confirm` uses its default, and the select
  /// prompts return their line-mode fallbacks; `secret` throws [StateError]
  /// because it has no fallback.
  Future<PromptAnswers> run() async {
    io.title('Artisanal prompts demo');

    final project = io.ask(
      'Project name',
      defaultValue: 'artisanal',
      validator: (value) {
        if (value.trim().isEmpty) return 'Project name cannot be empty';
        if (value.contains(' ')) return 'Project name cannot contain spaces';
        return null;
      },
    );

    final environment = await io.selectChoice<String>(
      'Target environment',
      choices: environments,
      defaultIndex: 0,
    );

    final confirmed = io.confirm(
      'Deploy to ${environment ?? environments.first}?',
      defaultValue: true,
    );

    final registryToken = await io.secret('Registry token');

    final replicas = await io.number(
      'Replicas',
      defaultValue: 3,
      min: 1,
      max: 20,
      hint: '1-20',
    );

    final selectedFeatures = await io.multiSelectChoice<String>(
      'Features',
      choices: features,
      defaultSelected: const <int>[0],
    );

    return PromptAnswers(
      project: project,
      environment: environment ?? environments.first,
      confirmed: confirmed,
      registryToken: registryToken,
      replicas: replicas,
      features: selectedFeatures,
    );
  }
}
