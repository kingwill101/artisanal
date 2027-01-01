import 'dart:collection';
import 'dart:math' as math;

import 'package:artisanal/tui.dart';
import 'package:artisanal/uv.dart'
    show
        Attr,
        Canvas,
        Cell,
        Rectangle,
        Screen,
        UvRgb,
        UvStyle,
        drawSparklineRow,
        rect;

/// Runtime settings shared by terminal and browser sessions.
List<ProgramOption> programOptions() => [
  .fullScreen(),
  .fps(RolloutDemoModel.tickFps),
];

/// A staged percentage-rollout and feature-flag simulator.
///
/// Run with:
///
/// ```sh
/// dart run example/tui/rollout_demo.dart
/// ```
///
/// ## Catalog interpretation
///
/// The catalog's `rollout.ts` is a rolling deploy across nine nodes drawn as
/// isometric city blocks (nine nodes × four pods). This terminal app-level demo
/// preserves that structure as a staged rollout simulator: nine regional
/// cohorts and four feature flags. Each cohort has a rollout percentage that
/// ramps over simulated ticks, deterministic users are assigned by sticky
/// hash bucketing, and every cohort carries its own enabled flag set.
///
/// ## Bucketing
///
/// User ids are hashed with FNV-1a (32-bit) into a fixed bucket in `[0, 1)`.
/// A user is assigned when `bucket < percent / 100` (with explicit handling of
/// `0` and `100`). Because the bucket never changes, increasing a cohort's
/// percentage can only add users; it never unassigns an already-exposed user.
/// This monotonicity and determinism are covered by tests.
///
/// ## Controls
///
/// Up/down (or `k`/`j`) select a cohort, left/right (or `h`/`l`) select a flag,
/// `+`/`-` raise or lower the selected cohort's rollout percentage, `f`
/// toggles the selected flag for the selected cohort, `space` pauses or
/// resumes simulated ticks, `r` resets percentages/flags/history, and `q`,
/// `esc`, or `ctrl+c` quit. The detail panel follows the selected cohort and
/// flag, and the chart plots global adoption and synthetic error rates over
/// the rolling history.
///
/// [RolloutCore] is the headless state and painter (no terminal, timer, or
/// wall clock); [RolloutDemoModel] is the thin TEA shell that forwards frame
/// ticks and keys and paints through a [FrameView].
Future<void> main() async {
  await runProgram(RolloutDemoModel(), options: programOptions());
}

