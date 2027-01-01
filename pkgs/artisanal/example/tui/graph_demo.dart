import 'dart:math' as math;

import 'package:artisanal/tui.dart';
import 'package:ultraviolet/ultraviolet.dart' hide Key, MouseMode, MouseButton;

/// Runtime settings shared by terminal and browser sessions.
List<ProgramOption> programOptions() => [.fullScreen(), .mouseCellMotion()];

/// A force-directed monorepo dependency graph on a braille canvas.
///
/// Run with:
///
/// ```sh
/// dart run example/tui/graph_demo.dart
/// ```
///
/// This follows the upstream `graph.ts` example meaning: a deterministic
/// monorepo package graph settled by a fixed-step force simulation, with
/// pointer drag/hover highlighting and dependency lighting. `tab` (or
/// `shift+tab`) selects a node, arrow keys nudge the selected node, dragging
/// a node pins it under the pointer, space pauses the physics, `r` restores
/// the seeded layout, and `q`, `esc`, or `ctrl+c` quit.
///
/// Like the earth/radar demos, [GraphModel] is the headless simulation and
/// painter (no terminal, timer, or wall clock), while [GraphDemoModel] is the
/// thin TEA shell that forwards ticks, keys, pointer events, and viewport
/// sizes and paints through a [FrameView].
///
/// Nodes live in normalized world coordinates with the body extent
/// `[-worldExtent, worldExtent]` on each axis. Rendering maps the world into a
/// 2x4 braille [PixelCanvas] using square dots, drawing edges with
/// [PixelCanvas.drawLine] and nodes with [PixelCanvas.drawCircle] before
/// writing labels and HUD cells over the blitted canvas.
Future<void> main() async {
  await runProgram(GraphDemoModel(), options: programOptions());
}

/// TEA wrapper around the headless [GraphModel].
final class GraphDemoModel implements Model, FrameTickModel {
  /// Creates the demo, optionally wrapping an existing [graph] model.
  GraphDemoModel({GraphModel? graph}) : graph = graph ?? GraphModel();

  /// Headless graph model and state.
  final GraphModel graph;

  Canvas? _buffer;

  @override
  bool get wantsFrameTicks => !graph.paused;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case FrameTickMsg(:final delta):
        graph.advance(delta);
      case final KeyMsg keyMsg:
        if (graph.handleKey(keyMsg)) return (this, Cmd.quit());
      case final MouseMsg mouseMsg:
        graph.handleMouse(mouseMsg);
      case WindowSizeMsg(:final width, :final height):
        graph.updateViewport(width, height);
      case _:
        break;
    }
    return (this, null);
  }

  @override
  Object view() => FrameView(
    content: graph.fallbackText(),
    windowTitle: 'Artisanal graph demo',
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
    graph.paint(canvas);
    frame.write(canvas.render(trimTrailing: false), target: area, wrap: false);
  }
}

/// One package node in the dependency graph.
final class GraphNode {
  /// Creates a node at the seeded layout position ([x], [y]).
  GraphNode({
    required this.id,
    required this.label,
    required this.role,
    required this.description,
    required this.x,
    required this.y,
  });

  /// Full package name.
  final String id;

  /// Short label drawn beside the node in the graph body.
  final String label;

  /// One-line role shown in the detail panel.
  final String role;

  /// Short description shown in the detail panel.
  final String description;

  /// Current world x coordinate.
  double x;

  /// Current world y coordinate.
  double y;

  /// Current world x velocity (units per second).
  double vx = 0;

  /// Current world y velocity (units per second).
  double vy = 0;
}

/// A directed dependency edge: [from] depends on [to].
final class GraphEdge {
  /// Creates an edge from node index [from] to node index [to].
  const GraphEdge({required this.from, required this.to});

  /// Index of the dependent node in [GraphModel.nodes].
  final int from;

  /// Index of the dependency node in [GraphModel.nodes].
  final int to;
}

/// Cell geometry for one graph paint pass.
final class GraphViewLayout {
  /// Creates a layout description.
  const GraphViewLayout({
    required this.headerY,
    required this.footerY,
    required this.graphArea,
    required this.detailArea,
    required this.sideDetail,
  });

  /// Screen row of the top header.
  final int headerY;

  /// Screen row of the bottom help line, or the header row for one-row views.
  final int footerY;

