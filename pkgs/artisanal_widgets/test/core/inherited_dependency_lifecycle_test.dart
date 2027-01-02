import 'package:artisanal/runtime.dart' show Cmd;
import 'package:artisanal_widgets/src/widgets/core/element.dart';
import 'package:artisanal_widgets/src/widgets/core/framework.dart'
    show
        BuildContext,
        InheritedWidget,
        State,
        StatefulWidget,
        StatelessWidget;
import 'package:artisanal_widgets/src/widgets/core/widget.dart';
import 'package:artisanal_widgets/src/widgets/layout/_layout_core.dart';
import 'package:test/test.dart';

class _ValueScope extends InheritedWidget {
  _ValueScope({required this.value, required super.child});

  final int value;

  @override
  bool updateShouldNotify(covariant _ValueScope oldWidget) {
    return value != oldWidget.value;
  }
}

class _GatedScope extends InheritedWidget {
  _GatedScope({
    required this.value,
    required this.notify,
    required super.child,
  });

  final int value;
  final bool notify;

  @override
  bool updateShouldNotify(covariant _GatedScope oldWidget) => notify;
}

class _CountingReader extends StatelessWidget {
  static int builds = 0;

  @override
  Widget build(BuildContext context) {
    builds++;
    final v = context.dependOnInheritedWidgetOfExactType<_GatedScope>()?.value;
    return Text('v=$v');
  }
}

class _Lifecycle extends StatefulWidget {
  static final List<String> events = <String>[];

  @override
  State<_Lifecycle> createState() => _LifecycleState();
}

class _LifecycleState extends State<_Lifecycle> {
  @override
  void initState() {
    super.initState();
    _Lifecycle.events.add('init');
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _Lifecycle.events.add('deps');
  }

  @override
  Widget build(BuildContext context) {
    _Lifecycle.events.add('build');
    return Text('lifecycle');
  }
}

class _Dependent extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    // Register this element with the inherited provider, as FocusScope and
    // ThemeScope do for real input widgets.
    context.dependOnInheritedWidgetOfExactType<_ValueScope>();
    return Text('dependent');
  }
}

class _ConditionalReader extends StatelessWidget {
  _ConditionalReader(this.reads);

  final bool reads;
  static int builds = 0;

  @override
  Widget build(BuildContext context) {
    builds++;
    if (reads) {
      context.dependOnInheritedWidgetOfExactType<_ValueScope>();
    }
    return Text('conditional');
  }
}

class _HandlerReader extends StatefulWidget {
  static int builds = 0;
  static _HandlerReaderState? lastState;

  @override
  State<_HandlerReader> createState() => _HandlerReaderState();
}

class _HandlerReaderState extends State<_HandlerReader> {
  @override
  Widget build(BuildContext context) {
    _HandlerReader.builds++;
    _HandlerReader.lastState = this;
    return Text('handler');
  }
}

class _DepsReader extends StatefulWidget {
  static int? seenValue;

  @override
  State<_DepsReader> createState() => _DepsReaderState();
}

class _DepsReaderState extends State<_DepsReader> {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _DepsReader.seenValue =
        context.dependOnInheritedWidgetOfExactType<_ValueScope>()?.value;
  }

  @override
  Widget build(BuildContext context) {
    return Text('deps=${_DepsReader.seenValue}');
  }
}

class _OrderReader extends StatefulWidget {
  _OrderReader(this.version);

  final int version;
  static final List<String> events = <String>[];

  @override
  State<_OrderReader> createState() => _OrderReaderState();
}

class _OrderReaderState extends State<_OrderReader> {
  @override
  Cmd? didUpdateWidget(_OrderReader oldWidget) {
    super.didUpdateWidget(oldWidget);
    _OrderReader.events.add('didUpdate:${widget.version}');
    return null;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _OrderReader.events.add('deps:${widget.version}');
  }

  @override
  Widget build(BuildContext context) {
    context.dependOnInheritedWidgetOfExactType<_ValueScope>();
    _OrderReader.events.add('build:${widget.version}');
    return Text('order');
  }
}

