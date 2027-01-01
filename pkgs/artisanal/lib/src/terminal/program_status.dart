import 'dart:convert';

import 'package:ultraviolet/ultraviolet.dart' as uv show Ansi;

import 'ansi.dart' show Ansi;
import 'terminal_base.dart';

/// Program status states defined by the OSC 7501 protocol.
///
/// `clear` is not a stored state: it removes the addressed record and every
/// record beneath it.
///
/// {@category Terminal}
enum ProgramStatusState { idle, working, done, blocked, error, clear }

/// Blocking reasons for [ProgramStatusState.blocked] records.
///
/// {@category Terminal}
enum ProgramStatusKind { permission, question, auth }

/// Hard limits from the OSC 7501 Program Status Protocol specification.
///
/// All limits are measured in bytes. A report that exceeds a limit is
/// discarded whole by terminals.
///
/// {@category Terminal}
abstract final class ProgramStatusLimits {
  /// Maximum byte length of a whole OSC sequence, including introducer and
  /// terminator.
  static const int sequenceBytes = 4096;

  /// Maximum byte length of a report key.
  static const int keyBytes = 16;

  /// Maximum encoded byte length of a `msg` value.
  static const int msgEncodedBytes = 2732;

  /// Maximum decoded byte length of a `msg` value.
  static const int msgDecodedBytes = 2048;

  /// Maximum encoded byte length of a `title` value.
  static const int titleEncodedBytes = 256;

  /// Maximum decoded byte length of a `title` value.
  static const int titleDecodedBytes = 192;

  /// Maximum byte length of an `app` value.
  static const int appBytes = 32;

  /// Maximum byte length of an `id` path.
  static const int idBytes = 128;

  /// Maximum byte length of one `id` path segment.
  static const int idSegmentBytes = 32;

  /// Maximum number of segments in an `id` path.
  static const int idDepth = 8;

  /// Maximum number of records a terminal must keep per terminal.
  static const int recordsPerTerminal = 256;
}

/// A validated OSC 7501 program status report.
///
/// Values are validated eagerly against the protocol grammar and limits. Use
/// [toOsc] for the wire sequence, then write it through `Console`, TUI `Cmd`
/// commands, a [Terminal], or any terminal stream. Call [ProgramStatus.clear]
/// to remove records.
///
/// {@category Terminal}
final class ProgramStatus {
  /// Creates a validated program status report.
  ///
  /// Throws [ArgumentError] when [id], [app], [title], or [msg] violates the
  /// protocol grammar or limits, when [kind] is set for a state other than
  /// [ProgramStatusState.blocked], or when [progress] is set for a state other
  /// than `working` or `blocked`.
  factory ProgramStatus({
    required ProgramStatusState state,
    String? id,
    ProgramStatusKind? kind,
    int? progress,
    String? app,
    String? title,
    String? msg,
  }) {
    if (id != null && !_isValidId(id)) {
      throw ArgumentError.value(id, 'id', 'Invalid OSC 7501 record id');
    }
    if (kind != null && state != ProgramStatusState.blocked) {
      throw ArgumentError.value(
        kind,
        'kind',
        'kind is only valid for blocked reports',
      );
    }
    if (progress != null) {
      if (state != ProgramStatusState.working &&
          state != ProgramStatusState.blocked) {
        throw ArgumentError.value(
          progress,
          'progress',
          'progress is only valid for working and blocked reports',
        );
      }
      if (progress < 0 || progress > 100) {
        throw ArgumentError.value(
          progress,
          'progress',
          'Progress must be between 0 and 100',
        );
      }
    }
    if (app != null && !_isValidApp(app)) {
      throw ArgumentError.value(app, 'app', 'Invalid OSC 7501 app value');
    }
    _validateText(
      title,
      name: 'title',
      decodedLimit: ProgramStatusLimits.titleDecodedBytes,
      encodedLimit: ProgramStatusLimits.titleEncodedBytes,
    );
    _validateText(
      msg,
      name: 'msg',
      decodedLimit: ProgramStatusLimits.msgDecodedBytes,
      encodedLimit: ProgramStatusLimits.msgEncodedBytes,
    );
    return ProgramStatus._(
      state: state,
      id: id,
      kind: kind,
      progress: progress,
      app: app,
      title: title,
      msg: msg,
    );
  }

