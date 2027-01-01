import 'dart:convert';
import 'dart:io';

import 'package:artisanal/style.dart' show EllipsisChars;
import 'package:artisanal_docs/server/repo_docs.dart' show sidebarDocOrder;
import 'package:path/path.dart' as p;

import 'package:artisanal_docs/server/redirects.dart';
import 'package:artisanal_docs/server/repo_files.dart';

/// Complete website build for the Jaspr static site:
/// 1. `dart run tool/generate_native_demos.dart` — generate the native TEA and
///    widgets client registries (`lib/components/native_demos.g.dart`,
///    `lib/components/native_widgets.g.dart` + grouped libraries under `lib/`),
///    the excluded-id records, and `.native-demos/live_demo_meta.json`.
/// 2. Run `jaspr build` — compile client assets (including deferred native
///    demo JS parts) and statically render all routes (home, docs,
///    examples + gallery, search, 404, llms.txt, search-index.json,
///    `_redirects`) with sitemap generation. The hero reads demo ids from
///    `live_demo_meta.json` via `server/live_demos.dart` at SSR time.
/// 3. Promote `404/index.html` to `404.html`, write `_redirects` and
///    `_headers` at the root, and remove Jaspr/internal build artifacts
///    (`.build.manifest`, `.dart_tool/`, `packages/`).
/// 4. Verify the output tree.
Future<void> main(List<String> args) async {
  final website = websiteDir();
  final started = DateTime.now();
  stdout.writeln('[build] website: ${website.path}');

  await _generateNativeDemos(website);
  await _jasprBuild(website);
  _finalizeOutput(website);
  _verifyOutput(website);

  final seconds = (DateTime.now().difference(started).inMilliseconds / 1000).toStringAsFixed(1);
  stdout.writeln('[build] done in ${seconds}s');
}

Future<void> _generateNativeDemos(Directory website) async {
  stdout.writeln(
    '[build] 1/4 generating native TEA and widgets demos '
    '(dart run tool/generate_native_demos.dart)${EllipsisChars.horizontal}',
  );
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
  for (final name in ['native_ids.json', 'native_widget_ids.json', 'live_demo_meta.json']) {
    final generatedFile = File(p.join(website.path, '.native-demos', name));
    if (!generatedFile.existsSync()) {
      stdout.writeln(stdoutText);
      stderr.writeln(stderrText);
      throw StateError('generate_native_demos.dart did not produce .native-demos/$name');
    }
  }
  final summary = stdoutText.trim().split('\n').lastWhere((line) => line.trim().isNotEmpty, orElse: () => '');
  final seconds = (DateTime.now().difference(started).inMilliseconds / 1000).toStringAsFixed(1);
  stdout.writeln('[build]   ${summary.trim()} (${seconds}s)');
}

