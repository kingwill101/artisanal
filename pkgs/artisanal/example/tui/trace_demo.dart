import 'dart:math' as math;

import 'package:artisanal/tui.dart';
import 'package:artisanal/uv.dart'
    show Attr, Canvas, Cell, Rectangle, Screen, UvRgb, UvStyle, rect;

/// Runtime settings shared by terminal and browser sessions.
List<ProgramOption> programOptions() => [
  .fullScreen(),
  .fps(TraceDemoModel.tickFps),
];

/// A request-trace waterfall viewer built on `TuiTrace` event shapes.
///
/// Run with:
///
/// ```sh
/// dart run example/tui/trace_demo.dart
/// ```
///
/// ## Upstream interpretation
///
/// The catalog's `trace.ts` is a request-trace viewer: spans on service lanes
/// along a shared timeline, a zoom/pan viewport, and a 2,410 ms trace across
/// ~12 services. This port keeps the span waterfall, the 2,410 ms / 12-lane
/// demo trace, and shared bar geometry, while adapting interaction to the
/// terminal: `+`/`-` zoom, left/right pan, `,`/`.` scrub the playhead by tick,
/// up/down select spans, `space` plays or pauses, `r` resets the viewport, and
/// `q` / `esc` / `ctrl+c` quit. Mouse wheel zoom and pan are also routed.
///
/// ## TuiTrace mapping
///
/// The synthetic trace is encoded as a JSONL string of real TuiTrace
/// structured event lines ([demoTraceJsonl]) and parsed with
/// [TuiTrace.tryParseEventLine] into [TraceEventRecord]s:
///
/// - Each line uses the tracer's `[+Nus] [tag] @event {...}` shape. The `+Nus`
///   prefix becomes `TraceEventRecord.timestampUs`; the bracketed name becomes
///   `TraceEventRecord.tag` (a real [TraceTag]); the payload carries `v: 1`,
///   `type`, and `fields`.
/// - A span record has `type == TraceEventTypes.span` (`'trace.span'`) with
///   fields `id`, optional `parent`, `name`, `service` (the timeline lane),
///   `durationUs`, and optional `attrs` map. This mirrors the fields a
///   `TraceSpan` / `TuiTrace.event` pair would emit: `TraceTag` is the
///   category and color, `durationUs` is the span's measured microseconds, and
///   the start time is the structured event timestamp. In a real session the
///   absolute `ts` field can be present; [TuiTrace.tryParseEventLine] already
///   derives it from the prefix when omitted.
/// - Non-span records are retained verbatim as [TraceDocument.events] and drawn
///   as diamond markers on the ruler. [demoTraceJsonl] includes a
///   `window.size` ([TraceEventType.windowSize]) and an `input.batch`
///   ([TraceEventType.inputBatch]) event to show that shape.
///
/// [TraceCore] is the headless model and painter (no terminal, timer, or wall
/// clock); [TraceDemoModel] is the thin TEA shell that forwards ticks, keys,
/// and wheel events and paints through a [FrameView].
Future<void> main() async {
  await runProgram(TraceDemoModel(), options: programOptions());
}

/// Structured event types used by the demo trace.
///
/// TuiTrace's own [TraceEventType] currently defines `input.batch` and
/// `window.size`; the waterfall adds `trace.span` for span records while
/// leaving those standard events untouched.
abstract final class TraceEventTypes {
  /// A nested waterfall span encoded in `TuiTrace.event` fields.
  static const String span = 'trace.span';
}