  const ProgramStatus._({
    required this.state,
    required this.id,
    required this.kind,
    required this.progress,
    required this.app,
    required this.title,
    required this.msg,
  });

  /// Creates a report that clears the addressed record and descendants.
  ///
  /// With no [id], the report clears every record on the terminal.
  factory ProgramStatus.clear({String? id}) =>
      ProgramStatus(state: ProgramStatusState.clear, id: id);

  /// The state this report sets.
  final ProgramStatusState state;

  /// Hierarchical record path, or `null` for the root record.
  final String? id;

  /// Optional blocking reason, only for [ProgramStatusState.blocked].
  final ProgramStatusKind? kind;

  /// Optional percentage (`0`–`100`), only for `working` or `blocked`.
  final int? progress;

  /// Stable program identifier such as `terraform` or `claude-code`.
  final String? app;

  /// Optional short human-readable label.
  final String? title;

  /// Optional single-line human-readable message.
  final String? msg;

  /// Encodes this report as an OSC 7501 sequence terminated by ST (`ESC \\`).
  String toOsc() {
    final pairs = <String>['state=${state.name}'];
    if (id != null) pairs.add('id=$id');
    if (kind != null) pairs.add('kind=${kind!.name}');
    if (progress != null) pairs.add('progress=$progress');
    if (app != null) pairs.add('app=$app');
    if (title != null) {
      pairs.add('title=${base64.encode(utf8.encode(title!))}');
    }
    if (msg != null) {
      pairs.add('msg=${base64.encode(utf8.encode(msg!))}');
    }
    return '${Ansi.osc}7501;${pairs.join(':')}${Ansi.st}';
  }
}

/// Feature-detection support advertised by an OSC 7501 terminal.
///
/// Send [query] (or [Ansi.requestProgramStatusSupport]) to ask a terminal
/// whether it implements the protocol, then decode the reply with
/// [parseReply]. A terminal that supports the protocol replies with at least
/// `OSC 7501 ; ? ST`; [toOsc] encodes the full reply including accepted states
/// and kinds.
///
/// {@category Terminal}
final class ProgramStatusSupport {
  /// Creates a support description with explicit [states] and [kinds].
  const ProgramStatusSupport({
    this.states = _defaultStates,
    this.kinds = _defaultKinds,
  });

  static const Set<ProgramStatusState> _defaultStates = {
    ProgramStatusState.idle,
    ProgramStatusState.working,
    ProgramStatusState.done,
    ProgramStatusState.blocked,
    ProgramStatusState.error,
  };

  static const Set<ProgramStatusKind> _defaultKinds = {
    ProgramStatusKind.permission,
    ProgramStatusKind.question,
    ProgramStatusKind.auth,
  };

  /// The feature-detection query sequence.
  static const String query = Ansi.requestProgramStatusSupport;

  /// The default support set advertised by a rev 0.4 terminal.
  static const ProgramStatusSupport all = ProgramStatusSupport();

  /// States accepted by the terminal, excluding `clear`.
  final Set<ProgramStatusState> states;

  /// Kinds accepted by the terminal.
  final Set<ProgramStatusKind> kinds;

  /// Whether [state] is accepted.
  ///
  /// `clear` is always accepted by a supporting terminal.
  bool supportsState(ProgramStatusState state) =>
      state == ProgramStatusState.clear || states.contains(state);

  /// Whether [kind] is accepted for blocked records.
  bool supportsKind(ProgramStatusKind kind) => kinds.contains(kind);

  /// Encodes the feature-detection reply sequence.
  String toOsc() {
    final stateList = ProgramStatusState.values
        .where((s) => s != ProgramStatusState.clear && states.contains(s))
        .map((s) => s.name)
        .join(',');
    final kindList = ProgramStatusKind.values
        .where(kinds.contains)
        .map((k) => k.name)
        .join(',');
    return '${Ansi.osc}7501;?:states=$stateList:kinds=$kindList${Ansi.st}';
  }

