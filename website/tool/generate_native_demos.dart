// Generate grouped deferred Jaspr registries from examples.json and full
// documentation snippets. Only the bundle factories and snippet sources are
// generated under lib/. Original examples are linked once per source path.
// Metadata and coverage reports live in .native-demos/.
import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/ast/ast.dart';
import 'package:artisanal/style.dart' show EllipsisChars;
import 'package:artisanal_docs/server/examples_registry.dart';
import 'package:artisanal_docs/server/live_demos.dart';
import 'package:artisanal_docs/server/repo_files.dart';
import 'package:path/path.dart' as p;

import 'demo_source.dart';
import 'doc_snippets.dart';

/// Committed exclusion list: TEA demo/snippet ids that fail to compile in the
/// native Jaspr/dart2js client build. `native_ids.json` shares the reason with
/// downstream tooling; the list should stay empty now that the wasm fallback
/// dispatcher is retired.
///
/// Values are human-readable reasons (compiler diagnostics, missing symbols).
const Map<String, String> excludedNativeDemos = <String, String>{
  // Keep entries sorted by id. Example:
  // 'some_demo': 'dart2js: ...',
};

/// Committed exclusion list for widgets demos that fail to compile in the
/// native Jaspr/dart2js client build. `native_widget_ids.json` records the
/// reason; the list should stay empty now that the wasm fallback dispatcher is
/// retired.
const Map<String, String> excludedNativeWidgetDemos = <String, String>{};

const String _generatorPath = 'website/tool/generate_native_demos.dart';

/// Scripted answers for console snippets, keyed by `<docSlug>#<fenceIndex>`.
///
/// Console prompts are synchronous line reads; browsers cannot block on live
/// input, so console snippets play back from these queues. The host echoes each
/// answer as `> <answer>` into the output, and returns EOF (`null`) when a queue
/// is exhausted (Console's documented end-of-input semantics).
const Map<String, List<String>> consoleSnippetAnswerScripts = <String, List<String>>{
  // Quick start: What is your name? / Do you want to continue?
  'components_console#0': <String>['Ada Lovelace', 'y'],
  // Text Input fragment: What is your name? / What is your email?
  'components_console#9': <String>['Ada Lovelace', 'ada@example.com'],
  // Confirm Dialogs fragment: Are you sure? (the second confirm falls back to
  // its true default when the queue reaches EOF)
  'components_console#10': <String>['y'],
  // Selection Prompts: pick index 1 (Option 2), then accept the default index 1
  // for 'Green' (line-mode choices are 0-based and match the displayed list)
  'components_console#11': <String>['1', ''],
  // Prompt Validators: Email / Port / Name (email, integer 1-65535, string 3-20)
  'components_console#13': <String>['ada@example.com', '8080', 'Ada Lovelace'],
};

/// Generic scripted queue for console/print snippets without a tailored script.
const List<String> genericConsoleAnswerScripts = <String>['test', 'y', '1'];

/// Default embed height for console snippet demos, recorded in
/// `.native-demos/live_demo_meta.json`.
const int consoleSnippetDemoHeight = 320;

/// Import prefixes that cannot compile for a browser target.
const List<String> webIncompatibleImportPrefixes = <String>[
  'dart:io',
  'dart:ffi',
  'dart:isolate',
  'dart:mirrors',
  'dart:cli',
];

/// Human-readable note recorded for plain (non-`full`, non-`runner`) ```dart
/// fences that stay static because they reference surrounding document locals.
const String plainDartFenceNote =
    'Plain dart fences without a full or runner marker stay static: they are '
    'fragments that reference surrounding locals (for example unifiedDiff, '
    'addReviewComment) and cannot run verbatim.';

String _posixRelative(String fromDir, String toPath) {
  var rel = p.relative(toPath, from: fromDir).replaceAll('\\', '/');
  if (!rel.startsWith('.')) rel = './$rel';
  return rel;
}

String _dartString(String value) {
  final text = jsonEncode(value);
  return text;
}

class _SnippetClassification {
  _SnippetClassification({
    required this.runnable,
    required this.consoleSnippets,
    required this.terminalSnippets,
    required this.staticSnippets,
    required this.staticByReason,
    required this.staticReasons,
    required this.staticDetails,
    required this.errors,
  });

  final List<_RunnableSnippet> runnable;
  final List<_ConsoleSnippet> consoleSnippets;
  final List<_TerminalSnippet> terminalSnippets;
  final List<DocSnippet> staticSnippets;
  final Map<String, int> staticByReason;
  final Map<String, String> staticReasons;
  final Map<String, String> staticDetails;
  final List<String> errors;
}

class _TerminalSnippet {
  _TerminalSnippet({
    required this.snippet,
    required this.source,
    required this.mainCall,
  });

  final DocSnippet snippet;
  final String source;
  final String mainCall;
}

class _ConsoleSnippet {
  _ConsoleSnippet({
    required this.snippet,
    required this.source,
    required this.mainCall,
    required this.answers,
    required this.tailoredAnswers,
    required this.usesPrompts,
  });

  final DocSnippet snippet;
  final String source;
  final String mainCall;
  final List<String> answers;
  final bool tailoredAnswers;
  final bool usesPrompts;
}

class _RunnableSnippet {
  _RunnableSnippet({
    required this.snippet,
    required this.className,
    required this.modelFactory,
  });

  final DocSnippet snippet;
  final String className;
  final String? modelFactory;
}

