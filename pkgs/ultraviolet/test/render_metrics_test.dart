import 'package:ultraviolet/rendering.dart' show RenderMetrics;
import 'package:test/test.dart';

final class _TestClock {
  int micros = 0;

  int now() => micros;

  void advanceMicros(int delta) => micros += delta;
}

void main() {
  test('deliveredFps reports steady 60fps delivery', () {
    final clock = _TestClock();
    final metrics = RenderMetrics(monotonicMicros: clock.now);
    const frameMicros = 16700;

    // Present frames every 16.7ms for roughly 2 simulated seconds.
    for (int i = 0; i < 120; i++) {
      if (i > 0) clock.advanceMicros(frameMicros);
      metrics.beginFrame();
      metrics.endFrame();
    }

    expect(metrics.deliveredFps, closeTo(60.0, 2.0));
    expect(metrics.currentFps, metrics.deliveredFps);
  });

  test('deliveredFps decays to zero after idle time without new frames', () {
    final clock = _TestClock();
    final metrics = RenderMetrics(monotonicMicros: clock.now);
    const frameMicros = 16700;

    for (int i = 0; i < 120; i++) {
      if (i > 0) clock.advanceMicros(frameMicros);
      metrics.beginFrame();
      metrics.endFrame();
    }

    // No frames and no intermediate reads: the trailing window decays to 0.
    clock.advanceMicros(1500000);
    expect(metrics.deliveredFps, 0.0);
  });

  test('suspension gaps do not poison percentiles or deliveredFps', () {
    final clock = _TestClock();
    final metrics = RenderMetrics(monotonicMicros: clock.now);
    const frameMicros = 16700;

    // 60 frames at 60fps.
    for (int i = 0; i < 60; i++) {
      if (i > 0) clock.advanceMicros(frameMicros);
      metrics.beginFrame();
      metrics.endFrame();
    }

    // A 5 second suspension gap.
    clock.advanceMicros(5000000);

    // 30 frames at 60fps after resuming.
    for (int i = 0; i < 30; i++) {
      if (i > 0) clock.advanceMicros(frameMicros);
      metrics.beginFrame();
      metrics.endFrame();
    }

    // The 5s gap is excluded from the frame-time distribution.
    expect(metrics.p50FrameTime.inMicroseconds, inInclusiveRange(16000, 18000));
    expect(metrics.p95FrameTime.inMicroseconds, inInclusiveRange(16000, 18000));
    // Only half a second of resumed frames is in the trailing 1s window yet.
    expect(metrics.deliveredFps, 30.0);

    // A full second of resumed frames restores the steady delivered rate.
    for (int i = 0; i < 30; i++) {
      clock.advanceMicros(frameMicros);
      metrics.beginFrame();
      metrics.endFrame();
    }
    expect(metrics.p95FrameTime.inMicroseconds, inInclusiveRange(16000, 18000));
    expect(metrics.deliveredFps, closeTo(60.0, 2.0));
  });

  test('skipped frames count as presented frames', () {
    final clock = _TestClock();
    final metrics = RenderMetrics(monotonicMicros: clock.now);
    const frameMicros = 16700;

    int skipped = 0;
    for (int i = 0; i < 60; i++) {
      if (i > 0) clock.advanceMicros(frameMicros);
      metrics.beginFrame();
      final isSkipped = i % 3 == 0;
      metrics.endFrame(skipped: isSkipped);
      if (isSkipped) skipped++;
    }

    expect(skipped, 20);
    expect(metrics.skippedFrames, 20);
    expect(metrics.frameCount, 60);
    expect(metrics.deliveredFps, closeTo(60.0, 2.0));
  });

  test('metricsOnlyFrame cycles do not increase deliveredFps', () {
    final clock = _TestClock();
    final metrics = RenderMetrics(monotonicMicros: clock.now);
    const frameMicros = 16700;

    // 180 metrics-only cycles advance the clock about 3 simulated seconds.
    for (int i = 0; i < 180; i++) {
      clock.advanceMicros(frameMicros);
      metrics.metricsOnlyFrame = true;
      metrics.beginFrame();
      metrics.endFrame();
    }

    expect(metrics.metricsOnlyFrame, isFalse);
    expect(metrics.frameCount, 0);
    expect(metrics.skippedFrames, 0);
    expect(metrics.deliveredFps, 0.0);
    expect(metrics.p50FrameTime, Duration.zero);

    // The first real frame is the only presented timestamp in the window.
    metrics.beginFrame();
    metrics.endFrame();
    expect(metrics.deliveredFps, 1.0);
  });

  test('frame-time percentiles use nearest-rank over retained gaps', () {
    final clock = _TestClock();
    final metrics = RenderMetrics(monotonicMicros: clock.now);

    expect(metrics.p50FrameTime, Duration.zero);
    expect(metrics.p95FrameTime, Duration.zero);
    expect(metrics.p99FrameTime, Duration.zero);

    // Build 100 gaps of 10ms followed by 5 gaps of 100ms. The default
    // 60-sample ring buffer retains the last 60 gaps: 55 x 10ms + 5 x 100ms.
    metrics.beginFrame();
    metrics.endFrame();
    for (int i = 0; i < 100; i++) {
      clock.advanceMicros(10000);
      metrics.beginFrame();
      metrics.endFrame();
    }
    for (int i = 0; i < 5; i++) {
      clock.advanceMicros(100000);
      metrics.beginFrame();
      metrics.endFrame();
    }

    // Nearest-rank (1-based ceil(p/100 * n)) over n=60:
    // p50 -> rank 30 (10ms), p95 -> rank 57 (100ms), p99 -> rank 60 (100ms).
    expect(metrics.p50FrameTime.inMicroseconds, inInclusiveRange(9000, 11000));
    expect(
      metrics.p95FrameTime.inMicroseconds,
      inInclusiveRange(90000, 110000),
    );
    expect(
      metrics.p99FrameTime.inMicroseconds,
      inInclusiveRange(90000, 110000),
    );
  });

  test('percentiles are zero when only suspension gaps are retained', () {
    final clock = _TestClock();
    final metrics = RenderMetrics(monotonicMicros: clock.now);

    for (int i = 0; i < 3; i++) {
      clock.advanceMicros(2000000);
      metrics.beginFrame();
      metrics.endFrame();
    }

    expect(metrics.p50FrameTime, Duration.zero);
    expect(metrics.p95FrameTime, Duration.zero);
    expect(metrics.p99FrameTime, Duration.zero);
  });

  test('targetFps round-trips and appears in summary and toString', () {
    final clock = _TestClock();
    final metrics = RenderMetrics(monotonicMicros: clock.now);

    expect(metrics.targetFps, isNull);
    expect(metrics.summary(), isNot(contains('Target')));
    expect(metrics.toString(), isNot(contains('targetFps')));

    metrics.targetFps = 60.0;
    expect(metrics.targetFps, 60.0);
    expect(metrics.summary(), contains('FPS: 0.0'));
    expect(metrics.summary(), contains('Target: 60.0'));
    expect(metrics.toString(), contains('fps: 0.0'));
    expect(metrics.toString(), contains('targetFps: 60.0'));

    metrics.beginFrame();
    metrics.endFrame();
    expect(metrics.deliveredFps, 1.0);
    expect(metrics.summary(), contains('FPS: 1.0'));
    expect(metrics.toString(), contains('fps: 1.0'));

    // reset() clears timing samples but leaves host-configured target intact.
    metrics.reset();
    expect(metrics.targetFps, 60.0);
    expect(metrics.deliveredFps, 0.0);
    expect(metrics.summary(), contains('Target: 60.0'));

    metrics.targetFps = null;
    expect(metrics.targetFps, isNull);
    expect(metrics.summary(), isNot(contains('Target')));
    expect(metrics.toString(), isNot(contains('targetFps')));
  });
}
