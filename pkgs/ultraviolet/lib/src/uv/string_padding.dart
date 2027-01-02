/// Padding styled text to an exact visible size.
///
/// [padToSize] normalizes a string to a rectangle of cells: it keeps at
/// most a given number of lines and right-pads each kept line with spaces
/// to a given visible width. Layout code uses it to give composed content
/// (stacks, wraps, shadows, canvas renders) a uniform block size before
/// the block is placed.
///
/// {@category Ultraviolet}
/// {@subCategory Rendering}
library;

import 'dart:math' as math;

import '../ansi.dart' show Ansi;

/// Pads [content] to [width] columns by [height] rows.
///
/// Height is the only truncating dimension: if [content] has more than
/// [height] lines, only the first [height] are kept. Each kept line is
/// right-padded with spaces until its visible width reaches [width];
/// a line already wider than [width] is left untouched, never truncated.
/// Visible width ignores ANSI escape sequences, including private-mode
/// CSI (`ESC[?25h`) and BEL-terminated control strings (DCS/APC/OSC/
/// SOS/PM, which measure like their ST-terminated forms), and counts
/// wide glyphs (CJK, emoji) as the cells they occupy, via
/// [Ansi.visibleLength]. Bare control characters in an ESC-free ASCII
/// line count one cell each, matching the old layout ASCII fast path.
///
/// Missing lines are appended as blank lines of [width] spaces. A
/// non-positive [height] yields an empty string; a non-positive [width]
/// pads nothing and appends empty blank lines. When [content] already
/// has exactly [height] lines and no line needs padding, [content] is
/// returned unchanged.
///
/// {@category Ultraviolet}
String padToSize(String content, int width, int height) {
  if (height <= 0) return '';
  final lines = content.split('\n');
  var changed = lines.length != height;
  final count = math.min(lines.length, height);
  for (var i = 0; i < count; i++) {
    final line = lines[i];
    final gap = width - _visibleWidth(line);
    if (gap > 0) {
      lines[i] = '$line${' ' * gap}';
      changed = true;
    }
  }
  if (!changed) return content;
  if (height < lines.length) return lines.take(height).join('\n');
  if (height == lines.length) return lines.join('\n');
  final blank = ' ' * math.max(0, width);
  return lines.join('\n') + '\n$blank' * (height - lines.length);
}

int _visibleWidth(String line) {
  // Old Layout.visibleLength ASCII fast path: an ESC-free ASCII line
  // counts every code unit, controls included, as one cell.
  var ascii = true;
  for (var i = 0; i < line.length; i++) {
    final cu = line.codeUnitAt(i);
    if (cu == 0x1B || cu > 0x7F) {
      ascii = false;
      break;
    }
  }
  if (ascii) return line.length;
  return Ansi.visibleLength(_controlStringsAsSt(_withoutCsi(line)));
}

// Ansi.ansiPattern matches DCS/SOS/PM/APC only when ST-terminated
// (its OSC alternative already allows BEL), so a BEL-terminated span
// measures as text. Rewrite that BEL to the ST form the pattern, and
// its Kitty/Sixel display widths, already understands. ST-terminated
// and unterminated spans pass through untouched, so an unterminated
// control string stays text, like an unterminated CSI.
String _controlStringsAsSt(String line) {
  final out = StringBuffer();
  var segmentStart = 0;
  var i = 0;
  var changed = false;
  while (i < line.length) {
    final cu = line.codeUnitAt(i);
    final bool is8bit;
    if (cu == 0x1B &&
        i + 1 < line.length &&
        _isControlStringByte(line.codeUnitAt(i + 1))) {
      is8bit = false;
      i += 2;
    } else if (cu == 0x90 ||
        cu == 0x98 ||
        cu == 0x9D ||
        cu == 0x9E ||
        cu == 0x9F) {
      is8bit = true;
      i++;
    } else {
      i++;
      continue;
    }
    var belAt = -1;
    var termEnd = -1;
    while (i < line.length) {
      final p = line.codeUnitAt(i);
      if (p == 0x07) {
        belAt = i;
        termEnd = i + 1;
        break;
      }
      if (p == 0x9C) {
        termEnd = i + 1;
        break;
      }
      if (p == 0x1B &&
          i + 1 < line.length &&
          line.codeUnitAt(i + 1) == 0x5C) {
        termEnd = i + 2;
        break;
      }
      i++;
    }
    if (termEnd < 0) break;
    if (belAt >= 0) {
      out
        ..write(line.substring(segmentStart, belAt))
        ..write(is8bit ? '\x9c' : '\x1b\\');
      segmentStart = termEnd;
      changed = true;
    }
    i = termEnd;
  }
  if (!changed) return line;
  out.write(line.substring(segmentStart));
  return out.toString();
}

bool _isControlStringByte(int cu) =>
    cu == 0x50 || cu == 0x58 || cu == 0x5D || cu == 0x5E || cu == 0x5F;

String _withoutCsi(String line) {
  // Ansi.ansiPattern's CSI parameter class excludes private bytes
  // (0x3C-0x3F), so ESC[?25h measures as text. Drop every CSI span
  // (consumed to the first final byte 0x40-0x7E, as the old hand
  // scanner did) before measuring; spans the regex already matched
  // are zero-width either way, and an unterminated CSI stays text.
  final out = StringBuffer();
  var segmentStart = 0;
  var i = 0;
  var dropped = false;
  while (i < line.length) {
    final cu = line.codeUnitAt(i);
    final int paramStart;
    if (cu == 0x1B &&
        i + 1 < line.length &&
        line.codeUnitAt(i + 1) == 0x5B) {
      paramStart = i + 2;
    } else if (cu == 0x9B) {
      paramStart = i + 1;
    } else {
      i++;
      continue;
    }
    var end = paramStart;
    while (end < line.length) {
      final p = line.codeUnitAt(end);
      if (p >= 0x40 && p <= 0x7E) break;
      end++;
    }
    if (end >= line.length) {
      i++;
      continue;
    }
    out.write(line.substring(segmentStart, i));
    segmentStart = end + 1;
    i = segmentStart;
    dropped = true;
  }
  if (!dropped) return line;
  out.write(line.substring(segmentStart));
  return out.toString();
}
