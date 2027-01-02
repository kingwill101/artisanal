import 'dart:convert';
import 'dart:io';

import 'package:artisanal_docs/markdown/dart_fence_syntax.dart';
import 'package:artisanal_docs/server/repo_files.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:path/path.dart' as p;

import 'src/demo_source.dart';
import 'src/doc_snippets.dart';

/// Analyze the same programs used by the demo generator.
Future<void> main() async {
  _checkSnippetSyntax();
  final repoRoot = websiteDir().absolute.path;
  final docsDir = repoDocsDir().absolute.path;
  if (!Directory(docsDir).existsSync()) {
    stderr.writeln('[check-snippets] docs directory not found: $docsDir');
    exitCode = 1;
    return;
  }

  final (snippets: allSnippets, errors: fenceErrors) = scanDocs(docsDir);
  final temp = Directory(repoRoot).createTempSync('snippet_check_');
  final tempDir = temp.path;
  try {
    final snippetByFile = <String, _CheckedSnippet>{};
    for (var i = 0; i < allSnippets.length; i++) {
      final snippet = allSnippets[i];
      if (snippet.fence.file != null) continue;
      final safeName = snippet.docPath.replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_');
      final fileName = 's${(i + 1).toString().padLeft(3, '0')}_${safeName}_${snippet.fenceLine}.dart';
      final wrapped = snippet.isRunner ? wrapRunnerSnippet(snippet) : (source: snippet.source, lineOffset: 0);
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

/// Compare generated ids and source with the actual Markdown renderer.
void _checkSnippetSyntax() {
  _checkDemoSyntax();
  const markdown = '''
~~~~dart run main
// first
~~~
~~~~

```dart
// fragment
```

```dart run main
// second
```

```dart run
console.info('wrapped');
```
''';
  final dir = Directory.systemTemp.createTempSync('snippet-smoke-');
  try {
    final file = File('${dir.path}/mixed-case.md')..writeAsStringSync(markdown);
    final result = scanDocs(dir.path);
    final rendered = docsMarkdown('docs/mixed-case.md')
        .parse(markdown)
        .whereType<md.Element>()
        .where((node) => node.tag == 'DartSnippet')
        .toList();
    if (result.errors.isNotEmpty || result.snippets.length != 3 || rendered.length != 3) {
      throw StateError('Expected two full snippets and one runner snippet: ${result.errors}');
    }
    if (!result.snippets[2].isRunner) {
      throw StateError('Third marked fence should be a runner fragment');
    }
    for (final (index, snippet) in result.snippets.indexed) {
      final attrs = rendered[index].attributes;
      if (!snippet.id.startsWith('snippet_mixed_case_') ||
          attrs['data-snippet-id'] != snippet.id ||
          utf8.decode(base64Url.decode(attrs['data-source']!)) != snippet.source) {
        throw StateError('Snippet mismatch at ${snippet.fenceLine}');
      }
    }
    final wrapped = wrapRunnerSnippet(result.snippets.last);
    if (!wrapped.source.contains('final console = Console();') || wrapped.lineOffset <= 0) {
      throw StateError('Missing local console binding');
    }
    const embed = '<Example src="example.dart" model="Counter" />';
    file.writeAsStringSync(embed);
    final example = scanDocs(dir.path).snippets.single;
    final node = docsMarkdown('docs/mixed-case.md').parse(embed).single as md.Element;
    if (node.tag != 'DartSnippet' ||
        node.attributes['src'] != 'example.dart' ||
        node.attributes['data-snippet-id'] != example.id ||
        example.fence.mode != 'model=Counter') {
      throw StateError('File embed does not match the generated preview');
    }
    file.writeAsStringSync('~~~dart run main\n```');
    if (scanDocs(dir.path).errors.isEmpty) throw StateError('Accepted mismatched closing fence');
  } finally {
    dir.deleteSync(recursive: true);
  }
}

void _checkDemoSyntax() {
  const source = r"""
import 'stub.dart' if (dart.library.js_interop) 'web.dart';
// class Fake implements Model {}
class Demo implements tui.Model {
  const Demo({this.label = 'runApp(Fake())'});
  final String label;
  Demo.named({required this.label});
  static Demo initial() => const Demo();
  void main() {}
}
void main(List<String> args) {
  print('runProgram(Fake())');
  print('${console.ask("name")}');
  runProgram<Demo>(const Demo());
}
""";
  final unit = parseDemo(source, 'example.dart');
  final model = unit.classNamed('Demo')!;
  if (unit.sourceUris.join(',') != 'stub.dart,web.dart' ||
      unit.classNamed('Fake') != null ||
      mainArguments(unit.functionNamed('main')!) != '(<String>[])' ||
      !model.isModel ||
      !model.canCreate(null) ||
      model.canCreate('named') ||
      !model.canCreate('initial')) {
    throw StateError('Incorrect demo syntax classification');
  }
}