  /// Cell area used by the braille graph body.
  final Rectangle graphArea;

  /// Cell area used by the selected node detail panel; may be empty.
  final Rectangle detailArea;

  /// Whether the detail panel sits to the right of the graph.
  final bool sideDetail;
}

/// Headless force-directed graph model and painter.
final class GraphModel {
  /// Creates a graph model.
  ///
  /// [seed] deterministically places [nodes] around the centre. Physics
  /// always integrates in fixed [physicsRate] Hz steps through [FixedStep].
  GraphModel({this.seed = defaultSeed}) {
    final specs = defaultNodeSpecs;
    for (final spec in specs) {
      nodes.add(
        GraphNode(
          id: spec.id,
          label: spec.label,
          role: spec.role,
          description: spec.description,
          x: 0,
          y: 0,
        ),
      );
    }
    edges.addAll(defaultEdges);
    _fx = List<double>.filled(nodes.length, 0);
    _fy = List<double>.filled(nodes.length, 0);
    _seedLayout();
    _fixed = FixedStep(_integrateStep, rate: physicsRate);
  }

  /// Default deterministic seed for the initial layout.
  static const int defaultSeed = 20260117;

  /// Fixed physics rate in steps per second.
  static const double physicsRate = 120;

  /// Half-extent of the normalized world box on each axis.
  static const double worldExtent = 0.9;

  /// Edge spring rest length in world units.
  static const double restLength = 0.48;

  /// Spring stiffness for dependency edges.
  static const double springStiffness = 7.5;

  /// Pairwise node repulsion strength.
  static const double repulsion = 0.055;

  /// Pull toward the world origin.
  static const double centerGravity = 2.2;

  /// Exponential velocity damping per second.
  static const double damping = 4.6;

  /// Maximum node speed in world units per second.
  static const double maxSpeed = 3.5;

  /// Minimum pairwise distance used for repulsion, avoiding singularities.
  static const double minPairDistance = 0.12;

  /// Arrow-key nudging distance in world units.
  static const double keyMoveStep = 0.09;

  /// Deterministic default node set for this workspace's packages.
  static const List<
    ({String id, String label, String role, String description})
  >
  defaultNodeSpecs = [
    (
      id: 'ultraviolet',
      label: 'uv',
      role: 'renderer',
      description: 'Cell buffers, diff rendering, and terminal input.',
    ),
    (
      id: 'artisanal',
      label: 'core',
      role: 'toolkit',
      description: 'TEA runtime, styles, markdown, charts, and editor core.',
    ),
    (
      id: 'artisanal_widgets',
      label: 'widgets',
      role: 'widgets',
      description: 'Flutter-inspired widget framework.',
    ),
    (
      id: 'artisanal_test',
      label: 'test',
      role: 'PTY harness',
      description: 'PTY sessions, captures, and replay traces.',
    ),
    (
      id: 'artisanal_capture',
      label: 'capture',
      role: 'captures',
      description: 'Cell captures, PNG exports, and scenarios.',
    ),
    (
      id: 'flutter_artisanal',
      label: 'flutter',
      role: 'Flutter shell',
      description: 'Flutter rendering and input bridge.',
    ),
    (
      id: 'github_cli',
      label: 'gh_cli',
      role: 'app',
      description: 'GitHub terminal dashboard.',
    ),
    (
      id: 'artisanal_editor',
      label: 'editor',
      role: 'app',
      description: 'Editor application shell.',
    ),
    (
      id: 'opencode',
      label: 'opencode',
      role: 'app',
      description: 'Agent workspace application.',
    ),
    (
      id: 'artisanal_pty',
      label: 'pty',
      role: 'PTY backend',
      description: 'PTY backend adapters and process transport.',
    ),
    (
      id: 'flutter_cli_port',
      label: 'cli_port',
      role: 'example',
      description: 'Widget CLI dashboard port example.',
    ),
  ];

