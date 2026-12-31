import 'cli_environment.dart';
import 'examples_registry.dart';

/// Result of executing a registered example child process.
///
/// [error] is a multi-line human-readable error; a non-null error always comes
/// with a non-zero [exitCode].
typedef ExampleRunResult = ({int exitCode, String? error});

/// Returns the Flutter-SDK error text when [entry] needs Flutter and it is
/// missing, or `null` when the entry can run.
String? flutterRequirementError(
  ExampleEntry? entry,
  CliEnvironment environment,
) {
  if (entry == null || !entry.requiresFlutter) return null;
  if (environment.flutter() != null) return null;
  return 'example "${entry.id}" requires the Flutter SDK, but `flutter` was not found.\n'
      'Install Flutter (https://docs.flutter.dev/get-started/install) and '
      'ensure `flutter` is on PATH.';
}

/// Builds the argv for running a registered example.
///
/// Arguments stay a separate list (never a shell string); callers forward
/// them after `--` on the command line.
List<String> buildExampleRunArguments(
  ExampleEntry entry, {
  List<String> forwardedArguments = const [],
}) {
  return ['run', entry.sourcePath, ...forwardedArguments];
}

/// Runs [entry] through `dart run` with inherited stdio.
///
/// Both `examples run` and the interactive picker share this path so Flutter
/// checks, argv construction, working directory, and launch errors stay in one
/// place.
Future<ExampleRunResult> runExampleEntry({
  required CliEnvironment environment,
  required ExamplesRegistryLocation location,
  required ExampleEntry entry,
  List<String> forwardedArguments = const [],
}) async {
  final flutterError = flutterRequirementError(entry, environment);
  if (flutterError != null) {
    return (exitCode: 1, error: flutterError);
  }

  try {
    final code = await environment.runProcess(
      'dart',
      buildExampleRunArguments(entry, forwardedArguments: forwardedArguments),
      workingDirectory: location.packageRoot,
    );
    return (exitCode: code, error: null);
  } catch (error) {
    return (
      exitCode: 1,
      error: 'failed to launch `dart run ${entry.sourcePath}`: $error',
    );
  }
}

/// Writes the first line of a multi-line error with `error: ` and the rest as
/// continuation lines.
void writeExampleError(void Function(String line) writeErr, String error) {
  final lines = error.split('\n');
  writeErr('error: ${lines.first}');
  for (final line in lines.skip(1)) {
    writeErr(line);
  }
}
