import 'package:ack/ack.dart';

/// Formats an ack [SchemaError] into a concise, field-aware error string.
///
/// Ack's `SchemaNestedError.message` is intentionally generic
/// ("One or more nested schemas failed validation."); its structured `errors`
/// tree is public, and each leaf exposes a JSON Pointer [SchemaError.path]
/// plus typed detail. This mapper flattens that tree and uses those fields.
///
/// Values are deliberately omitted: `SchemaError.value` and `toString()`
/// include rejected input, which may contain secret data when validating
/// payloads or serialized snapshots.
///
/// Limitation (ack 1.7.1): if a codec callback itself fails, ack wraps it in a
/// [SchemaTransformError] (or [SchemaEncodeError.encoderThrew]) carrying only
/// the codec's context path, not a deeper field path. Constraint failures
/// expose `ConstraintError.message` and their `SchemaContext.path`, but not
/// additional constraint-specific location data.
String formatAgentSchemaError(SchemaError error) {
  final issues = <String>[];
  _collectAgentSchemaIssues(error, issues);
  if (issues.isEmpty) return error.message;
  return issues.join('; ');
}

void _collectAgentSchemaIssues(SchemaError error, List<String> issues) {
  if (error is SchemaNestedError) {
    if (error.errors.isEmpty) {
      issues.add(_formatIssue(error));
      return;
    }
    for (final child in error.errors) {
      _collectAgentSchemaIssues(child, issues);
    }
    return;
  }
  issues.add(_formatIssue(error));
}

String _formatIssue(SchemaError error) {
  final path = error.path;
  final location = (path.isEmpty || path == '#') ? '' : path;
  final detail = switch (error) {
    TypeMismatchError e => 'expected ${e.expectedType}, got ${e.actualType}',
    SchemaConstraintsError e => _constraintDetail(e),
    SchemaEncodeError e => _encodeDetail(e),
    SchemaValidationError e => e.message,
    SchemaTransformError e => e.message,
    _ => error.message,
  };
  return location.isEmpty ? detail : '$location: $detail';
}

String _constraintDetail(SchemaConstraintsError error) {
  final messages = error.constraints
      .map((constraint) => constraint.message)
      .where((message) => message.isNotEmpty)
      .toList(growable: false);
  return messages.isEmpty ? error.message : messages.join(', ');
}

String _encodeDetail(SchemaEncodeError error) {
  final property = error.propertyKey == null
      ? ''
      : ' (property: ${error.propertyKey})';
  return '${error.message}$property [${error.kind.name}]';
}
