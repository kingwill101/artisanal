import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:artisanal_docs/server/repo_files.dart';

/// Checks that documentation snippets marked as complete programs still compile.
///
/// Marker convention: a fenced code block whose info string starts with `dart`
/// and also contains the exact whitespace-separated token `full`, e.g.
///
/// ```dart full
/// void main() {}
/// ```
///
/// Port of the old `website/scripts/check-snippets.mjs`:
/// 1. Walk docs/**/*.md (excluding docs/examples/), extract every `dart full`
///    block and remember its doc line number.
/// 2. Write the blocks to pkgs/artisanal/example/_snippet_check/ as temporary
///    Dart files so the workspace package resolution applies.
/// 3. Run one `dart analyze --format=machine` over that temporary directory.
/// 4. Map ERROR diagnostics back to docs file:line and delete the temporary
///    directory in a finally block.
Future<void> main() async {
  final repoRoot = repoRootDir().absolute.path;
  final docsDir = repoDocsDir().absolute.path;
  final tempDir = p.join(repoRoot, 'pkgs', 'artisanal', 'example', '_snippet_check');
  if (!Directory(docsDir).existsSync()) {
    stderr.writeln('[check-snippets] docs directory not found: $docsDir');
    exitCode = 1;
    return;
  }

  final allSnippets = <_Snippet>[];
  final fenceErrors = <String>[];
  final docFiles = _walkMarkdown(docsDir, docsRoot: docsDir);
  for (final file in docFiles) {
    final relPath = p.relative(file.path, from: repoRoot).replaceAll('\\', '/');
    final result = _extractSnippets(file, relPath);
    allSnippets.addAll(result.snippets);
    fenceErrors.addAll(result.fenceErrors);
  }

  final temp = Directory(tempDir);
  if (temp.existsSync()) temp.deleteSync(recursive: true);
  temp.createSync(recursive: true);
  try {
    final snippetByFile = <String, _Snippet>{};
    for (var i = 0; i < allSnippets.length; i++) {
      final snippet = allSnippets[i];
      final safeName = snippet.relPath.replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_');
      final fileName = 's${(i + 1).toString().padLeft(3, '0')}_${safeName}_${snippet.fenceLine}.dart';
      File(p.join(tempDir, fileName)).writeAsStringSync('${snippet.source}\n');
      snippetByFile[fileName] = snippet;
    }

    for (final error in fenceErrors) {
      stderr.writeln('[check-snippets] $error');
    }

    if (allSnippets.isEmpty) {
      stdout.writeln('[check-snippets] no marked snippets found');
      if (fenceErrors.isNotEmpty) exitCode = 1;
      return;
    }

    final analyzeTarget = p.relative(tempDir, from: repoRoot).replaceAll('\\', '/');
    final result = await Process.run(
      'dart',
      ['analyze', '--format=machine', analyzeTarget],
      workingDirectory: repoRoot,
      runInShell: false,
    );
    final output = '${result.stdout ?? ''}\n${result.stderr ?? ''}';
    final parsed = _parseAnalyzerOutput(output, snippetByFile);
    final errors = parsed.errors;
    errors.sort((a, b) {
      final byPath = a.relPath.compareTo(b.relPath);
      if (byPath != 0) return byPath;
      final byLine = a.line.compareTo(b.line);
      return byLine != 0 ? byLine : a.column.compareTo(b.column);
    });

    if (errors.isNotEmpty) {
      for (final error in errors) {
        stderr.writeln('${error.relPath}:${error.line}:${error.column} [${error.code}] ${error.message}');
      }
      stderr.writeln('[check-snippets] ${errors.length} error(s) in marked snippets');
      exitCode = 1;
    } else {
      stdout.writeln('[check-snippets] ${allSnippets.length} marked snippet(s) compiled');
      if (fenceErrors.isNotEmpty) exitCode = 1;
    }

    final totalNotes = parsed.warnings + parsed.infos;
    if (totalNotes > 0) {
      stdout.writeln('[check-snippets] ignored ${parsed.warnings} warning(s) and ${parsed.infos} info diagnostic(s)');
    }
  } finally {
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  }
}