/// Deterministic 2,410 ms checkout trace in TuiTrace structured-event JSONL.
///
/// Shape (one event per line, comments and blank lines ignored):
///
/// ```text
/// # trace start: 2026-04-01T12:00:00.000000Z
/// [+0us] [render] @event {"v":1,"type":"trace.span","fields":{"id":"root",...}}
/// ```
///
/// Span lines carry `id`, `parent`, `name`, `service`, `durationUs`, and
/// `attrs` under `fields`; non-span lines use the tracer's standard event
/// types and fields. All timestamps are relative to trace origin and every
/// span is nested inside its parent's `[start, start + durationUs]` window.
const String demoTraceJsonl = r'''# trace start: 2026-04-01T12:00:00.000000Z
[+0us] [input] @event {"v":1,"type":"window.size","width":120,"height":40}
[+0us] [render] @event {"v":1,"type":"trace.span","fields":{"id":"root","name":"GET /checkout","service":"edge","durationUs":2410000,"attrs":{"method":"GET","path":"/checkout","status":200,"user":"u-4127"}}}
[+8000us] [dispatch] @event {"v":1,"type":"trace.span","fields":{"id":"auth-verify","parent":"root","name":"verify session","service":"auth","durationUs":96000,"attrs":{"token":"jwt","user":"u-4127"}}}
[+18000us] [flush] @event {"v":1,"type":"trace.span","fields":{"id":"db-session","parent":"auth-verify","name":"session lookup","service":"db","durationUs":42000,"attrs":{"rows":1,"query":"select session"}}}
[+64000us] [scroll] @event {"v":1,"type":"trace.span","fields":{"id":"cache-session","parent":"auth-verify","name":"session cache","service":"cache","durationUs":14000,"attrs":{"hit":true}}}
[+80000us] [dispatch] @event {"v":1,"type":"trace.span","fields":{"id":"jwt-parse","parent":"auth-verify","name":"parse jwt","service":"auth","durationUs":12000,"attrs":{"alg":"RS256"}}}
[+110000us] [queue] @event {"v":1,"type":"trace.span","fields":{"id":"gw-route","parent":"root","name":"route request","service":"gateway","durationUs":410000,"attrs":{"route":"/checkout"}}}
[+120000us] [layout] @event {"v":1,"type":"trace.span","fields":{"id":"inventory-check","parent":"gw-route","name":"check inventory","service":"inventory","durationUs":180000,"attrs":{"sku":"SKU-2048"}}}
[+130000us] [flush] @event {"v":1,"type":"trace.span","fields":{"id":"db-stock","parent":"inventory-check","name":"stock query","service":"db","durationUs":90000,"attrs":{"rows":4}}}
[+150000us] [rebuild] @event {"v":1,"type":"trace.span","fields":{"id":"pricing-quote","parent":"gw-route","name":"quote pricing","service":"pricing","durationUs":210000,"attrs":{"currency":"USD"}}}
[+155000us] [scroll] @event {"v":1,"type":"trace.span","fields":{"id":"cache-price","parent":"pricing-quote","name":"price cache","service":"cache","durationUs":22000,"attrs":{"hit":true}}}
[+180000us] [rebuild] @event {"v":1,"type":"trace.span","fields":{"id":"promo-engine","parent":"pricing-quote","name":"apply promo","service":"pricing","durationUs":120000,"attrs":{"promo":"SAVE10"}}}
[+225000us] [layout] @event {"v":1,"type":"trace.span","fields":{"id":"warehouse-rpc","parent":"inventory-check","name":"warehouse rpc","service":"inventory","durationUs":60000,"attrs":{"region":"us-east"}}}
[+370000us] [focus] @event {"v":1,"type":"trace.span","fields":{"id":"search-recs","parent":"gw-route","name":"search recs","service":"search","durationUs":150000,"attrs":{"limit":6}}}
[+380000us] [focus] @event {"v":1,"type":"trace.span","fields":{"id":"vector-query","parent":"search-recs","name":"vector query","service":"search","durationUs":100000,"attrs":{"dims":768}}}
[+390000us] [flush] @event {"v":1,"type":"trace.span","fields":{"id":"db-recs","parent":"vector-query","name":"recs query","service":"db","durationUs":70000,"attrs":{"rows":6}}}
[+450000us] [input] @event {"v":1,"type":"input.batch","parser":"uv","messages":[]}
[+460000us] [cmd] @event {"v":1,"type":"trace.span","fields":{"id":"order-create","parent":"root","name":"create order","service":"orders","durationUs":1450000,"attrs":{"order":"ORD-8841"}}}
[+520000us] [paint] @event {"v":1,"type":"trace.span","fields":{"id":"payment-charge","parent":"order-create","name":"charge card","service":"payments","durationUs":820000,"attrs":{"amount":"84.20","currency":"USD"}}}
[+600000us] [paint] @event {"v":1,"type":"trace.span","fields":{"id":"auth-capture","parent":"payment-charge","name":"authorize payment","service":"payments","durationUs":200000,"attrs":{"provider":"acme-pay"}}}
[+620000us] [paint] @event {"v":1,"type":"trace.span","fields":{"id":"bank-authorize","parent":"auth-capture","name":"bank authorize","service":"payments","durationUs":160000,"attrs":{"code":"AUTH-OK"}}}
[+820000us] [metrics] @event {"v":1,"type":"trace.span","fields":{"id":"ledger-post","parent":"payment-charge","name":"post ledger","service":"ledger","durationUs":380000,"attrs":{"entries":2}}}
[+840000us] [flush] @event {"v":1,"type":"trace.span","fields":{"id":"db-ledger","parent":"ledger-post","name":"ledger insert","service":"db","durationUs":240000,"attrs":{"rows":2}}}
[+1090000us] [metrics] @event {"v":1,"type":"trace.span","fields":{"id":"audit-hash","parent":"ledger-post","name":"audit hash","service":"ledger","durationUs":90000,"attrs":{"sha":"9f2c"}}}
[+1360000us] [cmd] @event {"v":1,"type":"trace.span","fields":{"id":"order-finalize","parent":"order-create","name":"finalize order","service":"orders","durationUs":520000,"attrs":{"state":"confirmed"}}}
[+1380000us] [flush] @event {"v":1,"type":"trace.span","fields":{"id":"db-order","parent":"order-finalize","name":"order insert","service":"db","durationUs":260000,"attrs":{"rows":1}}}
[+1420000us] [layout] @event {"v":1,"type":"trace.span","fields":{"id":"inventory-reserve","parent":"order-finalize","name":"reserve stock","service":"inventory","durationUs":180000,"attrs":{"qty":2}}}
[+1660000us] [general] @event {"v":1,"type":"trace.span","fields":{"id":"email-receipt","parent":"order-finalize","name":"send receipt","service":"email","durationUs":140000,"attrs":{"template":"receipt"}}}
[+1670000us] [general] @event {"v":1,"type":"trace.span","fields":{"id":"template-render","parent":"email-receipt","name":"render template","service":"email","durationUs":60000,"attrs":{"format":"mjml"}}}
[+1740000us] [general] @event {"v":1,"type":"trace.span","fields":{"id":"smtp-send","parent":"email-receipt","name":"smtp send","service":"email","durationUs":52000,"attrs":{"queued":true}}}
[+1920000us] [render] @event {"v":1,"type":"trace.span","fields":{"id":"response-flush","parent":"root","name":"flush response","service":"edge","durationUs":480000,"attrs":{"bytes":18432}}}
[+1930000us] [render] @event {"v":1,"type":"trace.span","fields":{"id":"compress-body","parent":"response-flush","name":"compress body","service":"edge","durationUs":120000,"attrs":{"codec":"gzip"}}}
[+2060000us] [queue] @event {"v":1,"type":"trace.span","fields":{"id":"flush-socket","parent":"response-flush","name":"flush socket","service":"gateway","durationUs":180000,"attrs":{"chunks":4}}}
[+2340000us] [render] @event {"v":1,"type":"trace.span","fields":{"id":"edge-log","parent":"response-flush","name":"access log","service":"edge","durationUs":60000,"attrs":{"status":200}}}
''';

/// Formats [microseconds] as compact millisecond text (`2410ms`, `12.3ms`).
String formatTraceDuration(int microseconds) {
  if (microseconds == 0) return '0ms';
  final ms = microseconds / 1000.0;
  if ((ms - ms.round()).abs() < 0.05) return '${ms.round()}ms';
  return '${ms.toStringAsFixed(1)}ms';
}

/// One decoded span in the waterfall tree.
final class TraceSpanNode {
  /// Creates an immutable span node.
  const TraceSpanNode({
    required this.id,
    required this.parentId,
    required this.name,
    required this.tag,
    required this.lane,
    required this.startUs,
    required this.durationUs,
    required this.depth,
    required this.attrs,
    required this.children,
  });

  /// Stable span identifier from the event's `id` field.
  final String id;

  /// Parent span id, or `null` for a root span.
  final String? parentId;

  /// Human-readable operation name.
  final String name;

  /// TuiTrace category used for grouping and coloring.
  final TraceTag tag;

  /// Service lane name from the `service` field.
  final String lane;

  /// Start offset in microseconds from trace origin.
  final int startUs;

  /// Span duration in microseconds.
  final int durationUs;

  /// Nesting depth (`0` for roots).
  final int depth;

  /// Extra structured attributes from the event's `attrs` field.
  final Map<String, Object?> attrs;

  /// Direct child spans in start-time order.
  final List<TraceSpanNode> children;

  /// End offset in microseconds from trace origin.
  int get endUs => startUs + durationUs;

  /// Category label (the [TraceTag] name).
  String get category => tag.name;

  /// Number of direct children.
  int get childCount => children.length;

