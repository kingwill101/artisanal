/// Generates `lib/src/unicode/unicode_tables.dart` from the checked-in
/// Unicode 17.0.0 property snapshot.
///
/// Run from `pkgs/ultraviolet`:
/// ```sh
/// dart run tool/generate_unicode_tables.dart
/// ```
/// Pass `--check` to verify that the checked-in generated file is up to date
/// without rewriting it.
///
/// The snapshot records its offline provenance (Python 3.15.3 `unicodedata`
/// for East_Asian_Width/General_Category and Ruby 4.0.10 regex properties for
/// Emoji/Emoji_Presentation/Extended_Pictographic, both Unicode 17.0.0).
/// Output is deterministic: spans are sorted, merged and emitted with fixed
/// uppercase hex formatting.
library;

import 'dart:io';

const _snapshotRelativePath = 'tool/data/unicode_17.0.0_properties.txt';
const _outputRelativePath = 'lib/src/unicode/unicode_tables.dart';

const _requiredSections = <String>[
  'wide',
  'zero_width',
  'ambiguous',
  'emoji',
  'emoji_presentation',
  'pictographic',
];

void main(List<String> args) {
  final check = args.contains('--check');
  final unknown = args.where((arg) => arg != '--check').toList();
  if (unknown.isNotEmpty) {
    stderr.writeln('Unknown arguments: ${unknown.join(' ')}');
    stderr.writeln(
      'Usage: dart run tool/generate_unicode_tables.dart [--check]',
    );
    exitCode = 64;
    return;
  }

  final root = _findPackageRoot();
  final snapshotFile = File('${root.path}/$_snapshotRelativePath');
  if (!snapshotFile.existsSync()) {
    stderr.writeln('Missing Unicode snapshot: ${snapshotFile.path}');
    exitCode = 66;
    return;
  }

  final snapshot = _parseSnapshot(snapshotFile.readAsStringSync());
  final generated = _renderTables(snapshot);
  final outputFile = File('${root.path}/$_outputRelativePath');

  if (check) {
    final current = outputFile.existsSync()
        ? outputFile.readAsStringSync()
        : null;
    if (current == generated) {
      stdout.writeln('${outputFile.path} is up to date.');
      return;
    }
    stderr.writeln(
      '${outputFile.path} is out of date; run '
      'dart run tool/generate_unicode_tables.dart',
    );
    exitCode = 1;
    return;
  }

  outputFile.parent.createSync(recursive: true);
  final changed =
      !outputFile.existsSync() || outputFile.readAsStringSync() != generated;
  if (changed) outputFile.writeAsStringSync(generated);
  stdout.writeln(
    '${changed ? 'Wrote' : 'Unchanged'} ${outputFile.path} '
    '(Unicode ${snapshot.version}).',
  );
}

Directory _findPackageRoot() {
  final candidates = <Directory>[];
  if (Platform.script.scheme == 'file') {
    candidates.addAll(_ancestors(File.fromUri(Platform.script).parent));
  }
  candidates.addAll(_ancestors(Directory.current));

  for (final dir in candidates) {
    final hasPackage = File('${dir.path}/pubspec.yaml').existsSync();
    final hasSnapshot = File('${dir.path}/$_snapshotRelativePath').existsSync();
    final hasWidth = File('${dir.path}/lib/src/unicode/width.dart')
        .existsSync();
    if (hasPackage && hasSnapshot && hasWidth) return dir;
  }
  throw StateError(
    'Could not locate pkgs/ultraviolet package root from '
    '${Directory.current.path}. Run from pkgs/ultraviolet or the repository root.',
  );
}

Iterable<Directory> _ancestors(Directory start) sync* {
  var dir = start.absolute;
  while (true) {
    yield dir;
    final parent = dir.parent;
    if (parent.path == dir.path) return;
    dir = parent;
  }
}

final class _Snapshot {
  const _Snapshot({
    required this.version,
    required this.note,
    required this.sections,
  });

  final String version;
  final String? note;
  final Map<String, List<_Span>> sections;
}

final class _Span implements Comparable<_Span> {
  const _Span(this.start, this.end);

  final int start;
  final int end;

  @override
  int compareTo(_Span other) {
    final byStart = start.compareTo(other.start);
    return byStart != 0 ? byStart : end.compareTo(other.end);
  }
}

_Snapshot _parseSnapshot(String contents) {
  String? version;
  String? note;
  final sections = <String, List<_Span>>{};
  List<_Span>? current;
  final lines = contents.split('\n');

  for (var index = 0; index < lines.length; index++) {
    final lineNumber = index + 1;
    final rawLine = lines[index].trim();
    if (rawLine.isEmpty) continue;
    if (rawLine.startsWith('# Unicode version:')) {
      version = rawLine.substring('# Unicode version:'.length).trim();
      continue;
    }
    if (rawLine.startsWith('# Properties note:')) {
      note = rawLine.substring('# Properties note:'.length).trim();
      continue;
    }
    if (rawLine.startsWith('#')) continue;
    if (rawLine.startsWith('[') && rawLine.endsWith(']')) {
      final name = rawLine.substring(1, rawLine.length - 1).trim();
      if (!_requiredSections.contains(name)) {
        throw FormatException('Unknown section "$name" at line $lineNumber');
      }
      if (sections.containsKey(name)) {
        throw FormatException('Duplicate section "$name" at line $lineNumber');
      }
      current = <_Span>[];
      sections[name] = current;
      continue;
    }
    if (current == null) {
      throw FormatException('Data before section header at line $lineNumber');
    }
    final match = RegExp(r'^0x([0-9A-Fa-f]+)\.\.0x([0-9A-Fa-f]+)$')
        .firstMatch(rawLine);
    if (match == null) {
      throw FormatException('Bad span "$rawLine" at line $lineNumber');
    }
    final start = int.parse(match.group(1)!, radix: 16);
    final end = int.parse(match.group(2)!, radix: 16);
    if (start > end || end > 0x10FFFF) {
      throw FormatException('Invalid span "$rawLine" at line $lineNumber');
    }
    if (start <= 0xDFFF && end >= 0xD800) {
      throw FormatException('Surrogate span "$rawLine" at line $lineNumber');
    }
    current.add(_Span(start, end));
  }

  if (version == null || version.isEmpty) {
    throw const FormatException('Snapshot is missing "# Unicode version:"');
  }
  for (final name in _requiredSections) {
    if (!sections.containsKey(name)) {
      throw FormatException('Snapshot is missing section [$name]');
    }
  }
  return _Snapshot(version: version, note: note, sections: sections);
}

