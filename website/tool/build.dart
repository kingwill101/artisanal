import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:artisanal_docs/server/redirects.dart';

/// Complete website build for the Jaspr static site:
/// 1. `dart run tool/generate_native_demos.dart` — generate the native TEA and
///    widgets client registries (`lib/components/native_demos.g.dart`,
///    `lib/components/native_widgets.g.dart` + wrappers in `.native-demos/`),
///    the excluded-id records under `.native-demos/`, and the metadata-only
///    `static/live-demos/manifest.json`.
/// 2. `node scripts/build-live-demos.mjs` — compile the deferred wasm
///    dispatcher fallback for excluded TEA/widgets entries into
///    `website/static/live-demos/` (it reads `native_ids.json` and
///    `native_widget_ids.json` to skip native entries).
/// 3. `jaspr build` — compile client assets (including deferred native demo
///    JS parts) and statically render all routes (home, 36 docs, 222 examples
///    + gallery, search, 404, llms.txt, search-index.json, `_redirects`) with
///    sitemap generation.
/// 4. Copy the hybrid live-demo assets into `build/jaspr/live-demos/`.
/// 5. Promote `404/index.html` to `404.html`, move `_redirects` to the root
///    as a raw file, and remove Jaspr/internal build artifacts
///    (`.build.manifest`, `.dart_tool/`, `packages/`).
Future<void> main(List<String> args) async {
  final website = _findWebsiteDir();
  final started = DateTime.now();
  stdout.writeln('[build] website: ${website.path}');

  await _generateNativeDemos(website);
  await _buildLiveDemos(website);
  await _jasprBuild(website);
  _copyLiveDemos(website);
  _finalizeOutput(website);
  _verifyOutput(website);

  final seconds = (DateTime.now().difference(started).inMilliseconds / 1000).toStringAsFixed(1);
  stdout.writeln('[build] done in ${seconds}s');
}

Directory _findWebsiteDir() {
  final candidates = <Directory>[
    Directory.current.absolute,
    Directory(p.join(Directory.current.absolute.path, 'website')),
    Directory.current.absolute.parent,
  ];
  for (final candidate in candidates) {
    final pubspec = File(p.join(candidate.path, 'pubspec.yaml'));
    if (!pubspec.existsSync()) continue;
    final text = pubspec.readAsStringSync();
    if (RegExp(r'^name:\s*artisanal_docs\s*$', multiLine: true).hasMatch(text)) {
      return candidate;
    }
  }
  throw StateError('Could not locate website/pubspec.yaml (name: artisanal_docs) from ${Directory.current.path}');
}

Future<void> _generateNativeDemos(Directory website) async {
  stdout.writeln('[build] 1/5 generating native TEA demos (dart run tool/generate_native_demos.dart)…');
  final started = DateTime.now();
  final result = await Process.run(
    'dart',
    ['run', 'tool/generate_native_demos.dart'],
    workingDirectory: website.path,
  );
  final stdoutText = '${result.stdout ?? ''}';
  final stderrText = '${result.stderr ?? ''}';
  if (result.exitCode != 0) {
    stdout.writeln(stdoutText);
    stderr.writeln(stderrText);
    throw ProcessException('dart', [
      'run',
      'tool/generate_native_demos.dart',
    ], 'native demos generation failed (${result.exitCode})');
  }
  for (final name in ['native_ids.json', 'native_widget_ids.json']) {
    final idsFile = File(p.join(website.path, '.native-demos', name));
    if (!idsFile.existsSync()) {
      stdout.writeln(stdoutText);
      stderr.writeln(stderrText);
      throw StateError('generate_native_demos.dart did not produce .native-demos/$name');
    }
  }
  final summary = stdoutText.trim().split('\n').lastWhere((line) => line.trim().isNotEmpty, orElse: () => '');
  final seconds = (DateTime.now().difference(started).inMilliseconds / 1000).toStringAsFixed(1);
  stdout.writeln('[build]   ${summary.trim()} (${seconds}s)');
}

Future<void> _buildLiveDemos(Directory website) async {
  stdout.writeln('[build] 2/5 compiling fallback live demos (node scripts/build-live-demos.mjs)…');
  final started = DateTime.now();
  final result = await Process.run(
    'node',
    ['scripts/build-live-demos.mjs'],
    workingDirectory: website.path,
  );
  final stdoutText = '${result.stdout ?? ''}';
  final stderrText = '${result.stderr ?? ''}';
  if (result.exitCode != 0) {
    stdout.writeln(stdoutText);
    stderr.writeln(stderrText);
    throw ProcessException('node', ['scripts/build-live-demos.mjs'], 'live-demos build failed (${result.exitCode})');
  }
  final manifestFile = File(p.join(website.path, 'static', 'live-demos', 'manifest.json'));
  if (!manifestFile.existsSync()) {
    stdout.writeln(stdoutText);
    stderr.writeln(stderrText);
    throw StateError('live-demos build did not produce static/live-demos/manifest.json');
  }
  final manifest = jsonDecode(manifestFile.readAsStringSync()) as Map<String, Object?>;
  final demos = manifest['demos'] as List<Object?>? ?? const [];
  final files = manifest['files'] as List<Object?>? ?? const [];
  final seconds = (DateTime.now().difference(started).inMilliseconds / 1000).toStringAsFixed(1);
  stdout.writeln('[build]   live demos ready: ${demos.length} demos, ${files.length} files (${seconds}s)');
}

