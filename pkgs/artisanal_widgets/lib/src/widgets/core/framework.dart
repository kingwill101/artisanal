/// Flutter-style widget framework primitives.
library;

import 'package:meta/meta.dart' show internal, mustCallSuper;

import 'package:artisanal/runtime.dart' show Cmd, Msg;

import 'widget.dart';

/// An opaque handle to location in the widget tree.
abstract class BuildContext {
  /// The widget currently associated with this context.
  Widget get widget;

  /// Returns the nearest ancestor widget of type [T], or `null`.
  T? findAncestorWidgetOfExactType<T extends Widget>();

  /// Returns the nearest inherited widget of type [T] and registers this
  /// context as a dependent.
  T? dependOnInheritedWidgetOfExactType<T extends InheritedWidget>();

  /// Returns the nearest ancestor [State] of type [T], or `null`.
  T? findAncestorStateOfType<T extends State>();

  /// Returns the outermost (closest to the root) ancestor [State] of
  /// type [T], or `null`. Used for root-Navigator lookups.
  T? findRootAncestorStateOfType<T extends State>();

  /// Dispatches [msg] to this context element's children,
  /// bypassing this element's own intercept phase — used to
  /// re-offer a message declined by an ancestor interceptor to
  /// the subtree below it. Returns the first non-null command
  /// produced below (coalesced across children for non-key
  /// messages), or null when nothing handled it. No-op (null)
  /// for unbound contexts.
  Cmd? dispatchToSubtree(Msg msg) => null;
}

/// A widget with a build method and no mutable state.
abstract class StatelessWidget extends Widget {
  /// Creates a stateless widget.
  StatelessWidget({super.key});

  /// Describes the part of the UI represented by this widget.
  Widget build(BuildContext context);

  @override
  Object view() {
    final built = build(_FallbackBuildContext(this));
    return built.view();
  }
}

/// A widget with mutable state managed by a [State] object.
abstract class StatefulWidget extends Widget {
  /// Creates a stateful widget.
  StatefulWidget({super.key});

  /// Creates the mutable [State] associated with this widget.
  State createState();

  @override
  Object view() {
    throw StateError('StatefulWidget requires WidgetApp rendering.');
  }
}

/// Mutable state for a [StatefulWidget].
abstract class State<T extends StatefulWidget> {
  /// The current configuration for this state.
  late T widget;

  /// The build context for this state.
  late BuildContext context;
  void Function()? _onMarkNeedsBuild;
  void Function(Cmd)? _onEnqueueCommand;

  /// Whether this state is currently mounted in the element tree.
  bool get mounted => _onMarkNeedsBuild != null;

  /// Called when the state is inserted into the tree.
  @mustCallSuper
  void initState() {}

  /// Called when the widget configuration changes.
  ///
  /// Return a [Cmd] to schedule side effects caused by the configuration
  /// update.
  @mustCallSuper
  Cmd? didUpdateWidget(covariant T oldWidget) => null;

  /// Called when this state is permanently removed from the tree.
  @mustCallSuper
  void dispose() {}

  /// Called when an inherited widget this state depends on changes.
  @mustCallSuper
  void didChangeDependencies() {}

  /// Called once when the widget tree is first mounted.
  ///
  /// Return a [Cmd] to schedule initialization work such as starting
  /// animations.  This is the State-level equivalent of
  /// [Widget.handleInit].
  Cmd? handleInit() => null;

  /// Called before children during message dispatch.
  ///
  /// Return a [Cmd] to intercept the message and prevent it from reaching
  /// children.
  Cmd? handleIntercept(Msg msg) => null;

  /// Called after children during message dispatch.
  Cmd? handleUpdate(Msg msg) => null;

  /// Builds the widget subtree for this state.
  Widget build(BuildContext context);

  /// Notifies the framework that this state's internal data has changed.
  ///
  /// The callback [fn] runs synchronously, then the owning element is marked
  /// dirty so it can rebuild in the next build scope. A mounted `WidgetApp`
  /// wakes its runtime for changes made outside message dispatch, including
  /// asynchronous completions and listenable callbacks.
  void setState(void Function() fn) {
    fn();
    _onMarkNeedsBuild?.call();
  }

  /// Schedules a runtime effect from a lifecycle callback that cannot return a
  /// [Cmd], such as [didChangeDependencies]. The widget app executes the
  /// command through its normal event loop after reconciliation finishes.
  void schedule(Cmd command) {
    _onEnqueueCommand?.call(command);
  }

  @internal
  void attach({
    required void Function() markNeedsBuild,
    void Function(Cmd)? enqueueCommand,
    required BuildContext context,
    required T widget,
  }) {
    _onMarkNeedsBuild = markNeedsBuild;
    _onEnqueueCommand = enqueueCommand;
    this.context = context;
    this.widget = widget;
  }

  @internal
  void detach() {
    _onMarkNeedsBuild = null;
    _onEnqueueCommand = null;
  }
}

/// A widget that exposes data to descendants.
abstract class InheritedWidget extends Widget {
  /// Creates an inherited widget that wraps [child].
  InheritedWidget({required this.child, super.key});

  /// The descendant subtree that can depend on this widget's data.
  final Widget child;

  @override
  List<Widget> get children => [child];

  @override
  Object view() => child.view();

  /// Whether dependents should rebuild when this widget updates.
  bool updateShouldNotify(covariant InheritedWidget oldWidget);
}

class _FallbackBuildContext implements BuildContext {
  _FallbackBuildContext(this._widget);

  final Widget _widget;

  @override
  Widget get widget => _widget;

  @override
  T? findAncestorWidgetOfExactType<T extends Widget>() => null;

  @override
  T? dependOnInheritedWidgetOfExactType<T extends InheritedWidget>() => null;

  @override
  T? findAncestorStateOfType<T extends State>() => null;

  @override
  T? findRootAncestorStateOfType<T extends State>() => null;

  @override
  Cmd? dispatchToSubtree(Msg msg) => null;
}