  /// Number of nested descendants at every depth.
  int get descendantCount {
    var total = 0;
    for (final child in children) {
      total += 1 + child.descendantCount;
    }
    return total;
  }

  @override
  String toString() => 'TraceSpanNode($id, $startUs+$durationUs)';
}

final class _RawSpan {
  const _RawSpan({
    required this.id,
    required this.parentId,
    required this.name,
    required this.tag,
    required this.lane,
    required this.startUs,
    required this.durationUs,
    required this.attrs,
  });

  final String id;
  final String? parentId;
  final String name;
  final TraceTag tag;
  final String lane;
  final int startUs;
  final int durationUs;
  final Map<String, Object?> attrs;

  _RawSpan shifted(int originUs) => _RawSpan(
    id: id,
    parentId: parentId,
    name: name,
    tag: tag,
    lane: lane,
    startUs: startUs - originUs,
    durationUs: durationUs,
    attrs: attrs,
  );
}

/// Parsed trace document: nested spans, ordered service lanes, and events.
final class TraceDocument {
  TraceDocument._(
    this.spans,
    this.rootSpans,
    this.lanes,
    this.events,
    this.totalUs,
    this._spansById,
    this._laneIndexes,
    this._spansByLane,
  );

  /// Parses TuiTrace structured event lines into a trace document.
  ///
  /// Comment lines (`# ...`) and blank lines are skipped. Every other line
  /// must parse via [TuiTrace.tryParseEventLine]; malformed lines raise
  /// [FormatException]. Span start times are normalized against the earliest
  /// span so absolute `ts` values from real trace files work too.
  factory TraceDocument.parseJsonl(String jsonl) {
    final records = <TraceEventRecord>[];
    final lines = jsonl.split('\n');
    for (var index = 0; index < lines.length; index++) {
      final line = lines[index].trim();
      if (line.isEmpty || line.startsWith('#')) continue;
      final record = TuiTrace.tryParseEventLine(line);
      if (record == null) {
        throw FormatException('line ${index + 1} is not a TuiTrace event line');
      }
      records.add(record);
    }
    return TraceDocument.fromRecords(records);
  }

  /// Builds a document from already-parsed TuiTrace event records.
  factory TraceDocument.fromRecords(Iterable<TraceEventRecord> records) {
    final recordList = records.toList(growable: false);
    final rawSpans = <_RawSpan>[];
    final otherEvents = <TraceEventRecord>[];
    for (final record in recordList) {
      if (record.type != TraceEventTypes.span) {
        otherEvents.add(record);
        continue;
      }
      final fields = record.fields;
      final id = fields['id'];
      final name = fields['name'];
      final duration = fields['durationUs'];
      final parent = fields['parent'];
      final service = fields['service'];
      if (id is! String || id.isEmpty) {
        throw const FormatException('span record missing id');
      }
      if (name is! String || name.isEmpty) {
        throw FormatException('span $id missing name');
      }
      if (duration is! num || duration <= 0) {
        throw FormatException('span $id has invalid durationUs');
      }
      if (parent != null && parent is! String) {
        throw FormatException('span $id has invalid parent');
      }
      final lane = service is String && service.isNotEmpty
          ? service
          : 'general';
      final attrsValue = fields['attrs'];
      final attrs = attrsValue is Map
          ? Map<String, Object?>.unmodifiable(
              Map<String, Object?>.from(attrsValue),
            )
          : const <String, Object?>{};
      rawSpans.add(
        _RawSpan(
          id: id,
          parentId: parent as String?,
          name: name,
          tag: record.tag,
          lane: lane,
          startUs: record.timestampUs,
          durationUs: duration.toInt(),
          attrs: attrs,
        ),
      );
    }
    if (rawSpans.isEmpty) {
      throw const FormatException('trace contains no span records');
    }
    final originUs = rawSpans.map((span) => span.startUs).reduce(math.min);
    final normalized = <_RawSpan>[
      for (final span in rawSpans) span.shifted(originUs),
    ];
    final byId = <String, _RawSpan>{};
    for (final span in normalized) {
      if (byId.containsKey(span.id)) {
        throw FormatException('duplicate span id ${span.id}');
      }
      byId[span.id] = span;
    }
    final childIds = <String, List<String>>{
      for (final span in normalized) span.id: <String>[],
    };
    final roots = <_RawSpan>[];
    for (final span in normalized) {
      final parentId = span.parentId;
      if (parentId == null || parentId.isEmpty) {
        roots.add(span);
        continue;
      }
      if (!byId.containsKey(parentId)) {
        throw FormatException(
          'span ${span.id} references unknown parent $parentId',
        );
      }
      childIds[parentId]!.add(span.id);
    }
    final depths = <String, int>{};
    int depthOf(String id, Set<String> visiting) {
      final cached = depths[id];
      if (cached != null) return cached;
      if (!visiting.add(id)) {
        throw FormatException('span parent cycle at $id');
      }
      final parentId = byId[id]!.parentId;
      final depth = parentId == null || parentId.isEmpty
          ? 0
          : depthOf(parentId, visiting) + 1;
      visiting.remove(id);
      depths[id] = depth;
      return depth;
    }

    for (final span in normalized) {
      depthOf(span.id, <String>{});
    }
    final built = <String, TraceSpanNode>{};
    TraceSpanNode build(String id) {
      final existing = built[id];
      if (existing != null) return existing;
      final raw = byId[id]!;
      final children = <TraceSpanNode>[];
      for (final childId in childIds[id]!) {
        children.add(build(childId));
      }
      children.sort((a, b) {
        final byStart = a.startUs.compareTo(b.startUs);
        return byStart != 0 ? byStart : a.id.compareTo(b.id);
      });
      final node = TraceSpanNode(
        id: raw.id,
        parentId: raw.parentId,
        name: raw.name,
        tag: raw.tag,
        lane: raw.lane,
        startUs: raw.startUs,
        durationUs: raw.durationUs,
        depth: depths[raw.id]!,
        attrs: raw.attrs,
        children: List<TraceSpanNode>.unmodifiable(children),
      );
      built[id] = node;
      return node;
    }

    final rootSpans = <TraceSpanNode>[for (final raw in roots) build(raw.id)];
    rootSpans.sort((a, b) {
      final byStart = a.startUs.compareTo(b.startUs);
      return byStart != 0 ? byStart : a.id.compareTo(b.id);
    });
    final allSpans = built.values.toList(growable: false)
      ..sort((a, b) {
        final byStart = a.startUs.compareTo(b.startUs);
        if (byStart != 0) return byStart;
        final byDepth = a.depth.compareTo(b.depth);
        return byDepth != 0 ? byDepth : a.id.compareTo(b.id);
      });
    final lanes = <String>[];
    final laneIndexes = <String, int>{};
    final spansByLane = <String, List<TraceSpanNode>>{};
    for (final span in allSpans) {
      if (!laneIndexes.containsKey(span.lane)) {
        laneIndexes[span.lane] = lanes.length;
        lanes.add(span.lane);
        spansByLane[span.lane] = <TraceSpanNode>[];
      }
      spansByLane[span.lane]!.add(span);
    }
    final totalUs = allSpans.map((span) => span.endUs).reduce(math.max);
    final events = <TraceEventRecord>[
      for (final event in otherEvents)
        TraceEventRecord(
          timestampUs: event.timestampUs - originUs,
          tag: event.tag,
          type: event.type,
          fields: event.fields,
        ),
    ]..sort((a, b) => a.timestampUs.compareTo(b.timestampUs));
    final spansById = <String, TraceSpanNode>{
      for (final span in allSpans) span.id: span,
    };
    final frozenByLane = <String, List<TraceSpanNode>>{
      for (final entry in spansByLane.entries)
        entry.key: List<TraceSpanNode>.unmodifiable(entry.value),
    };
    return TraceDocument._(
      List<TraceSpanNode>.unmodifiable(allSpans),
      List<TraceSpanNode>.unmodifiable(rootSpans),
      List<String>.unmodifiable(lanes),
      List<TraceEventRecord>.unmodifiable(events),
      totalUs,
      spansById,
      laneIndexes,
      frozenByLane,
    );
  }