String _renderTables(_Snapshot snapshot) {
  final wide = _merge(snapshot.sections['wide']!);
  final zeroWidth = _merge(snapshot.sections['zero_width']!);
  final ambiguous = _merge(snapshot.sections['ambiguous']!);
  final emoji = _merge(
    _withCompatibilityEmojiBase(
      _removeKeycapBaseRanges(snapshot.sections['emoji']!),
    ),
  );
  final emojiPresentation = _merge(snapshot.sections['emoji_presentation']!);
  final pictographic = _merge(snapshot.sections['pictographic']!);

  final buffer = StringBuffer()
    ..writeln('// GENERATED FILE - DO NOT EDIT.')
    ..writeln('//')
    ..writeln('// Generated by tool/generate_unicode_tables.dart from')
    ..writeln('// tool/data/unicode_17.0.0_properties.txt.')
    ..writeln('// Unicode version: ${snapshot.version}.')
    ..writeln('//')
    ..writeln(
      '// ${snapshot.note ?? 'Source properties are pinned in the snapshot.'}',
    )
    ..writeln('//')
    ..writeln('// Regenerate from pkgs/ultraviolet:')
    ..writeln('//   dart run tool/generate_unicode_tables.dart')
    ..writeln('//')
    ..writeln(
      '// Tables are sorted, merged inclusive code point spans stored as',
    )
    ..writeln(
      '// flat (start, end) pairs, matching the runtime helpers in width.dart.',
    )
    ..writeln('// dart format off')
    ..writeln('library;')
    ..writeln();

  _writeTable(
    buffer,
    'wideRanges',
    'East_Asian_Width=W/F spans (Unicode ${snapshot.version}).',
    wide,
  );
  _writeTable(
    buffer,
    'zeroWidthRanges',
    'General_Category Mn/Me/Cf spans plus Hangul Jamo V/T ranges.',
    zeroWidth,
  );
  _writeTable(
    buffer,
    'ambiguousRanges',
    'East_Asian_Width=A spans for assigned non-private code points.',
    ambiguous,
  );
  _writeTable(
    buffer,
    'emojiRanges',
    'Unicode Emoji=Yes spans used as VS16 bases (ASCII keycap bases '
        'excluded; U+2713 kept for compatibility).',
    emoji,
  );
  _writeTable(
    buffer,
    'emojiPresentationRanges',
    'Emoji_Presentation=Yes spans.',
    emojiPresentation,
  );
  _writeTable(
    buffer,
    'pictographicRanges',
    'Extended_Pictographic=Yes spans.',
    pictographic,
  );
  return buffer.toString();
}

List<_Span> _merge(List<_Span> spans) {
  final sorted = [...spans]..sort();
  final merged = <_Span>[];
  for (final span in sorted) {
    if (merged.isNotEmpty && span.start <= merged.last.end + 1) {
      final last = merged.removeLast();
      final end = span.end > last.end ? span.end : last.end;
      merged.add(_Span(last.start, end));
    } else {
      merged.add(span);
    }
  }
  return merged;
}

/// Removes the ASCII keycap bases (#, *, 0-9) from the Emoji property. They
/// carry Emoji=Yes only as keycap sequence bases; VS16 after them should not
/// widen by itself (keycaps are handled by U+20E3 in width.dart).
List<_Span> _removeKeycapBaseRanges(List<_Span> spans) {
  final excluded = <int>{0x23, 0x2A, for (var cp = 0x30; cp <= 0x39; cp++) cp};
  final result = <_Span>[];
  for (final span in _merge(spans)) {
    var start = span.start;
    for (var cp = span.start; cp <= span.end; cp++) {
      if (!excluded.contains(cp)) continue;
      if (start < cp) result.add(_Span(start, cp - 1));
      start = cp + 1;
    }
    if (start <= span.end) result.add(_Span(start, span.end));
  }
  return result;
}

/// U+2713 CHECK MARK is not Emoji in Unicode 17.0.0, but existing tests pin
/// `✓` + VS16 widening to emoji presentation width. Keep that legacy base.
List<_Span> _withCompatibilityEmojiBase(List<_Span> spans) => [
  ...spans,
  const _Span(0x2713, 0x2713),
];

void _writeTable(
  StringBuffer buffer,
  String name,
  String doc,
  List<_Span> spans,
) {
  buffer.writeln('/// $doc');
  buffer.writeln('const List<int> $name = <int>[');
  for (final span in spans) {
    buffer.writeln('  ${_hex(span.start)}, ${_hex(span.end)},');
  }
  buffer.writeln('];');
  buffer.writeln();
}

String _hex(int codePoint) =>
    '0x${codePoint.toRadixString(16).toUpperCase().padLeft(4, '0')}';