/// FNV-1a 32-bit hash of [userId].
///
/// Deterministic across VM and web: the hash is masked to 32 bits after every
/// prime multiply and uses UTF-16 code units.
int rolloutHash(String userId) {
  var hash = 0x811c9dc5;
  for (final unit in userId.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash;
}

/// Sticky bucket in `[0, 1)` for [userId].
double rolloutBucket(String userId) => (rolloutHash(userId) % 10000) / 10000.0;

bool _bucketInRollout(double bucket, double percent) {
  if (percent <= 0) return false;
  if (percent >= 100) return true;
  return bucket < percent / 100.0;
}

/// Whether [userId] is inside the first [percent]% of a rollout.
///
/// Pure and monotonic: for any `p1 <= p2`, if [isUserInRollout] is true at
/// `p1` it is also true at `p2`. Percentages outside `[0, 100]` are treated as
/// their clamped bounds.
bool isUserInRollout(String userId, double percent) =>
    _bucketInRollout(rolloutBucket(userId), percent);

/// Deterministic member id for [index] in [cohortId].
String rolloutUserId(String cohortId, int index) =>
    '$cohortId:u${index.toString().padLeft(3, '0')}';

/// Definition of one feature flag in the rollout simulator.
final class RolloutFlag {
  /// Creates a flag definition.
  const RolloutFlag({
    required this.id,
    required this.label,
    required this.shortLabel,
    required this.description,
  });

  /// Stable flag identifier.
  final String id;

  /// Full display label.
  final String label;

  /// Single-cell chip label used in the cohort table.
  final String shortLabel;

  /// Short description shown in the detail panel.
  final String description;
}

/// The four demo flags (one per catalog pod).
const List<RolloutFlag> defaultRolloutFlags = <RolloutFlag>[
  RolloutFlag(
    id: 'checkout_v2',
    label: 'Checkout v2',
    shortLabel: 'C',
    description: 'New checkout flow',
  ),
  RolloutFlag(
    id: 'search_v2',
    label: 'Search v2',
    shortLabel: 'S',
    description: 'Ranked search results',
  ),
  RolloutFlag(
    id: 'recs_v2',
    label: 'Recs v2',
    shortLabel: 'R',
    description: 'Personalized recommendations',
  ),
  RolloutFlag(
    id: 'dark_mode',
    label: 'Dark mode',
    shortLabel: 'D',
    description: 'Dark terminal palette',
  ),
];

/// Static configuration for one rollout cohort.
final class RolloutCohortSpec {
  /// Creates a cohort specification.
  const RolloutCohortSpec({
    required this.id,
    required this.label,
    required this.description,
    required this.initialPercent,
    required this.rampPerSecond,
    required this.initialFlags,
  });

  /// Stable cohort identifier.
  final String id;

  /// Display label.
  final String label;

  /// Short cohort description.
  final String description;

  /// Starting rollout percentage (clamped to `0..100` at construction).
  final double initialPercent;

  /// Automatic ramp rate in percentage points per simulated second.
  final double rampPerSecond;

  /// Flags enabled for this cohort at start and after reset.
  final Set<String> initialFlags;
}

/// The nine regional demo cohorts in staged rollout order.
const List<RolloutCohortSpec> defaultRolloutCohorts = <RolloutCohortSpec>[
  RolloutCohortSpec(
    id: 'us-east',
    label: 'US East',
    description: 'Primary production region',
    initialPercent: 45.0,
    rampPerSecond: 10.0,
    initialFlags: <String>{'checkout_v2', 'search_v2', 'recs_v2', 'dark_mode'},
  ),
  RolloutCohortSpec(
    id: 'us-west',
    label: 'US West',
    description: 'Secondary US region',
    initialPercent: 32.0,
    rampPerSecond: 9.0,
    initialFlags: <String>{'checkout_v2', 'search_v2', 'dark_mode'},
  ),
  RolloutCohortSpec(
    id: 'eu-west',
    label: 'EU West',
    description: 'European primary region',
    initialPercent: 24.0,
    rampPerSecond: 8.0,
    initialFlags: <String>{'checkout_v2', 'search_v2'},
  ),
  RolloutCohortSpec(
    id: 'eu-central',
    label: 'EU Central',
    description: 'European secondary region',
    initialPercent: 17.0,
    rampPerSecond: 7.0,
    initialFlags: <String>{'checkout_v2', 'recs_v2'},
  ),
  RolloutCohortSpec(
    id: 'ap-south',
    label: 'AP South',
    description: 'South Asia region',
    initialPercent: 11.0,
    rampPerSecond: 6.0,
    initialFlags: <String>{'checkout_v2'},
  ),
  RolloutCohortSpec(
    id: 'ap-east',
    label: 'AP East',
    description: 'East Asia region',
    initialPercent: 7.0,
    rampPerSecond: 5.0,
    initialFlags: <String>{'checkout_v2', 'search_v2'},
  ),
  RolloutCohortSpec(
    id: 'sa-east',
    label: 'SA East',
    description: 'South America region',
    initialPercent: 4.0,
    rampPerSecond: 4.0,
    initialFlags: <String>{'checkout_v2'},
  ),
  RolloutCohortSpec(
    id: 'af-south',
    label: 'AF South',
    description: 'Africa region',
    initialPercent: 2.0,
    rampPerSecond: 3.0,
    initialFlags: <String>{'checkout_v2'},
  ),
  RolloutCohortSpec(
    id: 'au-east',
    label: 'AU East',
    description: 'Australia region',
    initialPercent: 0.0,
    rampPerSecond: 2.5,
    initialFlags: <String>{},
  ),
];

/// Mutable state of one rollout cohort.
final class RolloutCohort {
  RolloutCohort._({
    required this.spec,
    required this.userIds,
    required this.buckets,
    required Set<String> initialFlags,
  }) : _initialFlags = Set<String>.unmodifiable(initialFlags),
       enabledFlags = Set<String>.of(initialFlags),
       percent = spec.initialPercent.clamp(0.0, 100.0).toDouble(),
       errorPercent = 0;

  /// Static configuration.
  final RolloutCohortSpec spec;

  /// Deterministic member user ids in index order.
  final List<String> userIds;

  /// Precomputed sticky buckets parallel to [userIds].
  final List<double> buckets;

  final Set<String> _initialFlags;

  /// Current rollout percentage in `[0, 100]`.
  double percent;

  /// Flags enabled for this cohort.
  Set<String> enabledFlags;

  /// Latest synthetic error percentage for this cohort.
  double errorPercent;

  /// Cohort identifier.
  String get id => spec.id;

  /// Cohort display label.
  String get label => spec.label;

  /// Cohort description.
  String get description => spec.description;

  /// Number of deterministic users in the cohort.
  int get userCount => userIds.length;

  /// Configured automatic ramp rate.
  double get rampPerSecond => spec.rampPerSecond;

  /// Whether the cohort is at 100% rollout.
  bool get isFullRollout => percent >= 100;

  /// Number of users currently assigned by sticky bucketing.
  int get assignedUserCount {
    if (percent <= 0) return 0;
    if (percent >= 100) return userCount;
    final threshold = percent / 100.0;
    var count = 0;
    for (final bucket in buckets) {
      if (bucket < threshold) count++;
    }
    return count;
  }

  /// Percentage of cohort users currently assigned.
  double get adoptionPercent =>
      userCount == 0 ? 0 : assignedUserCount / userCount * 100.0;

  /// Number of flags enabled in this cohort.
  int get enabledFlagCount => enabledFlags.length;

  /// Whether [flagId] is enabled in this cohort.
  bool hasFlag(String flagId) => enabledFlags.contains(flagId);

  void _reset() {
    percent = spec.initialPercent.clamp(0.0, 100.0).toDouble();
    enabledFlags = Set<String>.of(_initialFlags);
  }

  void _setPercent(double value) {
    percent = value.clamp(0.0, 100.0).toDouble();
  }

  bool _toggleFlag(String flagId) {
    if (enabledFlags.remove(flagId)) return false;
    enabledFlags.add(flagId);
    return true;
  }

  @override
  String toString() => 'RolloutCohort($id ${percent.toStringAsFixed(1)}%)';
}

/// One history sample for the adoption/error chart.
final class RolloutSample {
  /// Creates a history sample.
  const RolloutSample({
    required this.index,
    required this.adoptionPercent,
    required this.errorPercent,
  });

  /// Sample/step index (0 is the initial state).
  final int index;

  /// Global user-weighted adoption percentage.
  final double adoptionPercent;

  /// Global user-weighted synthetic error percentage.
  final double errorPercent;

  @override
  String toString() =>
      'RolloutSample($index adopt ${adoptionPercent.toStringAsFixed(1)}% '
      'err ${errorPercent.toStringAsFixed(2)}%)';
}

/// Headless staged-rollout state, controls, and painter.
final class RolloutCore {
  /// Creates a rollout simulator.
  ///
  /// [cohortSpecs] and [flags] default to the nine-cohort/four-flag demo
  /// configuration. [sampleInterval] controls both ramp and chart cadence;
  /// [usersPerCohort] deterministic users are generated per cohort.
  RolloutCore({
    List<RolloutCohortSpec>? cohortSpecs,
    List<RolloutFlag>? flags,
    int usersPerCohort = 80,
    this.seed = 7,
    Duration sampleInterval = const Duration(milliseconds: 250),
    int historyLength = 96,
    int maxSamplesPerTick = 64,
    this.paused = false,
  }) : assert(usersPerCohort > 0),
       assert(sampleInterval > Duration.zero),
       assert(historyLength > 0),
       assert(maxSamplesPerTick > 0),
       userCountPerCohort = usersPerCohort,
       sampleInterval = sampleInterval,
       historyLength = historyLength,
       maxSamplesPerTick = maxSamplesPerTick,
       flags = List<RolloutFlag>.unmodifiable(flags ?? defaultRolloutFlags) {
    final specs = cohortSpecs ?? defaultRolloutCohorts;
    if (specs.isEmpty) {
      throw ArgumentError('rollout needs at least one cohort');
    }
    if (this.flags.isEmpty) {
      throw ArgumentError('rollout needs at least one flag');
    }
    final knownFlags = <String>{for (final flag in this.flags) flag.id};
    for (final spec in specs) {
      final members = List<String>.generate(
        usersPerCohort,
        (index) => rolloutUserId(spec.id, index),
        growable: false,
      );
      final buckets = List<double>.generate(
        usersPerCohort,
        (index) => rolloutBucket(members[index]),
        growable: false,
      );
      final initialFlags = spec.initialFlags.where(knownFlags.contains).toSet();
      _cohorts.add(
        RolloutCohort._(
          spec: spec,
          userIds: members,
          buckets: buckets,
          initialFlags: initialFlags,
        ),
      );
    }
    _recomputeErrors();
    _recordSample();
  }

  /// Frame rate used by the demo.
  static const int tickFps = 30;

  /// Percentage adjustment for `+` / `-` controls.
  static const double controlStep = 5.0;

  /// Seed used for deterministic synthetic error jitter.
  final int seed;

  /// Number of deterministic users per cohort.
  final int userCountPerCohort;

  /// Simulated time between ramp/chart samples.
  final Duration sampleInterval;

  /// Maximum number of history samples retained.
  final int historyLength;

  /// Maximum ramp samples consumed by one [advance] call.
  final int maxSamplesPerTick;

  /// Flag definitions in display order.
  final List<RolloutFlag> flags;

  final List<RolloutCohort> _cohorts = <RolloutCohort>[];
  final List<RolloutSample> _history = <RolloutSample>[];
  Duration _pending = Duration.zero;
  int _stepCount = 0;
  int _selectedCohortIndex = 0;
  int _selectedFlagIndex = 0;

  /// Cohorts in staged order.
  late final UnmodifiableListView<RolloutCohort> cohorts =
      UnmodifiableListView<RolloutCohort>(_cohorts);

  /// Rolling adoption/error history.
  late final UnmodifiableListView<RolloutSample> history =
      UnmodifiableListView<RolloutSample>(_history);

  /// Whether simulated ticks are paused.
  bool paused;

  /// Number of ramp/chart steps applied since construction or reset.
  int get stepCount => _stepCount;

  /// Selected cohort row index.
  int get selectedCohortIndex => _selectedCohortIndex;

  /// Selected flag column index.
  int get selectedFlagIndex => _selectedFlagIndex;

  /// Selected cohort.
  RolloutCohort get selectedCohort => _cohorts[_selectedCohortIndex];

  /// Selected flag.
  RolloutFlag get selectedFlag => flags[_selectedFlagIndex];

  /// Total deterministic users across all cohorts.
  int get totalUsers =>
      _cohorts.fold(0, (sum, cohort) => sum + cohort.userCount);

  /// Total assigned users across all cohorts.
  int get assignedUsers =>
      _cohorts.fold(0, (sum, cohort) => sum + cohort.assignedUserCount);

  /// Global user-weighted adoption percentage.
  double get adoptionPercent =>
      totalUsers == 0 ? 0 : assignedUsers / totalUsers * 100.0;

  /// Global user-weighted synthetic error percentage.
  double get errorPercent {
    var weighted = 0.0;
    var users = 0;
    for (final cohort in _cohorts) {
      weighted += cohort.errorPercent * cohort.userCount;
      users += cohort.userCount;
    }
    return users == 0 ? 0 : weighted / users;
  }

  /// Whether the selected flag is enabled in the selected cohort.
  bool get selectedFlagEnabled => selectedCohort.hasFlag(selectedFlag.id);

  /// Users in the selected cohort exposed to the selected flag.
  int get selectedFlagExposedUsers =>
      selectedFlagEnabled ? selectedCohort.assignedUserCount : 0;

  /// How many cohorts have the selected flag enabled.
  int get selectedFlagCohortsEnabled =>
      _cohorts.where((cohort) => cohort.hasFlag(selectedFlag.id)).length;

  /// Latest history sample, or `null` when history is empty.
  RolloutSample? get latestSample => _history.isEmpty ? null : _history.last;

  /// Looks up a cohort by [id], or returns `null` when unknown.
  RolloutCohort? cohortById(String id) {
    for (final cohort in _cohorts) {
      if (cohort.id == id) return cohort;
    }
    return null;
  }

  /// Looks up a flag by [id], or returns `null` when unknown.
  RolloutFlag? flagById(String id) {
    for (final flag in flags) {
      if (flag.id == id) return flag;
    }
    return null;
  }

  /// Selects the cohort with [id]; returns `false` when unknown.
  bool selectCohortById(String id) {
    final index = _cohorts.indexWhere((cohort) => cohort.id == id);
    if (index == -1) return false;
    _selectedCohortIndex = index;
    return true;
  }

  /// Selects the flag with [id]; returns `false` when unknown.
  bool selectFlagById(String id) {
    final index = flags.indexWhere((flag) => flag.id == id);
    if (index == -1) return false;
    _selectedFlagIndex = index;
    return true;
  }

  /// Selects the next cohort, wrapping at the end.
  void selectNextCohort() {
    _selectedCohortIndex = (_selectedCohortIndex + 1) % _cohorts.length;
  }

  /// Selects the previous cohort, wrapping at the start.
  void selectPreviousCohort() {
    _selectedCohortIndex =
        (_selectedCohortIndex - 1 + _cohorts.length) % _cohorts.length;
  }

  /// Selects the next flag, wrapping at the end.
  void selectNextFlag() {
    _selectedFlagIndex = (_selectedFlagIndex + 1) % flags.length;
  }

  /// Selects the previous flag, wrapping at the start.
  void selectPreviousFlag() {
    _selectedFlagIndex = (_selectedFlagIndex - 1 + flags.length) % flags.length;
  }

  /// Whether [flagId] is enabled for [cohortId] (ignores user bucketing).
  bool isFlagEnabledForCohort(String flagId, String cohortId) {
    if (flagById(flagId) == null) return false;
    final cohort = cohortById(cohortId);
    if (cohort == null) return false;
    return cohort.hasFlag(flagId);
  }

  /// Evaluates [flagId] for [userId] in [cohortId].
  ///
  /// Returns true only when the cohort has [flagId] enabled and [userId] falls
  /// in the cohort's current rollout percentage by sticky bucketing.
  bool isFlagEnabledForUser(String flagId, String cohortId, String userId) {
    if (flagById(flagId) == null) return false;
    final cohort = cohortById(cohortId);
    if (cohort == null) return false;
    if (!cohort.hasFlag(flagId)) return false;
    return isUserInRollout(userId, cohort.percent);
  }

  /// Increases the selected cohort's rollout percentage by [step], clamped.
  void increaseRollout([double step = controlStep]) {
    if (!step.isFinite || step <= 0) return;
    selectedCohort._setPercent(selectedCohort.percent + step);
    _recomputeErrors();
  }

  /// Decreases the selected cohort's rollout percentage by [step], clamped.
  void decreaseRollout([double step = controlStep]) {
    if (!step.isFinite || step <= 0) return;
    selectedCohort._setPercent(selectedCohort.percent - step);
    _recomputeErrors();
  }

  /// Toggles the selected flag in the selected cohort; returns new state.
  bool toggleSelectedFlag() {
    final enabled = selectedCohort._toggleFlag(selectedFlag.id);
    _recomputeErrors();
    return enabled;
  }

  /// Toggles [flagId] in [cohortId]; returns new state or `false` if unknown.
  bool toggleFlagInCohort(String cohortId, String flagId) {
    if (flagById(flagId) == null) return false;
    final cohort = cohortById(cohortId);
    if (cohort == null) return false;
    final enabled = cohort._toggleFlag(flagId);
    _recomputeErrors();
    return enabled;
  }

  /// Sets pause state.
  void setPaused(bool value) {
    paused = value;
  }

  /// Toggles pause state.
  void togglePause() {
    paused = !paused;
  }

  /// Restores initial percentages, flags, selection, and history, clearing
  /// pause and pending tick accumulation.
  void reset() {
    for (final cohort in _cohorts) {
      cohort._reset();
    }
    _stepCount = 0;
    _pending = Duration.zero;
    _history.clear();
    _selectedCohortIndex = 0;
    _selectedFlagIndex = 0;
    paused = false;
    _recomputeErrors();
    _recordSample();
  }

  /// Advances rollout ramping and chart sampling by [elapsed].
  ///
  /// Paused models ignore the tick. Each whole [sampleInterval] advances every
  /// cohort's percentage by `rampPerSecond * intervalSeconds`, clamped to
  /// `0..100`, then records an adoption/error sample. At most
  /// [maxSamplesPerTick] samples are consumed per call; leftover whole
  /// intervals are dropped when the cap is hit.
  void advance(Duration elapsed) {
    if (paused || elapsed <= Duration.zero) return;
    _pending += elapsed;
    var steps = 0;
    while (_pending >= sampleInterval && steps < maxSamplesPerTick) {
      _pending -= sampleInterval;
      _stepOnce();
      steps++;
    }
    if (steps == maxSamplesPerTick && _pending >= sampleInterval) {
      _pending = Duration.zero;
    }
  }

  void _stepOnce() {
    _stepCount++;
    final seconds = sampleInterval.inMicroseconds / 1000000.0;
    for (final cohort in _cohorts) {
      cohort._setPercent(cohort.percent + cohort.rampPerSecond * seconds);
    }
    _recomputeErrors();
    _recordSample();
  }

  void _recomputeErrors() {
    for (final cohort in _cohorts) {
      final jitter =
          (rolloutBucket('${cohort.id}:$seed:error:$_stepCount') - 0.5) * 0.9;
      final flagLoad = cohort.enabledFlags.length * 0.06;
      final value = 0.25 + cohort.percent * 0.018 + flagLoad + jitter;
      cohort.errorPercent = value.clamp(0.0, 100.0).toDouble();
    }
  }

  void _recordSample() {
    _history.add(
      RolloutSample(
        index: _stepCount,
        adoptionPercent: adoptionPercent,
        errorPercent: errorPercent,
      ),
    );
    if (_history.length > historyLength) {
      _history.removeRange(0, _history.length - historyLength);
    }
  }

  /// Handles one key event and returns `true` when the app should quit.
  bool handleKey(KeyMsg msg) {
    final key = msg.key;
    if (key.isRelease) return false;
    if (_isCtrlC(key)) return true;
    if (key.type == KeyType.escape) return true;
    if (_isPlainRune(key, 0x71)) return true; // q
    if (_isSpaceKey(key)) {
      togglePause();
      return false;
    }
    switch (key.type) {
      case KeyType.up:
        selectPreviousCohort();
        return false;
      case KeyType.down:
        selectNextCohort();
        return false;
      case KeyType.left:
        selectPreviousFlag();
        return false;
      case KeyType.right:
        selectNextFlag();
        return false;
      default:
        break;
    }
    if (_isPlainRune(key, 0x6b)) {
      selectPreviousCohort();
    } else if (_isPlainRune(key, 0x6a)) {
      selectNextCohort();
    } else if (_isPlainRune(key, 0x68)) {
      selectPreviousFlag();
    } else if (_isPlainRune(key, 0x6c)) {
      selectNextFlag();
    } else if (_isPlainRune(key, 0x2b) || _isPlainRune(key, 0x3d)) {
      increaseRollout(); // + / =
    } else if (_isPlainRune(key, 0x2d) || _isPlainRune(key, 0x5f)) {
      decreaseRollout(); // - / _
    } else if (_isPlainRune(key, 0x66)) {
      toggleSelectedFlag(); // f
    } else if (_isPlainRune(key, 0x72)) {
      reset(); // r
    }
    return false;
  }

  /// Plain-text fallback for non-frame renderers.
  String fallbackText() {
    final cohort = selectedCohort;
    final flag = selectedFlag;
    return 'ROLLOUT ${paused ? 'PAUSED' : 'LIVE'} '
        '${_cohorts.length} cohorts ${flags.length} flags '
        'adopt ${adoptionPercent.toStringAsFixed(1)}% '
        'err ${errorPercent.toStringAsFixed(2)}% '
        'sel ${cohort.label} ${cohort.percent.toStringAsFixed(1)}% '
        'flag ${flag.id} ${selectedFlagEnabled ? 'ON' : 'OFF'}';
  }

  String _headerText(int width) {
    final state = paused ? 'PAUSED' : 'LIVE';
    final cohort = selectedCohort;
    final full =
        'ROLLOUT  ${cohort.label} ${cohort.percent.toStringAsFixed(1)}%  '
        'adopt ${adoptionPercent.toStringAsFixed(1)}%  '
        'err ${errorPercent.toStringAsFixed(2)}%  '
        '${_cohorts.length} cohorts  $state  t$_stepCount';
    if (width >= full.length) return full;
    final short =
        'ROLLOUT  ${cohort.label} ${cohort.percent.toStringAsFixed(1)}%  '
        'adopt ${adoptionPercent.toStringAsFixed(1)}%  $state';
    if (width >= short.length) return short;
    return 'ROLLOUT $state';
  }

  String _footerText(int width) {
    const full =
        ' up/down cohort  left/right flag  +/- rollout%  f toggle flag  '
        'space pause  r reset  q quit';
    if (width >= full.length) return full;
    const compact = ' up/down  left/right  +/-  f flag  space  r reset  q quit';
    if (width >= compact.length) return compact;
    return ' space  r  q quit';
  }

  /// Paints the rollout header, cohort table, detail/chart sidebar, footer.
  void paint(Screen screen) {
    final bounds = screen.bounds();
    if (bounds.isEmpty) return;
    if (bounds.width < 30 || bounds.height < 8) {
      _writeRolloutText(
        screen,
        bounds,
        bounds.minX,
        bounds.minY,
        _fitRolloutText(
          'ROLLOUT ${selectedCohort.label} ${paused ? 'PAUSED' : 'LIVE'}',
          bounds.width,
        ),
        _rolloutHeaderStyle,
      );
      return;
    }
    final headerY = bounds.minY;
    final footerY = bounds.maxY - 1;
    _writeRolloutText(
      screen,
      bounds,
      bounds.minX,
      headerY,
      _fitRolloutText(_headerText(bounds.width), bounds.width),
      _rolloutHeaderStyle,
    );
    _writeRolloutText(
      screen,
      bounds,
      bounds.minX,
      footerY,
      _fitRolloutText(_footerText(bounds.width), bounds.width),
      _rolloutFooterStyle,
    );
    final contentTop = bounds.minY + 1;
    final contentHeight = bounds.height - 2;
    if (contentHeight <= 0) return;
    final wide = bounds.width >= 80 && bounds.height >= 14;
    if (wide) {
      final sidebarWidth = bounds.width >= 100 ? 34 : 30;
      final leftWidth = bounds.width - sidebarWidth - 1;
      final splitX = bounds.minX + leftWidth;
      for (var y = contentTop; y < contentTop + contentHeight; y++) {
        screen.setCell(
          splitX,
          y,
          Cell(content: '│', style: _rolloutMutedStyle),
        );
      }
      _paintCohorts(screen, bounds.minX, contentTop, leftWidth, contentHeight);
      _paintSidebar(
        screen,
        splitX + 1,
        contentTop,
        sidebarWidth,
        contentHeight,
      );
    } else {
      final detailHeight = contentHeight >= 16
          ? 6
          : (contentHeight >= 11 ? 4 : 0);
      final tableHeight = contentHeight - detailHeight;
      _paintCohorts(screen, bounds.minX, contentTop, bounds.width, tableHeight);
      if (detailHeight > 0) {
        _paintSidebar(
          screen,
          bounds.minX,
          contentTop + tableHeight,
          bounds.width,
          detailHeight,
        );
      }
    }
  }

  void _paintCohorts(Screen screen, int left, int top, int width, int height) {
    if (width <= 0 || height <= 0) return;
    final barWidth = (width - 36).clamp(4, 14).toInt();
    final labelX = left + 2;
    const labelWidth = 10;
    final barX = labelX + labelWidth + 1;
    final pctX = barX + barWidth + 1;
    const pctWidth = 4;
    final usersX = pctX + pctWidth + 1;
    const usersWidth = 7;
    final flagsX = usersX + usersWidth + 1;
    final clip = rect(left, top, width, height);
    final headerY = top;
    _writeRolloutText(
      screen,
      clip,
      labelX,
      headerY,
      _fitRolloutText('COHORT', labelWidth),
      _rolloutMutedStyle,
    );
    _writeRolloutText(
      screen,
      clip,
      barX,
      headerY,
      _fitRolloutText(barWidth >= 7 ? 'ROLLOUT' : 'ROLL', barWidth),
      _rolloutMutedStyle,
    );
    _writeRolloutText(
      screen,
      clip,
      pctX,
      headerY,
      _fitRolloutText('   %', pctWidth),
      _rolloutMutedStyle,
    );
    _writeRolloutText(
      screen,
      clip,
      usersX,
      headerY,
      _fitRolloutText('USERS', usersWidth),
      _rolloutMutedStyle,
    );
    for (var j = 0; j < flags.length; j++) {
      final flag = flags[j];
      final selectedFlag = j == _selectedFlagIndex;
      _writeRolloutText(
        screen,
        clip,
        flagsX + j * 2,
        headerY,
        _fitRolloutText(flag.shortLabel, 1),
        UvStyle(
          fg: rolloutFlagColor(flag.id),
          attrs: Attr.bold | (selectedFlag ? Attr.reverse : 0),
        ),
      );
    }
    final rows = height - 1;
    if (rows <= 0) return;
    final first = _cohorts.length > rows
        ? (_selectedCohortIndex - rows ~/ 2)
              .clamp(0, _cohorts.length - rows)
              .toInt()
        : 0;
    final drawCount = math.min(rows, _cohorts.length - first);
    for (var row = 0; row < drawCount; row++) {
      final cohortIndex = first + row;
      final cohort = _cohorts[cohortIndex];
      final y = top + 1 + row;
      final selectedRow = cohortIndex == _selectedCohortIndex;
      if (selectedRow) {
        _writeRolloutText(screen, clip, left, y, '›', _rolloutSelectStyle);
      }
      _writeRolloutText(
        screen,
        clip,
        labelX,
        y,
        _fitRolloutText(cohort.label, labelWidth),
        UvStyle(
          fg: selectedRow
              ? const UvRgb(240, 248, 255)
              : const UvRgb(190, 202, 220),
          attrs: selectedRow ? Attr.bold : 0,
        ),
      );
      final barColor = _rolloutBarColor(cohort.percent);
      for (var i = 0; i < barWidth; i++) {
        final filled = (i + 0.5) / barWidth * 100.0 <= cohort.percent;
        final x = barX + i;
        if (x >= left + width) break;
        screen.setCell(
          x,
          y,
          Cell(
            content: filled ? '█' : '░',
            style: UvStyle(
              fg: filled ? barColor : const UvRgb(62, 76, 98),
              attrs: selectedRow ? Attr.bold : 0,
            ),
          ),
        );
      }
      _writeRolloutText(
        screen,
        clip,
        pctX,
        y,
        _fitRolloutText(
          '${cohort.percent.round().toString().padLeft(3)}%',
          pctWidth,
        ),
        UvStyle(
          fg: const UvRgb(224, 232, 244),
          attrs: selectedRow ? Attr.bold : 0,
        ),
      );
      _writeRolloutText(
        screen,
        clip,
        usersX,
        y,
        _fitRolloutText(
          '${cohort.assignedUserCount.toString().padLeft(3)}/'
          '${cohort.userCount.toString().padLeft(3)}',
          usersWidth,
        ),
        _rolloutMutedStyle,
      );
      for (var j = 0; j < flags.length; j++) {
        final flag = flags[j];
        final enabled = cohort.hasFlag(flag.id);
        final selectedFlag = j == _selectedFlagIndex;
        final x = flagsX + j * 2;
        if (x >= left + width) break;
        screen.setCell(
          x,
          y,
          Cell(
            content: flag.shortLabel,
            style: UvStyle(
              fg: enabled
                  ? rolloutFlagColor(flag.id)
                  : const UvRgb(72, 84, 102),
              attrs:
                  (enabled ? Attr.bold : 0) | (selectedFlag ? Attr.reverse : 0),
            ),
          ),
        );
      }
    }
  }

  void _paintSidebar(Screen screen, int left, int top, int width, int height) {
    if (width <= 0 || height <= 0) return;
    final cohort = selectedCohort;
    final flag = selectedFlag;
    final enabled = selectedFlagEnabled;
    final lines = <(String, UvStyle)>[
      ('COHORT / FLAG', _rolloutAccentStyle),
      ('cohort ${cohort.label} (${cohort.id})', _rolloutDetailStyle),
      (
        'rollout ${cohort.percent.toStringAsFixed(1)}%  '
            'adopt ${cohort.adoptionPercent.toStringAsFixed(1)}%',
        _rolloutDetailStyle,
      ),
      (
        'users ${cohort.assignedUserCount}/${cohort.userCount}  '
            'err ${cohort.errorPercent.toStringAsFixed(2)}%',
        _rolloutDetailStyle,
      ),
      ('flags ${cohort.enabledFlagCount}/${flags.length}', _rolloutDetailStyle),
      (
        'flag ${flag.id} ${enabled ? 'ON' : 'OFF'}',
        enabled ? _rolloutOnStyle : _rolloutOffStyle,
      ),
      ('name ${flag.label} (${flag.shortLabel})', _rolloutDetailStyle),
      ('exposed $selectedFlagExposedUsers users', _rolloutDetailStyle),
      (
        'cohorts $selectedFlagCohortsEnabled/${cohorts.length}',
        _rolloutDetailStyle,
      ),
      ('desc ${flag.description}', _rolloutMutedStyle),
      (
        'global adopt ${adoptionPercent.toStringAsFixed(1)}% '
            'err ${errorPercent.toStringAsFixed(2)}%',
        _rolloutDetailStyle,
      ),
    ];
    final chartHeight = height >= 20 ? 7 : (height >= 10 ? 4 : 0);
    final detailHeight = height - chartHeight;
    var y = top;
    for (var i = 0; i < lines.length && i < detailHeight; i++) {
      _writeRolloutText(
        screen,
        rect(left, y, width, 1),
        left,
        y,
        _fitRolloutText(lines[i].$1, width),
        lines[i].$2,
      );
      y++;
    }
    if (chartHeight > 0) {
      _paintChart(screen, left, top + detailHeight, width, chartHeight);
    }
  }

  void _paintChart(Screen screen, int left, int top, int width, int height) {
    if (width <= 0 || height <= 0) return;
    var y = top;
    _writeRolloutText(
      screen,
      rect(left, y, width, 1),
      left,
      y,
      _fitRolloutText('ADOPTION / ERRORS', width),
      _rolloutPanelTitleStyle,
    );
    y++;
    if (y >= top + height) return;
    _writeRolloutText(
      screen,
      rect(left, y, width, 1),
      left,
      y,
      _fitRolloutText(
        'adopt ${adoptionPercent.toStringAsFixed(1)}%  '
        'err ${errorPercent.toStringAsFixed(2)}%',
        width,
      ),
      _rolloutDetailStyle,
    );
    y++;
    final adoptionValues = <num?>[
      for (final sample in _history) sample.adoptionPercent,
    ];
    final errorValues = <num?>[
      for (final sample in _history) sample.errorPercent,
    ];
    if (y < top + height) {
      drawSparklineRow(
        screen,
        rect(left, y, width, 1),
        adoptionValues,
        style: const UvStyle(fg: UvRgb(86, 224, 168)),
        min: 0,
        max: 100,
      );
      y++;
    }
    if (y < top + height) {
      drawSparklineRow(
        screen,
        rect(left, y, width, 1),
        errorValues,
        style: const UvStyle(fg: UvRgb(255, 120, 128)),
      );
    }
  }
}

/// TEA wrapper around the headless [RolloutCore].
final class RolloutDemoModel implements Model, FrameTickModel {
  /// Creates the demo, optionally wrapping an existing [rollout] core.
  RolloutDemoModel({RolloutCore? rollout}) : rollout = rollout ?? RolloutCore();

  /// Headless rollout state.
  final RolloutCore rollout;

  /// Frame rate used by the demo.
  static const int tickFps = RolloutCore.tickFps;

  Canvas? _buffer;

  @override
  bool get wantsFrameTicks => !rollout.paused;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    switch (msg) {
      case FrameTickMsg(:final delta):
        rollout.advance(delta);
      case final KeyMsg keyMsg:
        if (rollout.handleKey(keyMsg)) return (this, Cmd.quit());
      case _:
        break;
    }
    return (this, null);
  }

  @override
  Object view() => FrameView(
    content: rollout.fallbackText(),
    windowTitle: 'Artisanal rollout demo',
    paint: _paint,
  );

  void _paint(Frame frame) {
    final area = frame.area;
    if (area.width <= 0 || area.height <= 0) return;
    final canvas = _buffer ??= Canvas(area.width, area.height);
    if (canvas.width() != area.width || canvas.height() != area.height) {
      canvas.resize(area.width, area.height);
    }
    canvas.clear();
    rollout.paint(canvas);
    frame.write(canvas.render(trimTrailing: false), target: area, wrap: false);
  }
}