  /// The deterministic demo trace parsed from [demoTraceJsonl].
  static final TraceDocument demo = TraceDocument.parseJsonl(demoTraceJsonl);

  /// All spans in waterfall order (start time, then depth, then id).
  final List<TraceSpanNode> spans;

  /// Root spans in start-time order.
  final List<TraceSpanNode> rootSpans;

  /// Service lanes in order of first span appearance.
  final List<String> lanes;

  /// Non-span TuiTrace events with timestamps normalized to trace origin.
  final List<TraceEventRecord> events;

  /// Wall-clock length of the trace in microseconds.
  final int totalUs;

  final Map<String, TraceSpanNode> _spansById;
  final Map<String, int> _laneIndexes;
  final Map<String, List<TraceSpanNode>> _spansByLane;

  /// Trace title derived from the first root span.
  String get title => rootSpans.isEmpty ? 'trace' : rootSpans.first.name;

  /// Number of spans in the document.
  int get spanCount => spans.length;

  /// Number of service lanes.
  int get laneCount => lanes.length;

  /// First root span; the demo trace has exactly one root.
  TraceSpanNode get root => rootSpans.first;

  /// Looks up a span by id, or returns `null` when unknown.
  TraceSpanNode? spanById(String id) => _spansById[id];

  /// Lane index for [lane], or `null` when absent.
  int? laneIndexOf(String lane) => _laneIndexes[lane];

  /// Spans on [lane] in start-time order.
  List<TraceSpanNode> spansInLane(String lane) =>
      _spansByLane[lane] ?? const <TraceSpanNode>[];
}

/// Geometry of one span bar inside the timeline, in cells.
final class TraceSpanBar {
  /// Creates a bar geometry.
  const TraceSpanBar({
    required this.x,
    required this.width,
    required this.clippedStart,
    required this.clippedEnd,
  });

  /// Starting cell offset from the timeline's left edge.
  final int x;

  /// Bar width in cells (always at least 1).
  final int width;

  /// Whether the span starts before the visible viewport.
  final bool clippedStart;

  /// Whether the span ends after the visible viewport.
  final bool clippedEnd;

  @override
  String toString() => 'TraceSpanBar($x+$width)';
}

/// Maps a span time range into a timeline viewport of [width] cells.
///
/// Returns `null` when the span is entirely outside the viewport, invalid, or
/// when [width] is non-positive. Partially visible spans are clipped to the
/// viewport; visible spans narrower than a cell still get a 1-cell bar.
TraceSpanBar? layoutTraceSpanBar({
  required int startUs,
  required int endUs,
  required int viewStartUs,
  required int viewSpanUs,
  required int width,
}) {
  if (width <= 0 || viewSpanUs <= 0 || endUs <= startUs) return null;
  final viewEndUs = viewStartUs + viewSpanUs;
  if (endUs <= viewStartUs || startUs >= viewEndUs) return null;
  final rawStart = (startUs - viewStartUs) / viewSpanUs * width;
  final rawEnd = (endUs - viewStartUs) / viewSpanUs * width;
  final startCell = rawStart.floor().clamp(0, width - 1).toInt();
  final endCell = rawEnd.ceil().clamp(startCell + 1, width).toInt();
  return TraceSpanBar(
    x: startCell,
    width: endCell - startCell,
    clippedStart: rawStart < 0,
    clippedEnd: rawEnd > width,
  );
}

/// Maps a trace timestamp to a fractional cell offset in the viewport.
double traceXForTime({
  required int timeUs,
  required int viewStartUs,
  required int viewSpanUs,
  required int width,
}) {
  if (viewSpanUs <= 0 || width <= 0) return 0;
  return (timeUs - viewStartUs) / viewSpanUs * width;
}

/// Maps a cell offset back to a timestamp clamped to the viewport bounds.
int traceTimeForX({
  required num x,
  required int viewStartUs,
  required int viewSpanUs,
  required int width,
}) {
  final viewEndUs = viewStartUs + viewSpanUs;
  if (width <= 0 || viewSpanUs <= 0) return viewStartUs;
  final clampedX = x.clamp(0, width);
  return (viewStartUs + (clampedX / width * viewSpanUs).round())
      .clamp(viewStartUs, viewEndUs)
      .toInt();
}

/// Chooses a readable ruler tick interval for the viewport and width.
int chooseTraceTickStepUs({required int viewSpanUs, required int width}) {
  const steps = <int>[
    10000,
    20000,
    50000,
    100000,
    250000,
    500000,
    1000000,
    2500000,
    5000000,
    10000000,
    30000000,
    60000000,
  ];
  if (viewSpanUs <= 0 || width <= 0) return steps.last;
  for (final step in steps) {
    final cells = step / viewSpanUs * width;
    if (cells >= 9) return step;
  }
  return steps.last;
}

