import 'dart:convert';
import 'dart:io';

/// Shared by the in-memory scaling probe and the on-disk fixture generator.
const fixtureRow = 'abcdefghijklmnopqrstuvwxyz012345';

/// Writes LF-separated ASCII rows without a trailing newline.
/// Existing files are never overwritten.
void writeDocumentFixture(File file, int lines) {
  if (lines < 2) {
    throw ArgumentError.value(lines, 'lines', 'Expected at least 2');
  }
  const batch = 8192;
  final block = ascii.encode('\n$fixtureRow' * batch);
  file.createSync(recursive: true, exclusive: true);
  try {
    final out = file.openSync(mode: FileMode.write);
    try {
      out.writeFromSync(ascii.encode(fixtureRow));
      var remaining = lines - 1;
      while (remaining >= batch) {
        out.writeFromSync(block);
        remaining -= batch;
      }
      out.writeFromSync(block, 0, remaining * (fixtureRow.length + 1));
    } finally {
      out.closeSync();
    }
  } on FileSystemException {
    if (file.existsSync()) file.deleteSync();
    rethrow;
  }
}