  /// Parses a feature-detection reply.
  ///
  /// Accepts either a full OSC 7501 reply sequence (scanned with the existing
  /// ultraviolet ANSI parser) or its bare `?` body. Returns `null` when
  /// [input] is not a feature-detection reply. Unknown pairs are ignored; a
  /// missing `states` or `kinds` pair means the protocol defaults.
  static ProgramStatusSupport? parseReply(String input) {
    String? body;
    for (var i = 0; i < input.length;) {
      final esc = input.indexOf(Ansi.escape, i);
      if (esc < 0) break;
      final end = uv.Ansi.consumeEscapeSequence(input, esc);
      if (end <= esc) break;
      final sequence = input.substring(esc, end);
      final isSt = sequence.endsWith(Ansi.st);
      final isBel = sequence.endsWith(Ansi.bel);
      if (sequence.startsWith('${Ansi.osc}7501;') && (isSt || isBel)) {
        body = sequence.substring(
          7,
          isSt ? sequence.length - 2 : sequence.length - 1,
        );
        break;
      }
      i = end;
    }
    if (body == null) {
      final trimmed = input.trim();
      if (!trimmed.startsWith('?')) return null;
      body = trimmed;
    }

    final segments = body.split(':');
    if (segments.isEmpty || segments.first.trim() != '?') return null;

    Set<ProgramStatusState> states = _defaultStates;
    Set<ProgramStatusKind> kinds = _defaultKinds;
    var statesSeen = false;
    var kindsSeen = false;
    for (final raw in segments.skip(1)) {
      final segment = raw.trim();
      if (segment.isEmpty) continue;
      final equals = segment.indexOf('=');
      if (equals <= 0) continue;
      final key = segment.substring(0, equals).trim();
      final value = segment.substring(equals + 1).trim();
      if (key == 'states') {
        statesSeen = true;
        states = _parseStates(value);
      } else if (key == 'kinds') {
        kindsSeen = true;
        kinds = _parseKinds(value);
      }
    }
    return ProgramStatusSupport(
      states: statesSeen ? Set.unmodifiable(states) : _defaultStates,
      kinds: kindsSeen ? Set.unmodifiable(kinds) : _defaultKinds,
    );
  }

  static Set<ProgramStatusState> _parseStates(String value) {
    final result = <ProgramStatusState>{};
    for (final token in value.split(',')) {
      final state = _statesByName[token.trim()];
      if (state != null && state != ProgramStatusState.clear) {
        result.add(state);
      }
    }
    return result;
  }

  static Set<ProgramStatusKind> _parseKinds(String value) {
    final result = <ProgramStatusKind>{};
    for (final token in value.split(',')) {
      final kind = _kindsByName[token.trim()];
      if (kind != null) result.add(kind);
    }
    return result;
  }
}

/// Convenience emitters for [Terminal] implementations.
///
extension ProgramStatusTerminalExtension on Terminal {
  /// Reports [status] using an OSC 7501 sequence.
  void setProgramStatus(ProgramStatus status) => write(status.toOsc());

  /// Clears the record addressed by [id] (or every record when omitted).
  void clearProgramStatus({String? id}) =>
      setProgramStatus(ProgramStatus.clear(id: id));
}

/// One program status record stored by a terminal.
///
/// A record contains exactly the keys of the last report that addressed its
/// [id]. Missing keys are `null`.
///
/// {@category Terminal}
final class ProgramStatusRecord {
  const ProgramStatusRecord({
    required this.id,
    required this.state,
    this.kind,
    this.progress,
    this.app,
    this.effectiveApp,
    this.title,
    this.msg,
  });

  /// The record path, or `null` for the root record.
  final String? id;

  /// The current state. Never [ProgramStatusState.clear].
  final ProgramStatusState state;

  /// The blocking reason reported for a `blocked` record.
  final ProgramStatusKind? kind;

  /// The reported progress percentage (`0`–`100`), if any.
  final int? progress;

  /// The explicit `app` reported on this record, if any.
  final String? app;