/// Color for each [TraceTag] category used by the waterfall bars.
UvRgb traceTagColor(TraceTag tag) {
  return switch (tag) {
    TraceTag.input => const UvRgb(96, 196, 255),
    TraceTag.queue => const UvRgb(255, 184, 92),
    TraceTag.dispatch => const UvRgb(190, 140, 255),
    TraceTag.rebuild => const UvRgb(255, 112, 128),
    TraceTag.layout => const UvRgb(92, 220, 156),
    TraceTag.paint => const UvRgb(255, 116, 188),
    TraceTag.render => const UvRgb(118, 206, 255),
    TraceTag.flush => const UvRgb(244, 214, 96),
    TraceTag.focus => const UvRgb(112, 234, 216),
    TraceTag.scroll => const UvRgb(178, 164, 255),
    TraceTag.metrics => const UvRgb(236, 236, 236),
    TraceTag.cmd => const UvRgb(178, 226, 104),
    TraceTag.general => const UvRgb(160, 172, 188),
  };
}

/// Resolved detail model for the currently selected span.
final class TraceSpanDetail {
  /// Creates a detail snapshot.
  const TraceSpanDetail({
    required this.span,
    required this.parent,
    required this.laneIndex,
    required this.childCount,
    required this.descendantCount,
  });

  /// Selected span.
  final TraceSpanNode span;

  /// Parent span, or `null` for a root.
  final TraceSpanNode? parent;

  /// Zero-based lane row of [span].
  final int laneIndex;

  /// Number of direct children.
  final int childCount;

  /// Number of nested descendants at all depths.
  final int descendantCount;

  /// Sorted `key=value` lines for the detail panel attrs section.
  List<String> get attributeLines {
    final entries = span.attrs.entries.toList(growable: false)
      ..sort((a, b) => a.key.compareTo(b.key));
    return <String>[for (final entry in entries) '${entry.key}=${entry.value}'];
  }
}

/// Headless trace viewer state, viewport, playhead, and painter.
final class TraceCore {
  /// Creates a trace viewer, defaulting to [TraceDocument.demo].
  TraceCore({TraceDocument? document, this.playing = true})
    : document = document ?? TraceDocument.demo {
    if (this.document.spans.isEmpty) {
      throw ArgumentError('trace document has no spans');
    }
    _viewSpanUs = this.document.totalUs;
    _selectedSpanId = this.document.root.id;
  }

  /// Demo frame rate.
  static const int tickFps = 60;

  /// Playhead step in microseconds for `,` / `.` scrubbing.
  static const int scrubStepUs = 100000;

  /// Smallest zoom window in microseconds.
  static const int minimumZoomUs = 20000;

  /// Multiplicative zoom step for `+` / `-`.
  static const double zoomFactor = 1.4;

  /// Viewport pan fraction for left/right keys.
  static const double panFraction = 0.1;

  /// Parsed trace document.
  final TraceDocument document;

  int _viewStartUs = 0;
  late int _viewSpanUs;
  int _playheadUs = 0;
  late String _selectedSpanId;

  /// Total trace duration in microseconds.
  int get totalUs => document.totalUs;

  /// Left edge of the visible time viewport.
  int get viewStartUs => _viewStartUs;

  /// Right edge of the visible time viewport.
  int get viewEndUs => _viewStartUs + _viewSpanUs;

  /// Width of the visible time viewport.
  int get viewSpanUs => _viewSpanUs;

  /// Current playhead timestamp in microseconds.
  int get playheadUs => _playheadUs;

  /// Whether the playhead advances on frame ticks.
  bool playing;

  /// Currently selected span id.
  String get selectedSpanId => _selectedSpanId;

  /// Currently selected span node.
  TraceSpanNode get selectedSpan =>
      document.spanById(_selectedSpanId) ?? document.root;

  /// Lane row index of the selected span.
  int get selectedLaneIndex => document.laneIndexOf(selectedSpan.lane) ?? 0;

  /// Smallest permitted zoom viewport for this document.
  int get minZoomSpanUs => math.min(minimumZoomUs, totalUs);

  /// Whether the viewport can zoom in further.
  bool get canZoomIn => _viewSpanUs > minZoomSpanUs;

  /// Whether the viewport can zoom out further.
  bool get canZoomOut => _viewSpanUs < totalUs;

  /// Detail snapshot synchronized with the selected span.
  TraceSpanDetail get detail {
    final span = selectedSpan;
    return TraceSpanDetail(
      span: span,
      parent: span.parentId == null ? null : document.spanById(span.parentId!),
      laneIndex: document.laneIndexOf(span.lane) ?? 0,
      childCount: span.childCount,
      descendantCount: span.descendantCount,
    );
  }

  /// Fractional x offset of [timeUs] inside a timeline [width] cells wide.
  double xForTime(int timeUs, int width) => traceXForTime(
    timeUs: timeUs,
    viewStartUs: _viewStartUs,
    viewSpanUs: _viewSpanUs,
    width: width,
  );

  /// Timestamp at cell [x] in a timeline [width] cells wide.
  int timeForX(num x, int width) => traceTimeForX(
    x: x,
    viewStartUs: _viewStartUs,
    viewSpanUs: _viewSpanUs,
    width: width,
  );

  /// Bar geometry for [span] in a timeline [width] cells wide.
  TraceSpanBar? spanBar(TraceSpanNode span, int width) => layoutTraceSpanBar(
    startUs: span.startUs,
    endUs: span.endUs,
    viewStartUs: _viewStartUs,
    viewSpanUs: _viewSpanUs,
    width: width,
  );

  /// Zooms the viewport by [factor] around the playhead, clamped to bounds.
  ///
  /// `factor > 1` zooms in; `0 < factor < 1` zooms out. The viewport never
  /// shrinks below [minimumZoomUs] (or the full trace when shorter) and never
  /// extends past `[0, totalUs]`.
  void zoomBy(double factor) {
    if (!factor.isFinite || factor <= 0) return;
    final newSpan = (_viewSpanUs / factor)
        .round()
        .clamp(minZoomSpanUs, totalUs)
        .toInt();
    final anchor = _playheadUs.clamp(_viewStartUs, viewEndUs).toInt();
    final fraction = _viewSpanUs == 0
        ? 0.0
        : (anchor - _viewStartUs) / _viewSpanUs;
    final newStart = (anchor - (newSpan * fraction).round())
        .clamp(0, totalUs - newSpan)
        .toInt();
    _viewStartUs = newStart;
    _viewSpanUs = newSpan;
  }

  /// Zooms in around the playhead by [zoomFactor].
  void zoomIn() => zoomBy(zoomFactor);

  /// Zooms out around the playhead by [zoomFactor].
  void zoomOut() => zoomBy(1 / zoomFactor);

  /// Pans the viewport by [fraction] of its current span, clamped to bounds.
  void panByFraction(double fraction) {
    if (!fraction.isFinite) return;
    final maxStart = totalUs - _viewSpanUs;
    final delta = (_viewSpanUs * fraction).round();
    _viewStartUs = (_viewStartUs + delta).clamp(0, maxStart).toInt();
  }