_ClassifySnippetResult _classifySnippet(DocSnippet snippet, SnippetCalls facts) {
  final unit = parseDemo(snippet.source, '${snippet.docPath}:${snippet.fenceLine}');
  if (unit.sourceUris.contains('dart:io')) {
    return _ClassifySnippetResult(runnable: false, reason: 'dart-io');
  }
  unit.accept(facts);
  if (facts.runs.isNotEmpty) {
    final call = modelCall(facts.runs.first);
    if (call == null || facts.runs.length != 1) {
      return _ClassifySnippetResult(runnable: false, reason: 'ambiguous-run-call');
    }
    final declaration = unit.classNamed(call.name);
    if (declaration == null || !declaration.isModel || call.name.startsWith('_')) {
      return _ClassifySnippetResult(runnable: false, reason: 'no-public-model');
    }
    if (call.hasArguments || !declaration.canCreate(call.factory)) {
      return _ClassifySnippetResult(runnable: false, reason: 'required-args');
    }
    return _ClassifySnippetResult(
      runnable: true,
      className: call.name,
      modelFactory: call.factory,
    );
  }

  final calls = facts.calls;
  for (final uri in unit.sourceUris) {
    for (final prefix in webIncompatibleImportPrefixes) {
      if (uri == prefix || uri.startsWith('$prefix/')) {
        return _ClassifySnippetResult(runnable: false, reason: 'web-import', detail: uri);
      }
    }
  }
  if (facts.notifies) {
    return _ClassifySnippetResult(runnable: false, reason: 'console-notify', detail: 'calls console.notify');
  }
  if (facts.names.contains('Process')) {
    return _ClassifySnippetResult(runnable: false, reason: 'process', detail: 'uses Process');
  }
  if (calls.contains('runWidgetApp')) {
    // An explicit factory lets the browser own the app's lifetime.
    if (unit.functionNamed('buildDemo') != null) {
      return _ClassifySnippetResult(runnable: true, className: 'buildDemo');
    }
    return _ClassifySnippetResult(
      runnable: false,
      reason: 'widget-app',
      detail: 'widget apps render into their own canvas and wait for keys',
    );
  }
  if (calls.contains('Terminal')) {
    return _ClassifySnippetResult(
      runnable: false,
      reason: 'interactive-terminal',
      detail: 'raw ultraviolet Terminal() event loop has no browser host wiring in the web export',
    );
  }
  var terminalCandidate = false;
  if (calls.contains('StdioTerminal')) {
    if (calls.contains('readByte') || calls.contains('readLine')) {
      return _ClassifySnippetResult(
        runnable: false,
        reason: 'stdio-sync-input',
        detail: 'synchronous readByte()/readLine() loop blocks the browser event loop',
      );
    }
    if (facts.names.any(const {'KittyImage', 'ITerm2Image', 'SixelImage'}.contains)) {
      return _ClassifySnippetResult(
        runnable: false,
        reason: 'terminal-graphics',
        detail: 'terminal graphics protocol output has no canvas renderer in the web export',
      );
    }
    terminalCandidate = true;
  }
  if (calls.any((name) => name.startsWith('run') && name.endsWith('Prompt')) || calls.contains('textArea')) {
    terminalCandidate = true;
  }

  final main = unit.functionNamed('main');
  if (main == null) {
    return _ClassifySnippetResult(runnable: false, reason: 'no-main');
  }
  final args = mainArguments(main);
  if (args == null) {
    return _ClassifySnippetResult(
      runnable: false,
      reason: 'main-params',
      detail: 'unsupported main parameters: ${main.functionExpression.parameters}',
    );
  }
  final mainCall = 'main$args';
  if (terminalCandidate) {
    return _ClassifySnippetResult(
      runnable: false,
      terminal: true,
      terminalSource: snippet.source,
      terminalMainCall: mainCall,
    );
  }
  return _ClassifySnippetResult(
    runnable: false,
    console: true,
    consoleSource: snippet.source,
    consoleMainCall: mainCall,
  );
}

/// Same static-reason taxonomy used by [_classifySnippet], applied to a
/// wrapped `dart runner` fragment before the browser compile probe.
_ClassifySnippetResult? _fragmentStaticBlocker(CompilationUnit unit, SnippetCalls facts) {
  if (unit.sourceUris.contains('dart:io')) {
    return _ClassifySnippetResult(runnable: false, reason: 'dart-io');
  }
  for (final uri in unit.sourceUris) {
    for (final prefix in webIncompatibleImportPrefixes) {
      if (uri == prefix || uri.startsWith('$prefix/')) {
        return _ClassifySnippetResult(runnable: false, reason: 'web-import', detail: uri);
      }
    }
  }
  if (facts.names.contains('Process')) {
    return _ClassifySnippetResult(runnable: false, reason: 'process', detail: 'uses Process');
  }
  return null;
}

class _ClassifySnippetResult {
  _ClassifySnippetResult({
    required this.runnable,
    this.console = false,
    this.terminal = false,
    this.reason,
    this.detail,
    this.className,
    this.modelFactory,
    this.consoleSource,
    this.consoleMainCall,
    this.terminalSource,
    this.terminalMainCall,
  });

  final bool runnable;
  final bool console;
  final bool terminal;
  final String? reason;
  final String? detail;
  final String? className;
  final String? modelFactory;
  final String? consoleSource;
  final String? consoleMainCall;
  final String? terminalSource;
  final String? terminalMainCall;
}

String _resolvePackageConfig(String websitePath) {
  final candidates = <String>[
    p.join(websitePath, '.dart_tool', 'package_config.json'),
    p.join(p.dirname(websitePath), '.dart_tool', 'package_config.json'),
  ];
  for (final candidate in candidates) {
    if (File(candidate).existsSync()) return p.normalize(p.absolute(candidate));
  }
  throw StateError(
    'Could not find package_config.json for the console-snippet web compile probe. '
    'Run `dart pub get` first.',
  );
}

String _truncateOutput(String value, [int max = 1200]) {
  final trimmed = value.trim();
  return trimmed.length <= max
      ? trimmed
      : '${trimmed.substring(0, max)}\n${EllipsisChars.horizontal}';
}