  /// The `app` value used for this record.
  ///
  /// When [app] is `null`, this is inherited from the nearest ancestor record
  /// that has one.
  final String? effectiveApp;

  /// Decoded single-line title, if reported.
  final String? title;

  /// Decoded single-line message, if reported.
  final String? msg;

  @override
  String toString() =>
      'ProgramStatusRecord(id: $id, state: ${state.name}, app: $effectiveApp)';
}

/// Parses OSC 7501 reports and stores a terminal's program status records.
///
/// The store enforces the protocol grammar and hard limits before applying a
/// report. Records are keyed by hierarchical id (with `null` for the root
/// record) and track least-recently-updated order for the 256-record cap.
///
/// {@category Terminal}
final class ProgramStatusStore {
  /// Creates a store capped at [maxRecords] records.
  ProgramStatusStore({this.maxRecords = ProgramStatusLimits.recordsPerTerminal})
    : assert(maxRecords > 0);

  /// Maximum number of retained records.
  final int maxRecords;

  final Map<String?, _StoredProgramStatus> _records =
      <String?, _StoredProgramStatus>{};
  bool _progressMappingSuppressed = false;
  bool _rootFromProgress = false;

  /// Number of stored records.
  int get length => _records.length;

  /// Whether no records are stored.
  bool get isEmpty => _records.isEmpty;

  /// Whether at least one record is stored.
  bool get isNotEmpty => _records.isNotEmpty;

  /// Returns the root record, if one exists.
  ProgramStatusRecord? get root => recordFor(null);

  /// Returns a snapshot of the record at [id], or `null` if absent.
  ///
  /// Pass `null` (or omit [id]) for the root record.
  ProgramStatusRecord? recordFor([String? id]) {
    final stored = _records[id];
    if (stored == null) return null;
    return ProgramStatusRecord(
      id: id,
      state: stored.state,
      kind: stored.kind,
      progress: stored.progress,
      app: stored.app,
      effectiveApp: effectiveAppFor(id),
      title: stored.title,
      msg: stored.msg,
    );
  }

  /// Returns all records sorted by id, with the root record first.
  List<ProgramStatusRecord> get records {
    final ids = _records.keys.toList()
      ..sort((a, b) {
        if (a == null) return b == null ? 0 : -1;
        if (b == null) return 1;
        return a.compareTo(b);
      });
    return List<ProgramStatusRecord>.unmodifiable(
      ids.map((id) => recordFor(id)!),
    );
  }

  /// Resolves the `app` value for [id], walking ancestors when necessary.
  String? effectiveAppFor(String? id) {
    String? current = id;
    while (true) {
      final stored = _records[current];
      if (stored != null && stored.app != null) return stored.app;
      if (current == null) return null;
      final slash = current.lastIndexOf('/');
      current = slash < 0 ? null : current.substring(0, slash);
    }
  }

  /// Removes every record, as required by a full terminal reset (`RIS`).
  bool clear() {
    final changed = _records.isNotEmpty;
    _records.clear();
    _progressMappingSuppressed = false;
    _rootFromProgress = false;
    return changed;
  }

  /// Drops `working` and `blocked` records.
  ///
  /// Terminals apply this on process exit and new shell prompts (OSC 133 `A`).
  /// `idle`, `done`, and `error` records survive.
  bool dropTransient() {
    final before = _records.length;
    _records.removeWhere(
      (_, record) =>
          record.state == ProgramStatusState.working ||
          record.state == ProgramStatusState.blocked,
    );
    if (!_records.containsKey(null)) _rootFromProgress = false;
    return _records.length != before;
  }