  /// Pans by whole timeline cells [cells] at a timeline [width] wide.
  void panByCells(int cells, int width) {
    if (width <= 0) return;
    panByFraction(cells / width);
  }

  /// Resets the viewport to the full trace range.
  void resetView() {
    _viewStartUs = 0;
    _viewSpanUs = totalUs;
  }

  /// Moves the playhead to [us], clamped to `[0, totalUs]`.
  void seekPlayhead(int us) {
    _playheadUs = us.clamp(0, totalUs).toInt();
  }

  /// Scrubs the playhead by [steps] times [scrubStepUs], clamped to bounds.
  void scrubBySteps(int steps) {
    seekPlayhead(_playheadUs + steps * scrubStepUs);
  }

  /// Sets play/pause state.
  void setPlaying(bool value) {
    playing = value;
  }

  /// Toggles play/pause state.
  void togglePlaying() {
    playing = !playing;
  }

  /// Advances the playhead by [delta] while playing, wrapping at [totalUs].
  void advance(Duration delta) {
    if (!playing || delta <= Duration.zero) return;
    final total = totalUs;
    if (total <= 0) return;
    _playheadUs = (_playheadUs + delta.inMicroseconds) % total;
  }

  /// Selects the span with [id]; returns `false` when unknown.
  bool selectSpan(String id) {
    if (document.spanById(id) == null) return false;
    _selectedSpanId = id;
    return true;
  }

  /// Selects the next span in waterfall order, wrapping at the ends.
  void selectNextSpan() {
    final spans = document.spans;
    if (spans.isEmpty) return;
    final index = spans.indexWhere((span) => span.id == _selectedSpanId);
    if (index == -1) {
      _selectedSpanId = spans.first.id;
      return;
    }
    _selectedSpanId = spans[(index + 1) % spans.length].id;
  }

  /// Selects the previous span in waterfall order, wrapping at the ends.
  void selectPreviousSpan() {
    final spans = document.spans;
    if (spans.isEmpty) return;
    final index = spans.indexWhere((span) => span.id == _selectedSpanId);
    if (index == -1) {
      _selectedSpanId = spans.first.id;
      return;
    }
    _selectedSpanId = spans[(index - 1 + spans.length) % spans.length].id;
  }

  /// Handles one key event and returns `true` when the app should quit.
  bool handleKey(KeyMsg msg) {
    final key = msg.key;
    if (key.isRelease) return false;
    if (_isCtrlC(key)) return true;
    if (key.type == KeyType.escape) return true;
    if (_isPlainRune(key, 0x71)) return true; // q
    if (_isSpaceKey(key)) {
      togglePlaying();
      return false;
    }
    switch (key.type) {
      case KeyType.up:
        selectPreviousSpan();
        return false;
      case KeyType.down:
        selectNextSpan();
        return false;
      case KeyType.left:
        panByFraction(-panFraction);
        return false;
      case KeyType.right:
        panByFraction(panFraction);
        return false;
      default:
        break;
    }
    if (_isPlainRune(key, 0x6b)) {
      selectPreviousSpan();
    } else if (_isPlainRune(key, 0x6a)) {
      selectNextSpan();
    } else if (_isPlainRune(key, 0x68)) {
      panByFraction(-panFraction);
    } else if (_isPlainRune(key, 0x6c)) {
      panByFraction(panFraction);
    } else if (_isPlainRune(key, 0x2b) || _isPlainRune(key, 0x3d)) {
      zoomIn(); // + / =
    } else if (_isPlainRune(key, 0x2d) || _isPlainRune(key, 0x5f)) {
      zoomOut(); // - / _
    } else if (_isPlainRune(key, 0x2c)) {
      scrubBySteps(-1); // ,
    } else if (_isPlainRune(key, 0x2e)) {
      scrubBySteps(1); // .
    } else if (_isPlainRune(key, 0x72)) {
      resetView(); // r
    }
    return false;
  }

  /// Handles mouse wheel zoom and pan.
  void handleMouse(MouseMsg msg) {
    if (msg.action != MouseAction.wheel) return;
    switch (msg.button) {
      case MouseButton.wheelUp:
        zoomIn();
      case MouseButton.wheelDown:
        zoomOut();
      case MouseButton.wheelLeft:
        panByFraction(-panFraction);
      case MouseButton.wheelRight:
        panByFraction(panFraction);
      default:
        break;
    }
  }

  /// Plain-text fallback for non-frame renderers.
  String fallbackText() {
    final span = selectedSpan;
    return 'TRACE ${document.title} ${formatTraceDuration(totalUs)} '
        '${document.lanes.length} lanes ${document.spanCount} spans '
        'selected ${span.name} '
        'view ${formatTraceDuration(_viewStartUs)}-${formatTraceDuration(viewEndUs)} '
        'head ${formatTraceDuration(_playheadUs)} '
        '${playing ? 'PLAYING' : 'PAUSED'}';
  }

  String _headerText(int width) {
    final state = playing ? 'PLAYING' : 'PAUSED';
    final full =
        'TRACE ${document.title}  ${document.lanes.length} lanes  '
        '${document.spanCount} spans  total ${formatTraceDuration(totalUs)}  '
        'view ${formatTraceDuration(_viewStartUs)}-${formatTraceDuration(viewEndUs)}  '
        'head ${formatTraceDuration(_playheadUs)}  $state';
    if (width >= full.length) return full;
    final short =
        'TRACE ${document.title}  ${formatTraceDuration(totalUs)}  '
        'head ${formatTraceDuration(_playheadUs)}  $state';
    if (width >= short.length) return short;
    return 'TRACE ${document.title} $state';
  }

  String _footerText(int width) {
    const full =
        ' space pause  ,/. scrub  +/- zoom  <-/-> pan  up/down span  '
        'r reset view  q quit';
    if (width >= full.length) return full;
    const compact = ' space  ,. scrub  +/- zoom  up/down  r reset  q quit';
    if (width >= compact.length) return compact;
    return ' space  q quit';
  }

