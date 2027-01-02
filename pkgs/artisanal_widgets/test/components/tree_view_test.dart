import 'package:artisanal/bubbles.dart' as bubbles;
import 'package:artisanal/terminal.dart' show KeyType;
import 'package:artisanal/tui.dart'
    show Cmd, Msg, MouseAction, MouseButton, MouseMsg;
import 'package:artisanal_widgets/widgets.dart';
import 'package:test/test.dart';
import 'package:artisanal_widgets/testing.dart';

void main() {
  group('TreeViewNode', () {
    test('fromMap parses basic node', () {
      final node = TreeViewNode.fromMap({'label': 'Root'});
      expect(node.label, equals('Root'));
      expect(node.children, isEmpty);
      expect(node.icon, isNull);
      expect(node.expanded, isTrue);
    });

    test('fromMap accepts "name" as alternative to "label"', () {
      final node = TreeViewNode.fromMap({'name': 'Alt'});
      expect(node.label, equals('Alt'));
    });

    test('fromMap defaults to empty string when no label/name', () {
      final node = TreeViewNode.fromMap({});
      expect(node.label, equals(''));
    });

    test('fromMap parses children recursively', () {
      final node = TreeViewNode.fromMap({
        'label': 'Parent',
        'children': [
          {'label': 'Child1'},
          {'label': 'Child2', 'icon': '📄'},
        ],
      });
      expect(node.children, hasLength(2));
      expect(node.children[0].label, equals('Child1'));
      expect(node.children[1].label, equals('Child2'));
      expect(node.children[1].icon, equals('📄'));
    });

    test('fromMap parses icon', () {
      final node = TreeViewNode.fromMap({'label': 'F', 'icon': '📁'});
      expect(node.icon, equals('📁'));
    });

    test('fromMap parses expanded flag', () {
      final collapsed = TreeViewNode.fromMap({'label': 'C', 'expanded': false});
      expect(collapsed.expanded, isFalse);

      final expanded = TreeViewNode.fromMap({'label': 'E', 'expanded': true});
      expect(expanded.expanded, isTrue);
    });

    test('fromMap defaults expanded to true', () {
      final node = TreeViewNode.fromMap({'label': 'X'});
      expect(node.expanded, isTrue);
    });
  });

  group('TreeView', () {
    test('renders single root node label', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(
        TreeView.model(
          model: treeModelFromNodes([TreeViewNode(label: 'Root')]),
          showExpandIndicators: false,
          showSelection: false,
        ),
      );

      expect(tester.find.text('Root'), isTrue);
    });

    test('renders multiple root nodes', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(
        TreeView.model(
          model: treeModelFromNodes([
            TreeViewNode(label: 'First'),
            TreeViewNode(label: 'Second'),
            TreeViewNode(label: 'Third'),
          ]),
          showExpandIndicators: false,
          showSelection: false,
        ),
      );

      expect(tester.find.text('First'), isTrue);
      expect(tester.find.text('Second'), isTrue);
      expect(tester.find.text('Third'), isTrue);
    });

    test('renders child nodes with connectors', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(
        TreeView.model(
          model: treeModelFromNodes([
            TreeViewNode(
              label: 'Parent',
              children: [TreeViewNode(label: 'Child')],
            ),
          ]),
          showExpandIndicators: false,
          showSelection: false,
        ),
      );

      expect(tester.find.text('Parent'), isTrue);
      expect(tester.find.text('Child'), isTrue);
      // The last child uses └─ connector.
      expect(tester.find.text('└'), isTrue);
    });

    test('renders branch connector for non-last siblings', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(
        TreeView.model(
          model: treeModelFromNodes([
            TreeViewNode(
              label: 'Root',
              children: [
                TreeViewNode(label: 'A'),
                TreeViewNode(label: 'B'),
              ],
            ),
          ]),
          showExpandIndicators: false,
          showSelection: false,
        ),
      );

      // First child (non-last) uses ├─ connector.
      expect(tester.find.text('├'), isTrue);
      // Last child uses └─ connector.
      expect(tester.find.text('└'), isTrue);
    });

    test('renders icons when provided', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(
        TreeView.model(
          model: treeModelFromNodes([
            TreeViewNode(
              label: 'src',
              icon: '📁',
              children: [TreeViewNode(label: 'main.dart', icon: '📄')],
            ),
          ]),
          showExpandIndicators: false,
          showSelection: false,
        ),
      );

      expect(tester.find.text('📁'), isTrue);
      expect(tester.find.text('📄'), isTrue);
      expect(tester.find.text('src'), isTrue);
      expect(tester.find.text('main.dart'), isTrue);
    });

    test('hides children when expanded is false', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(
        TreeView.model(
          model: treeModelFromNodes([
            TreeViewNode(
              label: 'Collapsed',
              expanded: false,
              children: [TreeViewNode(label: 'Hidden')],
            ),
          ]),
          showExpandIndicators: false,
          showSelection: false,
        ),
      );

      expect(tester.find.text('Collapsed'), isTrue);
      expect(tester.find.text('Hidden'), isFalse);
    });

    test('shows children when expanded is true', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(
        TreeView.model(
          model: treeModelFromNodes([
            TreeViewNode(
              label: 'Open',
              expanded: true,
              children: [TreeViewNode(label: 'Visible')],
            ),
          ]),
          showExpandIndicators: false,
          showSelection: false,
        ),
      );

      expect(tester.find.text('Open'), isTrue);
      expect(tester.find.text('Visible'), isTrue);
    });

    test('renders deeply nested tree', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(
        TreeView.model(
          model: treeModelFromNodes([
            TreeViewNode(
              label: 'L0',
              children: [
                TreeViewNode(
                  label: 'L1',
                  children: [
                    TreeViewNode(
                      label: 'L2',
                      children: [TreeViewNode(label: 'L3')],
                    ),
                  ],
                ),
              ],
            ),
          ]),
          showExpandIndicators: false,
          showSelection: false,
        ),
      );

      expect(tester.find.text('L0'), isTrue);
      expect(tester.find.text('L1'), isTrue);
      expect(tester.find.text('L2'), isTrue);
      expect(tester.find.text('L3'), isTrue);
    });

    test('renders continuation lines for deep nesting', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(
        TreeView.model(
          model: treeModelFromNodes([
            TreeViewNode(
              label: 'Root',
              children: [
                TreeViewNode(
                  label: 'A',
                  children: [TreeViewNode(label: 'Deep')],
                ),
                TreeViewNode(label: 'B'),
              ],
            ),
          ]),
          showExpandIndicators: false,
          showSelection: false,
        ),
      );

      // Continuation line '│' should appear for non-last children.
      expect(tester.find.text('│'), isTrue);
    });

    test('indentSize controls connector width', () async {
      final narrowTester = WidgetTester(screenWidth: 60);
      addTearDown(() => narrowTester.dispose());
      final wideTester = WidgetTester(screenWidth: 60);
      addTearDown(() => wideTester.dispose());

      final tree = [
        TreeViewNode(
          label: 'Root',
          children: [TreeViewNode(label: 'Child')],
        ),
      ];

      await narrowTester.pumpWidget(
        TreeView.model(
          model: treeModelFromNodes(tree, indentSize: 2),
          showExpandIndicators: false,
          showSelection: false,
        ),
      );
      await wideTester.pumpWidget(
        TreeView.model(
          model: treeModelFromNodes(tree, indentSize: 4),
          showExpandIndicators: false,
          showSelection: false,
        ),
      );

      // With indentSize 4, there should be more dashes (└─── vs └─).
      expect(wideTester.find.text('───'), isTrue);
      // With indentSize 2, there's only one dash.
      expect(narrowTester.find.text('───'), isFalse);
    });

    test('indentSize below 2 is clamped to 2', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(
        TreeView.model(
          model: treeModelFromNodes([
            TreeViewNode(
              label: 'Root',
              children: [TreeViewNode(label: 'Child')],
            ),
          ], indentSize: 0),
          showExpandIndicators: false,
          showSelection: false,
        ),
      );

      // Should still render with minimum indent.
      expect(tester.find.text('Root'), isTrue);
      expect(tester.find.text('Child'), isTrue);
      expect(tester.find.text('└'), isTrue);
    });

    test('empty nodes list renders without error', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());

      await tester.pumpWidget(
        TreeView.model(
          model: treeModelFromNodes([]),
          showExpandIndicators: false,
          showSelection: false,
        ),
      );

      // Should render without throwing — empty tree produces empty output.
    });

    test('has unique id', () {
      final t1 = TreeView.model(
        model: treeModelFromNodes([]),
        showExpandIndicators: false,
        showSelection: false,
      );
      final t2 = TreeView.model(
        model: treeModelFromNodes([]),
        showExpandIndicators: false,
        showSelection: false,
      );
      expect(t1.id, isNot(equals(t2.id)));
    });

    test('respects key', () {
      final t = TreeView.model(
        key: ValueKey('tree-key'),
        model: treeModelFromNodes([]),
        showExpandIndicators: false,
        showSelection: false,
      );
      expect(t.id, equals('tree-key'));
    });

    test('model constructor toggles branches from pointer input', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      final model = bubbles.TreeModel<String>(
        items: [
          bubbles.TreeItem(
            id: 'lib',
            label: 'lib',
            value: 'lib',
            children: [
              bubbles.TreeItem(
                id: 'lib/main.dart',
                label: 'main.dart',
                value: 'lib/main.dart',
              ),
            ],
          ),
        ],
      );
      bool? expanded;

      await tester.pumpWidget(
        TreeView<String>.model(
          model: model,
          onToggle: (item, value) {
            expanded = value;
            return null;
          },
        ),
      );

      final location = tester.locateText('lib');
      expect(location, isNotNull);
      tester.tapAt(location!.x, location.y);

      expect(model.isExpanded('lib'), isFalse);
      expect(expanded, isFalse);
      expect(tester.find.text('main.dart'), isFalse);
    });

    test('chevron holds pre-toggle glyph until animation settles', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      final model = bubbles.TreeModel<String>(
        items: [
          bubbles.TreeItem(
            id: 'lib',
            label: 'lib',
            value: 'lib',
            children: [
              bubbles.TreeItem(
                id: 'lib/main.dart',
                label: 'main.dart',
                value: 'lib/main.dart',
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(TreeView<String>.model(model: model));
      expect(tester.view, contains('▾'));

      final location = tester.locateText('lib');
      expect(location, isNotNull);
      tester.tapAt(location!.x, location.y);

      // The toggle dispatched immediately, but the shared 120ms chevron
      // controller still shows the pre-toggle glyph.
      expect(model.isExpanded('lib'), isFalse);
      expect(tester.view, contains('▾'));
      expect(tester.view, isNot(contains('▸')));

      // pumpAndSettle alone false-settles: its stable window is shorter
      // than the 120ms controller, and the glyph only flips at value 0.5.
      // Poll until the flipped glyph renders instead of sleeping a fixed
      // window that CI load can outrun.
      await _pumpUntil(tester, () => tester.view.contains('▸'));

      expect(tester.view, contains('▸'));
      expect(tester.view, isNot(contains('▾')));
    });

    test('model constructor activates leaves from pointer input', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      final model = bubbles.TreeModel<String>(
        items: [
          bubbles.TreeItem(
            id: 'README.md',
            label: 'README.md',
            value: 'readme',
          ),
        ],
      );
      String? activated;

      await tester.pumpWidget(
        TreeView<String>.model(
          model: model,
          onActivated: (item) {
            activated = item.value;
            return null;
          },
        ),
      );
      final location = tester.locateText('README.md');
      expect(location, isNotNull);
      tester.tapAt(location!.x, location.y);

      expect(activated, 'readme');
    });

    test('focused model tree delegates keyboard navigation', () async {
      final tester = WidgetTester();
      addTearDown(() => tester.dispose());
      final model = bubbles.TreeModel<String>(
        items: [
          bubbles.TreeItem(id: 'one', label: 'one', value: 'one'),
          bubbles.TreeItem(id: 'two', label: 'two', value: 'two'),
        ],
      );
      String? selected;

      await tester.pumpWidget(
        TreeView<String>.model(
          model: model,
          autofocus: true,
          onSelected: (item) {
            selected = item.value;
            return null;
          },
        ),
      );
      tester.sendSpecialKey(KeyType.down);

      expect(model.selectedItem?.id, 'two');
      expect(selected, 'two');
    });

    test('model activation preserves model and callback commands', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final model = bubbles.TreeModel<String>(
        items: [bubbles.TreeItem(id: 'one', label: 'one', value: 'one')],
      );
      var modelActivations = 0;
      var callbackActivations = 0;

      await tester.pumpWidget(
        _TreeActivationHost(
          onModelActivation: () => modelActivations++,
          child: TreeView<String>.model(
            model: model,
            autofocus: true,
            onActivated: (_) => Cmd(() async {
              callbackActivations++;
              return null;
            }),
          ),
        ),
      );
      tester.sendSpecialKey(KeyType.enter);
      await Future<void>.delayed(Duration.zero);

      expect(modelActivations, 1);
      expect(callbackActivations, 1);
    });

    test('replaces an externally owned model on rebuild', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final first = bubbles.TreeModel<String>(
        items: [bubbles.TreeItem(id: 'first', label: 'first', value: 'first')],
      );
      final second = bubbles.TreeModel<String>(
        items: [
          bubbles.TreeItem(id: 'second', label: 'second', value: 'second'),
        ],
      );

      await tester.pumpWidget(
        _ModelReplacementHost(first: first, second: second),
      );
      expect(tester.view, contains('first'));
      tester.sendMsg(const _ReplaceTreeModelMsg());

      expect(tester.view, contains('second'));
      expect(tester.view, isNot(contains('first')));
    });

    test('model replaceItems rebuild preserves collapsed branches', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);

      await tester.pumpWidget(_ModelRebuildHost());
      tester.tapAt(tester.locateText('lib')!.x, tester.locateText('lib')!.y);
      expect(tester.view, isNot(contains('main.dart')));
      tester.sendMsg(const _RebuildModelTreeMsg());

      expect(tester.view, isNot(contains('main.dart')));
    });

    test('horizontal panning preserves emoji and wide labels', () async {
      final tester = WidgetTester();
      addTearDown(tester.dispose);
      final model = bubbles.TreeModel<String>(
        items: [
          bubbles.TreeItem(
            id: 'unicode',
            label: '你好.dart',
            value: 'unicode',
            icon: '📁',
          ),
        ],
      )..setHorizontalOffset(1);

      await tester.pumpWidget(
        TreeView<String>.model(model: model, showExpandIndicators: false),
      );
      expect(tester.view, contains('📁'));
      expect(tester.view, isNot(contains('\uFFFD')));

      model.setHorizontalOffset(4);
      await tester.pumpWidget(
        TreeView<String>.model(model: model, showExpandIndicators: false),
      );
      expect(tester.view, contains('你'));
      expect(tester.view, isNot(contains('\uFFFD')));
    });

    test('constrained model tree exposes shared scroll state', () async {
      final tester = WidgetTester(screenHeight: 8);
      addTearDown(() => tester.dispose());
      final model = bubbles.TreeModel<int>(
        items: [
          for (var index = 0; index < 12; index++)
            bubbles.TreeItem(id: '$index', label: 'item $index', value: index),
        ],
      );

      await tester.pumpWidget(TreeView<int>.model(model: model, height: 4));
      final location = tester.locateText('item 1');
      expect(location, isNotNull);
      tester.sendMsg(
        MouseMsg(
          action: MouseAction.wheel,
          button: MouseButton.wheelDown,
          x: location!.x,
          y: location.y,
        ),
      );

      expect(model.offset, greaterThan(0));
    });

    test('model tree scroll controller animates through the tick chain', () async {
      final tester = WidgetTester(screenHeight: 8);
      addTearDown(() => tester.dispose());
      final model = bubbles.TreeModel<int>(
        items: [
          for (var index = 0; index < 12; index++)
            bubbles.TreeItem(id: '$index', label: 'item $index', value: index),
        ],
      );

      await tester.pumpWidget(TreeView<int>.model(model: model, height: 4));
      final controller = _treeScrollController(tester);
      expect(controller.maxOffset, 8);

      final cmd = controller.animateTo(
        6,
        duration: const Duration(milliseconds: 96),
      );
      expect(cmd, isNotNull);
      // Animated, not snapped: the offset moves only as ticks arrive.
      expect(model.offset, 0);

      final firstTick = await cmd!.execute();
      expect(firstTick, isNotNull);
      tester.sendMsg(firstTick!);
      // pumpAndSettle false-settles inside the 96ms tick chain; poll
      // until the offset actually lands.
      await _pumpUntil(tester, () => model.offset == 6);

      expect(model.offset, 6);
    });

    test('model tree scroll controller snaps when motion is disabled', () async {
      final tester = WidgetTester(screenHeight: 8);
      addTearDown(() => tester.dispose());
      final model = bubbles.TreeModel<int>(
        items: [
          for (var index = 0; index < 12; index++)
            bubbles.TreeItem(id: '$index', label: 'item $index', value: index),
        ],
      );

      await tester.pumpWidget(
        MotionScope(
          enabled: false,
          child: TreeView<int>.model(model: model, height: 4),
        ),
      );
      final controller = _treeScrollController(tester);

      final cmd = controller.animateTo(
        6,
        duration: const Duration(milliseconds: 96),
      );

      expect(cmd, isNull);
      expect(model.offset, 6);
    });

    test('model tree user scroll cancels an in-flight animation', () async {
      final tester = WidgetTester(screenHeight: 8);
      addTearDown(() => tester.dispose());
      final model = bubbles.TreeModel<int>(
        items: [
          for (var index = 0; index < 12; index++)
            bubbles.TreeItem(id: '$index', label: 'item $index', value: index),
        ],
      );

      await tester.pumpWidget(TreeView<int>.model(model: model, height: 4));
      final controller = _treeScrollController(tester);

      final jumpTick = await controller
          .animateTo(6, duration: const Duration(milliseconds: 200))!
          .execute();
      controller.jumpTo(3);
      tester.sendMsg(jumpTick!);
      expect(model.offset, 3);

      final scrollTick = await controller
          .animateTo(6, duration: const Duration(milliseconds: 200))!
          .execute();
      controller.scrollBy(1);
      tester.sendMsg(scrollTick!);
      expect(model.offset, 4);
    });
  });
}

