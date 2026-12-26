import 'dart:convert';

import 'package:artisanal/terminal.dart';
import 'package:test/test.dart';

void main() {
  group('ProgramStatus encoding', () {
    test('encodes the minimal report golden sequence', () {
      final status = ProgramStatus(state: ProgramStatusState.working);

      expect(status.toOsc(), '\x1b]7501;state=working\x1b\\');
    });

    test('encodes the spec blocked example byte-for-byte', () {
      final status = ProgramStatus(
        state: ProgramStatusState.blocked,
        kind: ProgramStatusKind.permission,
        app: 'terraform',
        msg: 'Apply 3 to add, 1 to change, 0 to destroy?',
      );

      expect(
        status.toOsc(),
        '\x1b]7501;state=blocked:kind=permission:app=terraform:'
        'msg=QXBwbHkgMyB0byBhZGQsIDEgdG8gY2hhbmdlLCAwIHRvIGRlc3Ryb3k/'
        '\x1b\\',
      );
    });

    test('encodes id, progress, title, and msg in canonical order', () {
      final status = ProgramStatus(
        state: ProgramStatusState.working,
        id: 'us-east',
        progress: 40,
        app: 'deploy',
        title: 'US East',
        msg: 'Pushing image',
      );

      expect(
        status.toOsc(),
        '\x1b]7501;state=working:id=us-east:progress=40:app=deploy:'
        'title=VVMgRWFzdA==:msg=UHVzaGluZyBpbWFnZQ==\x1b\\',
      );
    });

    test('encodes padded base64 and UTF-8 text', () {
      final status = ProgramStatus(
        state: ProgramStatusState.done,
        app: 'brew',
        title: 'Brew ✓',
        msg: 'Upgraded 12 packages',
      );

      expect(
        status.toOsc(),
        '\x1b]7501;state=done:app=brew:'
        'title=${base64.encode(utf8.encode('Brew ✓'))}:'
        'msg=VXBncmFkZWQgMTIgcGFja2FnZXM=\x1b\\',
      );
    });

    test('encodes clear reports for root and id scopes', () {
      expect(ProgramStatus.clear().toOsc(), '\x1b]7501;state=clear\x1b\\');
      expect(
        ProgramStatus.clear(id: 'eu-west').toOsc(),
        '\x1b]7501;state=clear:id=eu-west\x1b\\',
      );
    });
  });

  group('ProgramStatus validation', () {
    test('accepts id grammar boundaries', () {
      final maxId = '${'a' * 32}/${'b' * 32}/${'c' * 32}/${'d' * 29}';
      expect(maxId.length, 128);
      expect(
        ProgramStatus(state: ProgramStatusState.idle, id: maxId).id,
        maxId,
      );
      expect(
        ProgramStatus(state: ProgramStatusState.idle, id: 'a/b/c/d/e/f/g/h').id,
        'a/b/c/d/e/f/g/h',
      );
      expect(
        ProgramStatus(state: ProgramStatusState.idle, id: 'A_z.+-/0').id,
        'A_z.+-/0',
      );
    });

    test('rejects invalid ids', () {
      for (final id in [
        '',
        '/root',
        'root/',
        'a//b',
        'a b',
        'a@b',
        'a:h',
        'a' * 33,
        'a/b/c/d/e/f/g/h/i',
        '${'a' * 32}/${'b' * 32}/${'c' * 32}/${'d' * 30}',
      ]) {
        expect(
          () => ProgramStatus(state: ProgramStatusState.idle, id: id),
          throwsArgumentError,
          reason: 'id: $id',
        );
      }
    });

    test('validates app grammar and length', () {
      expect(
        ProgramStatus(
          state: ProgramStatusState.working,
          app: 'claude-code_2.1+build',
        ).app,
        'claude-code_2.1+build',
      );
      expect(
        ProgramStatus(state: ProgramStatusState.working, app: 'a' * 32).app,
        'a' * 32,
      );
      for (final app in ['', 'a' * 33, 'bad/app', 'bad app', 'bad:app']) {
        expect(
          () => ProgramStatus(state: ProgramStatusState.working, app: app),
          throwsArgumentError,
          reason: 'app: $app',
        );
      }
    });

    test('validates progress and kind state restrictions', () {
      for (final progress in [-1, 101]) {
        expect(
          () => ProgramStatus(
            state: ProgramStatusState.working,
            progress: progress,
          ),
          throwsArgumentError,
        );
      }
      for (final state in [
        ProgramStatusState.idle,
        ProgramStatusState.done,
        ProgramStatusState.error,
        ProgramStatusState.clear,
      ]) {
        expect(
          () => ProgramStatus(state: state, progress: 50),
          throwsArgumentError,
        );
        expect(
          () => ProgramStatus(state: state, kind: ProgramStatusKind.auth),
          throwsArgumentError,
        );
      }
      expect(
        ProgramStatus(
          state: ProgramStatusState.blocked,
          kind: ProgramStatusKind.auth,
          progress: 0,
        ).progress,
        0,
      );
      expect(
        ProgramStatus(
          state: ProgramStatusState.working,
          progress: 100,
        ).progress,
        100,
      );
    });

    test('rejects control characters in title and msg', () {
      for (final value in ['a\nb', 'a\tb', 'a\x00b', 'a\x7fb', 'a\u0085b']) {
        expect(
          () => ProgramStatus(state: ProgramStatusState.done, title: value),
          throwsArgumentError,
          reason: 'title control: $value',
        );
        expect(
          () => ProgramStatus(state: ProgramStatusState.done, msg: value),
          throwsArgumentError,
          reason: 'msg control: $value',
        );
      }
    });

    test('accepts title and msg decoded byte limits', () {
      final maxTitleAscii = 'a' * 192;
      final maxMsgAscii = 'a' * 2048;
      expect(
        ProgramStatus(
          state: ProgramStatusState.done,
          title: maxTitleAscii,
          msg: maxMsgAscii,
        ).msg,
        maxMsgAscii,
      );
      // 96 * 2-byte UTF-8 = 192 bytes; 97 * 2 = 194 bytes.
      expect(
        ProgramStatus(state: ProgramStatusState.done, title: 'é' * 96).title,
        'é' * 96,
      );
      expect(
        () => ProgramStatus(state: ProgramStatusState.done, title: 'a' * 193),
        throwsArgumentError,
      );
      expect(
        () => ProgramStatus(state: ProgramStatusState.done, title: 'é' * 97),
        throwsArgumentError,
      );
      expect(
        () => ProgramStatus(state: ProgramStatusState.done, msg: 'a' * 2049),
        throwsArgumentError,
      );
    });

    test('accepts maximally sized reports under the 4096-byte limit', () {
      final status = ProgramStatus(
        state: ProgramStatusState.blocked,
        id: '${'a' * 32}/${'b' * 32}/${'c' * 32}/${'d' * 29}',
        kind: ProgramStatusKind.question,
        progress: 100,
        app: 'a' * 32,
        title: 't' * 192,
        msg: 'm' * 2048,
      );
      expect(utf8.encode(status.toOsc()).length, lessThanOrEqualTo(4096));
    });
  });

  group('ProgramStatusSupport feature detection', () {
    test('query golden sequence', () {
      expect(ProgramStatusSupport.query, '\x1b]7501;?\x1b\\');
      expect(Ansi.requestProgramStatusSupport, ProgramStatusSupport.query);
    });

    test('encodes default feature reply', () {
      expect(
        ProgramStatusSupport.all.toOsc(),
        '\x1b]7501;?:'
        'states=idle,working,done,blocked,error:'
        'kinds=permission,question,auth\x1b\\',
      );
    });

    test('parses minimal reply with protocol defaults', () {
      final support = ProgramStatusSupport.parseReply('\x1b]7501;?\x1b\\');

      expect(support, isNotNull);
      expect(support!.states, {
        ProgramStatusState.idle,
        ProgramStatusState.working,
        ProgramStatusState.done,
        ProgramStatusState.blocked,
        ProgramStatusState.error,
      });
      expect(support.kinds, {
        ProgramStatusKind.permission,
        ProgramStatusKind.question,
        ProgramStatusKind.auth,
      });
      expect(support.supportsState(ProgramStatusState.clear), isTrue);
    });

    test('parses states, kinds, whitespace, and BEL terminator', () {
      final support = ProgramStatusSupport.parseReply(
        'noise\x1b[?1;2c\x1b]7501;? : states=working,done : '
        'kinds=auth : future=value\x07',
      );

      expect(support, isNotNull);
      expect(support!.states, {
        ProgramStatusState.working,
        ProgramStatusState.done,
      });
      expect(support.kinds, {ProgramStatusKind.auth});
      expect(support.supportsState(ProgramStatusState.idle), isFalse);
      expect(support.supportsState(ProgramStatusState.clear), isTrue);
    });

    test('ignores unknown state tokens and handles bare reply body', () {
      final support = ProgramStatusSupport.parseReply(
        '?:states=idle,future_state,working:kinds=permission,future_kind',
      );
      expect(support, isNotNull);
      expect(support!.states, {
        ProgramStatusState.idle,
        ProgramStatusState.working,
      });
      expect(support.kinds, {ProgramStatusKind.permission});
    });

    test('returns null for non-replies and malformed markers', () {
      expect(ProgramStatusSupport.parseReply(''), isNull);
      expect(ProgramStatusSupport.parseReply('hello'), isNull);
      expect(
        ProgramStatusSupport.parseReply('\x1b]7501;state=working\x1b\\'),
        isNull,
      );
      expect(ProgramStatusSupport.parseReply('\x1b]7501;?\x1b'), isNull);
    });
  });

  group('Terminal occupancy extension', () {
    test('setProgramStatus and clearProgramStatus write OSC 7501', () {
      final terminal = StringTerminal();
      final status = ProgramStatus(
        state: ProgramStatusState.working,
        app: 'deploy',
      );

      terminal.setProgramStatus(status);
      terminal.clearProgramStatus(id: 'eu-west');

      expect(
        terminal.output,
        '${status.toOsc()}'
        '\x1b]7501;state=clear:id=eu-west\x1b\\',
      );
    });
  });
}