/// Compiles every console candidate for the browser in one batch so the
/// classifier's "compiles for web" rule is verified by dart2js itself.
({Map<String, String> failures, List<String> errors}) _probeWebSnippetSources(
  List<({String id, String source})> snippets, {
  required String websitePath,
}) {
  final failures = <String, String>{};
  final errors = <String>[];
  if (snippets.isEmpty) return (failures: failures, errors: errors);
  final tempDir = Directory.systemTemp.createTempSync('artisanal-console-probe-');
  try {
    final probe = StringBuffer();
    for (var index = 0; index < snippets.length; index += 1) {
      final file = File(p.join(tempDir.path, 's$index.dart'));
      file.writeAsStringSync('${snippets[index].source}\n');
      probe.writeln("import 's$index.dart' as s$index;");
    }
    probe.writeln('void main() {}');
    final probeFile = File(p.join(tempDir.path, 'probe.dart'))..writeAsStringSync(probe.toString());
    final packageConfig = _resolvePackageConfig(websitePath);
    final result = Process.runSync(
      'dart',
      [
        'compile',
        'js',
        '--packages=$packageConfig',
        probeFile.path,
        '-o',
        p.join(tempDir.path, 'probe.js'),
      ],
      workingDirectory: websitePath,
    );
    if (result.exitCode != 0) {
      final output = '${result.stdout ?? ''}\n${result.stderr ?? ''}';
      final failedIndices = <int>{};
      final detailByIndex = <int, String>{};
      final lines = output.split(RegExp(r'\r?\n'));
      for (var index = 0; index < lines.length; index += 1) {
        final match = RegExp(r'(?:^|[\\/])s(\d+)\.dart:\d+:\d+').firstMatch(lines[index]);
        if (match == null) continue;
        final snippetIndex = int.tryParse(match.group(1)!);
        if (snippetIndex == null || snippetIndex < 0 || snippetIndex >= snippets.length) continue;
        failedIndices.add(snippetIndex);
        var detail = '';
        for (var next = index + 1; next < lines.length && next <= index + 3; next += 1) {
          final candidate = lines[next].trim();
          if (candidate.isEmpty) continue;
          detail = candidate.replaceFirst(RegExp(r'^Error:\s*'), '');
          break;
        }
        detailByIndex.putIfAbsent(snippetIndex, () => detail);
      }
      if (failedIndices.isEmpty) {
        errors.add('web-compile probe failed:\n${_truncateOutput(output)}');
      } else {
        for (final snippetIndex in failedIndices) {
          failures[snippets[snippetIndex].id] = detailByIndex[snippetIndex] ?? 'dart2js web compile error';
        }
      }
    }
  } finally {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  }
  return (failures: failures, errors: errors);
}

_SnippetClassification _classifyDocsSnippets(String docsDir, String websitePath) {
  final (snippets: allSnippets, :errors) = scanDocs(docsDir);
  final runnable = <_RunnableSnippet>[];
  final consoleCandidates = <_ConsoleSnippet>[];
  final terminalCandidates = <_TerminalSnippet>[];
  final staticSnippets = <DocSnippet>[];
  final staticByReason = <String, int>{};
  final staticReasons = <String, String>{};
  final staticDetails = <String, String>{};
  void recordStatic(DocSnippet snippet, String reason, [String? detail]) {
    staticSnippets.add(snippet);
    staticByReason[reason] = (staticByReason[reason] ?? 0) + 1;
    staticReasons[snippet.id] = reason;
    if (detail != null && detail.isNotEmpty) staticDetails[snippet.id] = detail;
  }

  for (final snippet in allSnippets) {
    if (snippet.isRunner) {
      final wrapped = wrapRunnerSnippet(snippet);
      final unit = parseDemo(wrapped.source, '${snippet.docPath}:${snippet.fenceLine}');
      final facts = SnippetCalls();
      unit.accept(facts);
      final blocker = _fragmentStaticBlocker(unit, facts);
      if (blocker != null) {
        recordStatic(snippet, blocker.reason!, blocker.detail);
        continue;
      }
      final key = '${snippetDocSlugForPagePath(snippet.docRelativePath)}#${snippet.fenceIndex}';
      final tailored = consoleSnippetAnswerScripts[key];
      consoleCandidates.add(
        _ConsoleSnippet(
          snippet: snippet,
          source: wrapped.source,
          mainCall: '_snippetMain()',
          answers: tailored ?? genericConsoleAnswerScripts,
          tailoredAnswers: tailored != null,
          usesPrompts: facts.usesPrompts,
        ),
      );
      continue;
    }
    final facts = SnippetCalls();
    final result = _classifySnippet(snippet, facts);
    if (result.runnable) {
      runnable.add(
        _RunnableSnippet(
          snippet: snippet,
          className: result.className!,
          modelFactory: result.modelFactory,
        ),
      );
    } else if (result.console) {
      final key = '${snippetDocSlugForPagePath(snippet.docRelativePath)}#${snippet.fenceIndex}';
      final tailored = consoleSnippetAnswerScripts[key];
      consoleCandidates.add(
        _ConsoleSnippet(
          snippet: snippet,
          source: result.consoleSource!,
          mainCall: result.consoleMainCall!,
          answers: tailored ?? genericConsoleAnswerScripts,
          tailoredAnswers: tailored != null,
          usesPrompts: facts.usesPrompts,
        ),
      );
    } else if (result.terminal) {
      terminalCandidates.add(
        _TerminalSnippet(
          snippet: snippet,
          source: result.terminalSource!,
          mainCall: result.terminalMainCall!,
        ),
      );
    } else {
      recordStatic(snippet, result.reason ?? 'unknown', result.detail);
    }
  }

  final probe = _probeWebSnippetSources(
    <({String id, String source})>[
      for (final candidate in consoleCandidates) (id: candidate.snippet.id, source: candidate.source),
      for (final candidate in terminalCandidates) (id: candidate.snippet.id, source: candidate.source),
    ],
    websitePath: websitePath,
  );
  errors.addAll(probe.errors);
  final consoleSnippets = <_ConsoleSnippet>[];
  for (final candidate in consoleCandidates) {
    final detail = probe.failures[candidate.snippet.id];
    if (detail != null) {
      recordStatic(candidate.snippet, 'web-compile', candidate.snippet.isRunner ? 'fragment: $detail' : detail);
    } else {
      consoleSnippets.add(candidate);
    }
  }
  final terminalSnippets = <_TerminalSnippet>[];
  for (final candidate in terminalCandidates) {
    final detail = probe.failures[candidate.snippet.id];
    if (detail != null) {
      recordStatic(candidate.snippet, 'web-compile', detail);
    } else {
      terminalSnippets.add(candidate);
    }
  }
  return _SnippetClassification(
    runnable: runnable,
    consoleSnippets: consoleSnippets,
    terminalSnippets: terminalSnippets,
    staticSnippets: staticSnippets,
    staticByReason: staticByReason,
    staticReasons: staticReasons,
    staticDetails: staticDetails,
    errors: errors,
  );
}