  /// Deterministic dependency edges matching the package pubspecs.
  static const List<GraphEdge> defaultEdges = [
    GraphEdge(from: 1, to: 0),
    GraphEdge(from: 2, to: 1),
    GraphEdge(from: 3, to: 0),
    GraphEdge(from: 4, to: 1),
    GraphEdge(from: 4, to: 2),
    GraphEdge(from: 4, to: 0),
    GraphEdge(from: 9, to: 1),
    GraphEdge(from: 9, to: 2),
    GraphEdge(from: 5, to: 1),
    GraphEdge(from: 5, to: 2),
    GraphEdge(from: 5, to: 0),
    GraphEdge(from: 10, to: 1),
    GraphEdge(from: 10, to: 2),
    GraphEdge(from: 6, to: 1),
    GraphEdge(from: 6, to: 2),
    GraphEdge(from: 6, to: 4),
    GraphEdge(from: 6, to: 0),
    GraphEdge(from: 7, to: 1),
    GraphEdge(from: 7, to: 9),
    GraphEdge(from: 7, to: 2),
    GraphEdge(from: 8, to: 1),
    GraphEdge(from: 8, to: 2),
  ];

  /// Layout seed.
  final int seed;

  /// Graph nodes in deterministic order.
  final List<GraphNode> nodes = <GraphNode>[];

  /// Directed dependency edges.
  final List<GraphEdge> edges = <GraphEdge>[];

  late final FixedStep _fixed;
  late final List<double> _fx;
  late final List<double> _fy;
  int _selectedIndex = 1;
  int? _hoveredIndex;
  int? _draggedIndex;
  double _dragOffsetX = 0;
  double _dragOffsetY = 0;
  int _viewportWidth = 80;
  int _viewportHeight = 24;
  bool _paused = false;
  _GraphSurface? _surface;

  /// Selected node index.
  int get selectedIndex => _selectedIndex;

  /// Selected node.
  GraphNode get selectedNode => nodes[_selectedIndex];

  /// Node currently under the pointer, if any.
  int? get hoveredIndex => _hoveredIndex;

  /// Node currently grabbed by pointer drag, if any.
  int? get draggedIndex => _draggedIndex;

  /// Whether physics integration is paused.
  bool get paused => _paused;

  /// Number of fixed physics steps run so far.
  int get stepCount => _fixed.ticks;

  /// Current cell viewport used for pointer hit-testing.
  int get viewportWidth => _viewportWidth;

  /// Current cell viewport height used for pointer hit-testing.
  int get viewportHeight => _viewportHeight;

  /// Node indices that [index] depends on (outgoing edges).
  List<int> dependenciesOf(int index) => [
    for (final edge in edges)
      if (edge.from == index) edge.to,
  ];

  /// Node indices that depend on [index] (incoming edges).
  List<int> dependentsOf(int index) => [
    for (final edge in edges)
      if (edge.to == index) edge.from,
  ];

  /// All node indices directly connected to [index].
  List<int> neighborsOf(int index) => {
    ...dependenciesOf(index),
    ...dependentsOf(index),
  }.toList(growable: false);

  /// Total incident edge count for [index].
  int degreeOf(int index) =>
      dependenciesOf(index).length + dependentsOf(index).length;

  /// Sets the pointer hit-test viewport size in cells.
  void updateViewport(int width, int height) {
    _viewportWidth = math.max(1, width);
    _viewportHeight = math.max(1, height);
  }

  /// Advances the fixed-step simulation by [elapsed].
  ///
  /// Negative durations and paused models are ignored.
  void advance(Duration elapsed) {
    if (elapsed <= Duration.zero || _paused) return;
    _fixed.advance(elapsed);
  }

  /// Toggles physics pause.
  void togglePause() {
    _paused = !_paused;
    _fixed.reset();
  }

  /// Restores the deterministic seeded layout and clears velocities.
  void resetLayout() {
    _draggedIndex = null;
    _hoveredIndex = null;
    _seedLayout();
    _fixed.reset();
  }

  /// Selects the node at [index], wrapping around the node list.
  void select(int index) {
    if (nodes.isEmpty) return;
    final count = nodes.length;
    _selectedIndex = ((index % count) + count) % count;
  }

  /// Moves the selected node by ([dx], [dy]) in world units.
  void moveSelectedBy(double dx, double dy) {
    if (nodes.isEmpty) return;
    final node = selectedNode;
    node.x = (node.x + dx).clamp(-worldExtent, worldExtent).toDouble();
    node.y = (node.y + dy).clamp(-worldExtent, worldExtent).toDouble();
    node.vx = 0;
    node.vy = 0;
  }

