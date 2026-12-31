import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

import '../../example/tui/trace_demo.dart' as example;

void main() {
  group('trace document', () {
    test('parses TuiTrace structured event lines into nested spans', () {
      final doc = example.TraceDocument.demo;
      expect(doc.spanCount, 32);
      expect(doc.laneCount, 12);
      expect(doc.totalUs, 2410000);
      expect(doc.title, 'GET /checkout');
      expect(
        doc.lanes,
        equals(const <String>[
          'edge',
          'auth',
          'db',
          'cache',
          'gateway',
          'inventory',
          'pricing',
          'search',
          'orders',
          'payments',
          'ledger',
          'email',
        ]),
      );
      final root = doc.root;
      expect(root.id, 'root');
      expect(root.name, 'GET /checkout');
      expect(root.tag, TraceTag.render);
      expect(root.lane, 'edge');
      expect(root.startUs, 0);
      expect(root.durationUs, 2410000);
      expect(root.endUs, 2410000);
      expect(root.depth, 0);
      expect(root.children.map((child) => child.id), const <String>[
        'auth-verify',
        'gw-route',
        'order-create',
        'response-flush',
      ]);
      expect(root.childCount, 4);
      expect(root.descendantCount, 31);
      expect(root.attrs['method'], 'GET');
      expect(root.attrs['path'], '/checkout');
      expect(root.attrs['status'], 200);

      final payment = doc.spanById('payment-charge')!;
      expect(payment.name, 'charge card');
      expect(payment.parentId, 'order-create');
      expect(payment.tag, TraceTag.paint);
      expect(payment.lane, 'payments');
      expect(payment.startUs, 520000);
      expect(payment.durationUs, 820000);
      expect(payment.endUs, 1340000);
      expect(payment.depth, 2);
      expect(payment.attrs['amount'], '84.20');
      expect(payment.childCount, 2);
      expect(payment.descendantCount, 5);

      final bank = doc.spanById('bank-authorize')!;
      expect(bank.depth, 4);
      expect(bank.parentId, 'auth-capture');
      expect(bank.tag, TraceTag.paint);
      expect(doc.spansInLane('db'), hasLength(5));
      expect(doc.laneIndexOf('db'), 2);
      expect(doc.laneIndexOf('email'), 11);
      expect(doc.laneIndexOf('missing'), isNull);

      // Non-span TuiTrace events keep their real types and normalized times.
      expect(doc.events, hasLength(2));
      expect(doc.events.first.type, TraceEventType.windowSize);
      expect(doc.events.first.tag, TraceTag.input);
      expect(doc.events.first.timestampUs, 0);
      expect(doc.events.first.fields['width'], 120);
      expect(doc.events.last.type, TraceEventType.inputBatch);
      expect(doc.events.last.timestampUs, 450000);
      expect(doc.events.last.fields['parser'], 'uv');

      // Every child lies inside its parent's time window.
      for (final span in doc.spans) {
        if (span.parentId == null) continue;
        final parent = doc.spanById(span.parentId!)!;
        expect(span.startUs, greaterThanOrEqualTo(parent.startUs));
        expect(span.endUs, lessThanOrEqualTo(parent.endUs));
      }
    });

    test('rejects malformed or cyclic trace input', () {
      expect(
        () => example.TraceDocument.parseJsonl('not an event'),
        throwsFormatException,
      );
      expect(
        () => example.TraceDocument.parseJsonl(
          '[+0us] [render] @event {"v":1,"type":"trace.span",'
          '"fields":{"id":"a","parent":"b","name":"A","durationUs":10}}\n'
          '[+0us] [render] @event {"v":1,"type":"trace.span",'
          '"fields":{"id":"b","parent":"a","name":"B","durationUs":10}}',
        ),
        throwsFormatException,
      );
      expect(
        () => example.TraceDocument.parseJsonl(
          '[+0us] [render] @event {"v":1,"type":"trace.span",'
          '"fields":{"id":"a","name":"A","durationUs":0}}',
        ),
        throwsFormatException,
      );
    });

    test('absolute timestamps normalize against the earliest span', () {
      final doc = example.TraceDocument.parseJsonl(
        '[+9000000us] [render] @event {"v":1,"type":"trace.span",'
        '"fields":{"id":"parent","name":"P","service":"svc","durationUs":1000}}\n'
        '[+9000200us] [render] @event {"v":1,"type":"trace.span",'
        '"fields":{"id":"child","parent":"parent","name":"C","service":"svc",'
        '"durationUs":300}}',
      );
      expect(doc.root.startUs, 0);
      expect(doc.root.endUs, 1000);
      expect(doc.spanById('child')!.startUs, 200);
      expect(doc.totalUs, 1000);
    });
  });

  group('waterfall layout math', () {
    test('maps time bounds to x and width with clipping', () {
      final root = example.layoutTraceSpanBar(
        startUs: 0,
        endUs: 2410000,
        viewStartUs: 0,
        viewSpanUs: 2410000,
        width: 100,
      )!;
      expect(root.x, 0);
      expect(root.width, 100);
      expect(root.clippedStart, isFalse);
      expect(root.clippedEnd, isFalse);

      final routed = example.layoutTraceSpanBar(
        startUs: 110000,
        endUs: 450000,
        viewStartUs: 0,
        viewSpanUs: 2410000,
        width: 100,
      )!;
      expect(routed.x, 4);
      expect(routed.width, 15);
      expect(routed.clippedStart, isFalse);
      expect(routed.clippedEnd, isFalse);

      final leftClipped = example.layoutTraceSpanBar(
        startUs: 900000,
        endUs: 1200000,
        viewStartUs: 1000000,
        viewSpanUs: 1000000,
        width: 50,
      )!;
      expect(leftClipped.x, 0);
      expect(leftClipped.width, 10);
      expect(leftClipped.clippedStart, isTrue);
      expect(leftClipped.clippedEnd, isFalse);

      final rightClipped = example.layoutTraceSpanBar(
        startUs: 900000,
        endUs: 1200000,
        viewStartUs: 0,
        viewSpanUs: 1000000,
        width: 20,
      )!;
      expect(rightClipped.x, 18);
      expect(rightClipped.width, 2);
      expect(rightClipped.clippedStart, isFalse);
      expect(rightClipped.clippedEnd, isTrue);

      final tiny = example.layoutTraceSpanBar(
        startUs: 5000,
        endUs: 6000,
        viewStartUs: 0,
        viewSpanUs: 2410000,
        width: 100,
      )!;
      expect(tiny.x, 0);
      expect(tiny.width, 1);

      expect(
        example.layoutTraceSpanBar(
          startUs: 0,
          endUs: 1000,
          viewStartUs: 2000,
          viewSpanUs: 1000,
          width: 10,
        ),
        isNull,
      );
      expect(
        example.layoutTraceSpanBar(
          startUs: 3000,
          endUs: 4000,
          viewStartUs: 0,
          viewSpanUs: 1000,
          width: 10,
        ),
        isNull,
      );
      expect(
        example.layoutTraceSpanBar(
          startUs: 100,
          endUs: 100,
          viewStartUs: 0,
          viewSpanUs: 1000,
          width: 10,
        ),
        isNull,
      );
      expect(
        example.layoutTraceSpanBar(
          startUs: 0,
          endUs: 1000,
          viewStartUs: 0,
          viewSpanUs: 1000,
          width: 0,
        ),
        isNull,
      );

      expect(
        example.traceXForTime(
          timeUs: 1205000,
          viewStartUs: 0,
          viewSpanUs: 2410000,
          width: 100,
        ),
        closeTo(50, 1e-9),
      );
      expect(
        example.traceTimeForX(
          x: 50,
          viewStartUs: 0,
          viewSpanUs: 2410000,
          width: 100,
        ),
        1205000,
      );
      expect(
        example.traceTimeForX(
          x: -20,
          viewStartUs: 100,
          viewSpanUs: 400,
          width: 10,
        ),
        100,
      );
      expect(
        example.traceTimeForX(
          x: 99,
          viewStartUs: 100,
          viewSpanUs: 400,
          width: 10,
        ),
        500,
      );
    });

    test('assigns lanes in first-appearance order and tracks selection', () {
      final core = example.TraceCore();
      expect(core.document.lanes, hasLength(12));
      for (final span in core.document.spans) {
        expect(core.document.laneIndexOf(span.lane), isNotNull);
        expect(core.document.spansInLane(span.lane).contains(span), isTrue);
      }
      expect(core.selectedLaneIndex, 0);
      expect(core.selectSpan('db-recs'), isTrue);
      expect(core.selectedLaneIndex, 2);
      expect(core.selectSpan('unknown'), isFalse);
      expect(core.selectedSpan.id, 'db-recs');
    });

    test('zoom, pan, and ruler ticks stay inside bounds', () {
      final core = example.TraceCore();
      expect(core.viewStartUs, 0);
      expect(core.viewSpanUs, 2410000);
      expect(core.canZoomIn, isTrue);
      expect(core.canZoomOut, isFalse);

      core.zoomBy(2.0);
      expect(core.viewSpanUs, 1205000);
      expect(core.viewStartUs, 0);
      expect(core.canZoomOut, isTrue);

      core.panByFraction(0.5);
      expect(core.viewStartUs, 602500);
      core.panByFraction(10.0);
      expect(core.viewEndUs, 2410000);
      core.panByFraction(-10.0);
      expect(core.viewStartUs, 0);

      core.zoomBy(100000.0);
      expect(core.viewSpanUs, example.TraceCore.minimumZoomUs);
      expect(core.canZoomIn, isFalse);
      core.zoomBy(0.0001);
      expect(core.viewSpanUs, 2410000);
      expect(core.viewStartUs, 0);

      core.zoomIn();
      expect(core.viewSpanUs, lessThan(2410000));
      core.resetView();
      expect(core.viewSpanUs, 2410000);
      expect(core.viewStartUs, 0);

      expect(
        example.chooseTraceTickStepUs(viewSpanUs: 2410000, width: 50),
        500000,
      );
      expect(
        example.chooseTraceTickStepUs(viewSpanUs: 2410000, width: 10),
        2500000,
      );
      expect(example.chooseTraceTickStepUs(viewSpanUs: 0, width: 10), 60000000);
    });
  });

  group('trace detail and playhead', () {
    test('detail stays synchronized with selected span', () {
      final core = example.TraceCore();
      expect(core.selectedSpanId, 'root');
      expect(core.selectedSpan.id, 'root');
      expect(core.detail.span.id, core.selectedSpanId);
      expect(core.detail.span.name, 'GET /checkout');
      expect(core.detail.parent, isNull);
      expect(core.detail.childCount, 4);
      expect(core.detail.descendantCount, 31);
      expect(core.detail.laneIndex, 0);
      expect(core.detail.attributeLines, const <String>[
        'method=GET',
        'path=/checkout',
        'status=200',
        'user=u-4127',
      ]);

      expect(core.selectSpan('payment-charge'), isTrue);
      final detail = core.detail;
      expect(detail.span.id, core.selectedSpanId);
      expect(detail.span.name, 'charge card');
      expect(detail.span.lane, 'payments');
      expect(detail.span.tag, TraceTag.paint);
      expect(detail.span.category, 'paint');
      expect(detail.parent?.name, 'create order');
      expect(detail.childCount, 2);
      expect(detail.descendantCount, 5);
      expect(detail.laneIndex, 9);
      expect(core.selectedLaneIndex, 9);
      expect(detail.attributeLines, const <String>[
        'amount=84.20',
        'currency=USD',
      ]);

      core.selectNextSpan();
      expect(core.detail.span.id, core.selectedSpanId);
      final nextId = core.selectedSpanId;
      core.selectPreviousSpan();
      expect(core.selectedSpanId, 'payment-charge');
      core.selectNextSpan();
      expect(core.selectedSpanId, nextId);

      core.selectSpan('root');
      core.selectPreviousSpan();
      expect(core.selectedSpanId, 'edge-log');
      expect(core.detail.span.name, 'access log');
      core.selectNextSpan();
      expect(core.selectedSpanId, 'root');

      expect(core.detail.parent?.name, isNull);
      expect(core.handleKey(const KeyMsg(Key(KeyType.down))), isFalse);
      expect(core.selectedSpanId, 'auth-verify');
      expect(core.detail.parent?.id, 'root');
      expect(core.detail.span.id, core.selectedSpanId);
      expect(core.handleKey(const KeyMsg(Key(KeyType.up))), isFalse);
      expect(core.selectedSpanId, 'root');
      expect(
        core.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x71]))),
        isTrue,
      );
      expect(core.handleKey(const KeyMsg(Key(KeyType.escape))), isTrue);
      expect(
        core.handleKey(
          const KeyMsg(Key(KeyType.runes, runes: [0x63], ctrl: true)),
        ),
        isTrue,
      );
    });

    test('playhead scrubbing clamps and playback wraps', () {
      final core = example.TraceCore();
      expect(core.playheadUs, 0);
      expect(core.playing, isTrue);

      core.seekPlayhead(-500);
      expect(core.playheadUs, 0);
      core.seekPlayhead(core.totalUs + 500);
      expect(core.playheadUs, core.totalUs);

      core.scrubBySteps(-100);
      expect(core.playheadUs, 0);
      core.scrubBySteps(1);
      expect(core.playheadUs, example.TraceCore.scrubStepUs);
      core.scrubBySteps(-1);
      expect(core.playheadUs, 0);
      core.scrubBySteps(1000);
      expect(core.playheadUs, core.totalUs);
      expect(
        core.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x2e]))),
        isFalse,
      );
      expect(core.playheadUs, core.totalUs);
      core.seekPlayhead(0);
      expect(
        core.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x2c]))),
        isFalse,
      );
      expect(core.playheadUs, 0);
      expect(
        core.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x2e]))),
        isFalse,
      );
      expect(core.playheadUs, example.TraceCore.scrubStepUs);

      core.seekPlayhead(core.totalUs);
      core.advance(const Duration(milliseconds: 20));
      expect(core.playheadUs, 20000);

      core.seekPlayhead(0);
      core.advance(const Duration(milliseconds: 100));
      expect(core.playheadUs, 100000);

      core.setPlaying(false);
      final frozen = core.playheadUs;
      core.advance(const Duration(seconds: 5));
      expect(core.playheadUs, frozen);
      core.togglePlaying();
      expect(core.playing, isTrue);
      core.seekPlayhead(0);
      core.advance(const Duration(seconds: 10));
      expect(core.playheadUs, 10000000 % core.totalUs);

      expect(core.handleKey(const KeyMsg(Key(KeyType.space))), isFalse);
      expect(core.playing, isFalse);
      expect(
        core.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x20]))),
        isFalse,
      );
      expect(core.playing, isTrue);

      core.seekPlayhead(0);
      expect(
        core.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x2b]))),
        isFalse,
      );
      expect(core.viewSpanUs, lessThan(core.totalUs));
      expect(
        core.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x2d]))),
        isFalse,
      );
      expect(core.viewSpanUs, core.totalUs);
      core.zoomBy(2.0);
      expect(
        core.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x72]))),
        isFalse,
      );
      expect(core.viewSpanUs, core.totalUs);
      expect(core.handleKey(const KeyMsg(Key(KeyType.right))), isFalse);
      expect(core.viewStartUs, 0);
    });

    test('TEA wrapper forwards ticks, keys, and wheel', () async {
      final core = example.TraceCore();
      final demo = example.TraceDemoModel(trace: core);
      expect(demo.init(), isNull);
      expect(demo.view(), isA<FrameView>());
      demo.update(
        FrameTickMsg(
          time: DateTime.utc(2026),
          frameNumber: 1,
          delta: const Duration(milliseconds: 100),
        ),
      );
      expect(core.playheadUs, 100000);
      demo.update(const KeyMsg(Key(KeyType.down)));
      expect(core.selectedSpanId, 'auth-verify');
      final zoomed = core.viewSpanUs;
      demo.update(
        const MouseMsg(
          action: MouseAction.wheel,
          button: MouseButton.wheelUp,
          x: 0,
          y: 0,
        ),
      );
      expect(core.viewSpanUs, lessThan(zoomed));
      final (_, cmd) = demo.update(
        const KeyMsg(Key(KeyType.runes, runes: [0x71])),
      );
      expect(cmd, isNotNull);
      expect(await cmd!.execute(), isA<QuitMsg>());
    });
  });

  group('trace render smoke', () {
    test('renders waterfall lanes, bar colors, playhead, and detail', () async {
      final core = example.TraceCore();
      final demo = example.TraceDemoModel(trace: core);
      final renderer = await _render(demo.view(), width: 100, height: 30);
      final text = _screenText(renderer);
      expect(text, contains('TRACE'));
      expect(text, contains('GET /checkout'));
      expect(text, contains('2410ms'));
      expect(text, contains('PLAYING'));
      expect(text, contains('edge'));
      expect(text, contains('gateway'));
      expect(text, contains('payments'));
      expect(text, contains('email'));
      expect(text, contains('SPAN DETAIL'));
      expect(text, contains('name GET /checkout'));
      expect(text, contains('duration 2410ms'));
      expect(text, contains('children 4'));
      expect(text, contains('CHILDREN'));
      expect(text, contains('- verify session'));
      expect(text, contains('method=GET'));
      expect(text, contains('path=/checkout'));
      expect(text, contains('space'));
      expect(text, contains('q quit'));
      expect(_nonBlankRows(text), greaterThanOrEqualTo(8));
      expect(_coloredCells(renderer), greaterThan(40));
      renderer.dispose();

      core.selectSpan('payment-charge');
      final selected = await _render(demo.view(), width: 100, height: 30);
      final selectedText = _screenText(selected);
      expect(selectedText, contains('name charge card'));
      expect(selectedText, contains('duration 820ms'));
      expect(selectedText, contains('parent create order'));
      expect(selectedText, contains('amount=84.20'));
      expect(selectedText, contains('currency=USD'));
      expect(selectedText, isNot(equals(text)));
      selected.dispose();

      core.togglePlaying();
      final paused = await _render(demo.view(), width: 100, height: 30);
      expect(_screenText(paused), contains('PAUSED'));
      paused.dispose();
    });

    test('renders compact layout on smaller terminals', () async {
      final demo = example.TraceDemoModel(trace: example.TraceCore());
      final renderer = await _render(demo.view(), width: 60, height: 18);
      final text = _screenText(renderer);
      expect(text, contains('TRACE'));
      expect(text, contains('GET /checkout'));
      expect(text, contains('edge'));
      expect(text, contains('SPAN DETAIL'));
      expect(text, contains('name GET /checkout'));
      expect(text, contains('q quit'));
      expect(_nonBlankRows(text), greaterThanOrEqualTo(5));
      renderer.dispose();

      final tiny = await _render(demo.view(), width: 20, height: 5);
      final tinyText = _screenText(tiny);
      expect(tinyText, contains('TRACE'));
      expect(_nonBlankRows(tinyText), greaterThanOrEqualTo(1));
      tiny.dispose();
    });
  });
}