class _NativeDemoEntry {
  _NativeDemoEntry({
    required this.id,
    required this.kind,
    required this.entrySource,
    required this.sourceAbsolute,
    required this.entrySymbol,
    this.modelFactory,
    this.hasOptions = false,
    this.height,
    this.snippetSource,
    this.answers,
    this.widgetRootMode = 'widget',
    this.docPath,
    this.fenceLine,
    this.fenceIndex,
  });

  final String id;

  /// `tea`, `widgets`, `console`, or `terminal`.
  final String kind;
  final String entrySource;
  final String sourceAbsolute;
  final String entrySymbol;
  final String? modelFactory;
  final bool hasOptions;
  final int? height;
  final String? snippetSource;

  /// Widgets entries: `app` when [entrySymbol] names a `WidgetApp` subclass,
  /// otherwise `widget` (wrapped in `WidgetApp(...)`).
  final String widgetRootMode;
  final List<String>? answers;

  /// Snippet-only provenance from the docs fence classifier.
  final String? docPath;
  final int? fenceLine;
  final int? fenceIndex;

  bool get isSnippet => snippetSource != null;
}

String _resolveRegistrySource(String repoRoot, String raw, String label) {
  if (raw.isEmpty) {
    throw StateError('$label: entrySource must be a non-empty repo-relative path');
  }
  if (raw.contains('\u0000')) {
    throw StateError('$label: entrySource contains a NUL byte');
  }
  final normalized = raw.replaceAll('\\', '/');
  if (p.isAbsolute(raw) || p.isAbsolute(normalized) || RegExp(r'^[A-Za-z]:').hasMatch(normalized)) {
    throw StateError('$label: entrySource must be relative, not absolute: $raw');
  }
  if (normalized.split('/').contains('..')) {
    throw StateError("$label: entrySource must not contain '..' traversal: $raw");
  }
  final root = p.normalize(p.absolute(repoRoot));
  final absolute = p.normalize(p.join(root, normalized));
  if (!(absolute == root || p.isWithin(root, absolute))) {
    throw StateError('$label: entrySource escapes the repository: $raw');
  }
  final file = File(absolute);
  if (!file.existsSync() || FileSystemEntity.typeSync(absolute) != FileSystemEntityType.file) {
    throw StateError('$label: missing entrySource file: $raw');
  }
  if (!normalized.endsWith('.dart')) {
    throw StateError('$label: entrySource must be a .dart file: $raw');
  }
  final realRoot = Directory(root).resolveSymbolicLinksSync();
  final realFile = file.resolveSymbolicLinksSync();
  if (!(realFile == realRoot || p.isWithin(realRoot, realFile))) {
    throw StateError('$label: entrySource resolves outside the repository: $raw');
  }
  return realFile;
}

List<_NativeDemoEntry> _collectRegistryDemos(String repoRoot) {
  final result = <_NativeDemoEntry>[];
  final identifier = RegExp(r'^[A-Za-z][A-Za-z0-9_]*$');
  for (final entry in ExamplesRegistry.load().entries) {
    if (!entry.browserSupported) continue;
    final kind = entry.browserKind;
    final label = '${entry.category}/${entry.slug}';
    final id = entry.entryId;
    final symbol = entry.entrySymbol;
    final factory = entry.modelFactory;
    final source = entry.entrySource;
    if (kind != 'tea' && kind != 'widgets') throw StateError('$label: unsupported browser kind $kind');
    if (id == null || !RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(id)) {
      throw StateError('$label: invalid browser.entryId: $id');
    }
    if (symbol == null || !identifier.hasMatch(symbol) || source == null) {
      throw StateError('$label: expected a public entrySymbol and entrySource');
    }
    if (factory != null && (kind != 'tea' || !identifier.hasMatch(factory))) {
      throw StateError('$label: invalid modelFactory: $factory');
    }
    final path = _resolveRegistrySource(repoRoot, source, label);
    final unit = parseDemo(File(path).readAsStringSync(), path);
    final declaration = unit.classNamed(symbol);
    if (declaration == null) {
      if (unit.functionNamed(symbol) == null || factory != null) {
        throw StateError('$label: missing class or factory "$symbol" in $source');
      }
    } else if (kind == 'tea' && (!declaration.isModel || !declaration.canCreate(factory))) {
      throw StateError('$label: cannot construct Model $symbol with factory $factory');
    }
    result.add(
      _NativeDemoEntry(
        id: id,
        kind: kind!,
        entrySource: source,
        sourceAbsolute: path,
        entrySymbol: symbol,
        modelFactory: factory,
        hasOptions: unit.functionNamed('programOptions') != null,
        height: entry.browserHeight,
        answers: entry.answers,
        widgetRootMode: declaration?.extendsClause?.superclass.name.lexeme == 'WidgetApp' ||
                const {'WidgetApp', 'ArtisanalApp'}.contains(unit.functionNamed(symbol)?.returnType?.toSource().split('.').last)
            ? 'app'
            : 'widget',
      ),
    );
  }
  return result;
}