  /// Handles one key event and returns `true` when the app should quit.
  bool handleKey(KeyMsg msg) {
    final key = msg.key;
    if (key.isRelease) return false;
    if (_isCtrlC(key)) return true;
    if (key.type == KeyType.escape) return true;
    if (_isPlainRune(key, 0x71)) return true; // q
    if (key.type == KeyType.tab) {
      select(_selectedIndex + (key.shift ? -1 : 1));
      return false;
    }
    if (_isSpaceKey(key)) {
      togglePause();
      return false;
    }
    if (_isPlainRune(key, 0x72)) {
      resetLayout();
      return false;
    }
    switch (key.type) {
      case KeyType.left:
        moveSelectedBy(-keyMoveStep, 0);
      case KeyType.right:
        moveSelectedBy(keyMoveStep, 0);
      case KeyType.up:
        moveSelectedBy(0, keyMoveStep);
      case KeyType.down:
        moveSelectedBy(0, -keyMoveStep);
      case _:
        break;
    }
    return false;
  }

  /// Handles a pointer press, motion, or release event.
  bool handleMouse(MouseMsg msg) {
    switch (msg.action) {
      case MouseAction.press:
        if (msg.button != MouseButton.left) return false;
        final hit = _hitTestCell(msg.x, msg.y);
        if (hit == null) return false;
        select(hit);
        _hoveredIndex = hit;
        _draggedIndex = hit;
        final world = _worldFromCell(msg.x, msg.y);
        if (world != null) {
          final node = nodes[hit];
          _dragOffsetX = node.x - world.x;
          _dragOffsetY = node.y - world.y;
        }
        return true;
      case MouseAction.motion:
        if (_draggedIndex != null) {
          final world = _worldFromCell(msg.x, msg.y);
          if (world != null) {
            final node = nodes[_draggedIndex!];
            node.x = (world.x + _dragOffsetX)
                .clamp(-worldExtent, worldExtent)
                .toDouble();
            node.y = (world.y + _dragOffsetY)
                .clamp(-worldExtent, worldExtent)
                .toDouble();
            node.vx = 0;
            node.vy = 0;
            _hoveredIndex = _draggedIndex;
          }
          return true;
        }
        _hoveredIndex = _hitTestCell(msg.x, msg.y);
        return _hoveredIndex != null;
      case MouseAction.release:
        if (_draggedIndex == null) return false;
        _draggedIndex = null;
        _hoveredIndex = _hitTestCell(msg.x, msg.y);
        return true;
      case MouseAction.wheel:
        return false;
    }
  }

  /// Layout used for pointer hit testing at the current viewport size.
  GraphViewLayout layoutFor(
    int width,
    int height, {
    int originX = 0,
    int originY = 0,
  }) {
    final headerY = originY;
    final footerY = originY + (height > 1 ? height - 1 : 0);
    final bodyTop = height >= 3 ? originY + 1 : originY;
    final bodyHeight = height >= 3 ? height - 2 : math.max(0, height);
    if (width <= 0 || bodyHeight <= 0) {
      return GraphViewLayout(
        headerY: headerY,
        footerY: footerY,
        graphArea: Rectangle(
          minX: originX,
          minY: bodyTop,
          maxX: originX,
          maxY: bodyTop,
        ),
        detailArea: Rectangle(
          minX: originX,
          minY: bodyTop,
          maxX: originX,
          maxY: bodyTop,
        ),
        sideDetail: false,
      );
    }
    if (width >= 76 && bodyHeight >= 8) {
      final detailWidth = math.min(32, math.max(24, width ~/ 3)).toInt();
      final graphWidth = width - detailWidth - 1;
      return GraphViewLayout(
        headerY: headerY,
        footerY: footerY,
        graphArea: rect(originX, bodyTop, graphWidth, bodyHeight),
        detailArea: rect(
          originX + width - detailWidth,
          bodyTop,
          detailWidth,
          bodyHeight,
        ),
        sideDetail: true,
      );
    }
    final detailHeight = bodyHeight >= 6
        ? math.min(6, math.max(3, bodyHeight ~/ 3)).toInt()
        : 0;
    final graphHeight = bodyHeight - detailHeight;
    return GraphViewLayout(
      headerY: headerY,
      footerY: footerY,
      graphArea: rect(originX, bodyTop, width, graphHeight),
      detailArea: rect(originX, bodyTop + graphHeight, width, detailHeight),
      sideDetail: false,
    );
  }

