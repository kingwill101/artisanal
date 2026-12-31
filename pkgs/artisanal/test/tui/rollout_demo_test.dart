import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

import '../../example/tui/rollout_demo.dart' as example;

void main() {
  group('rollout bucketing', () {
    test('hash and bucket are deterministic and bounded', () {
      expect(example.rolloutHash(''), 0x811c9dc5);
      for (final id in const <String>[
        'us-east:u000',
        'us-east:u001',
        'eu-west:u050',
        'au-east:u079',
      ]) {
        final hash = example.rolloutHash(id);
        expect(hash, example.rolloutHash(id));
        expect(hash, inInclusiveRange(0, 0xffffffff));
        final bucket = example.rolloutBucket(id);
        expect(bucket, example.rolloutBucket(id));
        expect(bucket, greaterThanOrEqualTo(0));
        expect(bucket, lessThan(1));
        expect(bucket, closeTo((hash % 10000) / 10000.0, 1e-12));
      }
      expect(
        example.rolloutBucket('us-east:u000'),
        isNot(example.rolloutBucket('us-east:u001')),
      );
      expect(example.isUserInRollout('us-east:u000', 0), isFalse);
      expect(example.isUserInRollout('us-east:u000', -25), isFalse);
      expect(example.isUserInRollout('us-east:u000', 100), isTrue);
      expect(example.isUserInRollout('us-east:u000', 250), isTrue);
    });

    test('increasing percentage never unassigns a user', () {
      final users = <String>[
        for (final spec in example.defaultRolloutCohorts)
          for (var i = 0; i < 80; i++) example.rolloutUserId(spec.id, i),
      ];
      const ladder = <double>[
        0,
        0.25,
        1,
        2.5,
        5,
        10,
        25,
        40,
        50,
        60,
        75,
        90,
        99.99,
        100,
      ];
      for (final user in users) {
        final bucket = example.rolloutBucket(user);
        var wasAssigned = false;
        var assignedOnce = false;
        for (final percent in ladder) {
          final assigned = example.isUserInRollout(user, percent);
          final expected =
              percent >= 100 || (percent > 0 && bucket < percent / 100.0);
          expect(assigned, expected, reason: '$user at $percent%');
          if (wasAssigned) {
            expect(
              assigned,
              isTrue,
              reason: '$user unassigned when percent rose to $percent%',
            );
          }
          if (assigned) assignedOnce = true;
          wasAssigned = assigned;
        }
        expect(assignedOnce, isTrue, reason: '$user assigned at 100%');
      }
      // A larger percentage assigns a superset of any smaller percentage.
      for (var i = 0; i < ladder.length - 1; i++) {
        final low = ladder[i];
        final high = ladder[i + 1];
        var lowCount = 0;
        var highCount = 0;
        for (final user in users) {
          final lowAssigned = example.isUserInRollout(user, low);
          final highAssigned = example.isUserInRollout(user, high);
          if (lowAssigned) lowCount++;
          if (highAssigned) highCount++;
          if (lowAssigned) expect(highAssigned, isTrue);
        }
        expect(highCount, greaterThanOrEqualTo(lowCount));
      }
    });

    test('sticky assignment matches cohort counts and ignores floats', () {
      final core = example.RolloutCore(usersPerCohort: 100);
      final cohort = core.cohortById('us-east')!;
      final expected = cohort.buckets
          .where((bucket) => bucket < cohort.percent / 100.0)
          .length;
      expect(cohort.assignedUserCount, expected);
      expect(
        cohort.adoptionPercent,
        closeTo(cohort.assignedUserCount / cohort.userCount * 100.0, 1e-9),
      );
      // Full and empty rollout boundaries are exact.
      cohort._setPercentForTest(100);
      expect(cohort.assignedUserCount, cohort.userCount);
      cohort._setPercentForTest(0);
      expect(cohort.assignedUserCount, 0);
    });
  });

  group('rollout ramp and controls', () {
    test('ticks ramp percentages, accumulate intervals, and clamp at 100', () {
      final specs = <example.RolloutCohortSpec>[
        const example.RolloutCohortSpec(
          id: 'test',
          label: 'Test',
          description: 'test cohort',
          initialPercent: 0,
          rampPerSecond: 20,
          initialFlags: <String>{'checkout_v2'},
        ),
      ];
      final core = example.RolloutCore(
        cohortSpecs: specs,
        usersPerCohort: 20,
        sampleInterval: const Duration(milliseconds: 250),
        historyLength: 5,
      );
      final cohort = core.cohortById('test')!;
      expect(core.history, hasLength(1));
      expect(core.stepCount, 0);
      expect(cohort.percent, 0);

      core.advance(const Duration(milliseconds: 100));
      expect(core.stepCount, 0);
      expect(cohort.percent, 0);
      expect(core.history, hasLength(1));

      core.advance(const Duration(milliseconds: 150));
      expect(core.stepCount, 1);
      expect(cohort.percent, closeTo(5.0, 1e-9));
      expect(core.history, hasLength(2));
      expect(core.history.first.index, 0);
      expect(core.history.last.index, 1);
      expect(
        core.history.last.adoptionPercent,
        closeTo(core.adoptionPercent, 1e-9),
      );

      for (var i = 0; i < 40; i++) {
        core.advance(const Duration(milliseconds: 250));
        expect(cohort.percent, inInclusiveRange(0, 100));
        expect(core.adoptionPercent, inInclusiveRange(0, 100));
        expect(core.errorPercent, inInclusiveRange(0, 100));
      }
      expect(cohort.percent, 100);
      expect(cohort.isFullRollout, isTrue);
      expect(core.history, hasLength(5));
      expect(core.history.last.index, core.stepCount);
      expect(core.history.last.adoptionPercent, 100);

      // Huge ticks respect maxSamplesPerTick and drop leftover intervals.
      final capped = example.RolloutCore(
        cohortSpecs: specs,
        usersPerCohort: 5,
        maxSamplesPerTick: 3,
        sampleInterval: const Duration(milliseconds: 250),
      );
      capped.advance(const Duration(minutes: 5));
      expect(capped.stepCount, 3);
      expect(capped.history, hasLength(4));
      expect(capped.cohortById('test')!.percent, closeTo(15.0, 1e-9));
    });

    test('initial percentages clamp to 0..100', () {
      final specs = <example.RolloutCohortSpec>[
        const example.RolloutCohortSpec(
          id: 'high',
          label: 'High',
          description: 'high',
          initialPercent: 150,
          rampPerSecond: 0,
          initialFlags: <String>{},
        ),
        const example.RolloutCohortSpec(
          id: 'low',
          label: 'Low',
          description: 'low',
          initialPercent: -20,
          rampPerSecond: 0,
          initialFlags: <String>{},
        ),
      ];
      final core = example.RolloutCore(cohortSpecs: specs, usersPerCohort: 5);
      expect(core.cohortById('high')!.percent, 100);
      expect(core.cohortById('low')!.percent, 0);
      expect(core.cohortById('high')!.assignedUserCount, 5);
      expect(core.cohortById('low')!.assignedUserCount, 0);
    });

    test('increase/decrease clamp and update detail immediately', () {
      final core = example.RolloutCore();
      final cohort = core.selectedCohort;
      expect(cohort.id, 'us-east');
      expect(cohort.percent, 45);
      expect(core.selectedFlagEnabled, isTrue);

      core.increaseRollout();
      expect(cohort.percent, 50);
      core.increaseRollout(100);
      expect(cohort.percent, 100);
      core.increaseRollout();
      expect(cohort.percent, 100);
      expect(cohort.assignedUserCount, cohort.userCount);
      expect(core.selectedFlagExposedUsers, cohort.userCount);

      core.decreaseRollout(200);
      expect(cohort.percent, 0);
      core.decreaseRollout();
      expect(cohort.percent, 0);
      expect(cohort.assignedUserCount, 0);
      expect(core.selectedFlagExposedUsers, 0);
      expect(core.adoptionPercent, lessThan(100));

      core.increaseRollout(25);
      expect(cohort.percent, 25);
      expect(cohort.assignedUserCount, lessThanOrEqualTo(cohort.userCount));

      // Key controls map to the same operations.
      final before = cohort.percent;
      expect(
        core.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x2b]))),
        isFalse,
      );
      expect(cohort.percent, before + example.RolloutCore.controlStep);
      expect(
        core.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x2d]))),
        isFalse,
      );
      expect(cohort.percent, before);
    });

    test('pause freezes ticks and reset restores the initial state', () {
      final fresh = example.RolloutCore(seed: 11);
      final core = example.RolloutCore(seed: 11);
      core.selectNextCohort();
      core.selectNextFlag();
      core.toggleSelectedFlag();
      core.increaseRollout();
      core.advance(const Duration(seconds: 2));
      expect(core.stepCount, greaterThan(0));
      expect(core.history.length, greaterThan(1));

      core.togglePause();
      expect(core.paused, isTrue);
      final frozenStep = core.stepCount;
      final frozenHistory = core.history.length;
      final frozenPercent = core.selectedCohort.percent;
      core.advance(const Duration(seconds: 10));
      expect(core.stepCount, frozenStep);
      expect(core.history.length, frozenHistory);
      expect(core.selectedCohort.percent, frozenPercent);
      core.togglePause();
      expect(core.paused, isFalse);
      core.advance(const Duration(milliseconds: 250));
      expect(core.stepCount, frozenStep + 1);

      core.setPaused(true);
      core.reset();
      expect(core.paused, isFalse);
      expect(core.selectedCohortIndex, 0);
      expect(core.selectedFlagIndex, 0);
      expect(core.stepCount, 0);
      expect(core.history, hasLength(1));
      expect(core.selectedCohort.id, 'us-east');
      expect(core.selectedCohort.percent, 45);
      expect(
        core.selectedCohort.enabledFlags,
        fresh.selectedCohort.enabledFlags,
      );
      expect(
        core.cohorts.map((cohort) => cohort.percent),
        fresh.cohorts.map((cohort) => cohort.percent),
      );
      expect(
        core.cohorts.map((cohort) => cohort.enabledFlags),
        fresh.cohorts.map((cohort) => cohort.enabledFlags),
      );
      expect(core.adoptionPercent, fresh.adoptionPercent);
      expect(core.errorPercent, fresh.errorPercent);
      expect(
        core.history.map((sample) => sample.adoptionPercent),
        fresh.history.map((sample) => sample.adoptionPercent),
      );
      expect(
        core.history.map((sample) => sample.errorPercent),
        fresh.history.map((sample) => sample.errorPercent),
      );
    });
  });

  group('rollout flags and selection', () {
    test('flag evaluation is gated by cohort flag and percentage', () {
      final core = example.RolloutCore();
      final east = core.cohortById('us-east')!;
      const userId = 'us-east:u000';

      expect(core.isFlagEnabledForCohort('checkout_v2', 'us-east'), isTrue);
      expect(core.isFlagEnabledForCohort('dark_mode', 'us-east'), isTrue);
      expect(core.isFlagEnabledForCohort('checkout_v2', 'au-east'), isFalse);
      expect(core.isFlagEnabledForCohort('missing', 'us-east'), isFalse);
      expect(core.isFlagEnabledForCohort('checkout_v2', 'missing'), isFalse);

      core.selectCohortById('us-east');
      core.selectFlagById('checkout_v2');
      core.increaseRollout(100);
      expect(east.percent, 100);
      expect(example.isUserInRollout(userId, east.percent), isTrue);
      expect(
        core.isFlagEnabledForUser('checkout_v2', 'us-east', userId),
        isTrue,
      );
      expect(core.isFlagEnabledForUser('missing', 'us-east', userId), isFalse);
      expect(core.toggleSelectedFlag(), isFalse);
      expect(core.selectedFlagEnabled, isFalse);
      expect(
        core.isFlagEnabledForUser('checkout_v2', 'us-east', userId),
        isFalse,
      );
      expect(core.toggleSelectedFlag(), isTrue);
      expect(
        core.isFlagEnabledForUser('checkout_v2', 'us-east', userId),
        isTrue,
      );

      core.selectCohortById('au-east');
      expect(core.selectedCohort.id, 'au-east');
      expect(core.selectedCohort.enabledFlags, isEmpty);
      core.increaseRollout(100);
      expect(core.selectedCohort.percent, 100);
      expect(core.toggleSelectedFlag(), isTrue);
      expect(core.selectedFlagEnabled, isTrue);
      expect(
        core.isFlagEnabledForUser(
          'checkout_v2',
          'au-east',
          example.rolloutUserId('au-east', 0),
        ),
        isTrue,
      );
      core.decreaseRollout(100);
      expect(core.selectedCohort.percent, 0);
      expect(
        core.isFlagEnabledForUser(
          'checkout_v2',
          'au-east',
          example.rolloutUserId('au-east', 0),
        ),
        isFalse,
      );

      // Sticky evaluation: exposure never shrinks as percentage increases.
      final au = core.cohortById('au-east')!;
      final members = au.userIds;
      var previouslyEnabled = <String>{};
      for (final percent in const <double>[0, 5, 15, 30, 60, 85, 100]) {
        au._setPercentForTest(percent);
        final enabled = <String>{
          for (final user in members)
            if (core.isFlagEnabledForUser('checkout_v2', 'au-east', user)) user,
        };
        expect(previouslyEnabled.difference(enabled), isEmpty);
        previouslyEnabled = enabled;
      }
    });

    test('selection and detail fields stay synchronized', () {
      final core = example.RolloutCore();
      expect(core.selectedCohort.id, 'us-east');
      expect(core.selectedFlag.id, 'checkout_v2');
      expect(core.selectedFlagEnabled, isTrue);
      expect(
        core.selectedFlagExposedUsers,
        core.selectedCohort.assignedUserCount,
      );
      expect(core.selectedFlagCohortsEnabled, 8);

      expect(core.handleKey(const KeyMsg(Key(KeyType.down))), isFalse);
      expect(core.selectedCohort.id, 'us-west');
      expect(core.selectedFlag.id, 'checkout_v2');
      expect(core.selectedFlagEnabled, isTrue);
      expect(
        core.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x6a]))),
        isFalse,
      );
      expect(core.selectedCohort.id, 'eu-west');
      expect(core.handleKey(const KeyMsg(Key(KeyType.up))), isFalse);
      expect(core.selectedCohort.id, 'us-west');
      expect(core.handleKey(const KeyMsg(Key(KeyType.up))), isFalse);
      expect(core.selectedCohort.id, 'us-east');
      expect(core.handleKey(const KeyMsg(Key(KeyType.up))), isFalse);
      expect(core.selectedCohort.id, 'au-east');
      expect(core.handleKey(const KeyMsg(Key(KeyType.down))), isFalse);
      expect(core.selectedCohort.id, 'us-east');

      expect(core.handleKey(const KeyMsg(Key(KeyType.right))), isFalse);
      expect(core.selectedFlag.id, 'search_v2');
      expect(core.selectedFlagEnabled, isTrue);
      expect(
        core.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x66]))),
        isFalse,
      );
      expect(core.selectedFlagEnabled, isFalse);
      expect(core.isFlagEnabledForCohort('search_v2', 'us-east'), isFalse);
      expect(core.toggleFlagInCohort('us-east', 'search_v2'), isTrue);
      expect(core.selectedFlagEnabled, isTrue);
      expect(core.handleKey(const KeyMsg(Key(KeyType.left))), isFalse);
      expect(core.selectedFlag.id, 'checkout_v2');
      expect(core.handleKey(const KeyMsg(Key(KeyType.left))), isFalse);
      expect(core.selectedFlag.id, 'dark_mode');

      expect(core.toggleFlagInCohort('missing', 'checkout_v2'), isFalse);
      expect(core.toggleFlagInCohort('us-east', 'missing'), isFalse);
      expect(core.selectCohortById('missing'), isFalse);
      expect(core.selectFlagById('missing'), isFalse);
      expect(core.selectFlagById('recs_v2'), isTrue);
      expect(core.selectedFlag.id, 'recs_v2');

      core.selectCohortById('us-east');
      core.selectFlagById('checkout_v2');
      expect(core.selectedFlagCohortsEnabled, 8);
      expect(core.toggleFlagInCohort('au-east', 'checkout_v2'), isTrue);
      expect(core.selectedFlagCohortsEnabled, 9);

      expect(core.handleKey(const KeyMsg(Key(KeyType.space))), isFalse);
      expect(core.paused, isTrue);
      expect(
        core.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x20]))),
        isFalse,
      );
      expect(core.paused, isFalse);
      expect(
        core.handleKey(const KeyMsg(Key(KeyType.runes, runes: [0x71]))),
        isTrue,
      );
      expect(core.handleKey(const KeyMsg(Key(KeyType.escape))), isTrue);
      expect(
        core.handleKey(
          const KeyMsg(Key(KeyType.runes, runes: [0x63], ctrl: true)),
        ),
        isTrue,
      );
    });

    test('TEA wrapper forwards ticks and keys', () async {
      final core = example.RolloutCore();
      final demo = example.RolloutDemoModel(rollout: core);
      expect(demo.init(), isNull);
      expect(demo.view(), isA<FrameView>());
      demo.update(
        FrameTickMsg(
          time: DateTime.utc(2026),
          frameNumber: 1,
          delta: const Duration(milliseconds: 250),
        ),
      );
      expect(core.stepCount, 1);
      expect(core.history, hasLength(2));
      demo.update(const KeyMsg(Key(KeyType.down)));
      expect(core.selectedCohort.id, 'us-west');
      demo.update(
        FrameTickMsg(
          time: DateTime.utc(2026),
          frameNumber: 2,
          delta: const Duration(seconds: 1),
        ),
      );
      expect(core.stepCount, 5);
      final (_, cmd) = demo.update(
        const KeyMsg(Key(KeyType.runes, runes: [0x71])),
      );
      expect(cmd, isNotNull);
      expect(await cmd!.execute(), isA<QuitMsg>());
    });
  });

  group('rollout render smoke', () {
    test('renders cohorts, flags, detail, chart, and controls', () async {
      final core = example.RolloutCore();
      final demo = example.RolloutDemoModel(rollout: core);
      final renderer = await _render(demo.view(), width: 100, height: 30);
      final text = _screenText(renderer);
      expect(text, contains('ROLLOUT'));
      expect(text, contains('US East'));
      expect(text, contains('US West'));
      expect(text, contains('AU East'));
      expect(text, contains('COHORT'));
      expect(text, contains('ADOPTION / ERRORS'));
      expect(text, contains('adopt'));
      expect(text, contains('err'));
      expect(text, contains('COHORT / FLAG'));
      expect(text, contains('cohort US East (us-east)'));
      expect(text, contains('flag checkout_v2 ON'));
      expect(text, contains('LIVE'));
      expect(text, contains('space'));
      expect(text, contains('q quit'));
      expect(RegExp(r'[▁▂▃▄▅▆▇█]').hasMatch(text), isTrue);
      expect(_nonBlankRows(text), greaterThanOrEqualTo(12));
      expect(_coloredCells(renderer), greaterThan(80));
      renderer.dispose();

      core.selectCohortById('au-east');
      core.selectFlagById('checkout_v2');
      final off = await _render(demo.view(), width: 100, height: 30);
      final offText = _screenText(off);
      expect(offText, contains('cohort AU East (au-east)'));
      expect(offText, contains('flag checkout_v2 OFF'));
      expect(offText, isNot(equals(text)));
      off.dispose();

      core.toggleSelectedFlag();
      core.togglePause();
      final paused = await _render(demo.view(), width: 100, height: 30);
      final pausedText = _screenText(paused);
      expect(pausedText, contains('PAUSED'));
      expect(pausedText, contains('flag checkout_v2 ON'));
      paused.dispose();
    });

    test('renders compact and tiny layouts', () async {
      final demo = example.RolloutDemoModel(rollout: example.RolloutCore());
      final compact = await _render(demo.view(), width: 60, height: 20);
      final compactText = _screenText(compact);
      expect(compactText, contains('ROLLOUT'));
      expect(compactText, contains('US East'));
      expect(compactText, contains('AU East'));
      expect(compactText, contains('COHORT / FLAG'));
      expect(compactText, contains('flag checkout_v2 ON'));
      expect(compactText, contains('q quit'));
      expect(_nonBlankRows(compactText), greaterThanOrEqualTo(10));
      compact.dispose();

      final tiny = await _render(demo.view(), width: 24, height: 6);
      final tinyText = _screenText(tiny);
      expect(tinyText, contains('ROLLOUT'));
      expect(_nonBlankRows(tinyText), greaterThanOrEqualTo(1));
      tiny.dispose();
    });
  });
}

