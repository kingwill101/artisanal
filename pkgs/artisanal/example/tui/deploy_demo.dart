import 'dart:math' as math;

import 'package:artisanal/tui.dart';

/// Runtime settings shared by terminal and browser sessions.
List<ProgramOption> programOptions() => [
  .inline(height: DeployDemoModel.inlineHeight, anchor: UiAnchor.bottom),
  .noMouse(),
  .startupProbes(false),
];

/// An inline deploy command demo built on [ScreenMode.inline].
///
/// Run with:
///
/// ```sh
/// dart run example/tui/deploy_demo.dart
/// ```
///
/// This mirrors the upstream `deploy.ts` example: a command-style wizard that
/// keeps a small bounded UI below the cursor on the primary screen while
/// progress logs flow into native scrollback with [Cmd.println]. The flow is:
///
/// 1. pick a target environment from a list,
/// 2. toggle deploy features with checkboxes,
/// 3. type a release tag,
/// 4. watch timed deploy steps animate to completion.
///
/// The headless [DeployModel] owns every phase, the navigation/editing
/// behaviors, step timing, and pending log lines; [DeployDemoModel] is the thin
/// TEA host that advances it from frame ticks and drains logs as commands.
/// Keys: `↑`/`↓` move, `space` toggles features, `enter` advances or submits,
/// `esc` goes back/cancels (except while typing a tag), and `q`/`ctrl+c` quit
/// outside text input.
Future<void> main() async {
  await runProgram(DeployDemoModel(), options: programOptions());
}

/// One deploy wizard phase.
enum DeployPhase {
  /// Choose the target environment.
  environment,

  /// Toggle which features to deploy.
  features,

  /// Type and validate the release tag.
  version,

  /// Timed deploy steps are running.
  running,

  /// All steps finished.
  complete,

  /// The wizard was cancelled.
  cancelled,
}

/// One feature checkbox offered by the deploy wizard.
final class DeployFeature {
  /// Creates a feature.
  const DeployFeature({required this.id, required this.label});

  /// Stable feature id.
  final String id;

  /// Display label.
  final String label;
}

/// One timed deploy step.
final class DeployStep {
  /// Creates a step with a display [name] and [duration].
  const DeployStep({required this.name, required this.duration});

  /// Step label shown in the inline UI and logs.
  final String name;

  /// Time the step takes to complete.
  final Duration duration;
}

/// Default environments offered by the wizard.
const List<String> defaultDeployEnvironments = <String>[
  'staging',
  'production',
];

/// Default feature checkboxes offered by the wizard.
const List<DeployFeature> defaultDeployFeatures = <DeployFeature>[
  DeployFeature(id: 'metrics', label: 'metrics'),
  DeployFeature(id: 'tracing', label: 'tracing'),
  DeployFeature(id: 'backups', label: 'backups'),
];

/// Default timed deploy steps.
const List<DeployStep> defaultDeploySteps = <DeployStep>[
  DeployStep(name: 'validate manifest', duration: Duration(milliseconds: 400)),
  DeployStep(name: 'build release', duration: Duration(milliseconds: 900)),
  DeployStep(name: 'upload artifacts', duration: Duration(milliseconds: 700)),
  DeployStep(name: 'warm regions', duration: Duration(milliseconds: 300)),
];

/// TEA host for the inline deploy wizard.
final class DeployDemoModel implements Model, FrameTickModel {
  /// Creates the demo host, optionally wrapping an existing [deploy] model.
  DeployDemoModel({DeployModel? deploy}) : deploy = deploy ?? DeployModel();

  /// Headless deploy state.
  final DeployModel deploy;

  /// Inline UI height reserved below the cursor (max rendered lines).
  static const int inlineHeight = 8;

  int _width = 80;

  @override
  bool get wantsFrameTicks => deploy.phase == DeployPhase.running;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    var quit = false;
    switch (msg) {
      case final KeyMsg keyMsg:
        quit = deploy.handleKey(keyMsg);
      case WindowSizeMsg(:final width):
        _width = width;
      case FrameTickMsg(:final delta):
        deploy.advance(delta);
      case _:
        break;
    }

    final logs = deploy.drainLogs();
    final cmds = <Cmd>[
      for (final line in logs) Cmd.println(line),
      if (quit) Cmd.quit(),
    ];
    if (cmds.isEmpty) return (this, null);
    if (cmds.length == 1) return (this, cmds.first);
    return (this, Cmd.batch(cmds));
  }

  @override
  String view() => deploy.renderLines(_width).take(inlineHeight).join('\n');
}