  /// Screen cell containing node [index] at the current viewport size.
  ({int x, int y}) nodeCell(int index) {
    final layout = layoutFor(_viewportWidth, _viewportHeight);
    final area = layout.graphArea;
    if (area.isEmpty || nodes.isEmpty) return (x: 0, y: 0);
    final projection = _projectionFor(area);
    final clampedIndex = index < 0
        ? 0
        : (index >= nodes.length ? nodes.length - 1 : index);
    final node = nodes[clampedIndex];
    final px = projection.centerX + node.x * projection.scale;
    final py = projection.centerY - node.y * projection.scale;
    final localX = (px ~/ 2).clamp(0, math.max(0, area.width - 1)).toInt();
    final localY = (py ~/ 4).clamp(0, math.max(0, area.height - 1)).toInt();
    return (x: area.minX + localX, y: area.minY + localY);
  }

  /// Plain-text fallback for non-frame renderers.
  String fallbackText() {
    final deps = dependenciesOf(_selectedIndex)
        .map((index) => nodes[index].id)
        .join(', ');
    final dependents = dependentsOf(_selectedIndex)
        .map((index) => nodes[index].id)
        .join(', ');
    return 'GRAPH nodes ${nodes.length} edges ${edges.length} '
        'selected ${selectedNode.id} (${selectedNode.role})\n'
        'depends on: ${deps.isEmpty ? '(none)' : deps}\n'
        'used by: ${dependents.isEmpty ? '(none)' : dependents}\n'
        'tab select, arrows move, drag node, space pause, r reset, q quit';
  }

  /// Paints the graph, labels, HUD, and detail panel into [screen].
  void paint(Screen screen) {
    final bounds = screen.bounds();
    if (bounds.isEmpty) return;
    final layout = layoutFor(
      bounds.width,
      bounds.height,
      originX: bounds.minX,
      originY: bounds.minY,
    );
    final graphArea = layout.graphArea;
    if (graphArea.isEmpty) return;

    final surface = _surfaceFor(graphArea.width, graphArea.height);
    final canvas = surface.canvas;
    canvas.clear();
    final projection = _projectionFor(graphArea);
    final points = <({int x, int y})>[];
    for (final node in nodes) {
      points.add((
        x: (projection.centerX + node.x * projection.scale).round(),
        y: (projection.centerY - node.y * projection.scale).round(),
      ));
    }

    final selected = _selectedIndex;
    final hovered = _hoveredIndex;
    for (final edge in edges) {
      final from = edge.from;
      final to = edge.to;
      final color = _edgeColorFor(from, to, selected, hovered);
      canvas.drawLine(
        points[from].x,
        points[from].y,
        points[to].x,
        points[to].y,
        color,
      );
    }

    final neighbors = neighborsOf(selected).toSet();
    for (var i = 0; i < nodes.length; i++) {
      final point = points[i];
      final isSelected = i == selected;
      final isHovered = i == hovered;
      if (isSelected) {
        canvas.drawCircle(
          point.x,
          point.y,
          4,
          _selectedNodeColor,
          filled: true,
        );
        canvas.drawCircle(point.x, point.y, 6, _selectedRingColor);
      } else if (isHovered) {
        canvas.drawCircle(point.x, point.y, 3, _hoverNodeColor, filled: true);
        canvas.drawCircle(point.x, point.y, 5, _hoverNodeColor);
      } else if (neighbors.contains(i)) {
        canvas.drawCircle(
          point.x,
          point.y,
          2,
          _neighborNodeColor,
          filled: true,
        );
      } else {
        canvas.drawCircle(point.x, point.y, 2, _nodeColor, filled: true);
      }
    }
    canvas.draw(screen, graphArea);

    if (layout.sideDetail && graphArea.maxX < layout.detailArea.minX) {
      final dividerX = graphArea.maxX;
      for (var y = graphArea.minY; y < graphArea.maxY; y++) {
        screen.setCell(dividerX, y, Cell(content: '|', style: _dividerStyle));
      }
    }

    for (var i = 0; i < nodes.length; i++) {
      if (graphArea.width < 18 || graphArea.height < 3) break;
      final point = points[i];
      final label = nodes[i].label;
      final labelX = graphArea.minX + (point.x ~/ 2) + 2;
      final labelY = graphArea.minY + (point.y ~/ 4);
      if (labelY < graphArea.minY || labelY >= graphArea.maxY) continue;
      if (labelX >= graphArea.maxX) continue;
      final style = i == selected
          ? _labelSelectedStyle
          : i == hovered
          ? _labelHoverStyle
          : neighbors.contains(i)
          ? _labelNeighborStyle
          : _labelStyle;
      _writeLine(
        screen,
        labelX,
        labelY,
        label,
        style,
        maxWidth: graphArea.maxX - labelX,
      );
    }

    _writeLine(
      screen,
      bounds.minX,
      layout.headerY,
      _headerText(),
      _headerStyle,
      maxWidth: bounds.width,
    );
    if (layout.footerY != layout.headerY) {
      _writeLine(
        screen,
        bounds.minX,
        layout.footerY,
        _footerText(bounds.width),
        _footerStyle,
        maxWidth: bounds.width,
      );
    }
    _paintDetail(screen, layout);
  }