List<_NativeDemoEntry> _collectSnippetDemos(String srcDir, String widgetSrcDir, _SnippetClassification classification) {
  final result = <_NativeDemoEntry>[];
  for (final snippet in classification.runnable) {
    final id = snippet.snippet.id;
    if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(id)) {
      throw StateError(
        'snippet id ${jsonEncode(id)} for ${snippet.snippet.docPath}:${snippet.snippet.fenceLine} is not a valid demo id',
      );
    }
    final source = snippet.snippet.source;
    final widgetApp = snippet.className == 'buildDemo';
    result.add(
      _NativeDemoEntry(
        id: id,
        kind: widgetApp ? 'widgets' : 'tea',
        widgetRootMode: widgetApp ? 'app' : 'widget',
        entrySource: snippet.snippet.docPath,
        sourceAbsolute: p.join(widgetApp ? widgetSrcDir : srcDir, '$id.dart'),
        entrySymbol: snippet.className,
        modelFactory: snippet.modelFactory,
        snippetSource: source.endsWith('\n') ? source : '$source\n',
        docPath: snippet.snippet.docPath,
        fenceLine: snippet.snippet.fenceLine,
        fenceIndex: snippet.snippet.fenceIndex,
      ),
    );
  }
  for (final snippet in classification.consoleSnippets) {
    final id = snippet.snippet.id;
    if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(id)) {
      throw StateError(
        'snippet id ${jsonEncode(id)} for ${snippet.snippet.docPath}:${snippet.snippet.fenceLine} is not a valid demo id',
      );
    }
    result.add(
      _NativeDemoEntry(
        id: id,
        kind: 'console',
        entrySource: snippet.snippet.docPath,
        sourceAbsolute: p.join(srcDir, '$id.dart'),
        entrySymbol: 'createBrowserModel',
        height: consoleSnippetDemoHeight,
        snippetSource: _snippetWrapper(snippet.snippet, snippet.source, snippet.mainCall, answers: snippet.answers),
        docPath: snippet.snippet.docPath,
        fenceLine: snippet.snippet.fenceLine,
        fenceIndex: snippet.snippet.fenceIndex,
      ),
    );
  }
  for (final snippet in classification.terminalSnippets) {
    final id = snippet.snippet.id;
    if (!RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(id)) {
      throw StateError(
        'snippet id ${jsonEncode(id)} for ${snippet.snippet.docPath}:${snippet.snippet.fenceLine} is not a valid demo id',
      );
    }
    result.add(
      _NativeDemoEntry(
        id: id,
        kind: 'terminal',
        entrySource: snippet.snippet.docPath,
        sourceAbsolute: p.join(srcDir, '$id.dart'),
        entrySymbol: 'createBrowserModel',
        snippetSource: _snippetWrapper(snippet.snippet, snippet.source, snippet.mainCall),
        docPath: snippet.snippet.docPath,
        fenceLine: snippet.snippet.fenceLine,
        fenceIndex: snippet.snippet.fenceIndex,
      ),
    );
  }
  return result;
}

String _snippetWrapper(DocSnippet snippet, String source, String mainCall, {List<String>? answers}) {
  final script = answers == null ? '' : ', answers: <String>[${answers.map(_dartString).join(', ')}]';
  return '''
// GENERATED FILE — DO NOT EDIT.
// Regenerated by $_generatorPath from ${snippet.docPath}:${snippet.fenceLine}
// ignore_for_file: depend_on_referenced_packages, type=lint
import 'package:artisanal_docs/components/snippet_host.dart' as host;

$source

host.SnippetHost createBrowserModel() => host.SnippetHost(() => $mainCall$script);
''';
}

/// Returns every repo-relative source file in [entryAbsolute]'s closure of
/// relative imports/exports/parts (package and dart: imports are skipped).
Map<String, String> _collectRelativeSourceClosure(String entryAbsolute, String repoRoot) {
  final result = <String, String>{};
  final visited = <String>{};
  void visit(String absolute) {
    final normalized = p.normalize(p.absolute(absolute));
    if (!visited.add(normalized)) return;
    final relative = p.relative(normalized, from: repoRoot).replaceAll('\\', '/');
    result[relative] = normalized;
    final directory = p.dirname(normalized);
    final source = File(normalized).readAsStringSync();
    for (final raw in parseDemo(source, normalized).sourceUris) {
      final uri = Uri.parse(raw);
      if (uri.hasScheme || uri.hasAuthority || uri.hasAbsolutePath) continue;
      final target = p.normalize(p.join(directory, uri.toFilePath()));
      if (!p.isWithin(repoRoot, target)) throw StateError('Source outside repository: $target');
      if (FileSystemEntity.typeSync(target) == FileSystemEntityType.file) {
        visit(target);
      }
    }
  }

  visit(entryAbsolute);
  return result;
}

void _createSourceLink(String linkPath, String targetAbsolutePath, String label) {
  Directory(p.dirname(linkPath)).createSync(recursive: true);
  final target = _posixRelative(p.dirname(linkPath), targetAbsolutePath);
  try {
    Link(linkPath).createSync(target);
  } on FileSystemException catch (error) {
    throw StateError(
      '$label: could not create $linkPath -> $target (${error.message}). '
      'Symlink support is required to expose generated demo sources to lib/.',
    );
  }
}

