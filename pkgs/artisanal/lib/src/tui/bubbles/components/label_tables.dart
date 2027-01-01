/// Shared default label tables for alert/block and task-status components.
///
/// Internal to the package; not exported by the public component barrels.
library;

import '../../../style/color.dart';

/// Default alert/block prefix for a semantic [kind].
///
/// [warningLabel] preserves the `[WARN]`/`[WARNING]` call-site divergence.
String alertPrefixLabel(String kind, {String warningLabel = '[WARNING]'}) =>
    switch (kind) {
      'info' => '[INFO]',
      'success' => '[OK]',
      'warning' => warningLabel,
      'error' => '[ERROR]',
      'note' => '[NOTE]',
      _ => throw StateError('Unknown alert kind: $kind'),
    };

/// Presentation for a task status name.
///
/// [skippedLabel] preserves the `SKIP`/`SKIPPED` call-site divergence.
({String role, Color color, String label}) taskStatusPresentation(
  String status, {
  String skippedLabel = 'SKIPPED',
}) => switch (status) {
  'success' => (role: 'success', color: Colors.success, label: 'DONE'),
  'failure' => (role: 'error', color: Colors.error, label: 'FAIL'),
  'skipped' => (role: 'warning', color: Colors.warning, label: skippedLabel),
  'running' => (role: 'info', color: Colors.info, label: '...'),
  _ => throw StateError('Unknown task status: $status'),
};