/// Headless deploy wizard and timed step state.
final class DeployModel {
  /// Creates a deploy model.
  ///
  /// [environments], [features], and [steps] default to the demo catalog;
  /// [initialSelectedFeatures] defaults to selecting the first feature so the
  /// happy path is one Enter away. The version input starts empty.
  DeployModel({
    List<String>? environments,
    List<DeployFeature>? features,
    List<DeployStep>? steps,
    this.initialSelectedFeatures = const <String>['metrics'],
    this.version = '',
  }) : environments = List<String>.of(
         environments ?? defaultDeployEnvironments,
       ),
       features = List<DeployFeature>.of(features ?? defaultDeployFeatures),
       steps = List<DeployStep>.of(steps ?? defaultDeploySteps) {
    _environmentNavigation = ListNavigationBehavior<String>(
      source: ListSourceAdapter<String>(
        this.environments,
        keyOf: (environment, _) => environment,
        labelOf: (environment, _) => environment,
      ),
    );
    _featureSelected = List<bool>.filled(this.features.length, false);
    for (var index = 0; index < this.features.length; index++) {
      if (initialSelectedFeatures.contains(this.features[index].label)) {
        _featureSelected[index] = true;
      }
    }
    _editing = TextEditingBehavior(text: version);
  }

  /// Target environments offered in the first phase.
  final List<String> environments;

  /// Feature checkboxes offered in the second phase.
  final List<DeployFeature> features;

  /// Timed steps run in the final phase.
  final List<DeployStep> steps;

  /// Committed version string the host last observed.
  String version;

  /// Initial selected feature labels passed to the constructor.
  final List<String> initialSelectedFeatures;

  static const _DeployBehaviorContext _context = _DeployBehaviorContext();

  late final ListNavigationBehavior<String> _environmentNavigation;
  late List<bool> _featureSelected;
  late final TextEditingBehavior _editing;
  final List<String> _pendingLogs = <String>[];

  DeployPhase _phase = DeployPhase.environment;
  int _featureHighlight = 0;
  int _completedSteps = 0;
  int _stepIndex = 0;
  Duration _stepElapsed = Duration.zero;
  Duration _elapsed = Duration.zero;
  String? _error;

  /// Current wizard phase.
  DeployPhase get phase => _phase;

  /// Highlighted feature index.
  int get featureHighlight => _featureHighlight;

  /// Highlighted feature, or `null` when no features are configured.
  DeployFeature? get highlightedFeature =>
      features.isEmpty ? null : features[_featureHighlight];

  /// Whether the feature at [index] is selected.
  bool isFeatureSelected(int index) =>
      index >= 0 && index < _featureSelected.length && _featureSelected[index];

  /// Selected feature labels in declaration order.
  List<String> get selectedFeatureLabels => <String>[
    for (var i = 0; i < features.length; i++)
      if (_featureSelected[i]) features[i].label,
  ];

  /// Highlighted target environment, or `null` when none are configured.
  String? get selectedEnvironment {
    if (environments.isEmpty) return null;
    final index = _environmentNavigation.highlightIndex;
    if (index < 0 || index >= environments.length) return environments.first;
    return environments[index];
  }

  /// Index of the currently running step.
  int get currentStepIndex {
    if (steps.isEmpty) return 0;
    return _stepIndex.clamp(0, steps.length - 1);
  }

  /// Number of completed steps.
  int get completedSteps => _completedSteps;

  /// Current step progress in `0..1`.
  double get stepProgress {
    if (_phase == DeployPhase.complete) return 1;
    if (_phase != DeployPhase.running || steps.isEmpty) return 0;
    final step = steps[currentStepIndex];
    final duration = step.duration.inMicroseconds;
    if (duration <= 0) return 1;
    return (_stepElapsed.inMicroseconds / duration).clamp(0.0, 1.0);
  }

  /// Wall-clock time accumulated while running (injected via [advance]).
  Duration get elapsed => _elapsed;

  /// Last validation error, or `null`.
  String? get error => _error;

  /// Returns and clears log lines that should be printed above the inline UI.
  List<String> drainLogs() {
    if (_pendingLogs.isEmpty) return const <String>[];
    final logs = List<String>.unmodifiable(_pendingLogs);
    _pendingLogs.clear();
    return logs;
  }