Future<UltravioletTuiRenderer> _render(
  Object view, {
  required int width,
  required int height,
}) async {
  final terminal = StringTerminal(terminalWidth: width, terminalHeight: height);
  final renderer = UltravioletTuiRenderer(
    terminal: terminal,
    options: const TuiRendererOptions(altScreen: false),
  );
  renderer.render(view);
  await renderer.flush();
  return renderer;
}

String _screenText(UltravioletTuiRenderer renderer) {
  final screen = renderer.screenBuffer!;
  final lines = <String>[];
  for (var y = 0; y < screen.height(); y++) {
    final line = StringBuffer();
    for (var x = 0; x < screen.width(); x++) {
      line.write(screen.cellAt(x, y)?.content ?? ' ');
    }
    lines.add(line.toString());
  }
  return lines.join('\n');
}

int _nonBlankRows(String text) =>
    text.split('\n').where((line) => line.trim().isNotEmpty).length;

int _coloredCells(UltravioletTuiRenderer renderer) {
  final screen = renderer.screenBuffer!;
  var count = 0;
  for (var y = 0; y < screen.height(); y++) {
    for (var x = 0; x < screen.width(); x++) {
      final cell = screen.cellAt(x, y);
      if (cell != null && (cell.style.fg != null || cell.style.bg != null)) {
        count++;
      }
    }
  }
  return count;
}