Future<void> _jasprBuild(Directory website) async {
  stdout.writeln('[build] 3/5 building Jaspr static site…');
  final started = DateTime.now();
  final args = [
    'build',
    '--sitemap-domain',
    'https://artisanal.dev',
    '--sitemap-exclude',
    r'^/(?:llms\.txt|_redirects|search-index\.json|404)(?:/|$)',
  ];
  ProcessResult result;
  try {
    result = await Process.run('jaspr', args, workingDirectory: website.path);
  } on ProcessException {
    result = await Process.run(
      'dart',
      ['pub', 'global', 'run', 'jaspr_cli:jaspr', ...args],
      workingDirectory: website.path,
    );
  }
  final stdoutText = '${result.stdout ?? ''}';
  final stderrText = '${result.stderr ?? ''}';
  if (result.exitCode != 0) {
    stdout.writeln(stdoutText);
    stderr.writeln(stderrText);
    throw ProcessException('jaspr', args, 'jaspr build failed (${result.exitCode})');
  }
  final lastLine = stdoutText.trim().split('\n').lastWhere((line) => line.trim().isNotEmpty, orElse: () => '');
  final seconds = (DateTime.now().difference(started).inMilliseconds / 1000).toStringAsFixed(1);
  stdout.writeln('[build]   jaspr build complete (${seconds}s); ${lastLine.trim()}');
}

void _copyLiveDemos(Directory website) {
  final src = Directory(p.join(website.path, 'static', 'live-demos'));
  final dest = Directory(p.join(website.path, 'build', 'jaspr', 'live-demos'));
  if (!src.existsSync()) {
    throw StateError('Missing static/live-demos; run build-live-demos first.');
  }
  if (dest.existsSync()) dest.deleteSync(recursive: true);
  _copyDirectory(src, dest);
  stdout.writeln('[build] 4/5 copied static/live-demos -> build/jaspr/live-demos');
}

void _copyDirectory(Directory source, Directory destination) {
  destination.createSync(recursive: true);
  for (final entity in source.listSync()) {
    final name = p.basename(entity.path);
    if (entity is Directory) {
      _copyDirectory(entity, Directory(p.join(destination.path, name)));
    } else if (entity is File) {
      entity.copySync(p.join(destination.path, name));
    }
  }
}

void _finalizeOutput(Directory website) {
  final out = Directory(p.join(website.path, 'build', 'jaspr'));

  // Raw 404 page for Wrangler's `not_found_handling: 404-page`.
  final notFoundSource = File(p.join(out.path, '404', 'index.html'));
  if (!notFoundSource.existsSync()) {
    throw StateError('Missing rendered 404 page at build/jaspr/404/index.html');
  }
  notFoundSource.copySync(p.join(out.path, '404.html'));

  // `_redirects` is emitted from the Dart rule data into the output root.
  for (final target in [
    Directory(p.join(out.path, '_redirects')),
    File(p.join(out.path, '_redirects')),
  ]) {
    if (target.existsSync()) target.deleteSync(recursive: true);
  }
  File(p.join(out.path, '_redirects')).writeAsStringSync(buildRedirects());

  // Jaspr internal build metadata that must not become public assets.
  final internalFiles = [
    File(p.join(out.path, '.build.manifest')),
    Directory(p.join(out.path, '.dart_tool')),
    Directory(p.join(out.path, 'packages')),
  ];
  for (final entity in internalFiles) {
    if (entity.existsSync()) entity.deleteSync(recursive: true);
  }
  stdout.writeln('[build] 5/5 finalized output (404.html, _redirects, cleaned internal artifacts)');
}

void _verifyOutput(Directory website) {
  final out = Directory(p.join(website.path, 'build', 'jaspr'));
  String requireFile(String relative) {
    final file = File(p.join(out.path, relative));
    if (!file.existsSync()) {
      throw StateError('Build output missing required file: $relative');
    }
    return relative;
  }

  requireFile('index.html');
  requireFile('docs/examples/index.html');
  requireFile('llms.txt');
  requireFile('_redirects');
  requireFile('404.html');
  requireFile('search-index.json');
  requireFile('sitemap.xml');
  requireFile('live-demos/manifest.json');

  final registry =
      jsonDecode(File(p.join(website.path, 'scripts', 'examples.json')).readAsStringSync()) as Map<String, Object?>;
  final entries = registry['entries'] as List<Object?>;
  final missingExamples = <String>[];
  for (final raw in entries) {
    final entry = raw as Map<String, Object?>;
    final sub = p.join('docs', 'examples', '${entry['category']}', '${entry['slug']}', 'index.html');
    if (!File(p.join(out.path, sub)).existsSync()) missingExamples.add(sub);
  }
  if (missingExamples.isNotEmpty) {
    throw StateError('Missing ${missingExamples.length} example route(s), first: ${missingExamples.first}');
  }

  var docsCount = 0;
  final docsRoot = Directory(p.join(out.path, 'docs'));
  for (final entity in docsRoot.listSync(recursive: true)) {
    if (entity is File && p.basename(entity.path) == 'index.html') {
      final rel = p.relative(entity.path, from: docsRoot.path).replaceAll('\\', '/');
      if (rel.startsWith('examples/')) continue;
      docsCount++;
    }
  }
  if (docsCount != 36) {
    throw StateError('Expected 36 published doc pages, found $docsCount');
  }

  for (final removed in [
    p.join(out.path, '.build.manifest'),
    p.join(out.path, '.dart_tool'),
    p.join(out.path, 'packages'),
  ]) {
    if (FileSystemEntity.typeSync(removed) != FileSystemEntityType.notFound) {
      throw StateError('Internal build artifact remained in output: $removed');
    }
  }

  final files = out.listSync(recursive: true).whereType<File>().length;
  stdout.writeln(
    '[build] verified: home + $docsCount docs + ${entries.length} examples + gallery + llms.txt + _redirects + 404.html + search-index.json + sitemap.xml + live-demos ($files files)',
  );
}
