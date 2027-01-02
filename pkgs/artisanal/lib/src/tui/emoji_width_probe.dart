import 'dart:async';

import 'package:artisanal/terminal.dart' show Ansi;

import 'package:ultraviolet/unicode.dart' as uni_width;

import 'msg.dart';
import 'startup_probe.dart';

import 'package:ultraviolet/input.dart' as uvev;

/// Best-effort probe to align emoji cell width with the active terminal.
///
/// Some terminals render emoji as 1 cell wide, others as 2. The UV renderer
/// needs to match the terminal's behavior to avoid overwriting graphemes.
final class EmojiWidthProbe implements StartupProbe {
  /// Creates an emoji width probe.
  EmojiWidthProbe({
    this.timeout = const Duration(milliseconds: 450),
    this.probeEmoji = '🍕',
    this.probeShaping = true,
  });

  /// Maximum time to wait for terminal response.
  final Duration timeout;

  /// The emoji character used for width probing.
  final String probeEmoji;

  /// Whether to also probe multi-codepoint cluster shaping.
  ///
  /// Set false when the caller already knows the answer (e.g. a
  /// `VTE_VERSION` environment fast path, or an explicit override).
  final bool probeShaping;

  /// ZWJ sequence used to detect cluster shaping: shaping terminals
  /// advance it by the emoji width (2); non-shaping terminals (VTE)
  /// advance per component (6).
  static const probeZwjEmoji = '\u{1F468}\u200D\u{1F469}\u200D\u{1F467}';

  final Completer<void> _done = Completer<void>();
  int? _startX;
  int? _startY;
  int _stage = 0;
  bool _active = false;

  /// Whether the probe is currently running.
  @override
  bool get isActive => _active;

  /// Whether non-critical messages should be gated during probing.
  @override
  bool get gateNonCriticalMessages => true;

  /// Starts the width probe by querying the terminal.
  @override
  Future<void> start(StartupProbeContext ctx) async {
    if (_active) return;
    if (!ctx.terminal.supportsAnsi || !ctx.terminal.isTerminal) return;
    _active = true;

    final term = ctx.terminal;

    // Save cursor position and move to the last row so probing happens in an
    // area the user won't notice (the content is already rendered above).
    // We do NOT enter alt screen — the renderer has already done that.
    term.saveCursor();

    // Move to the bottom-left of the screen and clear that line so the probe
    // emoji doesn't visually collide with rendered content.
    final (width: _, height: h) = term.size;
    term.write(Ansi.cursorTo(h, 1)); // Move to last row, col 1
    term.write(Ansi.clearLine);

    // Request cursor position to establish the baseline column.
    term.write(Ansi.requestExtendedCursorPosition);
    await term.flush();

    try {
      await _done.future.timeout(timeout);
    } on TimeoutException {
      // Best-effort: leave defaults.
    } finally {
      _active = false;
      // Erase probe artifacts on the last row and restore cursor.
      term.write(Ansi.cursorTo(h, 1));
      term.write(Ansi.clearLine);
      term.restoreCursor();
      await term.flush();
    }
  }

  /// Handles terminal response messages during probing.
  @override
  bool handleMsg(Msg msg, StartupProbeContext ctx) {
    if (!_active) return false;
    if (_done.isCompleted) return false;

    if (msg is! UvEventMsg) return false;
    final ev = msg.event;
    if (ev is! uvev.CursorPositionEvent) return false;

    final term = ctx.terminal;

    if (_stage == 0) {
      _startX = ev.x;
      _startY = ev.y;
      _stage = 1;

      term.write(probeEmoji);
      term.write(Ansi.requestExtendedCursorPosition);
      unawaited(term.flush());
      return true;
    }

    if (_stage == 1) {
      final sx = _startX;
      final sy = _startY;
      if (sx != null && sy != null && ev.y == sy) {
        final delta = ev.x - sx;
        if (delta == 1 || delta == 2) {
          uni_width.setEmojiPresentationWidth(delta);
        }
      }
      if (!probeShaping) {
        _done.complete();
        return true;
      }
      // Reposition and measure a ZWJ sequence for cluster shaping.
      final (width: _, height: h) = term.size;
      term.write(Ansi.cursorTo(h, 1));
      term.write(Ansi.clearLine);
      term.write(Ansi.requestExtendedCursorPosition);
      unawaited(term.flush());
      _stage = 2;
      return true;
    }

    if (_stage == 2) {
      _startX = ev.x;
      _startY = ev.y;
      _stage = 3;
      term.write(probeZwjEmoji);
      term.write(Ansi.requestExtendedCursorPosition);
      unawaited(term.flush());
      return true;
    }

    if (_stage == 3) {
      final sx = _startX;
      final sy = _startY;
      if (sx != null && sy != null && ev.y == sy) {
        final delta = ev.x - sx;
        if (delta == uni_width.emojiPresentationWidth) {
          uni_width.setEmojiClusterShaping(true);
        } else if (delta > 2) {
          uni_width.setEmojiClusterShaping(false);
        }
      }
      _done.complete();
      return true;
    }

    return false;
  }

  @override
  void abort() {
    if (!_active || _done.isCompleted) return;
    _done.complete();
  }
}