// Keep the initial dashboard separate from the other homepage tabs.
// Each extra deferred import can split shared dependencies into more JS parts.
String _bundle(_NativeDemoEntry demo) {
  // Keep the Markdown parser, math fonts and syntax grammars off ordinary pages.
  if (demo.docPath == 'docs/components/markdown.md') return 'markdown';
  // Liquid includes timezone data used by the date filter.
  if (demo.docPath == 'docs/guides/experimental/liquid.md') return 'liquid';
  if (demo.entrySymbol == 'main') return 'programs';
  if (demo.isSnippet) return 'snippets_${demo.kind}';
  if (demo.kind == 'widgets') {
    return switch (demo.id) {
      'buttons' ||
      'action_chip' ||
      'chip' ||
      'choice_chip' ||
      'filter_chip' ||
      'input_chip' ||
      'slider' ||
      'range_slider' ||
      'implicitly_animated' ||
      'animated_tint' ||
      'progress_spinner' ||
      'linear_progress_indicator' ||
      'circular_progress_indicator' => 'controls',
      'dataviz' || 'charting' || 'uv_effects' => 'visuals',
      'selection_widgets' ||
      'image' ||
      'markdown_editor' ||
      'markdown_text' ||
      'editor_core_playground' ||
      'text_editor' ||
      'code_editor' ||
      'git_diff' => 'editors',
      _ => 'widgets',
    };
  }
  return switch (demo.id) {
    'maze' || 'shooter' || 'ember_lite' || 'runner' => 'games',
    'dashboard' || 'uv_tui_demo' => 'dashboard',
    'earth' || 'fluid' || 'globe' || 'koi' || 'fireworks' || 'shader' => 'animation',
    'logs' || 'finder' || 'agent_chat' => 'interactive',
    'glamour' || 'markdown' => 'markdown',
    _ => 'tea',
  };
}

// Jaspr's build graph can only import package libraries under lib/. Expose
// each original file once, preserving its relative imports and library identity.
String _linkExample(String srcDir, String repoRoot, _NativeDemoEntry demo) {
  final closure = _collectRelativeSourceClosure(demo.sourceAbsolute, repoRoot);
  for (final entry in closure.entries) {
    final path = p.join(srcDir, entry.key);
    if (!Link(path).existsSync()) _createSourceLink(path, entry.value, demo.id);
  }
  return p.relative(demo.sourceAbsolute, from: repoRoot).replaceAll('\\', '/');
}

void _generateRegistry(
  String output,
  String srcDir,
  String repoRoot,
  List<_NativeDemoEntry> demos, {
  bool widgets = false,
}) {
  final type = widgets ? 'WidgetApp' : 'Model';
  final name = widgets ? 'NativeWidget' : 'NativeDemo';
  final prefix = widgets ? 'nativeWidget' : 'nativeDemo';
  final api = widgets ? 'artisanal_widgets/app.dart' : 'artisanal/tui.dart';
  final header =
      """
// Generated by $_generatorPath. Do not edit.
import 'package:$api' show $type, ProgramOption;
""";
  final registry = StringBuffer(header);
  final groups = <String, List<_NativeDemoEntry>>{};
  for (final demo in demos) {
    groups.putIfAbsent(_bundle(demo), () => []).add(demo);
  }
  final cases = StringBuffer();
  for (final MapEntry(key: group, value: members) in groups.entries) {
    final file = 'bundle_$group.dart';
    final alias = 'bundle_$group';
    registry.writeln("import '../${p.basename(srcDir)}/$file' deferred as $alias;");
    final bundle = StringBuffer(header);
    if (members.any((demo) => demo.entrySymbol == 'main')) {
      bundle.writeln("import '../components/snippet_host.dart' show SnippetHost;");
    }
    final factories = StringBuffer();
    for (final demo in members) {
      final source = demo.isSnippet ? '${demo.id}.dart' : _linkExample(srcDir, repoRoot, demo);
      final library = 'demo_${demo.id}';
      bundle.writeln('import ${_dartString(source)} as $library;');
      final factory = demo.modelFactory == null ? '' : '.${demo.modelFactory}';
      final call = '$library.${demo.entrySymbol}$factory()';
      final expression = switch (demo.entrySymbol) {
        'main' => 'SnippetHost($library.main, answers: ${jsonEncode(demo.answers)})',
        _ when widgets && demo.widgetRootMode != 'app' => 'WidgetApp($call)',
        _ => call,
      };
      final settings = demo.hasOptions ? '$library.programOptions()' : 'const <ProgramOption>[]';
      factories.writeln('  ${_dartString(demo.id)} => (app: $expression, options: $settings),');
      cases.writeln('    case ${_dartString(demo.id)}:');
    }
    bundle.writeln("""
({$type app, List<ProgramOption> options}) create(String id) => switch (id) {
$factories  _ => throw ArgumentError.value(id),
};
""");
    File(p.join(srcDir, file)).writeAsStringSync(bundle.toString());
    cases.writeln("""
      await _load('$group', $alias.loadLibrary);
      return $alias.create(id);""");
  }
  registry.writeln("""
const ${prefix}Ids = <String>{
${demos.map((d) => '  ${_dartString(d.id)},').join('\n')}
};

final _loads = <String, Future<void>>{};
void clear${name}LoadCache() => _loads.clear();

Future<void> _load(String key, Future<void> Function() loader) async {
  final pending = _loads.putIfAbsent(key, loader);
  try {
    await pending;
  } catch (_) {
    if (identical(_loads[key], pending)) _loads.remove(key);
    rethrow;
  }
}

Future<({$type app, List<ProgramOption> options})?> create$name${widgets ? 'App' : 'Model'}(String id) async {
  switch (id) {
$cases    default: return null;
  }
}
""");
  File(output).writeAsStringSync(registry.toString());
}

