/// Route settings for the navigation system.
///
/// Provides metadata associated with a route, including its name and arguments.
library;

/// Immutable route metadata.
///
/// Describes a route configuration with an optional [name] for named routing
/// and optional [arguments] for passing data between routes.
///
/// ```dart
/// final settings = RouteSettings(name: '/details', arguments: {'id': 42});
/// ```
class RouteSettings {
  /// Creates route settings with the given [name] and [arguments].
  const RouteSettings({
    this.name,
    this.arguments,
    this.pathParameters = const <String, String>{},
    this.restorationId,
  });

  /// The name of the route (e.g., `'/settings'`).
  final String? name;

  /// Arbitrary arguments passed to the route.
  final Object? arguments;

  /// Parameters captured when [name] matched a pattern route such as
  /// `'/pulls/:number/comments'` (here: `{'number': '9'}`). Empty for
  /// exact-name routes. Read them via `Route.of(context).settings`.
  final Map<String, String> pathParameters;

  /// Restoration scope identifier for this route's page, if any.
  ///
  /// Carried from `Page.restorationId`; `PageRoute` wraps its
  /// content in a `RestorationScope` with this id so descendants
  /// using `RestorableStateMixin` can save/restore values.
  final String? restorationId;

  /// Creates a copy of these settings with the given fields replaced.
  RouteSettings copyWith({
    String? name,
    Object? arguments,
    Map<String, String>? pathParameters,
    String? restorationId,
  }) {
    return RouteSettings(
      name: name ?? this.name,
      arguments: arguments ?? this.arguments,
      pathParameters: pathParameters ?? this.pathParameters,
      restorationId: restorationId ?? this.restorationId,
    );
  }

  /// Matches [name] against a route [pattern] whose segments may be
  /// literals or `:param` captures. Returns the captured parameters
  /// (possibly empty) on a match, or null when the segment counts or
  /// any literal segment differ.
  static Map<String, String>? matchPattern(String pattern, String name) {
    final patternSegments = pattern
        .split('/')
        .where((s) => s.isNotEmpty)
        .toList();
    final nameSegments = name.split('/').where((s) => s.isNotEmpty).toList();
    if (patternSegments.length != nameSegments.length) return null;
    final params = <String, String>{};
    for (var i = 0; i < patternSegments.length; i++) {
      final segment = patternSegments[i];
      if (segment.startsWith(':') && segment.length > 1) {
        params[segment.substring(1)] = nameSegments[i];
      } else if (segment != nameSegments[i]) {
        return null;
      }
    }
    return params;
  }

  @override
  String toString() =>
      'RouteSettings(name: $name, arguments: $arguments, '
      'pathParameters: $pathParameters, restorationId: $restorationId)';
}
