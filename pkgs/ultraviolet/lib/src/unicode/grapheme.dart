import 'package:characters/characters.dart';

/// Returns a lazy iterable of extended grapheme clusters in [s].
///
/// Clusters follow Unicode extended grapheme rules (via `package:characters`):
/// combining marks and variation selectors attach to their base, ZWJ emoji
/// sequences and regional-indicator flag pairs form one cluster, and
/// skin-tone modifiers stay with their emoji base.
///
/// All index-based helpers in this library use Dart [String] (UTF-16 code
/// unit) offsets, not rune indices. Iterate clusters with [readGraphemeAt]
/// starting at `0` and always advance by the returned `nextIndex`.
Iterable<String> graphemes(String s) => s.characters;

/// Decodes a Dart String (UTF-16) into Unicode scalar values (code points).
///
List<int> codePoints(String s) => s.runes.toList(growable: false);

/// Reads the grapheme cluster at UTF-16 offset [index] and returns it along with
/// the next UTF-16 offset.
///
/// The returned `nextIndex` is always greater than [index] when non-empty, so
/// index-based scanning always makes progress. If [index] falls inside a
/// multi-code-unit cluster (or a surrogate pair), the containing cluster is
/// returned and `nextIndex` is the offset just past it. Out-of-range indices
/// return an empty cluster clamped to `s.length`.
///
/// This is useful when scanning strings with embedded ANSI escape sequences
/// (where we still need index-based parsing for the ASCII control bytes).
({String grapheme, int nextIndex}) readGraphemeAt(String s, int index) {
  if (index < 0) index = 0;
  if (index >= s.length) return (grapheme: '', nextIndex: s.length);

  final r = CharacterRange.at(s, index);
  if (!r.moveNext()) return (grapheme: '', nextIndex: s.length);

  final start = r.stringBeforeLength;
  final g = r.current;
  if (start == index) {
    return (grapheme: g, nextIndex: start + g.length);
  }

  // `CharacterRange.at` skips to the next cluster when the offset is inside
  // a cluster. Walk from the start to return the containing cluster instead.
  var pos = 0;
  for (final cluster in s.characters) {
    final end = pos + cluster.length;
    if (index < end) {
      return (grapheme: cluster, nextIndex: end);
    }
    pos = end;
  }
  return (grapheme: g, nextIndex: start + g.length);
}

int firstCodePoint(String s) {
  final iterator = s.runes.iterator;
  return iterator.moveNext() ? iterator.current : 0;
}

bool isSingleCodePoint(String s) {
  final iterator = s.runes.iterator;
  if (!iterator.moveNext()) return false;
  return !iterator.moveNext();
}
