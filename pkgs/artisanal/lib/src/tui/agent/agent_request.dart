import 'package:ack/ack.dart';

import 'agent_dto.dart';

/// Reserved action names for explicit key/text fallback injection.
///
/// The runtime never falls back to these automatically after an unsupported
/// semantic action; the agent must request them explicitly and policy must
/// approve them.
const String agentKeyFallbackAction = 'key';
const String agentTextFallbackAction = 'text';

/// Maximum number of steps accepted in one `act` request.
const int agentMaxActSteps = 100;

/// Maximum text length accepted by an explicit `text` fallback step.
const int agentMaxFallbackTextLength = 64 * 1024;

/// One batched `act` request containing ordered [AgentStep]s.
///
/// JSON keys (stable): `steps` (non-empty array of step objects).
///
/// {@category TUI}
final class AgentActRequest {
  AgentActRequest({required List<AgentStep> steps})
    : steps = List<AgentStep>.unmodifiable(steps) {
    if (this.steps.length > agentMaxActSteps) {
      throw ArgumentError.value(
        this.steps.length,
        'steps',
        'At most $agentMaxActSteps agent steps are allowed per act request',
      );
    }
  }

  /// Ordered steps to dispatch; execution stops at the first refusal/failure.
  final List<AgentStep> steps;

  /// Serializes this request to its stable JSON object shape.
  Map<String, Object?> toJson() => <String, Object?>{
    'steps': [for (final step in steps) step.toJson()],
  };

  /// Parses an untrusted wire payload.
  ///
  /// Accepts the canonical `{"steps": [...]}` shape and, for ergonomics, a
  /// single step object (wrapped as one step). All errors carry field-aware
  /// ack paths without echoing rejected values.
  static SchemaResult<AgentActRequest> safeParseJson(Object? payload) {
    if (payload is Map) {
      final hasSteps = payload.containsKey('steps');
      final looksLikeStep =
          payload.containsKey('ref') || payload.containsKey('action');
      if (!hasSteps && looksLikeStep) {
        final single = agentStepSchema.safeParse(payload);
        if (single.isOk) {
          final step = single.getOrNull();
          if (step != null) {
            return SchemaResult.ok(AgentActRequest(steps: [step]));
          }
        }
        return SchemaResult.fail(single.getError());
      }
    }
    return agentActRequestSchema.safeParse(payload);
  }
}

/// Ack schema for the canonical `act` request wire shape.
final AckSchema<Map<String, Object?>, AgentActRequest> agentActRequestSchema =
    Ack.object(<String, AckSchema<Object, Object>>{
      'steps': Ack.list(agentStepSchema).nonEmpty().maxItems(agentMaxActSteps),
    }).codec<AgentActRequest>(
      decode: (json) => AgentActRequest(
        steps: _asStepList(json['steps']),
      ),
      encode: (request) => <String, Object?>{
        'steps': [for (final step in request.steps) step.toJson()],
      },
    );

List<AgentStep> _asStepList(Object? value) {
  if (value is List<AgentStep>) return value;
  if (value is List) return List<AgentStep>.from(value);
  return const <AgentStep>[];
}
