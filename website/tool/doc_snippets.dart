import 'dart:io';

import 'package:analyzer/dart/analysis/results.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:artisanal_docs/markdown/dart_fence_syntax.dart';
import 'package:artisanal_docs/server/live_demos.dart';
import 'package:path/path.dart' as p;

import 'demo_source.dart';

List<String> _walkDocsMarkdown(String dir, String docsRoot, [List<String>? files]) {
  final out = files ?? <String>[];
  final entries = Directory(dir).listSync()..sort((a, b) => p.basename(a.path).compareTo(p.basename(b.path)));
  for (final entity in entries) {
    final absolute = entity.path;
    if (entity is Directory) {
      // docs/examples/ is generated from examples.json, not hand-written docs.
      if (p.equals(absolute, p.join(docsRoot, 'examples'))) continue;
      _walkDocsMarkdown(absolute, docsRoot, out);
    } else if (entity is File && entity.path.endsWith('.md')) {
      out.add(absolute);
    }
  }
  return out..sort();
}

/// Marker category of a hostable documentation Dart fence.
enum DartFenceKind {
  /// `dart full`: a complete program with its own `main`.
  full,

  /// `dart runner`: a statement fragment wrapped into `_snippetMain`.
  runner,
}

class DocSnippet {
  DocSnippet({
    required this.id,
    required this.docPath,
    required this.docRelativePath,
    required this.fenceIndex,
    required this.fenceLine,
    required this.source,
    required this.kind,
    this.prelude = '',
  });

  final String id;
  final String docPath;
  final String docRelativePath;
  final int fenceIndex;
  final int fenceLine;
  final String source;
  final DartFenceKind kind;

  /// Declarations extracted from earlier snippets in the same document that
  /// this fragment references (for example `unifiedDiff` defined by the
  /// preceding diff example).
  final String prelude;

  bool get isRunner => kind == DartFenceKind.runner;
}

List<DocSnippet> _extractDartFences(String filePath, String docRelativePath) {
  final lines = File(filePath).readAsStringSync().split(RegExp(r'\r?\n'));
  final snippets = <DocSnippet>[];
  var fenceIndex = 0;
  var i = 0;
  while (i < lines.length) {
    final opening = DartFenceSyntax.openingFence.firstMatch(lines[i]);
    if (opening == null) {
      i += 1;
      continue;
    }
    final marker = opening.group(1)!;
    var close = i + 1;
    while (close < lines.length) {
      if (DartFenceSyntax.closes(lines[close], marker)) break;
      close += 1;
    }
    if (close >= lines.length) {
      throw FormatException('docs/$docRelativePath:${i + 1}: unterminated code fence');
    }
    final tokens = opening.group(2)!.trim().split(RegExp(r'\s+')).where((token) => token.isNotEmpty).toList();
    final isDart = tokens.isNotEmpty && tokens.first == 'dart';
    final isFull = isDart && tokens.skip(1).contains('full');
    final isRunner = isDart && !isFull && tokens.skip(1).contains('runner');
    if (isFull || isRunner) {
      final docSlug = snippetDocSlugForPagePath(docRelativePath);
      final id = DartFenceSyntax.snippetId(docSlug, fenceIndex);
      snippets.add(
        DocSnippet(
          id: id,
          docPath: 'docs/$docRelativePath',
          docRelativePath: docRelativePath,
          fenceIndex: fenceIndex,
          fenceLine: i + 1,
          source: lines.sublist(i + 1, close).join('\n'),
          kind: isFull ? DartFenceKind.full : DartFenceKind.runner,
        ),
      );
      fenceIndex += 1;
    }
    i = close + 1;
  }
  return _withSnippetPreludes(snippets);
}

Map<String, String> _snippetVariableDeclarations(
  CompilationUnit unit,
  String source,
) {
  final declarations = <String, String>{};
  for (final declaration in unit.declarations.whereType<TopLevelVariableDeclaration>()) {
    final text = source.substring(declaration.offset, declaration.end).trim();
    for (final variable in declaration.variables.variables) {
      final name = variable.name.lexeme;
      declarations[name] = text;
    }
  }
  return declarations;
}

