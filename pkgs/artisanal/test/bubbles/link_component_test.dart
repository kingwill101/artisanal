import 'package:artisanal/bubbles.dart';
import 'package:test/test.dart';

void main() {
  group('LinkComponent.supportsOsc8', () {
    test('known OSC 8 terminals report support', () {
      expect(
        LinkComponent.supportsOsc8(term: '', termProgram: 'iTerm.app'),
        isTrue,
      );
      expect(
        LinkComponent.supportsOsc8(term: '', termProgram: 'vscode'),
        isTrue,
      );
      expect(
        LinkComponent.supportsOsc8(term: '', termProgram: 'WezTerm'),
        isTrue,
      );
      expect(
        LinkComponent.supportsOsc8(term: 'xterm-kitty', termProgram: ''),
        isTrue,
      );
      expect(
        LinkComponent.supportsOsc8(
          term: '',
          termProgram: '',
          hasWtSession: true,
        ),
        isTrue,
      );
    });

    test('unknown or generic ANSI terminals do not claim OSC 8', () {
      // ANSI color/cursor support does not imply hyperlink support (#20).
      expect(LinkComponent.supportsOsc8(term: '', termProgram: ''), isFalse);
      expect(
        LinkComponent.supportsOsc8(term: 'vt100', termProgram: ''),
        isFalse,
      );
      expect(
        LinkComponent.supportsOsc8(term: 'linux', termProgram: ''),
        isFalse,
      );
      // TERM values naming ANSI color capability are not OSC 8 evidence.
      for (final term in [
        'xterm',
        'xterm-256color',
        'screen-256color',
        'rxvt-256color',
      ]) {
        expect(
          LinkComponent.supportsOsc8(term: term, termProgram: ''),
          isFalse,
          reason: term,
        );
      }
    });
  });
}