  void _paintDetail(Screen screen, GraphViewLayout layout) {
    final area = layout.detailArea;
    if (area.isEmpty || nodes.isEmpty) return;
    final lines = _detailLines(area.height);
    for (var i = 0; i < lines.length && i < area.height; i++) {
      final line = lines[i];
      _writeLine(
        screen,
        area.minX,
        area.minY + i,
        line.text,
        line.style,
        maxWidth: area.width,
      );
    }
  }

  List<({String text, UvStyle style})> _detailLines(int maxRows) {
    final node = selectedNode;
    final deps = dependenciesOf(_selectedIndex);
    final dependents = dependentsOf(_selectedIndex);
    final lines = <({String text, UvStyle style})>[
      (text: 'SELECTED', style: _detailTitleStyle),
      (text: node.id, style: _detailNameStyle),
      (text: '${node.role} - ${node.description}', style: _detailBodyStyle),
      (
        text:
            'degree ${degreeOf(_selectedIndex)}  '
            'pos ${node.x.toStringAsFixed(2)},${node.y.toStringAsFixed(2)}',
        style: _detailDimStyle,
      ),
      (text: '', style: _detailBodyStyle),
      (text: 'depends on (${deps.length}):', style: _detailSectionStyle),
      for (final index in deps)
        (text: '- ${nodes[index].id}', style: _detailBodyStyle),
      (text: '', style: _detailBodyStyle),
      (text: 'used by (${dependents.length}):', style: _detailSectionStyle),
      for (final index in dependents)
        (text: '- ${nodes[index].id}', style: _detailBodyStyle),
    ];
    if (lines.length <= maxRows || maxRows <= 0) return lines;
    final kept = lines.sublist(0, maxRows);
    final hidden = lines.length - maxRows + 1;
    kept[maxRows - 1] = (text: '... +$hidden more', style: _detailDimStyle);
    return kept;
  }

  String _headerText() {
    final hovered = _hoveredIndex;
    final drag = _draggedIndex != null
        ? '  DRAG:${nodes[_draggedIndex!].label}'
        : '';
    final hover = hovered != null && hovered != _draggedIndex
        ? '  hover:${nodes[hovered].label}'
        : '';
    return 'GRAPH  nodes:${nodes.length}  edges:${edges.length}  '
        'selected:${selectedNode.label}  ${_paused ? 'PAUSED' : 'RUNNING'}'
        '$hover$drag';
  }

  String _footerText(int width) {
    if (width >= 78) {
      return 'tab select  arrows move  drag node  space pause  r reset  q quit';
    }
    if (width >= 50) {
      return 'tab select  arrows move  space pause  q quit';
    }
    return 'tab  arrows  space  q';
  }

  void _seedLayout() {
    final rng = math.Random(seed);
    const goldenAngle = 2.399963229728653;
    final count = nodes.length;
    for (var i = 0; i < count; i++) {
      final node = nodes[i];
      final jitter = (rng.nextDouble() - 0.5) * 0.5;
      final angle = i * goldenAngle + jitter;
      final ring = count <= 1
          ? 0.0
          : 0.16 + 0.62 * math.sqrt((i + 0.5) / count);
      final radius = ring * (0.86 + 0.28 * rng.nextDouble());
      node.x = math.cos(angle) * radius;
      node.y = math.sin(angle) * radius;
      node.vx = 0;
      node.vy = 0;
    }
  }

