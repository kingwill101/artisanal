import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

import '../../example/tui/deploy_demo.dart' as example;

const _enter = KeyMsg(Key(KeyType.enter));
const _escape = KeyMsg(Key(KeyType.escape));
const _up = KeyMsg(Key(KeyType.up));
const _down = KeyMsg(Key(KeyType.down));
const _space = KeyMsg(Key(KeyType.space));
const _backspace = KeyMsg(Key(KeyType.backspace));
const _ctrlC = KeyMsg(Key(KeyType.runes, runes: [0x63], ctrl: true));

KeyMsg _char(int rune) => KeyMsg(Key(KeyType.runes, runes: [rune]));

void _typeText(example.DeployModel model, String text) {
  for (final rune in text.runes) {
    model.handleKey(_char(rune));
  }
}

void _toVersion(example.DeployModel model) {
  model.handleKey(_enter); // environment -> features
  model.handleKey(_enter); // features -> version
}

void main() {
  group('deploy demo wizard phases', () {
    test('walks environment, features, version, and starts running', () {
      final model = example.DeployModel();
      expect(model.phase, example.DeployPhase.environment);
      expect(model.selectedEnvironment, 'staging');
      expect(model.selectedFeatureLabels, <String>['metrics']);
      expect(
        model.renderLines(80).length,
        lessThanOrEqualTo(example.DeployDemoModel.inlineHeight),
      );

      model.handleKey(_down);
      expect(model.selectedEnvironment, 'production');
      model.handleKey(_up);
      expect(model.selectedEnvironment, 'staging');
      model.handleKey(_down);
      model.handleKey(_enter);
      expect(model.phase, example.DeployPhase.features);

      expect(model.featureHighlight, 0);
      expect(model.highlightedFeature?.id, 'metrics');
      model.handleKey(_space);
      expect(model.selectedFeatureLabels, isEmpty);
      model.handleKey(_enter);
      expect(model.phase, example.DeployPhase.features);
      expect(model.error, contains('at least one feature'));

      model.handleKey(_down);
      expect(model.highlightedFeature?.id, 'tracing');
      model.handleKey(_space);
      expect(model.selectedFeatureLabels, <String>['tracing']);
      model.handleKey(_enter);
      expect(model.phase, example.DeployPhase.version);
      expect(model.error, isNull);

      _typeText(model, 'v1.2.3');
      expect(model.version, 'v1.2.3');
      model.handleKey(_backspace);
      expect(model.version, 'v1.2.');
      _typeText(model, '0');
      expect(model.version, 'v1.2.0');

      model.handleKey(_enter);
      expect(model.phase, example.DeployPhase.running);
      expect(model.currentStepIndex, 0);
      expect(model.completedSteps, 0);
      expect(model.stepProgress, 0);
      expect(
        model.renderLines(80).join('\n'),
        allOf(contains('RUNNING'), contains('validate manifest')),
      );
      expect(
        model.renderLines(80).length,
        lessThanOrEqualTo(example.DeployDemoModel.inlineHeight),
      );

      final logs = model.drainLogs();
      expect(logs, hasLength(2));
      expect(logs.first, contains('deploy: production tag=v1.2.0'));
      expect(logs.last, contains('deploy: features tracing'));
      expect(model.drainLogs(), isEmpty);
    });

    test('validates the release tag and supports back navigation', () {
      final model = example.DeployModel();
      _toVersion(model);
      expect(model.phase, example.DeployPhase.version);

      model.handleKey(_enter);
      expect(model.phase, example.DeployPhase.version);
      expect(model.error, 'release tag is required');

      _typeText(model, 'bad/tag');
      expect(model.version, 'bad/tag');
      model.handleKey(_enter);
      expect(model.phase, example.DeployPhase.version);
      expect(model.error, 'use letters, digits, . _ -');

      model.handleKey(_escape);
      expect(model.phase, example.DeployPhase.features);
      expect(model.error, isNull);
      model.handleKey(_escape);
      expect(model.phase, example.DeployPhase.environment);

      model.handleKey(_escape);
      expect(model.phase, example.DeployPhase.cancelled);
      expect(model.renderLines(80).join('\n'), contains('Deploy cancelled.'));
      expect(model.handleKey(_enter), isTrue);
      expect(model.handleKey(_escape), isTrue);
      expect(model.handleKey(_char(0x71)), isTrue);
    });

    test('q quits outside text input and ctrl+c quits everywhere', () {
      final model = example.DeployModel();
      expect(model.handleKey(_char(0x71)), isTrue);
      expect(model.handleKey(_ctrlC), isTrue);

      final editing = example.DeployModel();
      _toVersion(editing);
      expect(editing.handleKey(_char(0x71)), isFalse);
      expect(editing.version, 'q');
      expect(editing.phase, example.DeployPhase.version);
      expect(editing.handleKey(_ctrlC), isTrue);
    });
  });

  group('deploy demo timed steps', () {
    test('advances steps by injected frame deltas and logs milestones', () {
      const steps = <example.DeployStep>[
        example.DeployStep(
          name: 'validate',
          duration: Duration(milliseconds: 100),
        ),
        example.DeployStep(
          name: 'upload',
          duration: Duration(milliseconds: 200),
        ),
      ];
      final model = example.DeployModel(
        steps: steps,
        initialSelectedFeatures: const <String>['metrics', 'backups'],
      );
      _toVersion(model);
      _typeText(model, 'v1.0.0');
      model.handleKey(_enter);
      expect(model.phase, example.DeployPhase.running);
      expect(model.selectedFeatureLabels, <String>['metrics', 'backups']);
      expect(model.drainLogs(), hasLength(2));

      model.advance(const Duration(milliseconds: 50));
      expect(model.completedSteps, 0);
      expect(model.stepProgress, closeTo(0.5, 0.0001));
      expect(model.elapsed, const Duration(milliseconds: 50));
      expect(model.drainLogs(), isEmpty);
      expect(model.renderLines(80).join('\n'), contains('50%'));

      model.advance(const Duration(milliseconds: 50));
      expect(model.completedSteps, 1);
      expect(model.currentStepIndex, 1);
      expect(model.stepProgress, 0);
      expect(model.elapsed, const Duration(milliseconds: 100));
      final firstLogs = model.drainLogs();
      expect(firstLogs, <String>['✓ validate (100ms)']);
      expect(model.renderLines(80).join('\n'), contains('› upload'));

      model.advance(const Duration(milliseconds: 150));
      expect(model.stepProgress, closeTo(0.75, 0.0001));
      expect(model.drainLogs(), isEmpty);

      model.advance(const Duration(milliseconds: 50));
      expect(model.phase, example.DeployPhase.complete);
      expect(model.completedSteps, 2);
      expect(model.stepProgress, 1);
      expect(model.elapsed, const Duration(milliseconds: 300));
      final finalLogs = model.drainLogs();
      expect(finalLogs, hasLength(2));
      expect(finalLogs.first, '✓ upload (200ms)');
      expect(finalLogs.last, contains('deploy complete: staging v1.0.0'));

      final completeText = model.renderLines(80).join('\n');
      expect(completeText, contains('✓ Deploy complete'));
      expect(completeText, contains('target: staging'));
      expect(completeText, contains('tag: v1.0.0'));
      expect(completeText, contains('features: metrics, backups'));
      expect(completeText, contains('elapsed: 300ms'));
      expect(
        model.renderLines(80).length,
        lessThanOrEqualTo(example.DeployDemoModel.inlineHeight),
      );

      model.advance(const Duration(hours: 1));
      expect(model.elapsed, const Duration(milliseconds: 300));
      expect(model.handleKey(_enter), isTrue);
      expect(model.handleKey(_char(0x71)), isTrue);
    });

    test('a single large delta catches up across multiple steps', () {
      const steps = <example.DeployStep>[
        example.DeployStep(name: 'one', duration: Duration(milliseconds: 50)),
        example.DeployStep(name: 'two', duration: Duration(milliseconds: 50)),
        example.DeployStep(name: 'three', duration: Duration(milliseconds: 50)),
      ];
      final model = example.DeployModel(steps: steps);
      _toVersion(model);
      _typeText(model, 'v1');
      model.handleKey(_enter);
      model.drainLogs();

      model.advance(const Duration(milliseconds: 120));
      expect(model.completedSteps, 2);
      expect(model.currentStepIndex, 2);
      expect(model.stepProgress, closeTo(20 / 50, 0.0001));
      expect(model.drainLogs(), <String>['✓ one (50ms)', '✓ two (50ms)']);
    });
  });

  group('deploy demo inline host', () {
    test(
      'emits logs as commands and keeps the view within inline height',
      () async {
        const steps = <example.DeployStep>[
          example.DeployStep(
            name: 'publish',
            duration: Duration(milliseconds: 100),
          ),
        ];
        final model = example.DeployModel(steps: steps);
        final host = example.DeployDemoModel(deploy: model);
        expect(host.init(), isNull);

        expect(host.update(const WindowSizeMsg(72, 24)).$2, isNull);
        var lines = host.view().split('\n');
        expect(
          lines.length,
          lessThanOrEqualTo(example.DeployDemoModel.inlineHeight),
        );
        expect(lines.every((line) => line.length <= 72), isTrue);
        expect(host.view(), contains('DEPLOY  TARGET'));

        host.update(_enter); // environment -> features
        host.update(_enter); // features -> version
        for (final rune in 'v9.9.9'.runes) {
          host.update(_char(rune));
        }
        final (_, startCmd) = host.update(_enter);
        expect(model.phase, example.DeployPhase.running);
        expect(
          startCmd,
          isNotNull,
          reason: 'start logs are printed below cursor',
        );

        host.update(
          FrameTickMsg(
            time: DateTime(2026, 1, 1),
            frameNumber: 1,
            delta: const Duration(milliseconds: 100),
          ),
        );
        expect(model.phase, example.DeployPhase.complete);
        lines = host.view().split('\n');
        expect(
          lines.length,
          lessThanOrEqualTo(example.DeployDemoModel.inlineHeight),
        );
        expect(host.view(), contains('Deploy complete'));
        expect(host.view(), contains('tag: v9.9.9'));

        final (_, quitCmd) = host.update(_enter);
        expect(quitCmd, isNotNull);
        expect(await quitCmd!.execute(), isA<QuitMsg>());
      },
    );
  });
}
