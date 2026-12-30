import 'dart:io';

import 'document.dart';

void main(List<String> args) {
  const usage =
      'dart run fixtures/generate.dart [line-count ...] (default 18000000)';
  if (args.contains('--help') || args.contains('-h')) {
    stdout.writeln(usage);
    return;
  }
  final counts = <int>{};
  for (final arg in args) {
    final count = int.tryParse(arg, radix: 10);
    if (count == null || count < 2) {
      stderr.writeln('Expected a line count of at least 2. Usage: $usage');
      exitCode = 64;
      return;
    }
    counts.add(count);
  }
  if (counts.isEmpty) counts.add(18000000);
  for (final lines in counts) {
    final file = File.fromUri(
      Platform.script.resolve('generated/document-$lines.txt'),
    );
    try {
      writeDocumentFixture(file, lines);
      stdout.writeln('${file.path} ($lines lines, ${file.lengthSync()} bytes)');
    } on FileSystemException catch (error) {
      stderr.writeln(error);
      exitCode = 1;
    }
  }
}
