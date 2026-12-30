import 'package:ack/ack.dart';

import 'agent_schema_error.dart';

/// Shared ack schema for arbitrary JSON-safe maps used by DTO state/args.
///
/// Internal (not exported from the barrel): constructors use ack to validate
/// and deep-freeze Dart payload maps, keeping one validation rule for
/// in-memory and wire data.
final AckSchema<Map<String, Object?>, Map<String, Object?>> agentJsonMapSchema =
    Ack.map(Ack.any().nullable());

/// Validates and deep-freezes [value] as a JSON-safe map.
Map<String, Object?> freezeAgentJsonMap(
  Map<String, Object?> value, {
  required String path,
}) {
  final result = agentJsonMapSchema.safeParse(value);
  if (result.isFail) {
    throw ArgumentError('$path: ${formatAgentSchemaError(result.getError())}');
  }
  return result.getOrNull() ?? const <String, Object?>{};
}
