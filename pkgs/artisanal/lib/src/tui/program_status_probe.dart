import 'dart:async';

import 'package:ultraviolet/input.dart' as uvev;

import '../terminal/ansi.dart' show Ansi;
import '../terminal/program_status.dart' show ProgramStatusSupport;
import 'msg.dart';
import 'startup_probe.dart';

/// Best-effort startup probe for OSC 7501 Program Status Protocol support.
///
/// Sends `OSC 7501 ; ? ST` followed immediately by DA1 (`CSI c`). A feature
/// reply before DA1 means the protocol is supported; DA1 arriving first means
/// unsupported, since every terminal answers DA1. The parsed support is
/// exposed through [support] and [ProgramStatusSupportMsg].
final class ProgramStatusProbe implements StartupProbe {
  /// Creates an OSC 7501 feature-detection probe.
  ProgramStatusProbe({this.timeout = const Duration(milliseconds: 120)});

  /// Maximum time to wait for a terminal answer.
  final Duration timeout;

  Completer<void> _done = Completer<void>();
  bool _active = false;
  bool _resolvedUnsupported = false;
  ProgramStatusSupport? _support;

  /// Parsed support reported by the terminal, or `null` when unsupported.
  ProgramStatusSupport? get support => _support;

  /// Whether DA1 arrived before any feature reply, proving no support.
  bool get wasUnsupported => _resolvedUnsupported;

  @override
  bool get isActive => _active;

  @override
  bool get gateNonCriticalMessages => false;

  @override
  Future<void> start(StartupProbeContext ctx) async {
    if (_active) return;
    if (!ctx.terminal.supportsAnsi || !ctx.terminal.isTerminal) return;
    _active = true;
    _done = Completer<void>();
    _resolvedUnsupported = false;
    _support = null;

    final term = ctx.terminal;
    term.write(ProgramStatusSupport.query);
    term.write(Ansi.requestPrimaryDeviceAttributes);
    await term.flush();

    try {
      await _done.future.timeout(timeout);
    } on TimeoutException {
      // Best-effort only: unsupported or non-answering terminals time out.
    } finally {
      _active = false;
    }
  }

  @override
  bool handleMsg(Msg msg, StartupProbeContext ctx) {
    if (!_active || _done.isCompleted) return false;

    if (msg is ProgramStatusSupportMsg) {
      _support = msg.support;
      _done.complete();
      return false;
    }
    if (msg is PrimaryDeviceAttributesMsg) {
      // DA1 is sent after the query; its earlier reply means no 7501 support.
      _resolvedUnsupported = true;
      _done.complete();
      return false;
    }
    if (msg case UvEventMsg(event: final uvev.UnknownOscEvent event)) {
      final support = ProgramStatusSupport.parseReply(event.value);
      if (support != null) {
        _support = support;
        _done.complete();
      }
    }
    return false;
  }

  @override
  void abort() {
    if (!_active || _done.isCompleted) return;
    _done.complete();
  }
}