  /// Applies one complete OSC sequence related to program status.
  ///
  /// Handles OSC 7501 reports/queries and the OSC 133 `A` shell prompt marker
  /// (which drops transient `working`/`blocked` records). Uses the existing
  /// ultraviolet ANSI parser to validate sequence boundaries. Returns the
  /// feature-detection reply sequence for an OSC 7501 query, or `null`
  /// otherwise.
  String? applyOsc(String sequence) {
    if (sequence.isEmpty) return null;
    final end = uv.Ansi.consumeEscapeSequence(sequence, 0);
    if (end != sequence.length) return null;
    final isSt = sequence.endsWith(Ansi.st);
    final isBel = sequence.endsWith(Ansi.bel);
    if (!isSt && !isBel) return null;
    if (!sequence.startsWith(Ansi.osc)) return null;
    final bodyEnd = sequence.length - (isSt ? 2 : 1);
    final body = sequence.substring(2, bodyEnd);
    if (body == '133;A' || body.startsWith('133;A;')) {
      dropTransient();
      return null;
    }
    if (body.startsWith('9;4;')) {
      applyProgress(sequence);
      return null;
    }
    if (!body.startsWith('7501;')) return null;
    final sequenceBytes = utf8.encode(sequence).length;
    if (sequenceBytes > ProgramStatusLimits.sequenceBytes) return null;
    final payload = body.substring(5);
    if (payload.trim() == '?') return ProgramStatusSupport.all.toOsc();
    applyReportBody(payload, sequenceByteLength: sequenceBytes);
    return null;
  }

  /// Maps an `OSC 9;4` progress sequence to the root record.
  ///
  /// Accepts `0` (remove), `1` (indeterminate busy), `2` (error), `3` (done),
  /// and `4;percent` (working with `0`-`100`). Mapping is ignored after any
  /// OSC 7501 report until [clear] (RIS), and `0` only removes a root record
  /// created by this mapping.
  bool applyProgress(String sequence) {
    if (_progressMappingSuppressed || sequence.isEmpty) return false;
    final end = uv.Ansi.consumeEscapeSequence(sequence, 0);
    if (end != sequence.length) return false;
    final isSt = sequence.endsWith(Ansi.st);
    final isBel = sequence.endsWith(Ansi.bel);
    if (!isSt && !isBel) return false;
    if (!sequence.startsWith('${Ansi.osc}9;4;')) return false;
    if (utf8.encode(sequence).length > ProgramStatusLimits.sequenceBytes) {
      return false;
    }
    final bodyEnd = sequence.length - (isSt ? 2 : 1);
    final parts = sequence.substring(6, bodyEnd).split(';');
    if (parts.isEmpty || parts.length > 2) return false;
    final statusCode = _parseUnsigned(parts[0]);
    if (statusCode == null || statusCode > 4) return false;
    final percent = parts.length == 2 ? _parseUnsigned(parts[1]) : null;
    if (parts.length == 2 && (percent == null || percent > 100)) return false;

    switch (statusCode) {
      case 0:
        if (!_rootFromProgress || !_records.containsKey(null)) return false;
        _records.remove(null);
        _rootFromProgress = false;
        return true;
      case 1:
        return _storeProgressRoot(ProgramStatusState.working);
      case 2:
        return _storeProgressRoot(ProgramStatusState.error);
      case 3:
        return _storeProgressRoot(ProgramStatusState.done);
      case 4:
        if (percent == null) return false;
        return _storeProgressRoot(
          ProgramStatusState.working,
          progress: percent,
        );
      default:
        return false;
    }
  }

  bool _storeProgressRoot(ProgramStatusState state, {int? progress}) {
    final existed = _records.remove(null) != null;
    if (!existed && _records.length >= maxRecords) {
      _records.remove(_records.keys.first);
    }
    _records[null] = _StoredProgramStatus(
      state: state,
      kind: null,
      progress: progress,
      app: null,
      title: null,
      msg: null,
    );
    _rootFromProgress = true;
    return true;
  }

