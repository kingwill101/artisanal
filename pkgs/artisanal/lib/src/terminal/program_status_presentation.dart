import 'program_status.dart';

/// Data-only summary of a [ProgramStatusStore] for host presentation.
///
/// Records are surfaced as snapshots; no UI, markup, or notification work is
/// done here. The overall [state] uses the precedence `blocked`, `working`,
/// `error`, `done`, `idle`, so an active child blocks a quiet root. The
/// [primary] record is the first record at the winning precedence (root first,
/// then sorted ids); [progress] is that record's explicit percentage rather
/// than a synthetic roll-up, because the protocol does not define a weighting
/// across records.
///
/// {@category Terminal}
final class ProgramStatusPresentation {
  const ProgramStatusPresentation._({
    required this.records,
    required this.primary,
    required this.state,
    required this.progress,
  });

  /// Derives a presentation summary from [store]'s current records.
  factory ProgramStatusPresentation.fromStore(ProgramStatusStore store) {
    final records = store.records;
    if (records.isEmpty) {
      return const ProgramStatusPresentation._(
        records: <ProgramStatusRecord>[],
        primary: null,
        state: null,
        progress: null,
      );
    }
    ProgramStatusRecord? primary;
    var bestRank = 99;
    for (final record in records) {
      final rank = _stateRank(record.state);
      if (primary == null || rank < bestRank) {
        primary = record;
        bestRank = rank;
      }
    }
    return ProgramStatusPresentation._(
      records: records,
      primary: primary,
      state: primary?.state,
      progress: primary?.progress,
    );
  }

  /// All record snapshots in [ProgramStatusStore.records] order.
  final List<ProgramStatusRecord> records;

  /// The record determining [state], or `null` when [records] is empty.
  final ProgramStatusRecord? primary;

  /// Overall state by protocol precedence, or `null` when there are no records.
  final ProgramStatusState? state;

  /// Explicit progress of [primary], if it reported one.
  final int? progress;

  /// Number of records included in this summary.
  int get recordCount => records.length;

  /// Whether no records are present.
  bool get isEmpty => records.isEmpty;

  /// Whether any record is currently `working` or `blocked`.
  bool get hasActive => records.any(
    (record) =>
        record.state == ProgramStatusState.working ||
        record.state == ProgramStatusState.blocked,
  );

  /// Whether any record is `blocked`.
  bool get hasBlocked =>
      records.any((record) => record.state == ProgramStatusState.blocked);

  static int _stateRank(ProgramStatusState state) => switch (state) {
    ProgramStatusState.blocked => 0,
    ProgramStatusState.working => 1,
    ProgramStatusState.error => 2,
    ProgramStatusState.done => 3,
    ProgramStatusState.idle => 4,
    ProgramStatusState.clear => 5,
  };
}

/// Convenience access to [ProgramStatusPresentation] from a store.
extension ProgramStatusStorePresentation on ProgramStatusStore {
  /// Derives a presentation summary from the current records.
  ProgramStatusPresentation get presentation =>
      ProgramStatusPresentation.fromStore(this);
}
