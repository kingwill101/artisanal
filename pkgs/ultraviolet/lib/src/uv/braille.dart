/// Internal braille dot helpers shared by draw painters.
///
/// Not exported from the package barrels; chart and canvas painters use the
/// same dot ordering so output is consistent across pixels.
library;

/// Bit for each dot in a 2×4 braille cell, in row-major order
/// (dots 1, 4, 2, 5, 3, 6, 7, 8).
const List<int> brailleDotBits = <int>[
  0x01,
  0x08,
  0x02,
  0x10,
  0x04,
  0x20,
  0x40,
  0x80,
];

/// Braille glyphs for masks `0..255` (U+2800..U+28FF).
final List<String> brailleGlyphs = List<String>.generate(
  256,
  (mask) => String.fromCharCode(0x2800 + mask),
  growable: false,
);