  void _integrateStep(double seconds) {
    final count = nodes.length;
    if (count == 0) return;
    for (var i = 0; i < count; i++) {
      final node = nodes[i];
      _fx[i] = -centerGravity * node.x;
      _fy[i] = -centerGravity * node.y;
    }

    final minDistSq = minPairDistance * minPairDistance;
    for (var i = 0; i < count; i++) {
      final a = nodes[i];
      for (var j = i + 1; j < count; j++) {
        final b = nodes[j];
        final dx = b.x - a.x;
        final dy = b.y - a.y;
        var distSq = dx * dx + dy * dy;
        var ux = 0.0;
        var uy = 0.0;
        if (distSq <= 1e-12) {
          ux = 1.0;
        } else {
          final dist = math.sqrt(distSq);
          ux = dx / dist;
          uy = dy / dist;
          if (distSq < minDistSq) distSq = minDistSq;
        }
        final force = repulsion / distSq;
        _fx[i] -= ux * force;
        _fy[i] -= uy * force;
        _fx[j] += ux * force;
        _fy[j] += uy * force;
      }
    }

    for (final edge in edges) {
      final a = nodes[edge.from];
      final b = nodes[edge.to];
      final dx = b.x - a.x;
      final dy = b.y - a.y;
      final dist = math.sqrt(dx * dx + dy * dy);
      if (dist <= 1e-9) continue;
      final ux = dx / dist;
      final uy = dy / dist;
      final force = springStiffness * (dist - restLength);
      _fx[edge.from] += ux * force;
      _fy[edge.from] += uy * force;
      _fx[edge.to] -= ux * force;
      _fy[edge.to] -= uy * force;
    }

    final damp = math.exp(-damping * seconds);
    for (var i = 0; i < count; i++) {
      final node = nodes[i];
      if (_draggedIndex == i) {
        node.vx = 0;
        node.vy = 0;
        continue;
      }
      var vx = (node.vx + _fx[i] * seconds) * damp;
      var vy = (node.vy + _fy[i] * seconds) * damp;
      final speed = math.sqrt(vx * vx + vy * vy);
      if (speed > maxSpeed) {
        final scale = maxSpeed / speed;
        vx *= scale;
        vy *= scale;
      }
      node.vx = vx;
      node.vy = vy;
      var nx = node.x + vx * seconds;
      var ny = node.y + vy * seconds;
      if (nx > worldExtent) {
        nx = worldExtent;
        node.vx = 0;
      } else if (nx < -worldExtent) {
        nx = -worldExtent;
        node.vx = 0;
      }
      if (ny > worldExtent) {
        ny = worldExtent;
        node.vy = 0;
      } else if (ny < -worldExtent) {
        ny = -worldExtent;
        node.vy = 0;
      }
      node.x = nx;
      node.y = ny;
    }
  }

  _GraphProjection _projectionFor(Rectangle graphArea) {
    final pixelWidth = graphArea.width * 2;
    final pixelHeight = graphArea.height * 4;
    final minDim = math.min(pixelWidth, pixelHeight);
    final scale = math.max(1.0, (minDim * 0.5 - 2.0) / (worldExtent * 1.05));
    return _GraphProjection(
      scale: scale,
      centerX: (pixelWidth - 1) / 2.0,
      centerY: (pixelHeight - 1) / 2.0,
    );
  }

  ({double x, double y})? _worldFromCell(int cellX, int cellY) {
    final layout = layoutFor(_viewportWidth, _viewportHeight);
    final area = layout.graphArea;
    if (area.isEmpty) return null;
    if (cellX < area.minX ||
        cellX >= area.maxX ||
        cellY < area.minY ||
        cellY >= area.maxY) {
      return null;
    }
    final projection = _projectionFor(area);
    final px = (cellX - area.minX) * 2 + 1.0;
    final py = (cellY - area.minY) * 4 + 2.0;
    return (
      x: (px - projection.centerX) / projection.scale,
      y: (projection.centerY - py) / projection.scale,
    );
  }

