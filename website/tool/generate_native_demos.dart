// Generate grouped deferred Jaspr registries from examples.json and runnable
// documentation snippets. Only the bundle factories and snippet sources are
// generated under lib/. Original examples are linked once per source path.
// The shared metadata index lives in .native-demos/.
import 'dart:convert';
import 'dart:io';

import 'package:artisanal_docs/server/examples_registry.dart';
import 'package:artisanal_docs/server/repo_files.dart';
import 'package:path/path.dart' as p;

import 'demo_source.dart';
import 'doc_snippets.dart';

const String _generatorPath = 'website/tool/generate_native_demos.dart';

String _posixRelative(String fromDir, String toPath) {
  var rel = p.relative(toPath, from: fromDir).replaceAll('\\', '/');
  if (!rel.startsWith('.')) rel = './$rel';
  return rel;
}

String _dartString(String value) {
  final text = jsonEncode(value);
  return text.replaceAll(r'$', r'\$');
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

  /// Document path used for deferred bundle grouping.
  final String? docPath;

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
  for (final entry in ExamplesRegistry.load(refresh: true).entries) {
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
        widgetRootMode:
            declaration?.extendsClause?.superclass.name.lexeme == 'WidgetApp' ||
                const {
                  'WidgetApp',
                  'ArtisanalApp',
                }.contains(unit.functionNamed(symbol)?.returnType?.toSource().split('.').last)
            ? 'app'
            : 'widget',
      ),
    );
  }
  return result;
}

_NativeDemoEntry _snippetDemo(DocSnippet snippet, String srcDir, String widgetSrcDir) {
  final fence = snippet.fence;
  final mode = fence.mode;
  final kind = mode.startsWith('widget=')
      ? 'widgets'
      : mode.startsWith('model=')
      ? 'tea'
      : mode == 'terminal'
      ? 'terminal'
      : 'console';
  if (fence.file case final String file) {
    final path = _resolveRegistrySource(repoRootDir().path, file, snippet.docPath);
    final unit = parseDemo(File(path).readAsStringSync(), path);
    return _NativeDemoEntry(
      id: fence.id,
      kind: kind,
      entrySource: file,
      sourceAbsolute: path,
      entrySymbol: mode.split('=').last,
      widgetRootMode: 'app',
      hasOptions: unit.functionNamed('programOptions') != null,
    );
  }
  var source = snippet.isRunner ? wrapRunnerSnippet(snippet).source : snippet.source;
  var symbol = mode.split('=').last;
  if (kind == 'terminal' || kind == 'console') {
    final main = parseDemo(source, snippet.docPath).functionNamed('main');
    final args = main == null ? null : mainArguments(main);
    if (args == null) {
      throw FormatException('${snippet.docPath}:${snippet.fenceLine}: expected main() or main(List<String> args)');
    }
    source = _snippetWrapper(snippet, source, 'main$args', answers: kind == 'console' ? fence.answers : null);
    symbol = 'createBrowserModel';
  }
  return _NativeDemoEntry(
    id: fence.id,
    kind: kind,
    entrySource: snippet.docPath,
    sourceAbsolute: p.join(kind == 'widgets' ? widgetSrcDir : srcDir, '${fence.id}.dart'),
    entrySymbol: symbol,
    widgetRootMode: 'app',
    height: kind == 'console' ? 320 : null,
    snippetSource: source,
    docPath: snippet.docPath,
  );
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
    final link = Link(linkPath);
    if (link.existsSync() && link.targetSync() == target) return;
    if (FileSystemEntity.isLinkSync(linkPath)) link.deleteSync();
    link.createSync(target);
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
    _write(p.join(srcDir, file), bundle.toString());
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
  _write(output, registry.toString());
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

void main(List<String> args) => generate();

void _write(String path, String value) {
  final file = File(path);
  if (!file.existsSync() || file.readAsStringSync() != value) file.writeAsStringSync(value);
}

void generate({bool clean = true}) {
  final website = websiteDir();
  final repoRoot = website.parent.path;
  final docsDir = p.join(repoRoot, 'docs');
  final generatedDir = p.join(website.path, '.native-demos');
  final srcDir = p.join(website.path, 'lib', 'native_demos_src');
  final widgetSrcDir = p.join(website.path, 'lib', 'native_widgets_src');
  final outRegistry = p.join(website.path, 'lib', 'components', 'native_demos.g.dart');
  final outWidgetRegistry = p.join(website.path, 'lib', 'components', 'native_widgets.g.dart');

  final registry = _collectRegistryDemos(repoRoot);
  final (:snippets, :errors) = scanDocs(docsDir);
  if (errors.isNotEmpty) throw FormatException(errors.join('\n'));
  final snippetDemos = [
    for (final snippet in snippets)
      if (snippet.fence.mode != 'static') _snippetDemo(snippet, srcDir, widgetSrcDir),
  ];
  final allDemos = [...registry, ...snippetDemos];
  final ids = <String>{};
  for (final demo in allDemos) {
    if (!ids.add(demo.id)) throw StateError('Duplicate demo id ${demo.id}');
  }
  final nativeTeaDemos = allDemos.where((demo) => demo.kind != 'widgets').toList();
  final nativeWidgetDemos = allDemos.where((demo) => demo.kind == 'widgets').toList();
  // Clean generated sources so removed/excluded demos do not linger.
  Directory(generatedDir).createSync(recursive: true);
  final srcDirectory = Directory(srcDir);
  if (clean && srcDirectory.existsSync()) srcDirectory.deleteSync(recursive: true);
  srcDirectory.createSync(recursive: true);
  // The HTML example also runs during static generation, outside TEA.
  _createSourceLink(
    p.join(srcDir, 'html_report.dart'),
    p.join(repoRoot, 'pkgs/ultraviolet/example/html.dart'),
    'html_report',
  );
  final widgetSrcDirectory = Directory(widgetSrcDir);
  if (clean && widgetSrcDirectory.existsSync()) widgetSrcDirectory.deleteSync(recursive: true);
  widgetSrcDirectory.createSync(recursive: true);
  Directory(p.dirname(outRegistry)).createSync(recursive: true);

  for (final demo in snippetDemos) {
    if (demo.snippetSource != null) {
      _write(demo.sourceAbsolute, demo.snippetSource!);
    }
  }

  _generateRegistry(outRegistry, srcDir, repoRoot, nativeTeaDemos);
  _generateRegistry(outWidgetRegistry, widgetSrcDir, repoRoot, nativeWidgetDemos, widgets: true);

  _writeLiveDemoMeta(p.join(generatedDir, 'live_demo_meta.json'), allDemos);
  stdout.writeln(
    'Generated ${registry.length} registry demos and ${snippetDemos.length} live snippets from ${snippets.length} marked blocks.',
  );
}