List<File> _walkMarkdown(String dir, {required String docsRoot}) {
  final entries = Directory(dir).listSync()..sort((a, b) => a.path.compareTo(b.path));
  final files = <File>[];
  for (final entity in entries) {
    if (entity is Directory) {
      // docs/examples/ is generated from examples.json and is not hand-written docs.
      if (p.equals(entity.path, p.join(docsRoot, 'examples'))) continue;
      files.addAll(_walkMarkdown(entity.path, docsRoot: docsRoot));
    } else if (entity is File && entity.path.endsWith('.md')) {
      files.add(entity);
    }
  }
  return files..sort((a, b) => a.path.compareTo(b.path));
}

RegExpMatch? _openingFence(String line) => RegExp(r'^ {0,3}(`{3,})(.*)$').firstMatch(line);

bool _isClosingFence(String line, String fence) {
  final match = RegExp(r'^ {0,3}(`{3,})\s*$').firstMatch(line);
  return match != null && match.group(1)!.length >= fence.length;
}

({List<_Snippet> snippets, List<String> fenceErrors}) _extractSnippets(File file, String relPath) {
  final lines = file.readAsStringSync().split(RegExp(r'\r?\n'));
  final snippets = <_Snippet>[];
  final fenceErrors = <String>[];
  var i = 0;
  while (i < lines.length) {
    final fence = _openingFence(lines[i]);
    if (fence == null) {
      i += 1;
      continue;
    }
    final marker = fence.group(1)!;
    final info = fence.group(2)!.trim();
    var close = i + 1;
    while (close < lines.length && !_isClosingFence(lines[close], marker)) {
      close += 1;
    }
    if (close >= lines.length) {
      fenceErrors.add('$relPath:${i + 1}: unterminated code fence');
      break;
    }
    final tokens = info.split(RegExp(r'\s+')).where((token) => token.isNotEmpty).toList();
    final isDart = tokens.isNotEmpty && tokens.first == 'dart';
    final marked = isDart && tokens.skip(1).contains('full');
    if (marked) {
      snippets.add(
        _Snippet(
          relPath: relPath,
          fenceLine: i + 1,
          contentStartLine: i + 2,
          source: lines.sublist(i + 1, close).join('\n'),
        ),
      );
    }
    i = close + 1;
  }
  return (snippets: snippets, fenceErrors: fenceErrors);
}

({List<_Diagnostic> errors, int warnings, int infos}) _parseAnalyzerOutput(
  String output,
  Map<String, _Snippet> snippetByFile,
) {
  final errors = <_Diagnostic>[];
  var warnings = 0;
  var infos = 0;
  for (final rawLine in output.split(RegExp(r'\r?\n'))) {
    final parts = rawLine.split('|');
    if (parts.length < 8) continue;
    final severity = parts[0];
    final type = parts[1];
    final code = parts[2];
    final file = parts[3];
    final lineNumber = int.tryParse(parts[4]);
    final column = int.tryParse(parts[5]);
    final message = parts.sublist(7).join('|');
    if (severity == 'WARNING') {
      warnings++;
      continue;
    }
    if (severity == 'INFO') {
      infos++;
      continue;
    }
    if (severity != 'ERROR' || lineNumber == null || column == null) continue;
    final base = p.basename(file);
    final snippet = snippetByFile[base];
    if (snippet == null) continue;
    errors.add(
      _Diagnostic(
        relPath: snippet.relPath,
        line: snippet.contentStartLine + lineNumber - 1,
        column: column,
        code: code,
        type: type,
        message: message,
      ),
    );
  }
  return (errors: errors, warnings: warnings, infos: infos);
}

class _Snippet {
  _Snippet({
    required this.relPath,
    required this.fenceLine,
    required this.contentStartLine,
    required this.source,
  });
  final String relPath;
  final int fenceLine;
  final int contentStartLine;
  final String source;
}

class _Diagnostic {
  _Diagnostic({
    required this.relPath,
    required this.line,
    required this.column,
    required this.code,
    required this.type,
    required this.message,
  });
  final String relPath;
  final int line;
  final int column;
  final String code;
  final String type;
  final String message;
}
