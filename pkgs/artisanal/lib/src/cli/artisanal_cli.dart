import '../runner/command_runner.dart';
import 'build.dart';
import 'check.dart';
import 'cli_environment.dart';
import 'doctor.dart';
import 'examples.dart';
import 'init.dart';
import 'run.dart';

/// Builds the `artisanal` CLI command tree on the existing [CommandRunner].
CommandRunner<void> buildArtisanalRunner({
  CliEnvironment? environment,
  Write? out,
  Write? err,
  WriteRaw? outRaw,
  WriteRaw? errRaw,
  ExitCodeSetter? setExitCode,
  bool? ansi,
  int? usageLineLength,
}) {
  final env = environment ?? CliEnvironment();
  final runner = ArtisanalCommandRunner(
    'artisanal',
    'Artisanal terminal toolkit CLI: diagnose your setup, scaffold starters, check packages, run examples, and build binaries.',
    out: out,
    err: err,
    outRaw: outRaw,
    errRaw: errRaw,
    setExitCode: setExitCode,
    ansi: ansi,
    usageLineLength: usageLineLength,
  );
  runner
    ..addCommand(DoctorCommand(env))
    ..addCommand(InitCommand(env))
    ..addCommand(CheckCommand(env))
    ..addCommand(ExamplesCommand(env))
    ..addCommand(RunCommand(env))
    ..addCommand(BuildCommand(env));
  return runner;
}

/// [CommandRunner] with CLI-specific default-subcommand handling.
///
/// `examples` is a branch command (`examples list`, `examples run`), but a bare
/// `artisanal examples` should open the interactive picker on a TTY (or list
/// examples non-interactively). Normalizing the bare form to `examples picker`
/// keeps all parsing in `package:args`; the picker command itself falls back
/// to `examples list` output when non-TTY or `--no-interaction`.
class ArtisanalCommandRunner extends CommandRunner<void> {
  ArtisanalCommandRunner(
    super.executableName,
    super.description, {
    super.out,
    super.err,
    super.outRaw,
    super.errRaw,
    super.setExitCode,
    super.ansi,
    super.usageLineLength,
  });

  @override
  Future<void> run(Iterable<String> args) {
    return super.run(_normalizeExamplesShortcut(args.toList()));
  }
}

List<String> _normalizeExamplesShortcut(List<String> args) {
  var index = 0;
  while (index < args.length && args[index].startsWith('-')) {
    if (args[index] == '--') return args;
    index++;
  }
  if (index >= args.length || args[index] != 'examples') return args;

  final prefix = [...args.sublist(0, index + 1)];
  final trailing = args.sublist(index + 1);
  if (trailing.isEmpty) {
    return [...prefix, 'picker'];
  }
  final bareFlagTrailing = trailing.every(
    (argument) => argument == '--json' || _isGlobalTrailingFlag(argument),
  );
  if (bareFlagTrailing) {
    final command = trailing.contains('--json') ? 'list' : 'picker';
    return [...prefix, command, ...trailing];
  }
  return args;
}

bool _isGlobalTrailingFlag(String argument) {
  switch (argument) {
    case '--ansi':
    case '--no-ansi':
    case '--quiet':
    case '-q':
    case '--silent':
    case '--no-interaction':
    case '-n':
    case '--verbose':
    case '-v':
      return true;
    default:
      return RegExp(r'^-v+$').hasMatch(argument);
  }
}
