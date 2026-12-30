import '../runner/command_runner.dart';
import 'check.dart';
import 'cli_environment.dart';
import 'doctor.dart';
import 'examples.dart';
import 'init.dart';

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
    'Artisanal terminal toolkit CLI: diagnose your setup, scaffold starters, check packages, and run examples.',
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
    ..addCommand(ExamplesCommand(env));
  return runner;
}

/// [CommandRunner] with CLI-specific default-subcommand handling.
///
/// `examples` is a branch command (`examples list`, `examples run`), but a bare
/// `artisanal examples` should still list examples. Normalizing the bare form
/// to `examples list` keeps all parsing in `package:args`.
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

  final trailing = args.sublist(index + 1);
  final bareOrJsonOnly =
      trailing.isEmpty || trailing.every((argument) => argument == '--json');
  if (!bareOrJsonOnly) return args;
  return [...args.sublist(0, index + 1), 'list', ...trailing];
}
