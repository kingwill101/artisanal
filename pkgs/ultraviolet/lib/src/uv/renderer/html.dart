import 'dart:convert';

import '../buffer.dart';
import '../cell.dart';
import '../cell_paint.dart';
import '../color_utils.dart';

/// Returns a self-contained, selectable HTML fragment for a terminal [buffer].
///
/// Cell contents are escaped as text. Links and terminal controls are inert.
/// Concealed text is replaced with spaces. Use a monospace font for alignment.
String renderHtml(Buffer buffer, {UvPaintPolicy? paintPolicy}) {
  final policy = paintPolicy ?? UvPaintPolicy();
  final out = StringBuffer(
    '<div class="uv-grid" style="${gridStyle(policy)}">',
  );
  for (final line in buffer.lines) {
    out.write('<div class="uv-row">');
    for (final run in rowRuns(line)) {
      out.write(
        '<span style="${runStyle(run, policy)}">${htmlEscape.convert(run.text)}</span>',
      );
    }
    out.write('</div>');
  }
  return (out..write('</div>')).toString();
}

String gridStyle(UvPaintPolicy policy) =>
    'font:14px/1.2 monospace;font-variant-ligatures:none;white-space:pre;'
    'direction:ltr;width:max-content;color:${colorToHex(policy.foreground)};'
    'background:${colorToHex(policy.background)}';

typedef HtmlRun = ({String text, int columns, UvStyle style});

/// Runs use terminal columns, independent of UTF-16 string length.
List<HtmlRun> rowRuns(Line line) {
  final runs = <HtmlRun>[];
  for (var x = 0; x < line.length;) {
    final start = x;
    final style = line.at(x)!.style;
    final text = StringBuffer();
    while (x < line.length) {
      final cell = line.at(x)!;
      if (cell.style != style) break;
      final width = cell.width.clamp(1, line.length - x);
      if ((style.attrs & Attr.conceal) != 0 || cell.content.isEmpty) {
        text.write(' ' * width);
      } else {
        text.write(cell.content);
      }
      x += width;
    }
    runs.add((text: text.toString(), columns: x - start, style: style));
  }
  return runs;
}

String runStyle(HtmlRun run, UvPaintPolicy policy) {
  final style = run.style;
  final paint = policy.resolve(style);
  final decoration = [
    if (style.underline != UnderlineStyle.none) 'underline',
    if ((style.attrs & Attr.strikethrough) != 0) 'line-through',
  ];
  return [
    'display:inline-block',
    'width:${run.columns}ch',
    'color:${colorToHex(paint.foreground)}',
    'background:${colorToHex(paint.background)}',
    if ((style.attrs & Attr.bold) != 0) 'font-weight:bold',
    if ((style.attrs & Attr.italic) != 0) 'font-style:italic',
    if (decoration.isNotEmpty) 'text-decoration-line:${decoration.join(' ')}',
    if (style.underline != UnderlineStyle.none) ...[
      'text-decoration-color:${colorToHex(paint.underlineColor)}',
      'text-decoration-style:${switch (style.underline) {
        UnderlineStyle.curly => 'wavy',
        UnderlineStyle.single => 'solid',
        _ => style.underline.name,
      }}',
    ],
  ].join(';');
}