  /// Applies one OSC 7501 report body.
  ///
  /// [body] is the payload after `OSC 7501;` and before the terminator.
  /// [sequenceByteLength] is the full byte length from `ESC` through `ST` (or
  /// `BEL`) and is checked against the 4096-byte limit.
  ///
  /// The whole report is discarded if it violates any limit, contains invalid
  /// base64/UTF-8, or decodes to a control character. Every pair is validated
  /// before replacing a repeated key, so an earlier violation cannot be masked
  /// by a later duplicate. Malformed pairs and unknown keys are skipped,
  /// repeated keys use the last value, and an absent or unrecognized `state`
  /// ignores the report.
  void applyReportBody(String body, {required int sequenceByteLength}) {
    if (sequenceByteLength > ProgramStatusLimits.sequenceBytes) return;
    _progressMappingSuppressed = true;

    String? stateName;
    String? id;
    String? kindName;
    String? progressName;
    String? app;
    String? titleRaw;
    String? msgRaw;
    for (final rawPair in body.split(':')) {
      final pair = rawPair.trim();
      if (pair.isEmpty) continue;
      final equals = pair.indexOf('=');
      if (equals <= 0) {
        if (pair == 'id') return;
        continue;
      }
      final key = pair.substring(0, equals).trim();
      final value = pair.substring(equals + 1).trim();
      // Hard length limits are checked on the raw key/value before any
      // charset-based pair skipping, and discard the whole report even
      // when the value also contains disallowed bytes or is later
      // overridden by a repeated key (spec: check every pair before
      // touching any stored record).
      if (key.length > ProgramStatusLimits.keyBytes) return;
      if ((key == 'app' &&
              utf8.encode(value).length > ProgramStatusLimits.appBytes) ||
          (key == 'msg' &&
              utf8.encode(value).length >
                  ProgramStatusLimits.msgEncodedBytes) ||
          (key == 'title' &&
              utf8.encode(value).length >
                  ProgramStatusLimits.titleEncodedBytes)) {
        return;
      }
      // A malformed id pair must not silently turn into the root record.
      if (key == 'id' && !_isValue(value)) return;
      if (key.isEmpty || !_isKey(key)) continue;
      if (!_isValue(value)) continue;

      switch (key) {
        case 'state':
          stateName = value;
        case 'id':
          if (!_isValidId(value)) return;
          id = value;
        case 'kind':
          kindName = value;
        case 'progress':
          progressName = value;
        case 'app':
          app = _isValidApp(value) ? value : null;
        case 'title':
          titleRaw = value;
        case 'msg':
          msgRaw = value;
      }
    }

    if (stateName == null) return;
    final state = _stateFromWire(stateName);
    if (state == null) return;

    // Base64/UTF-8/control-character validity applies to the final
    // value of each repeated key: an earlier invalid pair that a later
    // valid pair overrides does not discard the report (last wins),
    // while the length limits above remain atomic per pair. Decoding
    // runs before clear handling so a clear report carrying invalid
    // base64 is discarded whole.
    final title = titleRaw == null
        ? null
        : _decodeTextValue(
            titleRaw,
            encodedLimit: ProgramStatusLimits.titleEncodedBytes,
            decodedLimit: ProgramStatusLimits.titleDecodedBytes,
          );
    if (titleRaw != null && title == null) return;
    final msg = msgRaw == null
        ? null
        : _decodeTextValue(
            msgRaw,
            encodedLimit: ProgramStatusLimits.msgEncodedBytes,
            decodedLimit: ProgramStatusLimits.msgDecodedBytes,
          );
    if (msgRaw != null && msg == null) return;

    ProgramStatusKind? kind;
    if (state == ProgramStatusState.blocked) {
      kind = _kindFromWire(kindName);
    }

    int? progress;
    if (state == ProgramStatusState.working ||
        state == ProgramStatusState.blocked) {
      progress = _parseProgress(progressName);
    }

    if (state == ProgramStatusState.clear) {
      if (id == null) {
        _records.clear();
        _rootFromProgress = false;
      } else {
        _records.removeWhere(
          (key, _) => key == id || (key != null && key.startsWith('$id/')),
        );
      }
      return;
    }

    final stored = _StoredProgramStatus(
      state: state,
      kind: kind,
      progress: progress,
      app: app,
      title: title,
      msg: msg,
    );
    final existed = _records.remove(id) != null;
    if (!existed && _records.length >= maxRecords) {
      _records.remove(_records.keys.first);
    }
    _records[id] = stored;
    if (id == null) _rootFromProgress = false;
  }
}

final class _StoredProgramStatus {
  const _StoredProgramStatus({
    required this.state,
    required this.kind,
    required this.progress,
    required this.app,
    required this.title,
    required this.msg,
  });