extension on example.RolloutCohort {
  void _setPercentForTest(double value) => percent = value;
}

Future<UltravioletTuiRenderer> _render(
  Object view, {
  required int width,
  required int height,
}) async {
  final terminal = StringTerminal(terminalWidth: width, terminalHeight: height);
  final renderer = UltravioletTuiRenderer(
    terminal: terminal,
    options: const TuiRendererOptions(altScreen: false),
  );
  renderer.render(view);
  await renderer.flush();
  return renderer;
}

String _screenText(UltravioletTuiRenderer renderer) {
  final screen = renderer.screenBuffer!;
  final lines = <String>[];
  for (var y = 0; y < screen.height(); y++) {
    final line = StringBuffer();
    for (var x = 0; x < screen.width(); x++) {
      line.write(screen.cellAt(x, y)?.content ?? ' ');
    }
    lines.add(line.toString());
  }
  return lines.join('\n');
}

int _nonBlankRows(String text) =>
    text.split('\n').where((line) => line.trim().isNotEmpty).length;

int _coloredCells(UltravioletTuiRenderer renderer) {
  final screen = renderer.screenBuffer!;
  var count = 0;
  for (var y = 0; y < screen.height(); y++) {
    for (var x = 0; x < screen.width(); x++) {
      final cell = screen.cellAt(x, y);
      if (cell != null && (cell.style.fg != null || cell.style.bg != null)) {
        count++;
      }
    }
  }
  return count;
}