void main() {
  test('didChangeDependencies runs on mount between initState and build', () {
    _Lifecycle.events.clear();
    final owner = BuildOwner();
    final tree = ElementTree(_Lifecycle(), owner: owner);
    tree.render();

    expect(_Lifecycle.events, ['init', 'deps', 'build']);
    tree.unmount();
  });

  test('unmounted inherited dependents are not retained or redirtied', () {
    final owner = BuildOwner();
    final tree = ElementTree(
      _ValueScope(value: 0, child: _Dependent()),
      owner: owner,
    );
    tree.render();

    for (var cycle = 1; cycle <= 25; cycle++) {
      tree.update(_ValueScope(value: cycle - 1, child: _Dependent()));
      tree.render();
      // Remove the dependent in a separate update so the provider does not
      // notify it before its unmount has removed the reverse edge.
      tree.update(_ValueScope(value: cycle - 1, child: Text('closed')));
      tree.render();
      expect(owner.hasDirty, isFalse);

      // A later provider change must not reach the old element. Before the
      // lifecycle fix this left the detached element in BuildOwner._dirty.
      tree.update(_ValueScope(value: cycle, child: Text('closed')));
      tree.render();
      expect(owner.hasDirty, isFalse);
    }

    tree.unmount();
  });

  test('notify=false keeps dependents stale; identical children skip', () {
    _CountingReader.builds = 0;
    final reader = _CountingReader();
    final owner = BuildOwner();
    final tree = ElementTree(
      _GatedScope(value: 1, notify: true, child: reader),
      owner: owner,
    );
    tree.render();
    final afterMount = _CountingReader.builds;

    // Same child instance, new scope value, notify suppressed:
    // the dependent must not rebuild.
    tree.update(_GatedScope(value: 2, notify: false, child: reader));
    tree.render();
    expect(_CountingReader.builds, afterMount);

    // Notify enabled: the dependent rebuilds exactly once.
    tree.update(_GatedScope(value: 3, notify: true, child: reader));
    tree.render();
    expect(_CountingReader.builds, afterMount + 1);

    tree.unmount();
  });

  test('conditional build reader is pruned once it stops reading', () {
    _ConditionalReader.builds = 0;
    final owner = BuildOwner();
    final tree = ElementTree(
      _ValueScope(value: 0, child: _ConditionalReader(true)),
      owner: owner,
    );
    tree.render();

    // Still subscribed while reading: a notify rebuilds it.
    tree.update(_ValueScope(value: 1, child: _ConditionalReader(true)));
    tree.render();
    final afterReading = _ConditionalReader.builds;

    // This build no longer reads the scope, so the registration left
    // over from the previous build must be pruned at build start.
    final off = _ConditionalReader(false);
    tree.update(_ValueScope(value: 1, child: off));
    tree.render();
    final afterStop = _ConditionalReader.builds;
    expect(afterStop, afterReading + 1);

    tree.update(_ValueScope(value: 2, child: off));
    tree.render();
    expect(_ConditionalReader.builds, afterStop);

    tree.unmount();
  });

  test('handler-phase registration does not survive the next build', () {
    _HandlerReader.builds = 0;
    final owner = BuildOwner();
    final tree = ElementTree(
      _ValueScope(value: 0, child: _HandlerReader()),
      owner: owner,
    );
    tree.render();

    // Simulate an event handler reading the scope outside build.
    _HandlerReader.lastState!.context
        .dependOnInheritedWidgetOfExactType<_ValueScope>();

    // A rebuild whose build does not read the scope prunes it.
    final rebuilt = _HandlerReader();
    tree.update(_ValueScope(value: 0, child: rebuilt));
    tree.render();
    final afterRebuild = _HandlerReader.builds;

    tree.update(_ValueScope(value: 1, child: rebuilt));
    tree.render();
    expect(_HandlerReader.builds, afterRebuild);

    tree.unmount();
  });

  test('didChangeDependencies registration persists across builds', () {
    _DepsReader.seenValue = null;
    final owner = BuildOwner();
    final child = _DepsReader();
    final tree = ElementTree(
      _ValueScope(value: 0, child: child),
      owner: owner,
    );
    tree.render();
    expect(_DepsReader.seenValue, 0);

    tree.update(_ValueScope(value: 5, child: child));
    tree.render();
    expect(_DepsReader.seenValue, 5);

    tree.unmount();
  });

  // Retained order: didChangeDependencies (old widget) fires during
  // InheritedElement.update, before didUpdateWidget. Reordering to
  // Flutter's didUpdateWidget-first breaks synchronous policy reads
  // in didUpdateWidget (e.g. AnimationController.animateTo snapping
  // under the stale reduced-motion policy), so this pins the current
  // contract until callers move those reads.
  test('didChangeDependencies runs before didUpdateWidget on update', () {
    _OrderReader.events.clear();
    final owner = BuildOwner();
    final tree = ElementTree(
      _ValueScope(value: 0, child: _OrderReader(1)),
      owner: owner,
    );
    tree.render();
    _OrderReader.events.clear();

    tree.update(_ValueScope(value: 1, child: _OrderReader(2)));
    tree.render();

    expect(_OrderReader.events, ['deps:1', 'didUpdate:2', 'build:2']);
    tree.unmount();
  });
}
