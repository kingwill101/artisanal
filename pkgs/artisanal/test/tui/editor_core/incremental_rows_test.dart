import 'dart:math';

import 'package:artisanal/editor_core.dart';
import 'package:artisanal/src/tui/editor_core/text_document.dart'
    show DocumentRowIndex;
import 'package:test/test.dart';

void main() {
  test('raw grapheme offsets stay independent across sparse pages', () {
    final lines = List.filled(1027, 'a');
    lines[0] = '👩‍💻z';
    lines[255] = '界x';
    lines[256] = 'e\u0301y';
    lines[1024] = '🙂w';
    final doc = TextDocument(text: lines.join('\n'));
    final original = doc.captureStorage();
    for (final i in [1024, 255, 0, 256, 1026]) {
      final offset = doc.lineStartOffset(i);
      doc.replaceTextRange(
        startOffset: offset,
        endOffset: offset + 1,
        replacement: '!',
      );
      expect(
        doc.lineAt(i),
        i == 1026 ? '!' : '!${lines[i].substring(lines[i].length - 1)}',
      );
    }
    doc.restoreStorage(original);
    expect(doc.text, lines.join('\n'));
  });

  test('prefixes reuse untouched siblings through splits and undo', () {
    // 32 full branches. An interior split must propagate through the root.
    const size = 256 * 32 * 32;
    final doc = TextDocument(text: 'x\n' * (size - 1) + 'x');
    final snapshot = doc.captureStorage();
    final rows = DocumentRowIndex(2);
    var visits = 0;
    int count(int line) {
      visits++;
      return (doc.lineLength(line) + 1) ~/ 2;
    }

    final original = rows.build(doc, count);
    expect(original.last, size);
    expect(visits, size);
    visits = 0;
    final offset = doc.lineStartOffset(12345);
    doc.replaceTextRange(
      startOffset: offset,
      endOffset: offset,
      replacement: 'aaaa\nbb',
    );
    final changed = rows.build(doc, count);
    expect(visits, lessThanOrEqualTo(256 + 1));
    expect(changed[12345], 12345);
    expect(changed[12346], 12347);
    expect(changed[12347], 12349);
    expect(changed.last, size + 3);
    expect(original.last, size);
    expect(doc.debugStorageDepth, 4);
    doc.restoreStorage(snapshot);
    visits = 0;
    expect(rows.build(doc, count).last, size);
    expect(visits, 0);
  });

  test(
    'wrapped viewport follows shifted Unicode rows, width, folds and undo',
    () {
      final doc = TextDocument(text: 'x\n' * 60000 + '界界界界界');
      final saved = doc.captureStorage();
      final view = TextView(width: 4, height: 3);
      int lastRow() => view
          .resolveCursorVisualPosition(
            doc,
            EditorState(line: doc.lineCount - 1),
          )!
          .visualRow;
      expect(view.totalVisualRows(doc), 60003);
      doc.replaceLineTextRange(
        startLine: 8191,
        endLine: 8192,
        replacementLineTexts: ['e\u0301' * 9, '界界界'],
      );
      expect(view.totalVisualRows(doc), 60007);
      expect(lastRow(), 60004);
      view.viewportStartRow = lastRow();
      expect(
        view
            .buildLinesForCurrentViewport(doc, EditorState())
            .map((l) => l.text),
        ['界界', '界界', '界'],
      );
      view.width = 6;
      expect(view.totalVisualRows(doc), 60004);
      view.folds = FoldState(
        ranges: [const FoldRange(startLine: 8190, endLine: 8192)],
      )..collapseAll();
      expect(view.totalVisualRows(doc), 60001);
      view.folds = null;
      doc.restoreStorage(saved);
      expect(lastRow(), 60000);
      expect(view.totalVisualRows(doc), 60002);
    },
  );

  test('scattered splices and cross-branch deletes match a flat document', () {
    final random = Random(219);
    final lines = List.generate(52000, (i) => '$i');
    final doc = TextDocument.fromLineTexts(lines);
    final view = TextView(width: 6);
    for (var i = 0; i < 400; i++) {
      final at = i == 0 ? 8191 : random.nextInt(lines.length - 4);
      final end = at + (i % 17 == 0 ? 4 : 1);
      final replacement = [if (i % 17 != 0) 'abcdefgh$i', if (i % 3 == 1) 'z'];
      doc.replaceLineTextRange(
        startLine: at,
        endLine: end,
        replacementLineTexts: replacement,
      );
      lines.replaceRange(at, end, replacement);
      if (i % 20 == 0 || i == 399) {
        expect(doc.text, lines.join('\n'));
        expect(doc.length, doc.text.length);
        expect(doc.positionForOffset(doc.lineStartOffset(at)).line, at);
        expect(
          view.totalVisualRows(doc),
          lines.fold<int>(0, (n, s) => n + (s.length + 5) ~/ 6),
        );
        expect(doc.debugStorageDepth, lessThanOrEqualTo(4));
      }
    }
  });
}
