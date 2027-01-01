import 'package:artisanal/style.dart' show Style;
import 'package:artisanal/tui.dart' as tui;
import 'package:test/test.dart';

void main() {
  group('KeymapHub scoped dispatch', () {
    late tui.KeymapHub hub;

    setUp(() {
      hub = tui.KeymapHub();
      hub.push(
        tui.ShortcutSurface(
          id: 'global',
          bindings: [
            tui.ShortcutBinding.single(
              id: 'global_save',
              key: 'ctrl+s',
              description: 'save',
            ),
            tui.ShortcutBinding.single(
              id: 'global_quit',
              key: 'q',
              description: 'quit',
            ),
          ],
        ),
      );
      hub.push(
        tui.ShortcutSurface(
          id: 'editor',
          bindings: [
            tui.ShortcutBinding.single(
              id: 'editor_save',
              key: 'ctrl+s',
              description: 'save file',
            ),
          ],
        ),
      );
      hub.push(
        tui.ShortcutSurface(
          id: 'dialog',
          bindings: [
            tui.ShortcutBinding.single(
              id: 'confirm',
              key: 'enter',
              description: 'confirm',
            ),
          ],
        ),
      );
    });

    test('innermost scope wins, then outer, then global', () {
      expect(hub.handle(tui.Keys.enter), 'confirm');
      expect(hub.handle(tui.Keys.ctrl('s')), 'editor_save');
      expect(hub.handle(tui.Key.char('q')), 'global_quit');
      expect(hub.handle(tui.Key.char('z')), isNull);
    });

    test('explicit scope starts dispatch at that scope', () {
      // Starting at editor skips the dialog above it.
      expect(hub.handle(tui.Keys.enter, scope: 'editor'), isNull);
      expect(hub.handle(tui.Keys.ctrl('s'), scope: 'editor'), 'editor_save');
      expect(hub.handle(tui.Keys.enter, scope: 'missing'), isNull);
    });

    test('disabled scope falls through to outer/global scopes', () {
      expect(hub.disableScope('editor'), isTrue);
      expect(hub.handle(tui.Keys.ctrl('s')), 'global_save');
      expect(hub.disableScope('missing'), isFalse);
      expect(hub.enableScope('editor'), isTrue);
      expect(hub.handle(tui.Keys.ctrl('s')), 'editor_save');
    });

    test('disabled exclusive scope does not block fallthrough', () {
      hub.push(
        tui.ShortcutSurface(
          id: 'modal',
          exclusive: true,
          bindings: [
            tui.ShortcutBinding.single(id: 'modal_ok', key: 'x', description: 'ok'),
          ],
        ),
      );
      // Exclusive and enabled: unbound keys stop at modal.
      expect(hub.handle(tui.Key.char('q')), isNull);
      hub.disableScope('modal');
      expect(hub.handle(tui.Key.char('q')), 'global_quit');
      expect(hub.handle(tui.Keys.ctrl('s')), 'editor_save');
    });

    test('when=false falls through within scope and across scopes', () {
      var allowConditional = false;
      hub.push(
        tui.ShortcutSurface(
          id: 'context',
          bindings: [
            tui.ShortcutBinding.single(
              id: 'conditional_q',
              key: 'q',
              description: 'conditional quit',
              when: () => allowConditional,
            ),
          ],
        ),
      );
      expect(hub.handle(tui.Key.char('q')), 'global_quit');
      allowConditional = true;
      expect(hub.handle(tui.Key.char('q')), 'conditional_q');

      // Same scope fallthrough: false predicate skips to later binding.
      var allowFirst = false;
      final local = tui.KeymapHub();
      local.push(
        tui.ShortcutSurface(
          id: 'local',
          bindings: [
            tui.ShortcutBinding.single(
              id: 'first',
              key: 'x',
              when: () => allowFirst,
            ),
            tui.ShortcutBinding.single(id: 'second', key: 'x'),
          ],
        ),
      );
      expect(local.handle(tui.Key.char('x')), 'second');
      allowFirst = true;
      expect(local.handle(tui.Key.char('x')), 'first');
    });

    test('declaration order wins within a scope', () {
      final local = tui.KeymapHub();
      local.push(
        tui.ShortcutSurface(
          id: 'scope',
          bindings: [
            tui.ShortcutBinding.single(id: 'first', key: 'ctrl+k'),
            tui.ShortcutBinding.single(id: 'second', key: 'ctrl+k'),
          ],
        ),
      );
      expect(local.handle(tui.Keys.ctrl('k')), 'first');
    });

    test('handle ignores key release and treats repeat as press', () {
      final release = tui.Key(
        tui.KeyType.runes,
        runes: [0x73],
        ctrl: true,
        isRelease: true,
      );
      expect(hub.handle(release), isNull);

      final repeat = tui.Key(
        tui.KeyType.runes,
        runes: [0x73],
        ctrl: true,
        isRepeat: true,
      );
      expect(hub.handle(repeat), 'editor_save');
    });

    test('normalized matching applies to hub dispatch', () {
      hub.push(
        tui.ShortcutSurface(
          id: 'normalized',
          bindings: [
            // Reversed modifier order and uppercase letter in the shared key
            // path should still match the decoded ctrl+shift+p key.
            tui.ShortcutBinding.single(
              id: 'command_palette',
              key: 'shift+ctrl+p',
            ),
          ],
        ),
      );
      expect(
        hub.handle(
          const tui.Key(
            tui.KeyType.runes,
            runes: [0x50],
            ctrl: true,
          ),
        ),
        'command_palette',
      );
    });

    test('onSend respects disabled scopes and when predicates', () {
      final hub = tui.KeymapHub();
      hub.push(
        tui.ShortcutSurface(
          id: 'global',
          bindings: [
            tui.ShortcutBinding.single(id: 'global_k', key: 'ctrl+k'),
            tui.ShortcutBinding.single(id: 'global_q', key: 'q'),
          ],
        ),
      );
      hub.push(
        tui.ShortcutSurface(
          id: 'dialog',
          bindings: [
            tui.ShortcutBinding.single(
              id: 'dialog_k',
              key: 'ctrl+k',
              when: () => false,
            ),
            tui.ShortcutBinding.single(id: 'dialog_x', key: 'x'),
          ],
        ),
      );

      final viaWhen = hub.onSend(tui.KeyMsg(tui.Keys.ctrl('k')));
      expect(viaWhen, isA<tui.KeymapActionMsg>());
      expect((viaWhen as tui.KeymapActionMsg).id, 'global_k');

      final dialogX = hub.onSend(tui.KeyMsg(tui.Key.char('x')));
      expect((dialogX as tui.KeymapActionMsg).id, 'dialog_x');

      hub.disableScope('dialog');
      final fallbackQ = hub.onSend(tui.KeyMsg(tui.Key.char('q')));
      expect((fallbackQ as tui.KeymapActionMsg).id, 'global_q');
      // Disabled dialog binding no longer claims x; key passes through.
      expect(hub.onSend(tui.KeyMsg(tui.Key.char('x'))), isA<tui.KeyMsg>());

      final release = hub.onSend(
        tui.KeyMsg(
          const tui.Key(
            tui.KeyType.runes,
            runes: [0x71],
            isRelease: true,
          ),
        ),
      );
      expect(release, isA<tui.KeyMsg>());
    });
  });

  group('KeymapHub help', () {
    test('lists active described bindings innermost first, shadow-aware', () {
      final hub = tui.KeymapHub();
      hub.push(
        tui.ShortcutSurface(
          id: 'global',
          bindings: [
            tui.ShortcutBinding.single(
              id: 'global_save',
              key: 'ctrl+s',
              description: 'save',
            ),
            tui.ShortcutBinding.single(
              id: 'global_undescribed',
              key: 'ctrl+u',
            ),
            tui.ShortcutBinding.single(
              id: 'global_quit',
              key: 'q',
              description: 'quit',
            ),
          ],
        ),
      );
      hub.push(
        tui.ShortcutSurface(
          id: 'editor',
          bindings: [
            tui.ShortcutBinding.single(
              id: 'editor_save',
              key: 'ctrl+s',
              description: 'save file',
            ),
            tui.ShortcutBinding.single(
              id: 'editor_close',
              key: 'ctrl+w',
              description: 'close',
            ),
          ],
        ),
      );
      hub.push(
        tui.ShortcutSurface(
          id: 'dialog',
          bindings: [
            tui.ShortcutBinding.single(
              id: 'confirm',
              key: 'enter',
              description: 'confirm',
            ),
            tui.ShortcutBinding.single(
              id: 'hidden',
              key: 'z',
              description: 'hidden',
              when: () => false,
            ),
          ],
        ),
      );

      expect(
        hub.help().map((b) => b.id).toList(),
        ['confirm', 'editor_save', 'editor_close', 'global_quit'],
      );
      // Shadowed global save is omitted, not duplicated.
      expect(hub.help().any((b) => b.id == 'global_save'), isFalse);

      hub.disableScope('dialog');
      expect(
        hub.help().map((b) => b.id).toList(),
        ['editor_save', 'editor_close', 'global_quit'],
      );

      hub.disableScope('editor');
      expect(
        hub.help().map((b) => b.id).toList(),
        ['global_save', 'global_quit'],
      );
    });

    test('exclusive scope hides outer bindings from help', () {
      final hub = tui.KeymapHub();
      hub.push(
        tui.ShortcutSurface(
          id: 'global',
          bindings: [
            tui.ShortcutBinding.single(
              id: 'global_quit',
              key: 'q',
              description: 'quit',
            ),
          ],
        ),
      );
      hub.push(
        tui.ShortcutSurface(
          id: 'modal',
          exclusive: true,
          bindings: [
            tui.ShortcutBinding.single(
              id: 'modal_ok',
              key: 'enter',
              description: 'ok',
            ),
          ],
        ),
      );
      expect(hub.help().map((b) => b.id).toList(), ['modal_ok']);
      hub.disableScope('modal');
      expect(hub.help().map((b) => b.id).toList(), ['global_quit']);
    });

    test('help omits undescribed bindings', () {
      final hub = tui.KeymapHub();
      hub.push(
        tui.ShortcutSurface(
          id: 'scope',
          bindings: [
            tui.ShortcutBinding.single(id: 'secret', key: 'z'),
            tui.ShortcutBinding.single(
              id: 'documented',
              key: 'q',
              description: 'quit',
            ),
          ],
        ),
      );
      expect(hub.help().map((b) => b.id).toList(), ['documented']);
    });
  });

  group('KeymapHub.drawHelp', () {
    late tui.KeymapHub hub;

    setUp(() {
      hub = tui.KeymapHub();
      hub.push(
        tui.ShortcutSurface(
          id: 'global',
          bindings: [
            tui.ShortcutBinding.single(
              id: 'quit',
              key: 'q',
              description: 'quit',
            ),
            tui.ShortcutBinding.single(
              id: 'close',
              key: 'x',
              description: 'close',
            ),
          ],
        ),
      );
    });

    String plain(String rendered) => Style.stripAnsi(rendered);

    test('renders all active bindings without width limit', () {
      final out = plain(hub.drawHelp());
      expect(out, contains('q quit'));
      expect(out, contains('x close'));
      expect(out, contains('•'));
      expect(out, isNot(contains('…')));
      expect(hub.drawHelp(), isNotEmpty);
    });

    test('clips with ellipsis to the requested width', () {
      final rendered = hub.drawHelp(width: 10);
      final out = plain(rendered);
      expect(out, startsWith('q quit'));
      expect(out, contains('…'));
      expect(out, isNot(contains('x close')));
      expect(Style.visibleLength(rendered), lessThanOrEqualTo(10));
    });

    test('fits both bindings when width allows', () {
      final out = plain(hub.drawHelp(width: 20));
      expect(out, contains('q quit'));
      expect(out, contains('x close'));
      expect(out, isNot(contains('…')));
    });

    test('returns empty string when there is nothing to show', () {
      expect(tui.KeymapHub().drawHelp(), isEmpty);
    });

    test('honors custom HelpStyles ellipsis', () {
      final out = plain(
        hub.drawHelp(
          width: 14,
          styles: tui.HelpStyles(ellipsis: '...'),
        ),
      );
      expect(out, contains('...'));
      expect(out, isNot(contains('x close')));
    });
  });

  group('KeymapHub Program integration proof', () {
    test('dialog scope shadows global bindings and pop restores them', () async {
      final hub = tui.KeymapHub();
      hub.push(
        tui.ShortcutSurface(
          id: 'global',
          bindings: [
            tui.ShortcutBinding.single(
              id: 'submit',
              key: 'enter',
              description: 'submit',
            ),
            tui.ShortcutBinding.single(
              id: 'palette',
              key: 'ctrl+k',
              description: 'commands',
            ),
          ],
        ),
      );
      hub.push(
        tui.ShortcutSurface(
          id: 'dialog',
          bindings: [
            tui.ShortcutBinding.single(
              id: 'confirm',
              key: 'enter',
              description: 'confirm',
            ),
          ],
        ),
      );

      final actions = <String>[];
      final terminal = tui.StringTerminal(
        terminalWidth: 40,
        terminalHeight: 8,
      );
      final program = tui.Program(
        _ActionLogModel(actions),
        legacyOptions: tui.ProgramOptions(
          altScreen: false,
          interceptor: hub,
        ),
        terminal: terminal,
      );

      final runFuture = program.run();
      await Future<void>.delayed(const Duration(milliseconds: 20));

      program.send(const tui.KeyMsg(tui.Key(tui.KeyType.enter)));
      await _waitUntil(() => actions.length == 1);
      expect(actions.single, 'dialog:confirm');

      // Global-only key still falls through the non-exclusive dialog scope.
      program.send(tui.KeyMsg(tui.Keys.ctrl('k')));
      await _waitUntil(() => actions.length == 2);
      expect(actions.last, 'global:palette');

      // Popping the dialog restores global enter resolution.
      expect(hub.pop('dialog')?.id, 'dialog');
      program.send(const tui.KeyMsg(tui.Key(tui.KeyType.enter)));
      await _waitUntil(() => actions.length == 3);
      expect(actions.last, 'global:submit');

      program.quit();
      await runFuture;
    });
  });
}

final class _ActionLogModel implements tui.Model {
  _ActionLogModel(this.actions);

  final List<String> actions;

  @override
  tui.Cmd? init() => null;

  @override
  (tui.Model, tui.Cmd?) update(tui.Msg msg) {
    if (msg is tui.KeymapActionMsg) {
      actions.add('${msg.surfaceId}:${msg.id}');
    }
    return (this, null);
  }

  @override
  String view() => 'actions=${actions.length}';
}

Future<void> _waitUntil(
  bool Function() condition, {
  Duration timeout = const Duration(milliseconds: 500),
  Duration poll = const Duration(milliseconds: 5),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting for test condition');
    }
    await Future<void>.delayed(poll);
  }
}