  /// Paints the trace header, waterfall, detail panel, and footer.
  void paint(Screen screen) {
    final bounds = screen.bounds();
    if (bounds.isEmpty) return;
    if (bounds.width < 24 || bounds.height < 6) {
      _writeTraceText(
        screen,
        bounds,
        bounds.minX,
        bounds.minY,
        _fitTraceText('TRACE ${document.title}', bounds.width),
        _traceHeaderStyle,
      );
      return;
    }
    final headerY = bounds.minY;
    final footerY = bounds.maxY - 1;
    _writeTraceText(
      screen,
      bounds,
      bounds.minX,
      headerY,
      _fitTraceText(_headerText(bounds.width), bounds.width),
      _traceHeaderStyle,
    );
    _writeTraceText(
      screen,
      bounds,
      bounds.minX,
      footerY,
      _fitTraceText(_footerText(bounds.width), bounds.width),
      _traceFooterStyle,
    );
    final contentTop = bounds.minY + 1;
    final contentHeight = bounds.height - 2;
    if (contentHeight <= 0) return;
    final wide = bounds.width >= 76 && bounds.height >= 12;
    if (wide) {
      final sidebarWidth = bounds.width >= 100 ? 34 : 28;
      final waterfallWidth = bounds.width - sidebarWidth - 1;
      final splitX = bounds.minX + waterfallWidth;
      for (var y = contentTop; y < contentTop + contentHeight; y++) {
        screen.setCell(splitX, y, Cell(content: '│', style: _traceMutedStyle));
      }
      _paintWaterfall(
        screen,
        bounds.minX,
        contentTop,
        waterfallWidth,
        contentHeight,
      );
      _paintDetail(screen, splitX + 1, contentTop, sidebarWidth, contentHeight);
    } else {
      final detailHeight = contentHeight >= 16
          ? 6
          : (contentHeight >= 11 ? 4 : 0);
      final waterfallHeight = contentHeight - detailHeight;
      _paintWaterfall(
        screen,
        bounds.minX,
        contentTop,
        bounds.width,
        waterfallHeight,
      );
      if (detailHeight > 0) {
        _paintDetail(
          screen,
          bounds.minX,
          contentTop + waterfallHeight,
          bounds.width,
          detailHeight,
        );
      }
    }
  }

  void _paintWaterfall(
    Screen screen,
    int left,
    int top,
    int width,
    int height,
  ) {
    if (width <= 0 || height <= 0) return;
    final labelWidth = width >= 40 ? 9 : 6;
    final timelineX = left + labelWidth + 1;
    final timelineWidth = width - labelWidth - 1;
    if (timelineWidth <= 0) return;
    final rulerY = top;
    for (var x = 0; x < timelineWidth; x++) {
      screen.setCell(
        timelineX + x,
        rulerY,
        Cell(content: '─', style: _traceMutedStyle),
      );
    }
    final stepUs = chooseTraceTickStepUs(
      viewSpanUs: _viewSpanUs,
      width: timelineWidth,
    );
    final firstTick = ((_viewStartUs + stepUs - 1) ~/ stepUs) * stepUs;
    var lastLabelEnd = -100;
    for (var t = firstTick; t <= viewEndUs; t += stepUs) {
      final x = xForTime(t, timelineWidth).floor();
      if (x < 0 || x >= timelineWidth) continue;
      final label = formatTraceDuration(t);
      if (x > lastLabelEnd) {
        _writeTraceText(
          screen,
          rect(timelineX, rulerY, timelineWidth, 1),
          timelineX + x,
          rulerY,
          label,
          _traceRulerStyle,
        );
        lastLabelEnd = x + label.length + 1;
      } else {
        screen.setCell(
          timelineX + x,
          rulerY,
          Cell(content: '┬', style: _traceRulerStyle),
        );
      }
    }
    for (final event in document.events) {
      if (event.timestampUs < _viewStartUs || event.timestampUs > viewEndUs) {
        continue;
      }
      final x = xForTime(
        event.timestampUs,
        timelineWidth,
      ).floor().clamp(0, timelineWidth - 1).toInt();
      screen.setCell(
        timelineX + x,
        rulerY,
        Cell(
          content: '◆',
          style: UvStyle(fg: traceTagColor(event.tag), attrs: Attr.bold),
        ),
      );
    }
    final laneRows = height - 1;
    if (laneRows <= 0) return;
    final lanes = document.lanes;
    final selectedLane = selectedLaneIndex;
    final firstLane = lanes.length > laneRows
        ? (selectedLane - laneRows ~/ 2)
              .clamp(0, lanes.length - laneRows)
              .toInt()
        : 0;
    final laneDrawCount = math.min(laneRows, lanes.length - firstLane);
    for (var row = 0; row < laneDrawCount; row++) {
      final lane = lanes[firstLane + row];
      final y = top + 1 + row;
      final laneSpans = document.spansInLane(lane);
      final laneTag = laneSpans.isNotEmpty
          ? laneSpans.first.tag
          : TraceTag.general;
      final label = _fitTraceText(' $lane', labelWidth);
      _writeTraceText(
        screen,
        rect(left, y, labelWidth, 1),
        left,
        y,
        label,
        UvStyle(
          fg: traceTagColor(laneTag),
          attrs: lane == selectedSpan.lane ? Attr.bold : 0,
        ),
      );
      screen.setCell(
        left + labelWidth,
        y,
        Cell(content: '│', style: _traceMutedStyle),
      );
      final visible = <TraceSpanNode>[];
      for (final span in laneSpans) {
        if (span.endUs <= _viewStartUs || span.startUs >= viewEndUs) continue;
        visible.add(span);
      }
      visible.sort((a, b) {
        if (a.id == _selectedSpanId) return 1;
        if (b.id == _selectedSpanId) return -1;
        final byDuration = b.durationUs.compareTo(a.durationUs);
        return byDuration != 0 ? byDuration : a.startUs.compareTo(b.startUs);
      });
      for (final span in visible) {
        final bar = spanBar(span, timelineWidth);
        if (bar == null) continue;
        _paintSpanBar(
          screen,
          timelineX,
          y,
          timelineWidth,
          bar,
          span,
          span.id == _selectedSpanId,
        );
      }
    }
    if (_playheadUs >= _viewStartUs && _playheadUs <= viewEndUs) {
      final px =
          timelineX +
          xForTime(
            _playheadUs,
            timelineWidth,
          ).floor().clamp(0, timelineWidth - 1).toInt();
      final maxY = top + laneDrawCount;
      for (var y = top; y <= maxY; y++) {
        screen.setCell(px, y, Cell(content: '│', style: _tracePlayheadStyle));
      }
    }
  }