  /// Handles one key event; returns `true` when the app should quit.
  bool handleKey(KeyMsg msg) {
    final key = msg.key;
    if (key.isRelease) return false;
    if (_isCtrlC(key)) return true;

    switch (_phase) {
      case DeployPhase.environment:
        if (_isPlainRune(key, 0x71)) return true; // q
        if (key.type == KeyType.escape) {
          _phase = DeployPhase.cancelled;
          return false;
        }
        if (key.type == KeyType.enter) {
          if (environments.isEmpty) {
            _error = 'no environments configured';
            return false;
          }
          _error = null;
          _phase = DeployPhase.features;
          return false;
        }
        _environmentNavigation.onKey(msg, _context);
        return false;
      case DeployPhase.features:
        if (_isPlainRune(key, 0x71)) return true; // q
        if (key.type == KeyType.escape) {
          _error = null;
          _phase = DeployPhase.environment;
          return false;
        }
        if (key.type == KeyType.enter) {
          if (selectedFeatureLabels.isEmpty) {
            _error = 'select at least one feature';
            return false;
          }
          _error = null;
          _phase = DeployPhase.version;
          return false;
        }
        if (key.type == KeyType.up || _isPlainRune(key, 0x6b)) {
          if (_featureHighlight > 0) _featureHighlight--;
          return false;
        }
        if (key.type == KeyType.down || _isPlainRune(key, 0x6a)) {
          if (_featureHighlight < features.length - 1) _featureHighlight++;
          return false;
        }
        if (_isSpace(key)) {
          if (features.isNotEmpty) {
            _featureSelected[_featureHighlight] =
                !_featureSelected[_featureHighlight];
            _error = null;
          }
          return false;
        }
        return false;
      case DeployPhase.version:
        if (key.type == KeyType.escape) {
          _error = null;
          _phase = DeployPhase.features;
          return false;
        }
        final result = _editing.onKey(msg, _context);
        if (result is Handled) {
          for (final effect in result.effects) {
            if (effect is! Emit) continue;
            final message = effect.message;
            if (message is TextChangedMsg) {
              version = message.text;
              _error = null;
            } else if (message is TextSubmittedMsg) {
              version = message.text;
              _submitVersion();
            }
          }
        }
        return false;
      case DeployPhase.running:
        if (_isPlainRune(key, 0x71)) return true; // q
        return false;
      case DeployPhase.complete:
      case DeployPhase.cancelled:
        if (key.type == KeyType.enter ||
            key.type == KeyType.escape ||
            _isPlainRune(key, 0x71)) {
          return true;
        }
        return false;
    }
  }

  /// Advances timed steps by [delta]. Does nothing outside [DeployPhase.running].
  void advance(Duration delta) {
    if (_phase != DeployPhase.running || delta <= Duration.zero) return;
    _elapsed += delta;
    _stepElapsed += delta;
    var guard = 0;
    while (_phase == DeployPhase.running && steps.isNotEmpty) {
      final step = steps[_stepIndex];
      if (_stepElapsed < step.duration) break;
      _stepElapsed -= step.duration;
      _completedSteps++;
      _pendingLogs.add('✓ ${step.name} (${step.duration.inMilliseconds}ms)');
      _stepIndex++;
      if (_stepIndex >= steps.length) {
        _phase = DeployPhase.complete;
        _pendingLogs.add(
          '✓ deploy complete: ${selectedEnvironment ?? '(none)'} '
          '${version.trim()}',
        );
        break;
      }
      if (++guard > steps.length + 1) break;
    }
  }

  /// Releases behavior resources.
  void dispose() {
    _editing.dispose();
  }

  void _submitVersion() {
    final tag = version.trim();
    if (tag.isEmpty) {
      _error = 'release tag is required';
      return;
    }
    if (RegExp(r'[^A-Za-z0-9._-]').hasMatch(tag)) {
      _error = 'use letters, digits, . _ -';
      return;
    }
    version = tag;
    _error = null;
    _phase = DeployPhase.running;
    _completedSteps = 0;
    _stepIndex = 0;
    _stepElapsed = Duration.zero;
    _elapsed = Duration.zero;
    _pendingLogs
      ..add('deploy: ${selectedEnvironment ?? '(none)'} tag=$tag')
      ..add('deploy: features ${selectedFeatureLabels.join(', ')}');
  }