String _snippetPrelude(
  CompilationUnit unit,
  String source,
  String? unifiedDiffDeclaration,
) {
  if (unifiedDiffDeclaration == null) return '';
  final own = _snippetVariableDeclarations(unit, source);
  // Fragments are statement lists parsed at top level, where analyzer
  // recovery drops ordinary expression statements; tokenize identifiers to
  // decide whether the fragment uses the shared diff text.
  final referenced = RegExp(
    r'[A-Za-z_$][A-Za-z0-9_$]*',
  ).allMatches(source).map((match) => match[0]!).toSet();
  final lines = <String>[];
  if (!own.containsKey('unifiedDiff') &&
      (referenced.contains('unifiedDiff') || referenced.contains('diffText'))) {
    lines.add(unifiedDiffDeclaration);
  }
  if (!own.containsKey('diffText') && referenced.contains('diffText')) {
    lines.add('final diffText = unifiedDiff;');
  }
  return lines.join('\n');
}

List<DocSnippet> _withSnippetPreludes(List<DocSnippet> snippets) {
  final resolved = <DocSnippet>[];
  String? unifiedDiffDeclaration;
  for (final snippet in snippets) {
    final unit = parseDemo(
      snippet.source,
      '${snippet.docPath}:${snippet.fenceLine}',
    );
    final own = _snippetVariableDeclarations(unit, snippet.source);
    final prelude = snippet.isRunner
        ? _snippetPrelude(unit, snippet.source, unifiedDiffDeclaration)
        : '';
    if (prelude.isEmpty) {
      resolved.add(snippet);
    } else {
      resolved.add(
        DocSnippet(
          id: snippet.id,
          docPath: snippet.docPath,
          docRelativePath: snippet.docRelativePath,
          fenceIndex: snippet.fenceIndex,
          fenceLine: snippet.fenceLine,
          source: snippet.source,
          kind: snippet.kind,
          prelude: prelude,
        ),
      );
    }
    if (own.containsKey('unifiedDiff')) {
      unifiedDiffDeclaration = own['unifiedDiff'];
    }
  }
  return resolved;
}

/// Shared by snippet validation and browser demo generation.
({List<DocSnippet> snippets, List<String> errors}) scanDocs(String docsDir) {
  final allSnippets = <DocSnippet>[];
  final errors = <String>[];
  if (Directory(docsDir).existsSync()) {
    for (final filePath in _walkDocsMarkdown(docsDir, docsDir)) {
      final docRelativePath = p.relative(filePath, from: docsDir).replaceAll('\\', '/');
      try {
        allSnippets.addAll(_extractDartFences(filePath, docRelativePath));
      } on FormatException catch (error) {
        errors.add(error.message);
      }
    }
  }
  return (snippets: allSnippets, errors: errors);
}

/// Wrapped form of a `dart runner` fragment, ready to compile as a library.
class WrappedRunnerSnippet {
  const WrappedRunnerSnippet({required this.source, required this.lineOffset});

  /// Wrapped Dart library source.
  final String source;

  /// Lines added before the fragment's original first line, used to map
  /// analyzer diagnostics back to documentation lines.
  final int lineOffset;
}

WrappedRunnerSnippet wrapRunnerSnippet(DocSnippet snippet) =>
    wrapRunnerSource(
      snippet.source,
      '${snippet.docPath}:${snippet.fenceLine}',
      prelude: snippet.prelude,
    );