/// Color chip for each demo flag id.
UvRgb rolloutFlagColor(String flagId) {
  return switch (flagId) {
    'checkout_v2' => const UvRgb(96, 196, 255),
    'search_v2' => const UvRgb(112, 232, 170),
    'recs_v2' => const UvRgb(255, 128, 196),
    'dark_mode' => const UvRgb(255, 214, 104),
    _ => const UvRgb(180, 190, 206),
  };
}

UvRgb _rolloutBarColor(double percent) {
  if (percent >= 85) return const UvRgb(255, 214, 104);
  if (percent >= 50) return const UvRgb(112, 232, 170);
  return const UvRgb(96, 196, 255);
}

const UvStyle _rolloutHeaderStyle = UvStyle(
  fg: UvRgb(112, 220, 255),
  attrs: Attr.bold,
);
const UvStyle _rolloutFooterStyle = UvStyle(fg: UvRgb(128, 144, 168));
const UvStyle _rolloutMutedStyle = UvStyle(fg: UvRgb(104, 118, 142));
const UvStyle _rolloutAccentStyle = UvStyle(
  fg: UvRgb(234, 240, 255),
  attrs: Attr.bold,
);
const UvStyle _rolloutPanelTitleStyle = UvStyle(
  fg: UvRgb(255, 214, 120),
  attrs: Attr.bold,
);
const UvStyle _rolloutDetailStyle = UvStyle(fg: UvRgb(196, 206, 224));
const UvStyle _rolloutSelectStyle = UvStyle(
  fg: UvRgb(255, 246, 160),
  attrs: Attr.bold,
);
const UvStyle _rolloutOnStyle = UvStyle(
  fg: UvRgb(112, 232, 170),
  attrs: Attr.bold,
);
const UvStyle _rolloutOffStyle = UvStyle(
  fg: UvRgb(255, 128, 128),
  attrs: Attr.bold,
);