  void _paintSpanBar(
    Screen screen,
    int timelineX,
    int y,
    int timelineWidth,
    TraceSpanBar bar,
    TraceSpanNode span,
    bool selected,
  ) {
    final color = traceTagColor(span.tag);
    final startX = timelineX + bar.x;
    final barWidth = math.min(bar.width, timelineX + timelineWidth - startX);
    if (barWidth <= 0) return;
    if (barWidth >= 4) {
      final runes = span.name.runes.toList(growable: false);
      for (var i = 0; i < barWidth; i++) {
        final content = i < runes.length ? String.fromCharCode(runes[i]) : ' ';
        screen.setCell(
          startX + i,
          y,
          Cell(
            content: content,
            style: UvStyle(
              fg: selected
                  ? const UvRgb(255, 255, 255)
                  : const UvRgb(12, 18, 28),
              bg: color,
              attrs: selected ? Attr.bold : 0,
            ),
          ),
        );
      }
    } else {
      for (var i = 0; i < barWidth; i++) {
        screen.setCell(
          startX + i,
          y,
          Cell(
            content: '█',
            style: UvStyle(fg: color, attrs: selected ? Attr.bold : 0),
          ),
        );
      }
    }
  }

  void _paintDetail(Screen screen, int left, int top, int width, int height) {
    if (width <= 0 || height <= 0) return;
    final detail = this.detail;
    final lines = <(String, UvStyle)>[
      ('SPAN DETAIL', _traceAccentStyle),
      ('name ${detail.span.name}', _traceDetailStyle),
      ('service ${detail.span.lane}', _traceDetailStyle),
      ('category ${detail.span.tag.name}', _traceDetailStyle),
      ('start ${formatTraceDuration(detail.span.startUs)}', _traceDetailStyle),
      (
        'duration ${formatTraceDuration(detail.span.durationUs)}',
        _traceDetailStyle,
      ),
      ('end ${formatTraceDuration(detail.span.endUs)}', _traceDetailStyle),
      (
        'depth ${detail.span.depth}  lane ${detail.laneIndex + 1}/${document.lanes.length}',
        _traceDetailStyle,
      ),
      (
        'children ${detail.childCount}  descendants ${detail.descendantCount}',
        _traceDetailStyle,
      ),
      ('parent ${detail.parent?.name ?? '-'}', _traceDetailStyle),
      ('id ${detail.span.id}', _traceMutedStyle),
      ('', _traceMutedStyle),
      if (detail.span.children.isNotEmpty) ...[
        ('CHILDREN', _tracePanelTitleStyle),
        for (final child in detail.span.children)
          ('- ${child.name}', _traceDetailStyle),
        ('', _traceMutedStyle),
      ],
      ('ATTRS', _tracePanelTitleStyle),
      ...detail.attributeLines.isEmpty
          ? <(String, UvStyle)>[('(none)', _traceMutedStyle)]
          : <(String, UvStyle)>[
              for (final line in detail.attributeLines)
                (line, _traceDetailStyle),
            ],
    ];
    var y = top;
    for (final line in lines) {
      if (y >= top + height) break;
      _writeTraceText(
        screen,
        rect(left, y, width, 1),
        left,
        y,
        _fitTraceText(line.$1, width),
        line.$2,
      );
      y++;
    }
  }
}

/// TEA wrapper around the headless [TraceCore].
final class TraceDemoModel implements Model, FrameTickModel {
  /// Creates the demo, optionally wrapping an existing [trace] core.
  TraceDemoModel({TraceCore? trace}) : trace = trace ?? TraceCore();

  /// Headless trace viewer state.
  final TraceCore trace;

  /// Frame rate used by the demo.
  static const int tickFps = TraceCore.tickFps;

  Canvas? _buffer;

  @override
  bool get wantsFrameTicks => trace.playing;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case FrameTickMsg(:final delta):
        trace.advance(delta);
      case final KeyMsg keyMsg:
        if (trace.handleKey(keyMsg)) return (this, Cmd.quit());
      case final MouseMsg mouseMsg:
        trace.handleMouse(mouseMsg);
      case _:
        break;
    }
    return (this, null);
  }

  @override
  Object view() => FrameView(
    content: trace.fallbackText(),
    windowTitle: 'Artisanal trace demo',
    paint: _paint,
  );

  void _paint(Frame frame) {
    final area = frame.area;
    if (area.width <= 0 || area.height <= 0) return;
    final canvas = _buffer ??= Canvas(area.width, area.height);
    if (canvas.width() != area.width || canvas.height() != area.height) {
      canvas.resize(area.width, area.height);
    }
    canvas.clear();
    trace.paint(canvas);
    frame.write(canvas.render(trimTrailing: false), target: area, wrap: false);
  }
}

const UvStyle _traceHeaderStyle = UvStyle(
  fg: UvRgb(112, 220, 255),
  attrs: Attr.bold,
);
const UvStyle _traceFooterStyle = UvStyle(fg: UvRgb(128, 144, 168));
const UvStyle _traceMutedStyle = UvStyle(fg: UvRgb(96, 110, 134));
const UvStyle _traceRulerStyle = UvStyle(fg: UvRgb(110, 130, 156));
const UvStyle _traceAccentStyle = UvStyle(
  fg: UvRgb(234, 240, 255),
  attrs: Attr.bold,
);
const UvStyle _tracePanelTitleStyle = UvStyle(
  fg: UvRgb(255, 214, 120),
  attrs: Attr.bold,
);
const UvStyle _traceDetailStyle = UvStyle(fg: UvRgb(196, 206, 224));
const UvStyle _tracePlayheadStyle = UvStyle(
  fg: UvRgb(255, 246, 160),
  attrs: Attr.bold,
);

String _fitTraceText(String text, int width) {
  if (width <= 0) return '';
  final runes = text.runes.toList(growable: false);
  if (runes.length <= width) return text;
  return String.fromCharCodes(runes.take(width));
}

void _writeTraceText(
  Screen screen,
  Rectangle clip,
  int x,
  int y,
  String text,
  UvStyle style,
) {
  if (y < clip.minY || y >= clip.maxY) return;
  var column = x;
  for (final rune in text.runes) {
    if (column >= clip.maxX) break;
    if (column >= clip.minX) {
      screen.setCell(
        column,
        y,
        Cell(content: String.fromCharCode(rune), style: style),
      );
    }
    column++;
  }
}

bool _isCtrlC(Key key) =>
    key.ctrl && key.runes.length == 1 && key.runes.first == 0x63;

bool _isPlainRune(Key key, int rune) =>
    !key.ctrl &&
    !key.alt &&
    !key.meta &&
    !key.hyper &&
    !key.superKey &&
    key.runes.length == 1 &&
    key.runes.first == rune;

bool _isSpaceKey(Key key) =>
    !key.ctrl &&
    !key.alt &&
    !key.meta &&
    !key.hyper &&
    !key.superKey &&
    (key.type == KeyType.space ||
        (key.type == KeyType.runes &&
            key.runes.length == 1 &&
            key.runes.first == 0x20));
