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
}