Future<void> _jasprBuild(Directory website) async {
  stdout.writeln(
    '[build] 2/4 building Jaspr static site${EllipsisChars.horizontal}',
  );
  final started = DateTime.now();
  final args = [
    'build',
    '--verbose',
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
  final client = File(p.join(website.path, 'build', 'jaspr', 'main.client.dart.js'));
  if (result.exitCode != 0 || !client.existsSync()) {
    stdout.writeln(stdoutText);
    stderr.writeln(stderrText);
    throw ProcessException('jaspr', args, 'jaspr build failed (${result.exitCode}), client emitted: ${client.existsSync()}');
  }
  final lastLine = stdoutText.trim().split('\n').lastWhere((line) => line.trim().isNotEmpty, orElse: () => '');
  final seconds = (DateTime.now().difference(started).inMilliseconds / 1000).toStringAsFixed(1);
  stdout.writeln('[build]   jaspr build complete (${seconds}s); ${lastLine.trim()}');
}

void _finalizeOutput(Directory website) {
  final out = Directory(p.join(website.path, 'build', 'jaspr'));

  // Raw 404 page for Wrangler's `not_found_handling: 404-page`.
  final notFoundSource = File(p.join(out.path, '404', 'index.html'));
  if (!notFoundSource.existsSync()) {
    throw StateError('Missing rendered 404 page at build/jaspr/404/index.html');
  }
  notFoundSource.copySync(p.join(out.path, '404.html'));

  // Plain static servers do not process Cloudflare's redirect rules.
  File(p.join(out.path, 'docs', 'index.html')).writeAsStringSync(
    '<!doctype html><title>Artisanal docs</title>'
    '<meta http-equiv="refresh" content="0;url=/docs/docs_index">'
    '<a href="/docs/docs_index">Introduction</a>',
  );

  // `_redirects` is emitted from the Dart rule data into the output root.
  for (final target in [
    Directory(p.join(out.path, '_redirects')),
    File(p.join(out.path, '_redirects')),
  ]) {
    if (target.existsSync()) target.deleteSync(recursive: true);
  }
  File(p.join(out.path, '_redirects')).writeAsStringSync(buildRedirects());

  // Deferred JS part filenames (`main.client.dart.js_<n>.part.js`) are not
  // content-hashed, and part numbering shifts between builds. A returning
  // visitor holding a previous deploy's `main.client.dart.js` would import
  // parts that no longer exist ("Importing a module script failed"), so
  // everything must revalidate; only the version-stable Geist font files
  // are immutable. Local `tool/serve.mjs` already sends `no-store`.
  File(p.join(out.path, '_headers')).writeAsStringSync('''/*
  Cache-Control: no-cache
/fonts/*
  Cache-Control: public, max-age=31536000, immutable
''');

  // Jaspr internal build metadata that must not become public assets.
  final internalFiles = [
    File(p.join(out.path, '.build.manifest')),
    Directory(p.join(out.path, '.dart_tool')),
    Directory(p.join(out.path, 'packages')),
  ];
  for (final entity in internalFiles) {
    if (entity.existsSync()) entity.deleteSync(recursive: true);
  }
  // Retired live-demos assets must not linger from an older build tree.
  final retiredLiveDemos = Directory(p.join(out.path, 'live-demos'));
  if (retiredLiveDemos.existsSync()) retiredLiveDemos.deleteSync(recursive: true);
  stdout.writeln('[build] 3/4 finalized output (404.html, _redirects, cleaned internal artifacts)');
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
  requireFile('main.client.dart.js');
  requireFile('favicon.svg');
  if (!out.listSync().whereType<File>().any((file) => file.path.endsWith('.part.js'))) {
    throw StateError('Missing deferred client bundles');
  }
  requireFile('docs/examples/index.html');
  requireFile('llms.txt');
  requireFile('_redirects');
  requireFile('_headers');
  requireFile('404.html');
  requireFile('search-index.json');
  requireFile('sitemap.xml');

  final metaFile = File(p.join(website.path, '.native-demos', 'live_demo_meta.json'));
  if (!metaFile.existsSync()) {
    throw StateError('Build output missing .native-demos/live_demo_meta.json');
  }
  final meta = jsonDecode(metaFile.readAsStringSync()) as Map<String, Object?>;
  final nativeDemos = (meta['demos'] as Map<String, Object?>?)?.length ?? 0;
  if (nativeDemos == 0) {
    throw StateError('native demo metadata is empty');
  }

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
      if (rel == 'index.html' || rel.startsWith('examples/')) continue;
      docsCount++;
    }
  }
  if (docsCount != sidebarDocOrder.length) {
    throw StateError('Expected ${sidebarDocOrder.length} published doc pages, found $docsCount');
  }

  for (final removed in [
    p.join(out.path, '.build.manifest'),
    p.join(out.path, '.dart_tool'),
    p.join(out.path, 'packages'),
    p.join(out.path, 'live-demos'),
  ]) {
    if (FileSystemEntity.typeSync(removed) != FileSystemEntityType.notFound) {
      throw StateError('Retired/internal build artifact remained in output: $removed');
    }
  }

  final files = out.listSync(recursive: true).whereType<File>().length;
  stdout.writeln(
    '[build] 4/4 verified: home + $docsCount docs + ${entries.length} examples + gallery + llms.txt + _redirects + 404.html + search-index.json + sitemap.xml + $nativeDemos native demos, no live-demos assets ($files files)',
  );
}