/// Wraps a `dart runner` fragment as a self-contained library.
///
/// Top-level classes and functions and any import/export directives are hoisted
/// out of the statement list; the remaining statements run inside
/// `Future<void> _snippetMain() async { ... }`. An artisanal import and a
/// `console` binding are added only when the fragment does not supply them.
WrappedRunnerSnippet wrapRunnerSource(
  String source,
  String path, {
  String prelude = '',
}) {
  final parsed = parseDemoResult(source, path);
  final unit = parsed.unit;
  final removedSpans = <({int start, int end})>[];
  final directives = <String>[];
  var hasArtisanalImport = false;
  for (final directive in unit.directives) {
    directives.add(source.substring(directive.offset, directive.end).trim());
    removedSpans.add((start: directive.offset, end: directive.end));
    if (directive is UriBasedDirective) {
      final uri = directive.uri.stringValue;
      if (uri != null && uri == 'package:artisanal/artisanal.dart') {
        hasArtisanalImport = true;
      }
    }
    if (directive is NamespaceDirective) {
      for (final configuration in directive.configurations) {
        final uri = configuration.uri.stringValue;
        if (uri != null && uri == 'package:artisanal/artisanal.dart') {
          hasArtisanalImport = true;
        }
      }
    }
  }
  final declarations = <String>[];
  for (final declaration in unit.declarations) {
    if (!_isHoistedDeclaration(parsed, declaration, source)) continue;
    declarations.add(source.substring(declaration.offset, declaration.end).trim());
    removedSpans.add((start: declaration.offset, end: declaration.end));
  }
  final bodyText = _blankSpans(source, removedSpans);
  final bodyUnit = parseDemo('Future<void> _snippetMain() async {\n$bodyText\n}', '$path#body');
  final bodyFunction = bodyUnit.functionNamed('_snippetMain');
  var declaresConsole = false;
  final functionBody = bodyFunction?.functionExpression.body;
  if (functionBody is BlockFunctionBody) {
    for (final statement in functionBody.block.statements) {
      if (statement is! VariableDeclarationStatement) continue;
      for (final variable in statement.variables.variables) {
        if (variable.name.lexeme == 'console') declaresConsole = true;
      }
    }
  }
  final header = StringBuffer();
  for (final directive in directives) {
    header.writeln(directive);
  }
  if (!hasArtisanalImport) {
    header.writeln("import 'package:artisanal/artisanal.dart';");
  }
  if (directives.isNotEmpty || !hasArtisanalImport) header.writeln();
  // The generated `console` binding must be a local of `_snippetMain`,
  // never a file-scope variable: `Console` captures its backend when
  // constructed, and the snippet host installs a fresh playback backend
  // per run — a global would keep writing to the first run's dead backend
  // after a restart. It is emitted as the body's first statement below.
  for (final declaration in declarations) {
    header.writeln(declaration);
    header.writeln();
  }
  if (prelude.trim().isNotEmpty) {
    header.writeln(prelude.trim());
    header.writeln();
  }
  header.writeln('Future<void> _snippetMain() async {');
  final headerText = header.toString();
  final lineOffset = '\n'.allMatches(headerText).length;
  final wrapped = StringBuffer(headerText);
  if (!declaresConsole) {
    wrapped.writeln('final console = Console();');
  }
  wrapped
    ..write(bodyText)
    ..write('\n}\n');
  return WrappedRunnerSnippet(source: wrapped.toString(), lineOffset: lineOffset);
}

bool _isHoistedDeclaration(ParseStringResult parsed, CompilationUnitMember declaration, String source) {
  if (declaration is ClassDeclaration) return true;
  if (declaration is! FunctionDeclaration) return false;
  if (declaration.name.lexeme.isEmpty) return false;
  final span = source.substring(declaration.offset, declaration.end);
  final body = declaration.functionExpression.body;
  final hasBody = switch (body) {
    BlockFunctionBody() => span.contains('{'),
    ExpressionFunctionBody() => span.contains('=>'),
    _ => false,
  };
  if (!hasBody) return false;
  return !parsed.errors.any((error) => error.offset >= declaration.offset && error.offset < declaration.end);
}

String _blankSpans(String source, List<({int start, int end})> spans) {
  spans.sort((a, b) => a.start.compareTo(b.start));
  final buffer = StringBuffer();
  var cursor = 0;
  for (final span in spans) {
    if (span.end <= cursor || span.end > source.length) continue;
    final start = span.start < cursor ? cursor : span.start;
    buffer.write(source.substring(cursor, start));
    buffer.write(source.substring(start, span.end).replaceAll(RegExp(r'[^\r\n]'), ' '));
    cursor = span.end;
  }
  buffer.write(source.substring(cursor));
  return buffer.toString();
}