  final ProgramStatusState state;
  final ProgramStatusKind? kind;
  final int? progress;
  final String? app;
  final String? title;
  final String? msg;
}

final Map<String, ProgramStatusState> _statesByName = {
  for (final state in ProgramStatusState.values) state.name: state,
};

final Map<String, ProgramStatusKind> _kindsByName = {
  for (final kind in ProgramStatusKind.values) kind.name: kind,
};

final RegExp _controlCharacters = RegExp(r'[\x00-\x1F\x7F-\x9F]');
final RegExp _keyPattern = RegExp(r'^[a-z]+$');
final RegExp _valuePattern = RegExp(r'^[A-Za-z0-9_.,+/=-]*$');
final RegExp _digitsPattern = RegExp(r'^[0-9]+$');

bool _hasControlCharacters(String value) => _controlCharacters.hasMatch(value);

ProgramStatusState? _stateFromWire(String value) => _statesByName[value];

ProgramStatusKind? _kindFromWire(String? value) =>
    value == null ? null : _kindsByName[value];

int? _parseProgress(String? value) {
  if (value == null || !_digitsPattern.hasMatch(value)) return null;
  final parsed = int.tryParse(value);
  if (parsed == null || parsed > 100) return null;
  return parsed;
}

int? _parseUnsigned(String value) {
  if (!_digitsPattern.hasMatch(value)) return null;
  return int.tryParse(value);
}

bool _isKey(String key) => _keyPattern.hasMatch(key);

bool _isValue(String value) => _valuePattern.hasMatch(value);

bool _isValidId(String id) {
  if (id.isEmpty || id.length > ProgramStatusLimits.idBytes) return false;
  final segments = id.split('/');
  if (segments.length > ProgramStatusLimits.idDepth) return false;
  for (final segment in segments) {
    if (segment.isEmpty ||
        segment.length > ProgramStatusLimits.idSegmentBytes) {
      return false;
    }
    for (final unit in segment.codeUnits) {
      if (!_isNameChar(unit)) return false;
    }
  }
  return true;
}

bool _isValidApp(String app) {
  if (app.isEmpty || app.length > ProgramStatusLimits.appBytes) return false;
  for (final unit in app.codeUnits) {
    if (!_isNameChar(unit)) return false;
  }
  return true;
}

bool _isNameChar(int unit) =>
    (unit >= 0x41 && unit <= 0x5A) ||
    (unit >= 0x61 && unit <= 0x7A) ||
    (unit >= 0x30 && unit <= 0x39) ||
    unit == 0x5F ||
    unit == 0x2E ||
    unit == 0x2B ||
    unit == 0x2D;

List<int>? _decodeBase64(String value) {
  try {
    return base64.decode(base64.normalize(value));
  } on FormatException {
    return null;
  }
}

String? _decodeTextValue(
  String raw, {
  required int encodedLimit,
  required int decodedLimit,
}) {
  if (raw.length > encodedLimit) return null;
  final bytes = _decodeBase64(raw);
  if (bytes == null || bytes.length > decodedLimit) return null;
  return _decodeText(bytes);
}

String? _decodeText(List<int> bytes) {
  final String text;
  try {
    text = utf8.decode(bytes, allowMalformed: false);
  } on FormatException {
    return null;
  }
  return _hasControlCharacters(text) ? null : text;
}

void _validateText(
  String? value, {
  required String name,
  required int decodedLimit,
  required int encodedLimit,
}) {
  if (value == null) return;
  final bytes = utf8.encode(value);
  if (bytes.length > decodedLimit) {
    throw ArgumentError.value(
      value,
      name,
      'Decoded $name exceeds $decodedLimit bytes',
    );
  }
  final encodedLength = base64.encode(bytes).length;
  if (encodedLength > encodedLimit) {
    throw ArgumentError.value(
      value,
      name,
      'Encoded $name exceeds $encodedLimit bytes',
    );
  }
  if (_hasControlCharacters(value)) {
    throw ArgumentError.value(
      value,
      name,
      '$name must not contain control characters',
    );
  }
}
