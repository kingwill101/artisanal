import 'package:args/args.dart' show ArgParser;

/// Browser/WASM placeholder for the native shell completion bridge.
///
/// Browsers have no shell environment or process exit, so completion requests
/// are ignored and script generation is unsupported.
class ShellCompleter {
  /// Creates a completer for [parser].
  ShellCompleter(ArgParser parser);

  /// Returns completion candidates for the current shell input.
  List<String> complete(List<String> args, String compLine, int compPoint) {
    throw UnsupportedError('ShellCompleter is not available on this platform.');
  }

  /// Generates a Bash and Zsh completion script for [executableName].
  static String generate(String executableName) => throw UnsupportedError(
    'ShellCompleter is not available on this platform.',
  );

  /// Generates a Bash and Zsh completion script for [executableNames].
  static String generateAll(List<String> executableNames) =>
      throw UnsupportedError(
        'ShellCompleter is not available on this platform.',
      );
}

/// Handles a shell-invoked completion request for [args].
///
/// No-op on web/WASM: there is no shell process to complete in.
void tryShellCompletion(
  List<String> args,
  List<String> Function(List<String> args, String compLine, int compPoint)
  completer,
) {}