void _writeLiveDemoMeta(String path, List<_NativeDemoEntry> demos) {
  final sorted = [...demos]..sort((a, b) => a.id.compareTo(b.id));
  final payload = <String, Object?>{
    'demos': {
      for (final demo in sorted)
        demo.id: <String, Object?>{
          'kind': demo.kind,
          'height': demo.height,
        },
    },
  };
  File(path)
    ..createSync(recursive: true)
    ..writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(payload)}\n');
}

void main(List<String> args) {
  final website = websiteDir();
  final repoRoot = website.parent.path;
  final docsDir = p.join(repoRoot, 'docs');
  final generatedDir = p.join(website.path, '.native-demos');
  final srcDir = p.join(website.path, 'lib', 'native_demos_src');
  final widgetSrcDir = p.join(website.path, 'lib', 'native_widgets_src');
  final outRegistry = p.join(website.path, 'lib', 'components', 'native_demos.g.dart');
  final outWidgetRegistry = p.join(website.path, 'lib', 'components', 'native_widgets.g.dart');
  final idsJsonPath = p.join(generatedDir, 'native_ids.json');
  final widgetIdsJsonPath = p.join(generatedDir, 'native_widget_ids.json');

  final errors = <String>[];
  final registry = _collectRegistryDemos(repoRoot);
  final registryTeaDemos = registry.where((d) => d.kind == 'tea');
  final registryWidgetDemos = registry.where((d) => d.kind == 'widgets');
  final classification = _classifyDocsSnippets(docsDir, website.path);
  for (final error in classification.errors) {
    errors.add(error);
  }

  final snippetSrcDir = srcDir;
  final snippetDemos = _collectSnippetDemos(snippetSrcDir, widgetSrcDir, classification);
  final allDemos = <_NativeDemoEntry>[...registryTeaDemos, ...registryWidgetDemos, ...snippetDemos];

  // Detect collisions across TEA, widgets, and snippet ids.
  final seen = <String>{};
  for (final demo in allDemos) {
    if (!seen.add(demo.id)) {
      errors.add('duplicate native demo id "${demo.id}"');
    }
  }
  for (final id in excludedNativeDemos.keys) {
    if (!allDemos.any((demo) => demo.id == id && demo.kind != 'widgets')) {
      errors.add('excludedNativeDemos lists unknown TEA demo "$id"');
    }
  }
  for (final id in excludedNativeWidgetDemos.keys) {
    if (!registryWidgetDemos.any((demo) => demo.id == id)) {
      errors.add('excludedNativeWidgetDemos lists unknown widgets demo "$id"');
    }
  }
  if (errors.isNotEmpty) {
    for (final error in errors) {
      stderr.writeln('native-demos: $error');
    }
    stderr.writeln('native-demos: ${errors.length} configuration error(s); refusing to generate.');
    exit(1);
  }

  final nativeTeaDemos = <_NativeDemoEntry>[];
  final nativeWidgetDemos = <_NativeDemoEntry>[];
  final excludedTea = <String, String>{};
  final excludedWidgets = <String, String>{};
  for (final demo in allDemos) {
    final table = demo.kind == 'widgets' ? excludedNativeWidgetDemos : excludedNativeDemos;
    final reason = table[demo.id];
    if (reason != null) {
      if (demo.kind == 'widgets') {
        excludedWidgets[demo.id] = reason;
      } else {
        excludedTea[demo.id] = reason;
      }
      continue;
    }
    if (demo.kind == 'widgets') {
      nativeWidgetDemos.add(demo);
    } else {
      nativeTeaDemos.add(demo);
    }
  }
  final allExcluded = <String, String>{...excludedTea, ...excludedWidgets};

  // Clean generated sources so removed/excluded demos do not linger.
  Directory(generatedDir).createSync(recursive: true);
  final srcDirectory = Directory(srcDir);
  if (srcDirectory.existsSync()) srcDirectory.deleteSync(recursive: true);
  srcDirectory.createSync(recursive: true);
  // The HTML example also runs during static generation, outside TEA.
  _createSourceLink(p.join(srcDir, 'html_report.dart'),
      p.join(repoRoot, 'pkgs/ultraviolet/example/html.dart'), 'html_report');
  final widgetSrcDirectory = Directory(widgetSrcDir);
  if (widgetSrcDirectory.existsSync()) widgetSrcDirectory.deleteSync(recursive: true);
  widgetSrcDirectory.createSync(recursive: true);
  Directory(p.dirname(outRegistry)).createSync(recursive: true);

  for (final demo in snippetDemos) {
    if (demo.snippetSource != null) {
      File(demo.sourceAbsolute).writeAsStringSync(demo.snippetSource!);
    }
  }

  _generateRegistry(outRegistry, srcDir, repoRoot, nativeTeaDemos);
  _generateRegistry(outWidgetRegistry, widgetSrcDir, repoRoot, nativeWidgetDemos, widgets: true);

  void writeIdsJson(String path, List<_NativeDemoEntry> demos, Map<String, String> excludedMap) {
    final sortedExcluded = {
      for (final key in excludedMap.keys.toList()..sort()) key: excludedMap[key]!,
    };
    final idsPayload = <String, Object?>{
      'native': [for (final demo in demos) demo.id],
      'excluded': sortedExcluded,
    };
    File(path)
      ..createSync(recursive: true)
      ..writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(idsPayload)}\n');
  }

  writeIdsJson(idsJsonPath, nativeTeaDemos, excludedTea);
  writeIdsJson(widgetIdsJsonPath, nativeWidgetDemos, excludedWidgets);
  _writeLiveDemoMeta(
    p.join(generatedDir, 'live_demo_meta.json'),
    [...nativeTeaDemos, ...nativeWidgetDemos],
  );
  _writeSnippetManifest(
    p.join(generatedDir, 'snippet_classification.json'),
    classification,
  );

  final teaRegistryCount = nativeTeaDemos.where((demo) => demo.kind == 'tea' && !demo.isSnippet).length;
  final teaSnippetCount = nativeTeaDemos.where((demo) => demo.kind == 'tea' && demo.isSnippet).length;
  final consoleSnippetCount = nativeTeaDemos.where((demo) => demo.kind == 'console').length;
  final terminalSnippetCount = nativeTeaDemos.where((demo) => demo.kind == 'terminal').length;
  final staticReasons = {
    for (final key in classification.staticByReason.keys.toList()..sort()) key: classification.staticByReason[key]!,
  };
  final staticSummary = staticReasons.entries.map((entry) => '${entry.key}=${entry.value}').join(', ');

  final tailored = classification.consoleSnippets.where((snippet) => snippet.tailoredAnswers).toList();
  final genericPromptUses = classification.consoleSnippets
      .where((snippet) => !snippet.tailoredAnswers && snippet.usesPrompts)
      .map((snippet) => snippet.snippet.id)
      .toList();
  if (tailored.isNotEmpty) {
    final scripts = tailored
        .map(
          (snippet) =>
              '${snippetDocSlugForPagePath(snippet.snippet.docRelativePath)}#${snippet.snippet.fenceIndex}='
              '${jsonEncode(snippet.answers)}',
        )
        .join('; ');
    stdout.writeln('[native-demos] tailored console answer scripts: $scripts');
  }
  stdout.writeln(
    '[native-demos] console snippets: $consoleSnippetCount runnable '
    '(${tailored.length} tailored script(s), ${classification.consoleSnippets.length - tailored.length} generic queue(s)); '
    '${genericPromptUses.isEmpty ? 'generic queue unused by current prompts' : 'generic queue in use: ${genericPromptUses.join(', ')}'}; '
    'empty queue -> readLine returns null (EOF)',
  );
  final runnerConsoleCount = classification.consoleSnippets.where((snippet) => snippet.snippet.isRunner).length;
  final runnerStaticCount = classification.staticSnippets.where((snippet) => snippet.isRunner).length;
  stdout.writeln(
    '[native-demos] runner fragments: $runnerConsoleCount runnable, $runnerStaticCount static',
  );
  stdout.writeln(
    '[native-demos] static dart-full snippets: ${classification.staticSnippets.length} '
    '(${staticSummary.isEmpty ? 'none' : staticSummary})',
  );
  final staticDetails = classification.staticReasons.entries
      .map((entry) {
        final detail = classification.staticDetails[entry.key];
        return detail == null ? '${entry.key} (${entry.value})' : '${entry.key} (${entry.value}: $detail)';
      })
      .join('; ');
  if (staticDetails.isNotEmpty) {
    stdout.writeln('[native-demos] static dart-full ids: $staticDetails');
  }
  stdout.writeln('[native-demos] $plainDartFenceNote');
  final excludedSummary = allExcluded.isEmpty ? '0 excluded' : '${allExcluded.length} excluded fallback(s)';
  stdout.writeln(
    '[native-demos] terminal snippets: $terminalSnippetCount runnable (live canvas-driven StdioTerminal/console prompts)',
  );
  stdout.writeln(
    '[native-demos] generated $teaRegistryCount native TEA registry + $teaSnippetCount TEA snippet + '
    '$consoleSnippetCount console snippet + $terminalSnippetCount terminal snippet demo(s) and ${nativeWidgetDemos.length} native widget demo(s) '
    '($excludedSummary; ${classification.staticSnippets.length} static dart-full: $staticSummary) '
    '-> ${p.relative(outRegistry, from: website.path)}, ${p.relative(outWidgetRegistry, from: website.path)}, '
    '.native-demos/live_demo_meta.json',
  );
}

