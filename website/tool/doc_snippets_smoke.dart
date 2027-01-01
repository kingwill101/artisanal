import 'dart:convert';
import 'dart:io';

import 'package:artisanal_docs/markdown/dart_fence_syntax.dart';
import 'package:markdown/markdown.dart' as md;

import 'demo_source.dart';
import 'doc_snippets.dart';

/// Compare generated ids and source with the actual Markdown renderer.
void main() {
  _checkDemoSyntax();
  _checkRunnerWrapping();
  const markdown = '''
~~~~dart full
// first
~~~
~~~~

```dart
// fragment
```

```dart full
// second
```

```dart runner
console.info('wrapped');
```
''';
  final dir = Directory.systemTemp.createTempSync('snippet-smoke-');
  try {
    final file = File('${dir.path}/mixed-case.md')..writeAsStringSync(markdown);
    final result = scanDocs(dir.path);
    final rendered = md.Document(
      blockSyntaxes: [DartFenceSyntax(docSlug: 'mixed_case')],
    ).parseLines(markdown.split('\n')).whereType<md.Element>().where((node) => node.tag == 'FullSnippet').toList();
    if (result.errors.isNotEmpty || result.snippets.length != 3 || rendered.length != 3) {
      throw StateError('Expected two full snippets and one runner snippet: ${result.errors}');
    }
    if (result.snippets[2].kind != DartFenceKind.runner) {
      throw StateError('Third marked fence should be a runner fragment');
    }
    for (final (index, snippet) in result.snippets.indexed) {
      final attrs = rendered[index].attributes;
      if (snippet.id != 'snippet_mixed_case_$index' ||
          attrs['data-snippet-id'] != snippet.id ||
          utf8.decode(base64Url.decode(attrs['data-source']!)) != snippet.source) {
        throw StateError('Snippet mismatch at ${snippet.fenceLine}');
      }
    }
    file.writeAsStringSync('~~~dart full\n```');
    if (scanDocs(dir.path).errors.isEmpty) throw StateError('Accepted mismatched closing fence');
  } finally {
    dir.deleteSync(recursive: true);
  }
}

void _checkRunnerWrapping() {
  const sharedDoc = """
```dart runner
final unifiedDiff = '''
+ added
''';
```

```dart runner
console.diff(unifiedDiff);
```

```dart runner
console.diff(diffText);
```
""";
  final sharedDir = Directory.systemTemp.createTempSync('snippet-prelude-');
  try {
    File('${sharedDir.path}/shared.md').writeAsStringSync(sharedDoc);
    final scanned = scanDocs(sharedDir.path);
    if (scanned.errors.isNotEmpty || scanned.snippets.length != 3) {
      throw StateError('Expected three marked snippets: ${scanned.errors}');
    }
    if (scanned.snippets[0].prelude.isNotEmpty ||
        !scanned.snippets[1].prelude.contains('unifiedDiff') ||
        !scanned.snippets[2].prelude.contains('final diffText = unifiedDiff;')) {
      throw StateError(
        'Shared snippet preludes not resolved: ${scanned.snippets.map((s) => s.prelude).toList()}',
      );
    }
    final wrapped = wrapRunnerSnippet(scanned.snippets[2]);
    if (!wrapped.source.contains('final unifiedDiff =') ||
        !wrapped.source.contains('final diffText = unifiedDiff;') ||
        wrapped.source.indexOf('final unifiedDiff =') >
            wrapped.source.indexOf('Future<void> _snippetMain() async {')) {
      throw StateError('Runner wrapper did not inject shared prelude:\n${wrapped.source}');
    }
  } finally {
    sharedDir.deleteSync(recursive: true);
  }

  final withHoist = wrapRunnerSource('''
class Helper {
  void run() {}
}

String label() => 'ok';

console.info(label());
''', 'fragment.dart');
  final mainIndex = withHoist.source.indexOf('Future<void> _snippetMain() async {');
  if (!withHoist.source.contains("import 'package:artisanal/artisanal.dart';") ||
      !withHoist.source.contains('final console = Console();') ||
      mainIndex < 0 ||
      !withHoist.source.contains('class Helper') ||
      !withHoist.source.contains('String label() =>') ||
      withHoist.source.indexOf('class Helper') > mainIndex ||
      withHoist.source.indexOf('String label() =>') > mainIndex ||
      withHoist.source.indexOf('console.info(label());') < mainIndex ||
      withHoist.lineOffset <= 0) {
    throw StateError('Runner wrapping did not hoist declarations or add prelude:\n${withHoist.source}');
  }
  final ownConsole = wrapRunnerSource('''
final console = Console(interactive: false);
console.info('x');
''', 'console.dart');
  if (ownConsole.source.contains('final console = Console();')) {
    throw StateError('Runner wrapping added duplicate console prelude:\n${ownConsole.source}');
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
  final facts = SnippetCalls();
  unit.accept(facts);
  final model = unit.classNamed('Demo')!;
  final call = modelCall(facts.runs.single);
  if (unit.sourceUris.join(',') != 'stub.dart,web.dart' ||
      unit.classNamed('Fake') != null ||
      mainArguments(unit.functionNamed('main')!) != '(<String>[])' ||
      !model.isModel ||
      !model.canCreate(null) ||
      model.canCreate('named') ||
      !model.canCreate('initial') ||
      call?.name != 'Demo' ||
      call?.hasArguments != false ||
      !facts.usesPrompts) {
    throw StateError('Incorrect demo syntax classification');
  }
}