  /// Plain text lines for the inline UI, bounded to the current phase.
  List<String> renderLines(int width) {
    final w = width <= 0 ? 80 : width;
    final target = selectedEnvironment ?? '(none)';
    final tag = version.trim();
    final header =
        'DEPLOY  ${_phaseLabel(_phase)}   target=$target   '
        'tag=${tag.isEmpty ? '(unset)' : tag}';
    final lines = <String>[header];
    switch (_phase) {
      case DeployPhase.environment:
        lines.add('Select target environment:');
        if (environments.isEmpty) {
          lines.add('  (none configured)');
        } else {
          for (final environment in environments) {
            final marker = environment == selectedEnvironment ? '›' : ' ';
            lines.add('$marker $environment');
          }
        }
        lines.add('↑/↓ move   enter next   esc cancel   q quit');
      case DeployPhase.features:
        lines.add('Select features:');
        for (var i = 0; i < features.length; i++) {
          final highlight = i == _featureHighlight ? '›' : ' ';
          final mark = _featureSelected[i] ? '[x]' : '[ ]';
          lines.add('$highlight $mark ${features[i].label}');
        }
        if (_error != null) {
          lines.add('  $_error');
        }
        lines.add('↑/↓ move   space toggle   enter next   esc back   q quit');
      case DeployPhase.version:
        lines.add('Release tag:');
        final cursor = version.isEmpty ? '' : '▌';
        lines.add('› ${version.isEmpty ? '(empty)' : version}$cursor');
        lines.add(_error ?? 'letters, digits, . _ -');
        lines.add('type tag   enter deploy   esc back');
      case DeployPhase.running:
        lines.add('  ${_progressBar(stepProgress, w)}');
        for (var i = 0; i < steps.length; i++) {
          final prefix = i < _completedSteps
              ? '✓'
              : i == currentStepIndex
              ? '›'
              : '·';
          lines.add('$prefix ${steps[i].name}');
        }
        lines.add('running automatically   ctrl+c cancel');
      case DeployPhase.complete:
        lines.add('✓ Deploy complete');
        lines.add('target: $target');
        lines.add('tag: ${tag.isEmpty ? '(unset)' : tag}');
        lines.add('features: ${selectedFeatureLabels.join(', ')}');
        lines.add('elapsed: ${_elapsed.inMilliseconds}ms');
        lines.add('press enter or q to exit');
      case DeployPhase.cancelled:
        lines.add('Deploy cancelled.');
        lines.add('press enter or q to exit');
    }
    return <String>[for (final line in lines) _fit(line, w)];
  }

  String _phaseLabel(DeployPhase phase) => switch (phase) {
    DeployPhase.environment => 'TARGET',
    DeployPhase.features => 'FEATURES',
    DeployPhase.version => 'TAG',
    DeployPhase.running => 'RUNNING',
    DeployPhase.complete => 'DONE',
    DeployPhase.cancelled => 'CANCELLED',
  };

  String _progressBar(double progress, int width) {
    final barWidth = math.min(24, math.max(8, width - 28));
    final filled = (barWidth * progress.clamp(0.0, 1.0)).round();
    final empty = barWidth - filled;
    final bar = '${'#' * filled}${'-' * empty}';
    return '[$bar] ${(progress.clamp(0.0, 1.0) * 100).round()}%';
  }

  String _fit(String text, int width) {
    if (width <= 0) return '';
    final runes = text.runes.toList(growable: false);
    if (runes.length <= width) return text;
    return String.fromCharCodes(runes.take(width));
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

bool _isSpace(Key key) =>
    !key.ctrl &&
    !key.alt &&
    !key.meta &&
    !key.hyper &&
    !key.superKey &&
    (key.type == KeyType.space ||
        (key.type == KeyType.runes &&
            key.runes.length == 1 &&
            key.runes.first == 0x20));

/// Minimal behavior host context for the TEA model.
final class _DeployBehaviorContext implements BehaviorContext {
  const _DeployBehaviorContext();

  @override
  String get ownerId => 'deploy-demo';

  @override
  bool get isFocused => true;

  @override
  BehaviorLayout? get layout => null;

  @override
  void requestRebuild() {}

  @override
  void requestRepaint() {}

  @override
  void capturePointer() =>
      throw UnsupportedError('deploy demo has no pointer capture');

  @override
  void releasePointer() =>
      throw UnsupportedError('deploy demo has no pointer capture');

  @override
  LayerHost? get layerHost => null;

  @override
  void pushLayer(Object layer) =>
      throw UnsupportedError('deploy demo has no behavior layers');

  @override
  void popLayer(Object layer) =>
      throw UnsupportedError('deploy demo has no behavior layers');

  @override
  String? get currentFocus =>
      throw UnsupportedError('deploy demo has no focus registry');

  @override
  bool requestFocus(String focusId) =>
      throw UnsupportedError('deploy demo has no focus registry');

  @override
  bool restoreFocus(String? focusId) =>
      throw UnsupportedError('deploy demo has no focus registry');

  @override
  void emit(Msg message) {}

  @override
  void run(Cmd command) {}
}