void _writeSnippetManifest(String path, _SnippetClassification classification) {
  final staticEntries = classification.staticSnippets.map((snippet) {
    final reason = classification.staticReasons[snippet.id] ?? 'unknown';
    final detail = classification.staticDetails[snippet.id];
    return <String, Object?>{
      'id': snippet.id,
      'doc': snippet.docPath,
      'fenceLine': snippet.fenceLine,
      'fenceIndex': snippet.fenceIndex,
      'reason': reason,
      if (detail != null) 'detail': detail,
    };
  }).toList()..sort((a, b) => (a['id']! as String).compareTo(b['id']! as String));
  final sortedByReason = {
    for (final key in classification.staticByReason.keys.toList()..sort()) key: classification.staticByReason[key]!,
  };
  final consoleEntries = [
    for (final snippet in classification.consoleSnippets)
      <String, Object?>{
        'id': snippet.snippet.id,
        'doc': snippet.snippet.docPath,
        'fenceLine': snippet.snippet.fenceLine,
        'fenceIndex': snippet.snippet.fenceIndex,
        'answers': snippet.answers,
        'tailored': snippet.tailoredAnswers,
        'usesPrompts': snippet.usesPrompts,
      },
  ];
  final terminalEntries = [
    for (final snippet in classification.terminalSnippets)
      <String, Object?>{
        'id': snippet.snippet.id,
        'doc': snippet.snippet.docPath,
        'fenceLine': snippet.snippet.fenceLine,
        'fenceIndex': snippet.snippet.fenceIndex,
      },
  ];
  final payload = <String, Object?>{
    'staticByReason': sortedByReason,
    'static': staticEntries,
    'console': consoleEntries,
    'terminal': terminalEntries,
    'consoleEofBehavior':
        'readLine() returns null (EOF) when a console snippet exhausts its '
        'scripted answer queue',
    'plainFragments': plainDartFenceNote,
  };
  File(path)
    ..createSync(recursive: true)
    ..writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(payload)}\n');
}