/// Pumps [tester] on a short real-time cadence until [condition] holds
/// or [timeout] passes, whichever comes first.
///
/// Animation ticks in these tests ride real-time `Cmd.tick` timers, so
/// neither a fixed sleep nor `pumpAndSettle` (whose stable window is
/// shorter than the animations) guarantees the end state under CI load.
/// Callers assert the end state after this returns, so a deadline expiry
/// fails on the behavioral expect with the actual value.
Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition() && DateTime.now().isBefore(deadline)) {
    await Future<void>.delayed(const Duration(milliseconds: 16));
    tester.pump();
  }
}

/// The controller [TreeView] hands to its internal [ScrollArea], reached
/// through the public `ScrollArea.controller` field.
ScrollController _treeScrollController(WidgetTester tester) {
  final area = tester
      .elementsWhere((element) => element.widget is ScrollArea)
      .map((element) => element.widget as ScrollArea)
      .single;
  return area.controller!;
}

final class _TreeActivationHost extends StatefulWidget {
  _TreeActivationHost({required this.child, required this.onModelActivation});

  final Widget child;
  final void Function() onModelActivation;

  @override
  State<_TreeActivationHost> createState() => _TreeActivationHostState();
}

final class _TreeActivationHostState extends State<_TreeActivationHost> {
  @override
  Cmd? handleUpdate(Msg msg) {
    if (msg is bubbles.TreeItemActivatedMsg<String>) {
      widget.onModelActivation();
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

final class _ReplaceTreeModelMsg extends Msg {
  const _ReplaceTreeModelMsg();
}

final class _ModelReplacementHost extends StatefulWidget {
  _ModelReplacementHost({required this.first, required this.second});

  final bubbles.TreeModel<String> first;
  final bubbles.TreeModel<String> second;

  @override
  State<_ModelReplacementHost> createState() => _ModelReplacementHostState();
}

final class _ModelReplacementHostState extends State<_ModelReplacementHost> {
  late bubbles.TreeModel<String> _model = widget.first;

  @override
  Cmd? handleUpdate(Msg msg) {
    if (msg is _ReplaceTreeModelMsg) {
      setState(() => _model = widget.second);
      return Cmd.none();
    }
    return null;
  }

  @override
  Widget build(BuildContext context) => TreeView<String>.model(model: _model);
}

final class _RebuildModelTreeMsg extends Msg {
  const _RebuildModelTreeMsg();
}

final class _ModelRebuildHost extends StatefulWidget {
  @override
  State<_ModelRebuildHost> createState() => _ModelRebuildHostState();
}

final class _ModelRebuildHostState extends State<_ModelRebuildHost> {
  int _generation = 0;
  late final bubbles.TreeModel<String> _model = treeModelFromNodes<String>([
    TreeViewNode(
      id: 'lib',
      label: 'lib',
      value: 'lib:0',
      children: [
        TreeViewNode(id: 'main', label: 'main.dart', value: 'main.dart'),
      ],
    ),
  ]);

  @override
  Cmd? handleUpdate(Msg msg) {
    if (msg is _RebuildModelTreeMsg) {
      setState(() {
        _generation++;
        _model.replaceItems(
          treeModelFromNodes<String>([
            TreeViewNode(
              id: 'lib',
              label: 'lib',
              value: 'lib:$_generation',
              children: [
                TreeViewNode(
                  id: 'main',
                  label: 'main.dart',
                  value: 'main.dart',
                ),
              ],
            ),
          ]).items,
        );
      });
      return Cmd.none();
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    return TreeView<String>.model(
      key: const ValueKey('model-tree'),
      model: _model,
      showExpandIndicators: false,
      showSelection: false,
    );
  }
}
