import 'dart:convert';
import 'dart:io';

import 'package:artisanal_docs/markdown/dart_fence_syntax.dart';
import 'package:markdown/markdown.dart' as md;

import 'demo_source.dart';
import 'doc_snippets.dart';

/// Compare generated ids and source with the actual Markdown renderer.
void main() {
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
    final rendered = md.Document(
      blockSyntaxes: [DartFenceSyntax(docSlug: 'mixed_case')],
    ).parseLines(markdown.split('\n')).whereType<md.Element>().where((node) => node.tag == 'FullSnippet').toList();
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