String _fitRolloutText(String text, int width) {
  if (width <= 0) return '';
  final runes = text.runes.toList(growable: false);
  if (runes.length <= width) return text;
  return String.fromCharCodes(runes.take(width));
}

void _writeRolloutText(
  Screen screen,
  Rectangle clip,
  int x,
  int y,
  String text,
  UvStyle style,
) {
  if (y < clip.minY || y >= clip.maxY) return;
  var column = x;
  for (final rune in text.runes) {
    if (column >= clip.maxX) break;
    if (column >= clip.minX) {
      screen.setCell(
        column,
        y,
        Cell(content: String.fromCharCode(rune), style: style),
      );
    }
    column++;
  }
}

bool _isCtrlC(Key key) =>
    key.ctrl && key.runes.length == 1 && key.runes.first == 0x63;

bool _isPlainRune(Key key, int rune) =>
    !key.ctrl &&
    !key.alt &&
    !key.meta &&
    !key.hyper &&
    !key.superKey &&
    key.runes.length == 1 &&
    key.runes.first == rune;

bool _isSpaceKey(Key key) =>
    !key.ctrl &&
    !key.alt &&
    !key.meta &&
    !key.hyper &&
    !key.superKey &&
    (key.type == KeyType.space ||
        (key.type == KeyType.runes &&
            key.runes.length == 1 &&
            key.runes.first == 0x20));
