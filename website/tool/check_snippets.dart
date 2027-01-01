import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:artisanal_docs/server/repo_files.dart';

import 'doc_snippets.dart';

/// Checks that documentation snippets marked as complete programs or runner
/// fragments still compile.
///
/// Marker convention: a fenced code block whose info string starts with `dart`
/// and also contains the exact whitespace-separated token `full` or `runner`:
///
/// ```dart full
/// void main() {}
/// ```
///
/// ```dart runner
/// console.info('fragment');
/// ```
///
/// `full` snippets compile verbatim; `runner` fragments compile through the
/// shared wrapper from `doc_snippets.dart` (the same wrapper the browser demo
/// generator compiles).
///
/// 1. Walk docs/**/*.md (excluding docs/examples/), extract every marked block
///    and remember its doc line number.
/// 2. Write the (wrapped) blocks to pkgs/artisanal/example/_snippet_check/ as
///    temporary Dart files so the workspace package resolution applies.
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

  final (snippets: allSnippets, errors: fenceErrors) = scanDocs(docsDir);
  final temp = Directory(tempDir);
  if (temp.existsSync()) temp.deleteSync(recursive: true);
  temp.createSync(recursive: true);
  try {
    final snippetByFile = <String, _CheckedSnippet>{};
    for (var i = 0; i < allSnippets.length; i++) {
      final snippet = allSnippets[i];
      final safeName = snippet.docPath.replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_');
      final fileName = 's${(i + 1).toString().padLeft(3, '0')}_${safeName}_${snippet.fenceLine}.dart';
      final wrapped = snippet.isRunner
          ? wrapRunnerSnippet(snippet)
          : WrappedRunnerSnippet(source: snippet.source, lineOffset: 0);
      File(p.join(tempDir, fileName)).writeAsStringSync('${wrapped.source}\n');
      snippetByFile[fileName] = _CheckedSnippet(snippet: snippet, lineOffset: wrapped.lineOffset);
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
    if ((result.exitCode != 0 && parsed.errors.isEmpty && parsed.warnings == 0 && parsed.infos == 0) ||
        (result.exitCode >= 3 && parsed.errors.isEmpty)) {
      throw StateError('Analyzer failed without mapped snippet diagnostics: $output');
    }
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

class _CheckedSnippet {
  const _CheckedSnippet({required this.snippet, required this.lineOffset});

  final DocSnippet snippet;
  final int lineOffset;
}

({List<_Diagnostic> errors, int warnings, int infos}) _parseAnalyzerOutput(
  String output,
  Map<String, _CheckedSnippet> snippetByFile,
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
    final checked = snippetByFile[base];
    if (checked == null) continue;
    final snippet = checked.snippet;
    errors.add(
      _Diagnostic(
        relPath: snippet.docPath,
        line: snippet.fenceLine + lineNumber - checked.lineOffset,
        column: column,
        code: code,
        type: type,
        message: message,
      ),
    );
  }
  return (errors: errors, warnings: warnings, infos: infos);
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
