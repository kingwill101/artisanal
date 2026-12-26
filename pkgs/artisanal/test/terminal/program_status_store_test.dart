import 'dart:convert';

import 'package:artisanal/terminal.dart';
import 'package:test/test.dart';

String _b64(String text) => base64.encode(utf8.encode(text));

String _seq(String body, {String terminator = '\x1b\\'}) =>
    '\x1b]7501;$body$terminator';

ProgramStatusStore _store() => ProgramStatusStore();

void _report(ProgramStatusStore store, String body) {
  final reply = store.applyOsc(_seq(body));
  expect(reply, isNull, reason: 'reports must not produce a feature reply');
}

void main() {
  group('OSC 7501 parsing and records', () {
    test('replaces records completely', () {
      final store = _store();
      _report(
        store,
        'state=working:app=deploy:title=${_b64('Deploy')}:'
        'msg=${_b64('Starting')}',
      );

      var record = store.root!;
      expect(record.id, isNull);
      expect(record.state, ProgramStatusState.working);
      expect(record.app, 'deploy');
      expect(record.effectiveApp, 'deploy');
      expect(record.title, 'Deploy');
      expect(record.msg, 'Starting');
      expect(record.kind, isNull);
      expect(record.progress, isNull);

      _report(store, 'state=done:msg=${_b64('Finished')}');

      record = store.root!;
      expect(record.state, ProgramStatusState.done);
      expect(record.app, isNull);
      expect(record.effectiveApp, isNull);
      expect(record.title, isNull);
      expect(record.msg, 'Finished');
      expect(store.length, 1);
    });

    test('parses optional keys and ignores inapplicable kind/progress', () {
      final store = _store();
      _report(
        store,
        'state=blocked:kind=permission:progress=40:app=terraform:'
        'title=${_b64('Plan')}:'
        'msg=${_b64('Apply 3 to add?')}',
      );

      var record = store.root!;
      expect(record.state, ProgramStatusState.blocked);
      expect(record.kind, ProgramStatusKind.permission);
      expect(record.progress, 40);
      expect(record.app, 'terraform');
      expect(record.title, 'Plan');
      expect(record.msg, 'Apply 3 to add?');

      _report(store, 'state=done:kind=auth:progress=50:app=terraform');
      record = store.root!;
      expect(record.state, ProgramStatusState.done);
      expect(record.kind, isNull);
      expect(record.progress, isNull);

      _report(store, 'state=blocked:kind=bogus:progress=101:app=terraform');
      record = store.root!;
      expect(record.kind, isNull);
      expect(record.progress, isNull);

      _report(store, 'state=working:progress=0:app=terraform');
      expect(store.root!.progress, 0);

      _report(store, 'state=working:progress=050:app=terraform');
      expect(store.root!.progress, 50);

      _report(store, 'state=working:progress=abc:app=terraform');
      expect(store.root!.progress, isNull);
    });

    test('skips malformed pairs, ignores unknown keys, last repeated wins', () {
      final store = _store();
      _report(
        store,
        'broken:=nokey:bad key=value:unknown=ignored:'
        'state=working:state=done',
      );

      expect(store.root!.state, ProgramStatusState.done);

      _report(
        store,
        ' state = working : msg = ${_b64('Hello')} : '
        'bad=va lue : alsoBroken : other=@',
      );

      final record = store.root!;
      expect(record.state, ProgramStatusState.working);
      expect(record.msg, 'Hello');

      _report(
        store,
        'state=working:msg=${_b64('first')}:msg=${_b64('second')}',
      );
      expect(store.root!.msg, 'second');
    });

    test('decodes base64 with and without padding and UTF-8 text', () {
      final store = _store();
      _report(store, 'state=done:msg=SGVsbG8');
      expect(store.root!.msg, 'Hello');

      _report(store, 'state=done:msg=SGVsbG8=');
      expect(store.root!.msg, 'Hello');

      final unicode = _b64('Café ✓');
      _report(store, 'state=done:title=Q2Fmw6kg4pyT:msg=$unicode');
      expect(store.root!.title, 'Café ✓');
      expect(store.root!.msg, 'Café ✓');

      _report(store, 'state=done:title=:msg=');
      expect(store.root!.title, '');
      expect(store.root!.msg, '');
    });

    test('maintains id hierarchy, descendants, and clear scopes', () {
      final store = _store();
      _report(store, 'state=working:app=deploy');
      _report(store, 'state=working:id=us-east:title=${_b64('US East')}');
      _report(store, 'state=working:id=us-east/pod-1');
      _report(store, 'state=blocked:id=eu-west:kind=auth');
      _report(store, 'state=done:id=us-east2');
      _report(store, 'state=done:id=ab');

      expect(store.records.map((r) => r.id), [
        null,
        'ab',
        'eu-west',
        'us-east',
        'us-east/pod-1',
        'us-east2',
      ]);
      expect(store.root!.state, ProgramStatusState.working);
      expect(store.recordFor('us-east')!.title, 'US East');

      _report(store, 'state=clear:id=us-east');

      expect(store.recordFor('us-east'), isNull);
      expect(store.recordFor('us-east/pod-1'), isNull);
      expect(store.recordFor('us-east2'), isNotNull);
      expect(store.recordFor('ab'), isNotNull);
      expect(store.root, isNotNull);

      _report(store, 'state=clear:id=missing');
      expect(store.length, 4);

      _report(store, 'state=clear');
      expect(store.isEmpty, isTrue);
      expect(store.records, isEmpty);
    });

    test('ignores invalid ids without overwriting the root record', () {
      final store = _store();
      _report(store, 'state=working:app=deploy');

      for (final id in [
        '',
        '/root',
        'root/',
        'a//b',
        'a,b',
        'a=b',
        'a b',
        'a' * 33,
        'a/b/c/d/e/f/g/h/i',
        '${'a' * 32}/${'b' * 32}/${'c' * 32}/${'d' * 30}',
      ]) {
        _report(store, 'state=done:id=$id');
        expect(
          store.root!.state,
          ProgramStatusState.working,
          reason: 'id=$id must not overwrite root',
        );
        expect(store.length, 1, reason: 'id=$id');
      }

      _report(store, 'state=done:id');
      expect(store.root!.state, ProgramStatusState.working);

      final maxId = '${'a' * 32}/${'b' * 32}/${'c' * 32}/${'d' * 29}';
      _report(store, 'state=done:id=$maxId');
      expect(store.recordFor(maxId)!.state, ProgramStatusState.done);
      _report(store, 'state=clear:id=$maxId');
    });

    test('ignores reports with a missing or unrecognized state', () {
      final store = _store();
      _report(store, 'state=working:app=deploy');

      for (final body in [
        'state=future',
        'state=WORKING',
        'msg=${_b64('no state')}',
        'state=',
      ]) {
        _report(store, body);
        expect(store.root!.state, ProgramStatusState.working, reason: body);
        expect(store.root!.app, 'deploy');
      }
    });

    test('treats invalid app as absent and inherits nearest ancestor', () {
      final store = _store();
      _report(store, 'state=working:app=deploy');
      _report(store, 'state=working:id=us-east');
      _report(store, 'state=working:id=us-east/pod-1');
      _report(store, 'state=working:id=missing/child');

      expect(store.root!.effectiveApp, 'deploy');
      expect(store.recordFor('us-east')!.app, isNull);
      expect(store.recordFor('us-east')!.effectiveApp, 'deploy');
      expect(store.recordFor('us-east/pod-1')!.effectiveApp, 'deploy');
      expect(store.recordFor('missing/child')!.effectiveApp, 'deploy');

      _report(store, 'state=working:id=us-east:app=worker');
      expect(store.recordFor('us-east/pod-1')!.effectiveApp, 'worker');
      _report(store, 'state=working:id=us-east/pod-1:app=custom');
      expect(store.recordFor('us-east/pod-1')!.effectiveApp, 'custom');

      // Replacing a parent without app restores inherited app.
      _report(store, 'state=working:id=us-east');
      expect(store.recordFor('us-east')!.effectiveApp, 'deploy');

      // Invalid app characters are treated as absent, not as a discard.
      _report(store, 'state=done:app=bad/app');
      expect(store.root!.app, isNull);
      expect(store.root!.effectiveApp, isNull);

      // An app over 32 bytes is a limit violation and discards the report.
      _report(store, 'state=idle:app=${'a' * 33}');
      expect(store.root!.state, ProgramStatusState.done);
    });

    test('enforces limits and discards the whole report', () {
      final store = _store();
      _report(store, 'state=working:app=deploy');

      final violations = <String>[
        // Sequence over 4096 bytes.
        'state=done:note=${'a' * 4100}',
        // Key over 16 bytes.
        'state=done:abcdefghijklmnopq=1',
        // Title encoded over 256 bytes.
        'state=done:title=${'a' * 257}',
        // Msg encoded over 2732 bytes.
        'state=done:msg=${'a' * 2733}',
        // Msg decoded bytes over 2048 despite fitting encoded cap.
        'state=done:msg=${'A' * 2732}',
        // Invalid base64.
        'state=done:msg=AAAAA',
        'state=done:msg=QQ=',
        // Invalid UTF-8 bytes.
        'state=done:msg=${base64.encode([0xff, 0xfe])}',
        // Control characters in msg/title.
        'state=done:msg=${_b64('bad\nline')}',
        'state=done:msg=${_b64('bad\x00line')}',
        'state=done:title=${_b64('bad\u0085line')}',
        // Limit violation later still discards earlier fields.
        'state=done:msg=${_b64('ok')}:title=${'a' * 257}',
        // Invalid base64 on clear must not clear anything.
        'state=clear:msg=AAAAA',
        // Repeated keys must not mask an earlier hard-limit failure:
        // length limits are atomic per pair even when later overridden.
        'state=clear:app=${'a' * 33}:app=ok',
        'state=done:title=${'a' * 257}:title=ok',
      ];

      for (final body in violations) {
        _report(store, body);
        expect(
          store.root!.state,
          ProgramStatusState.working,
          reason: 'report must be discarded: $body',
        );
        expect(store.length, 1, reason: body);
      }

      // Decode validity applies to the final value of a repeated key
      // (last wins): an earlier invalid-base64 or control-char pair that
      // a later valid pair overrides does not discard the report. This
      // matches the termstate conformance vectors (INT-3).
      _report(store, 'state=done:msg=AAAAA:msg=${_b64('ok')}');
      expect(store.root!.state, ProgramStatusState.done);
      expect(store.root!.msg, 'ok');
      _report(store, 'state=done:msg=${_b64('bad\nline')}:msg=${_b64('ok')}');
      expect(store.root!.state, ProgramStatusState.done);
      expect(store.root!.msg, 'ok');

      // Unknown keys with invalid characters are malformed pairs, not limit
      // violations; the report still applies.
      _report(store, 'state=done:msg=${_b64('ok')}:bad=***');
      expect(store.root!.state, ProgramStatusState.done);
      expect(store.root!.msg, 'ok');

      // Exact decoded limits are accepted.
      final maxTitle = 't' * 192;
      final maxMsg = 'm' * 2048;
      _report(store, 'state=done:title=${_b64(maxTitle)}:msg=${_b64(maxMsg)}');
      expect(store.root!.title, maxTitle);
      expect(store.root!.msg, maxMsg);
    });

    test('accepts a sequence of exactly 4096 bytes and rejects 4097', () {
      final store = _store();
      const prefix = 'state=done:x=';
      const overhead = 7 + 2; // ESC ] 7501 ; and ST
      final value = 'a' * (4096 - overhead - prefix.length);
      final body = '$prefix$value';
      expect(utf8.encode(_seq(body)).length, 4096);

      _report(store, body);
      expect(store.root!.state, ProgramStatusState.done);

      final oversized =
          'state=idle:x=${'a' * (4097 - overhead - 'state=idle:x='.length)}';
      expect(utf8.encode(_seq(oversized)).length, 4097);
      _report(store, oversized);
      expect(store.root!.state, ProgramStatusState.done);
    });

    test('evicts the least recently updated record at 256 records', () {
      final store = _store();
      for (var i = 0; i < 256; i++) {
        _report(store, 'state=working:id=n$i');
      }
      expect(store.length, 256);

      _report(store, 'state=done:id=n0');
      _report(store, 'state=done:id=n256');

      expect(store.length, 256);
      expect(store.recordFor('n1'), isNull);
      expect(store.recordFor('n0')!.state, ProgramStatusState.done);
      expect(store.recordFor('n256'), isNotNull);
    });

    test('ProgramStatusStore supports standalone parsing and custom caps', () {
      final store = ProgramStatusStore(maxRecords: 3);
      void apply(String body) =>
          store.applyReportBody(body, sequenceByteLength: _seq(body).length);

      apply('state=working:id=a');
      apply('state=working:id=b');
      apply('state=working:id=c');
      apply('state=done:id=a');
      apply('state=working:id=d');

      expect(store.records.map((r) => r.id), ['a', 'c', 'd']);
      expect(store.length, 3);
      expect(store.isNotEmpty, isTrue);
      expect(store.dropTransient(), isTrue);
      expect(store.records.map((r) => r.id), ['a']);
      expect(store.clear(), isTrue);
      expect(store.isEmpty, isTrue);
      expect(store.root, isNull);
    });
  });

  group('OSC 7501 feature detection', () {
    test('applyOsc returns a full feature reply for queries', () {
      final store = _store();

      expect(
        store.applyOsc('\x1b]7501;?\x1b\\'),
        ProgramStatusSupport.all.toOsc(),
      );
      expect(
        store.applyOsc('\x1b]7501;?\x07'),
        ProgramStatusSupport.all.toOsc(),
      );
      expect(
        store.applyOsc('\x1b]7501; ? \x1b\\'),
        ProgramStatusSupport.all.toOsc(),
      );
      expect(store.applyOsc(_seq('state=working')), isNull);

      expect(store.root!.state, ProgramStatusState.working);
    });

    test('applyOsc ignores incomplete or unrelated sequences', () {
      final store = _store();

      expect(store.applyOsc('\x1b]7501;state=working'), isNull);
      expect(store.applyOsc('\x1b]7501;state=working\x1b[?1;2c'), isNull);
      expect(store.applyOsc('\x1b]0;title\x07'), isNull);
      expect(store.applyOsc('plain text'), isNull);
      expect(store.isEmpty, isTrue);
    });
  });

  group('OSC 7501 lifecycle', () {
    test('dropTransient drops working/blocked and keeps done/error/idle', () {
      final store = _store();
      _report(store, 'state=working:app=deploy');
      _report(store, 'state=working:id=ui');
      _report(store, 'state=blocked:id=blocked-job:kind=question');
      _report(store, 'state=idle:id=idle-job');
      _report(store, 'state=done:id=done-job');
      _report(store, 'state=error:id=error-job');

      expect(store.dropTransient(), isTrue);

      expect(store.root, isNull);
      expect(store.recordFor('ui'), isNull);
      expect(store.recordFor('blocked-job'), isNull);
      expect(store.recordFor('idle-job'), isNotNull);
      expect(store.recordFor('done-job'), isNotNull);
      expect(store.recordFor('error-job'), isNotNull);
    });

    test('applyOsc drops transient records on OSC 133 A only', () {
      final store = _store();
      _report(store, 'state=working:app=deploy');
      _report(store, 'state=blocked:id=blocked-job:kind=question');
      _report(store, 'state=done:id=done-job');
      _report(store, 'state=error:id=error-job');

      expect(store.applyOsc('\x1b]133;D;0\x07'), isNull);
      expect(store.root, isNotNull);
      expect(store.recordFor('blocked-job'), isNotNull);

      expect(store.applyOsc('\x1b]133;A\x1b\\'), isNull);
      expect(store.root, isNull);
      expect(store.recordFor('blocked-job'), isNull);
      expect(store.recordFor('done-job'), isNotNull);
      expect(store.recordFor('error-job'), isNotNull);

      _report(store, 'state=working:id=worker');
      expect(store.applyOsc('\x1b]133;A;aid=1\x07'), isNull);
      expect(store.recordFor('worker'), isNull);
      expect(store.recordFor('done-job'), isNotNull);
    });

    test('clear removes every record for full reset', () {
      final store = _store();
      _report(store, 'state=working:app=deploy');
      _report(store, 'state=done:id=done-job');

      expect(store.clear(), isTrue);
      expect(store.isEmpty, isTrue);
      expect(store.records, isEmpty);
      expect(store.clear(), isFalse);
    });
  });

  group('OSC 9;4 progress mapping', () {
    test('maps ConPTY states into the root record', () {
      final store = _store();

      expect(store.applyProgress('\x1b]9;4;4;50\x1b\\'), isTrue);
      expect(store.root!.state, ProgramStatusState.working);
      expect(store.root!.progress, 50);
      expect(store.root!.kind, isNull);

      expect(store.applyProgress('\x1b]9;4;1\x07'), isTrue);
      expect(store.root!.state, ProgramStatusState.working);
      expect(store.root!.progress, isNull);

      expect(store.applyProgress('\x1b]9;4;2\x07'), isTrue);
      expect(store.root!.state, ProgramStatusState.error);

      expect(store.applyProgress('\x1b]9;4;3\x07'), isTrue);
      expect(store.root!.state, ProgramStatusState.done);
    });

    test('applyOsc routes OSC 9;4 and validates state and percent', () {
      final store = _store();

      expect(store.applyOsc('\x1b]9;4;4;40\x1b\\'), isNull);
      expect(store.root!.state, ProgramStatusState.working);
      expect(store.root!.progress, 40);

      for (final invalid in [
        '\x1b]9;4;5;40\x1b\\',
        '\x1b]9;4;4\x1b\\',
        '\x1b]9;4;4;101\x1b\\',
        '\x1b]9;4;4;-1\x1b\\',
        '\x1b]9;4;4;40;1\x1b\\',
        '\x1b]9;4;x;40\x1b\\',
        '\x1b]9;4;4;40',
      ]) {
        expect(store.applyProgress(invalid), isFalse, reason: invalid);
      }
      expect(store.root!.progress, 40);
    });

    test('remove only clears a progress-derived root record', () {
      final store = _store();
      expect(store.applyProgress('\x1b]9;4;4;30\x07'), isTrue);
      expect(store.root, isNotNull);
      expect(store.applyProgress('\x1b]9;4;0\x07'), isTrue);
      expect(store.root, isNull);

      _report(store, 'state=done:app=deploy');
      expect(store.applyOsc('\x1b]9;4;0\x07'), isNull);
      expect(store.root!.state, ProgramStatusState.done);
      expect(store.root!.app, 'deploy');
    });

    test('real OSC 7501 reports suppress mapping until RIS', () {
      final store = _store();

      expect(store.applyProgress('\x1b]9;4;4;20\x07'), isTrue);
      expect(store.applyOsc('\x1b]7501;?\x1b\\'), isNotNull);
      expect(store.applyProgress('\x1b]9;4;4;90\x07'), isTrue);
      expect(store.root!.progress, 90);

      _report(store, 'state=blocked:kind=permission:app=deploy');
      expect(store.applyProgress('\x1b]9;4;3\x07'), isFalse);
      expect(store.root!.state, ProgramStatusState.blocked);
      expect(store.root!.kind, ProgramStatusKind.permission);

      _report(store, 'state=clear');
      expect(store.applyProgress('\x1b]9;4;4;10\x07'), isFalse);

      store.clear();
      expect(store.applyProgress('\x1b]9;4;4;10\x07'), isTrue);
      expect(store.root!.state, ProgramStatusState.working);
      expect(store.root!.progress, 10);
    });
  });

  group('OSC 7501 end-to-end', () {
    test('emitted ProgramStatus reports parse into matching records', () {
      final store = _store();
      final status = ProgramStatus(
        state: ProgramStatusState.blocked,
        id: 'eu-west',
        kind: ProgramStatusKind.permission,
        progress: 75,
        app: 'deploy',
        title: 'EU West',
        msg: 'Approve deploy to eu-west (production)?',
      );

      expect(store.applyOsc(status.toOsc()), isNull);

      final record = store.recordFor('eu-west')!;
      expect(record.id, 'eu-west');
      expect(record.state, ProgramStatusState.blocked);
      expect(record.kind, ProgramStatusKind.permission);
      expect(record.progress, 75);
      expect(record.app, 'deploy');
      expect(record.effectiveApp, 'deploy');
      expect(record.title, 'EU West');
      expect(record.msg, 'Approve deploy to eu-west (production)?');

      expect(
        store.applyOsc(ProgramStatus.clear(id: 'eu-west').toOsc()),
        isNull,
      );
      expect(store.recordFor('eu-west'), isNull);
    });
  });
}