  int? _hitTestCell(int cellX, int cellY) {
    final layout = layoutFor(_viewportWidth, _viewportHeight);
    final area = layout.graphArea;
    if (area.isEmpty || nodes.isEmpty) return null;
    if (cellX < area.minX ||
        cellX >= area.maxX ||
        cellY < area.minY ||
        cellY >= area.maxY) {
      return null;
    }
    final projection = _projectionFor(area);
    final px = (cellX - area.minX) * 2 + 1.0;
    final py = (cellY - area.minY) * 4 + 2.0;
    var best = -1;
    var bestDistanceSq = 10.0 * 10.0;
    for (var i = 0; i < nodes.length; i++) {
      final node = nodes[i];
      final nx = projection.centerX + node.x * projection.scale;
      final ny = projection.centerY - node.y * projection.scale;
      final dx = px - nx;
      final dy = py - ny;
      final distanceSq = dx * dx + dy * dy;
      if (distanceSq <= bestDistanceSq) {
        bestDistanceSq = distanceSq;
        best = i;
      }
    }
    return best >= 0 ? best : null;
  }

  UvRgb _edgeColorFor(int from, int to, int selected, int? hovered) {
    if (from == selected) return _edgeOutColor;
    if (to == selected) return _edgeInColor;
    if (hovered != null && (from == hovered || to == hovered)) {
      return _edgeHoverColor;
    }
    return _edgeColor;
  }

  _GraphSurface _surfaceFor(int cellWidth, int cellHeight) {
    final existing = _surface;
    if (existing != null &&
        existing.cellWidth == cellWidth &&
        existing.cellHeight == cellHeight) {
      return existing;
    }
    final surface = _GraphSurface(
      cellWidth: cellWidth,
      cellHeight: cellHeight,
      canvas: PixelCanvas(
        cellWidth * 2,
        cellHeight * 4,
        mode: PixelCanvasMode.braille,
      ),
    );
    _surface = surface;
    return surface;
  }
}

final class _GraphProjection {
  const _GraphProjection({
    required this.scale,
    required this.centerX,
    required this.centerY,
  });

  final double scale;
  final double centerX;
  final double centerY;
}

final class _GraphSurface {
  const _GraphSurface({
    required this.cellWidth,
    required this.cellHeight,
    required this.canvas,
  });

  final int cellWidth;
  final int cellHeight;
  final PixelCanvas canvas;
}

const UvStyle _headerStyle = UvStyle(
  fg: UvRgb(140, 230, 255),
  attrs: Attr.bold,
);
const UvStyle _footerStyle = UvStyle(fg: UvRgb(130, 146, 168));
const UvStyle _detailTitleStyle = UvStyle(
  fg: UvRgb(255, 214, 102),
  attrs: Attr.bold,
);
const UvStyle _detailNameStyle = UvStyle(
  fg: UvRgb(238, 244, 252),
  attrs: Attr.bold,
);
const UvStyle _detailSectionStyle = UvStyle(
  fg: UvRgb(120, 220, 240),
  attrs: Attr.bold,
);
const UvStyle _detailBodyStyle = UvStyle(fg: UvRgb(178, 194, 214));
const UvStyle _detailDimStyle = UvStyle(fg: UvRgb(112, 128, 150));
const UvStyle _dividerStyle = UvStyle(fg: UvRgb(54, 70, 92));
const UvStyle _labelStyle = UvStyle(fg: UvRgb(98, 116, 140));
const UvStyle _labelNeighborStyle = UvStyle(fg: UvRgb(130, 190, 220));
const UvStyle _labelHoverStyle = UvStyle(
  fg: UvRgb(160, 240, 255),
  attrs: Attr.bold,
);
const UvStyle _labelSelectedStyle = UvStyle(
  fg: UvRgb(255, 232, 160),
  attrs: Attr.bold,
);

const UvRgb _edgeColor = UvRgb(46, 62, 80);
const UvRgb _edgeHoverColor = UvRgb(108, 150, 180);
const UvRgb _edgeOutColor = UvRgb(255, 196, 84);
const UvRgb _edgeInColor = UvRgb(84, 200, 230);
const UvRgb _nodeColor = UvRgb(96, 130, 170);
const UvRgb _neighborNodeColor = UvRgb(130, 200, 235);
const UvRgb _hoverNodeColor = UvRgb(150, 235, 255);
const UvRgb _selectedNodeColor = UvRgb(255, 214, 102);
const UvRgb _selectedRingColor = UvRgb(255, 240, 200);

void _writeLine(
  Screen screen,
  int x,
  int y,
  String text,
  UvStyle style, {
  required int maxWidth,
}) {
  final limit = math.min(text.length, math.max(0, maxWidth));
  for (var i = 0; i < limit; i++) {
    screen.setCell(x + i, y, Cell(content: text[i], style: style));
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
