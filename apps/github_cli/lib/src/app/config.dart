import 'package:args/args.dart' show ArgParser, ArgParserException, ArgResults;
import 'package:artisanal/tui.dart'
    show ReplayHarnessConfig, ReplayFlagsArgParser;
import 'package:artisanal_widgets/widgets.dart' as w;

import '../utils/repository_input.dart';
import 'compile_time_flags.dart';

final class GithubCliConfig {
  const GithubCliConfig({
    this.repository,
    this.owner,
    this.initialRoute,
    this.limit = 20,
    this.replay = const ReplayHarnessConfig(
      scenarioPath: null,
      tracePath: null,
      scriptFilter: '',
      sessionOut: '',
      scenarioOut: null,
      scenarioName: '',
      scenarioDescription: '',
      speed: 1,
      minSleepUs: 30000,
      leadInMs: 3500,
      screenWidth: 0,
      screenHeight: 0,
      fixedRightWidth: 0,
      blockInput: false,
      loop: false,
      keepOpen: false,
      timeoutSeconds: 180,
      convertOnly: false,
      captureTrace: false,
      traceOut: '',
      traceTags: '',
      captureDispatch: false,
      summaryCount: 0,
      maxSpanUs: 0,
      traceFromUs: null,
      traceToUs: null,
      traceIncludeHoverMoves: false,
    ),
    this.help = false,
    this.error,
  });

  final String? repository;
  final String? owner;

  /// Deep-link route (`/pulls/9/comments`) parsed from the target
  /// argument's suffix, when present.
  final String? initialRoute;
  final int limit;
  final ReplayHarnessConfig replay;
  final bool help;
  final String? error;

  bool get hasError => error != null;
  GithubDashboardTarget? get target {
    if (repository != null) {
      return GithubDashboardTarget.repository(repository!);
    }
    if (owner != null) return GithubDashboardTarget.owner(owner!);
    return null;
  }

  static GithubCliConfig parse(List<String> arguments) {
    final parser = ArgParser()..registerGithubCliFlags();
    final results = _parseArguments(parser, arguments);
    if (results case (error: final error?, results: _)) {
      return GithubCliConfig(error: error);
    }
    return fromArgResults(results.results!);
  }

  static GithubCliConfig fromArgResults(ArgResults parsed) {
    if (parsed['help'] == true) {
      return const GithubCliConfig(help: true);
    }

    final replay = githubCliReplayCliEnabled
        ? ReplayHarnessConfig.fromArgResults(parsed)
        : const ReplayHarnessConfig(
            scenarioPath: null,
            tracePath: null,
            scriptFilter: '',
            sessionOut: '',
            scenarioOut: null,
            scenarioName: '',
            scenarioDescription: '',
            speed: 1,
            minSleepUs: 30000,
            leadInMs: 3500,
            screenWidth: 0,
            screenHeight: 0,
            fixedRightWidth: 0,
            blockInput: false,
            loop: false,
            keepOpen: false,
            timeoutSeconds: 180,
            convertOnly: false,
            captureTrace: false,
            traceOut: '',
            traceTags: '',
            captureDispatch: false,
            summaryCount: 0,
            maxSpanUs: 0,
            traceFromUs: null,
            traceToUs: null,
            traceIncludeHoverMoves: false,
          );
    if (replay.error != null) return GithubCliConfig(error: replay.error);

    final repositoryOption = parsed['repo'] as String?;
    final rest = parsed.rest;
    if (repositoryOption != null && rest.isNotEmpty) {
      return GithubCliConfig(error: 'Unexpected argument: ${rest.first}');
    }
    if (rest.length > 1) {
      return GithubCliConfig(error: 'Unexpected argument: ${rest[1]}');
    }

    final limit = int.tryParse(parsed['limit'] as String? ?? '');
    if (limit == null || limit <= 0) {
      return const GithubCliConfig(
        error: '--limit must be a positive integer.',
      );
    }

    final targetInput =
        repositoryOption ?? (rest.isEmpty ? '@me' : rest.single);
    final target = parseGithubDashboardTarget(targetInput);
    if (target == null) {
      return const GithubCliConfig(
        error: 'Target must be owner, owner/repo, or a github.com URL.',
      );
    }

    return GithubCliConfig(
      repository: target.repository,
      owner: target.owner,
      initialRoute: _initialRouteFromArg(targetInput),
      limit: limit,
      replay: replay,
    );
  }

  static ({String? error, ArgResults? results}) _parseArguments(
    ArgParser parser,
    List<String> arguments,
  ) {
    try {
      return (error: null, results: parser.parse(arguments));
    } on ArgParserException catch (error) {
      return (error: error.message, results: null);
    }
  }
}

/// Extracts a tab/item route suffix (`pulls/9/comments`) from a
/// positional target such as `dart-lang/sdk/pulls/9/comments` or a
/// full github.com URL. Returns null for plain targets.
String? _initialRouteFromArg(String arg) {
  var path = arg.trim();
  for (final prefix in const [
    'https://github.com/',
    'http://github.com/',
    'github.com/',
  ]) {
    if (path.startsWith(prefix)) {
      path = path.substring(prefix.length);
      break;
    }
  }
  for (final (pattern, kind, openComments) in const [
    ('/:owner/:repo/pulls/:number/comments', 'pulls', true),
    ('/:owner/:repo/issues/:number/comments', 'issues', true),
    ('/:owner/:repo/pulls/:number', 'pulls', false),
    ('/:owner/:repo/issues/:number', 'issues', false),
  ]) {
    final params = w.RouteSettings.matchPattern(pattern, '/$path');
    final number = params == null ? null : int.tryParse(params['number']!);
    if (number != null) {
      return '/$kind/$number${openComments ? '/comments' : ''}';
    }
  }
  return null;
}

extension GithubCliArgumentRegistration on ArgParser {
  void registerGithubCliFlags({bool includeHelp = true}) {
    addOption(
      'repo',
      abbr: 'R',
      help: 'Repository, owner, or organization to inspect. Defaults to @me.',
      valueHelp: 'target',
    );
    addOption(
      'limit',
      abbr: 'L',
      defaultsTo: '20',
      help: 'Page size for issues, PRs, and runs.',
      valueHelp: 'count',
    );
    if (githubCliReplayCliEnabled) {
      registerReplayFlags();
    }
    if (includeHelp) {
      addFlag('help', abbr: 'h', negatable: false, help: 'Show this help.');
    }
  }
}
