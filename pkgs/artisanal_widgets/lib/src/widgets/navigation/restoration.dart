/// In-memory restoration buckets for declarative pages.
///
/// Mirrors the shape of Flutter's restoration API at terminal
/// scale: a [RestorationBucketScope] supplies a mutable bucket
/// (`Map<String, Object?>`), [RestorationScope] namespaces keys by
/// a slash-joined id path, and [RestorableStateMixin] lets a
/// `State` register save/restore callbacks that run on dispose /
/// initState. `Navigator` supplies a bucket for its page routes
/// unless an ancestor already provides one, and `PageRoute` wraps
/// page content in a `RestorationScope` when the page has a
/// `restorationId` — so registered values survive a page leaving
/// and re-entering the stack (and Navigator rebuilds, when the
/// bucket is supplied from above).
///
/// Buckets are plain in-memory maps: no disk/platform sync.
library;

import '../core/framework.dart'
    show BuildContext, InheritedWidget, State, StatefulWidget;
import '../core/widget.dart' show Widget;

/// Supplies a restoration [bucket] to descendants.
final class RestorationBucketScope extends InheritedWidget {
  /// Creates a scope exposing [bucket] to [child]'s subtree.
  RestorationBucketScope({
    required this.bucket,
    required super.child,
    super.key,
  });

  /// The mutable bucket map. Keys are slash-joined scope paths
  /// plus the registered property key (e.g. `'counter/count'`).
  final Map<String, Object?> bucket;

  /// The nearest ancestor bucket, or null. Non-subscribing;
  /// suitable for initState/dispose-time lookups.
  static Map<String, Object?>? findBucket(BuildContext context) =>
      context.findAncestorWidgetOfExactType<RestorationBucketScope>()?.bucket;

  @override
  bool updateShouldNotify(RestorationBucketScope oldWidget) =>
      !identical(bucket, oldWidget.bucket);
}

/// Namespaces restorable keys under [restorationId]'s path within
/// the nearest enclosing scopes. A null [restorationId] is a
/// pass-through: descendants register against their nearest
/// non-ancestor-named scope (or the bucket root).
final class RestorationScope extends StatefulWidget {
  /// Creates a scope identifying its subtree by [restorationId].
  RestorationScope({this.restorationId, required this.child, super.key});

  /// This scope's id segment, or null for a pass-through.
  final String? restorationId;

  /// The scoped subtree.
  final Widget child;

  @override
  State<RestorationScope> createState() => _RestorationScopeState();
}

final class _RestorationScopeState extends State<RestorationScope> {
  Map<String, Object?>? _ownBucket;

  /// The effective bucket: an ancestor RestorationBucketScope's,
  /// else the nearest ancestor scope's, else one owned here.
  Map<String, Object?> get bucket {
    final inherited = RestorationBucketScope.findBucket(context);
    if (inherited != null) return inherited;
    final ancestor = context.findAncestorStateOfType<_RestorationScopeState>();
    if (ancestor != null) return ancestor.bucket;
    return _ownBucket ??= <String, Object?>{};
  }

  /// Slash-joined id path from the outermost scope to this one
  /// (pass-through scopes contribute nothing).
  String get path {
    final parent =
        context.findAncestorStateOfType<_RestorationScopeState>()?.path ?? '';
    final id = widget.restorationId;
    if (id == null) return parent;
    return parent.isEmpty ? id : '$parent/$id';
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Mixin giving a `State` bucket-backed save/restore of values,
/// mirroring Flutter's `RestorationMixin` at terminal scale.
///
/// Call [registerRestorable] from `initState`: if the bucket holds
/// a value for the scoped key, [restore] is invoked synchronously
/// with it; on `dispose`, [save] is invoked and its result stored
/// under the scoped key (scope path + '/' + key). Without any
/// ancestor `RestorationScope`, keys are used unscoped against the
/// nearest bucket (or not stored at all when there is none).
mixin RestorableStateMixin<T extends StatefulWidget> on State<T> {
  // The bucket is captured at registration time: by dispose()
  // time the framework has already unmounted this element
  // (parent chain severed), so ancestor lookups find nothing.
  final Map<
    String,
    (
      Object? Function() save,
      void Function(Object? value) restore,
      Map<String, Object?>? bucket,
    )
  >
  _restorables = {};

  _RestorationScopeState? get _scope =>
      context.findAncestorStateOfType<_RestorationScopeState>();

  /// Registers [key] for restoration. [save] reads the current
  /// value (called on dispose); [restore] applies a previously
  /// saved value (called immediately if the bucket has one).
  void registerRestorable(
    String key, {
    required Object? Function() save,
    required void Function(Object? value) restore,
  }) {
    final scope = _scope;
    final scopedKey = scope == null || scope.path.isEmpty
        ? key
        : '${scope.path}/$key';
    final bucket = scope?.bucket;
    if (bucket != null && bucket.containsKey(scopedKey)) {
      restore(bucket[scopedKey]);
    }
    _restorables[scopedKey] = (save, restore, bucket);
  }

  @override
  void dispose() {
    for (final entry in _restorables.entries) {
      final bucket = entry.value.$3 ?? _scope?.bucket;
      if (bucket != null) bucket[entry.key] = entry.value.$1();
    }
    super.dispose();
  }
}
