import 'package:artisanal/terminal.dart' as terminal_keys;
import 'package:artisanal/tui.dart' show InterruptMsg, KeyMsg;
import 'package:artisanal_widgets/widgets.dart';
import 'package:test/test.dart';
import 'package:artisanal_widgets/testing.dart';

void main() {
  group('Wizard', () {
    test(
      'completes text, select, and multi-select steps from keyboard',
      () async {
        final tester = WidgetTester(screenWidth: 80, screenHeight: 24);
        addTearDown(() => tester.dispose());

        Map<String, dynamic>? completedAnswers;

        await tester.pumpWidget(
          ThemeScope(
            theme: Theme.dark(),
            child: FocusScope(
              child: Wizard(
                title: 'Create project',
                steps: [
                  WizardFormStep.textInput(key: 'name', prompt: 'Project name'),
                  WizardFormStep.select(
                    key: 'template',
                    prompt: 'Choose a template',
                    options: const ['console', 'package'],
                  ),
                  WizardFormStep.multiSelect(
                    key: 'features',
                    prompt: 'Select features',
                    options: const ['Testing', 'Docs'],
                    defaultSelected: const [0],
                  ),
                ],
                onCompleted: (answers) {
                  completedAnswers = answers;
                  return null;
                },
              ),
            ),
          ),
        );

        tester.sendKey('A');
        tester.sendKey('d');
        tester.sendKey('a');
        tester.sendSpecialKey(terminal_keys.KeyType.enter);

        expect(tester.find.text('Choose a template'), isTrue);

        tester.sendSpecialKey(terminal_keys.KeyType.down);
        tester.sendSpecialKey(terminal_keys.KeyType.enter);

        expect(tester.find.text('Select features'), isTrue);

        tester.sendSpecialKey(terminal_keys.KeyType.down);
        tester.sendKey(' ');
        tester.sendSpecialKey(terminal_keys.KeyType.enter);

        expect(completedAnswers, isNotNull);
        expect(completedAnswers!['name'], 'Ada');
        expect(completedAnswers!['template'], 'package');
        expect(completedAnswers!['features'], equals(['Testing', 'Docs']));
      },
    );

    test('skips conditional steps when their condition is false', () async {
      final tester = WidgetTester(screenWidth: 80, screenHeight: 24);
      addTearDown(() => tester.dispose());

      Map<String, dynamic>? completedAnswers;

      await tester.pumpWidget(
        ThemeScope(
          theme: Theme.dark(),
          child: FocusScope(
            child: Wizard(
              steps: [
                WizardFormStep.confirm(
                  key: 'subscribe',
                  prompt: 'Subscribe to release emails?',
                  defaultValue: false,
                ),
                WizardFormStep.conditional(
                  step: WizardFormStep.textInput(
                    key: 'email',
                    prompt: 'Email address',
                  ),
                  condition: (answers) => answers['subscribe'] == true,
                ),
              ],
              onCompleted: (answers) {
                completedAnswers = answers;
                return null;
              },
            ),
          ),
        ),
      );

      tester.sendSpecialKey(terminal_keys.KeyType.enter);

      expect(completedAnswers, isNotNull);
      expect(completedAnswers!['subscribe'], isFalse);
      expect(completedAnswers!.containsKey('email'), isFalse);
    });

    test(
      'flattens grouped steps and restores previous text when going back',
      () async {
        final tester = WidgetTester(screenWidth: 80, screenHeight: 24);
        addTearDown(() => tester.dispose());

        await tester.pumpWidget(
          ThemeScope(
            theme: Theme.dark(),
            child: FocusScope(
              child: Wizard(
                title: 'Author setup',
                steps: [
                  WizardFormStep.group(
                    key: 'author',
                    title: 'Author',
                    steps: [
                      WizardFormStep.textInput(
                        key: 'name',
                        prompt: 'Author name',
                      ),
                      WizardFormStep.textInput(
                        key: 'email',
                        prompt: 'Author email',
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );

        tester.sendKey('A');
        tester.sendKey('d');
        tester.sendKey('a');
        tester.sendSpecialKey(terminal_keys.KeyType.enter);

        expect(tester.find.text('Author email'), isTrue);

        tester.tap(tester.find.textLocation('Back'));

        expect(tester.find.text('Author name'), isTrue);
        expect(tester.view, contains('Ada'));
      },
    );

    test(
      'shows responsive exit affordances without stealing q from text input',
      () async {
        final tester = WidgetTester(screenWidth: 44, screenHeight: 18);
        addTearDown(() => tester.dispose());

        var exited = false;

        await tester.pumpWidget(
          ThemeScope(
            theme: Theme.dark(),
            child: FocusScope(
              child: Wizard(
                steps: [
                  WizardFormStep.textInput(key: 'name', prompt: 'Project name'),
                ],
                onExit: () {
                  exited = true;
                  return null;
                },
              ),
            ),
          ),
        );

        expect(tester.find.text('Finish'), isTrue);
        expect(tester.find.text('Quit'), isTrue);
        expect(tester.find.text('enter'), isTrue);
        expect(tester.find.text('finish'), isTrue);
        expect(tester.find.text('ctrl+c'), isTrue);
        expect(tester.find.text('quit'), isTrue);

        tester.sendKey('q');

        expect(tester.view, contains('> q'));
        expect(exited, isFalse);

        tester.sendMsg(
          KeyMsg(
            terminal_keys.Key(
              terminal_keys.KeyType.runes,
              runes: const [0x63],
              ctrl: true,
            ),
          ),
        );

        expect(exited, isTrue);
      },
    );

    test('exits on runtime interrupt messages and raw ctrl+c bytes', () async {
      final tester = WidgetTester(screenWidth: 44, screenHeight: 18);
      addTearDown(() => tester.dispose());

      var exits = 0;

      Future<void> pumpWizard() async {
        await tester.pumpWidget(
          ThemeScope(
            theme: Theme.dark(),
            child: FocusScope(
              child: Wizard(
                steps: [
                  WizardFormStep.textInput(key: 'name', prompt: 'Project name'),
                ],
                onExit: () {
                  exits++;
                  return null;
                },
              ),
            ),
          ),
        );
      }

      await pumpWizard();
      tester.sendMsg(const InterruptMsg());
      expect(exits, 1);

      await pumpWizard();
      tester.sendMsg(
        KeyMsg(
          terminal_keys.Key(terminal_keys.KeyType.runes, runes: const [0x03]),
        ),
      );
      expect(exits, 2);
    });

    test('rebuild with fresh equal steps preserves progress', () async {
      final tester = WidgetTester(screenWidth: 80, screenHeight: 24);
      addTearDown(() => tester.dispose());

      Map<String, dynamic>? completedAnswers;

      Widget app() => ThemeScope(
        theme: Theme.dark(),
        child: FocusScope(
          child: Wizard(
            steps: [
              WizardFormStep.textInput(key: 'name', prompt: 'Name prompt'),
              WizardFormStep.textInput(key: 'city', prompt: 'City prompt'),
            ],
            onCompleted: (answers) {
              completedAnswers = answers;
              return null;
            },
          ),
        ),
      );

      await tester.pumpWidget(app());
      tester.sendKey('A');
      tester.sendKey('d');
      tester.sendKey('a');
      tester.sendSpecialKey(terminal_keys.KeyType.enter);
      expect(tester.find.text('City prompt'), isTrue);

      // Inline-literal steps are recreated on every parent rebuild;
      // that alone must not reset the wizard to step 0.
      await tester.pumpWidget(app());
      await tester.pumpWidget(app());

      expect(tester.find.text('City prompt'), isTrue);
      tester.sendKey('P');
      tester.sendKey('a');
      tester.sendKey('r');
      tester.sendKey('i');
      tester.sendKey('s');
      tester.sendSpecialKey(terminal_keys.KeyType.enter);

      expect(completedAnswers!['name'], 'Ada');
      expect(completedAnswers!['city'], 'Paris');
    });

    test('step sequence change preserves surviving answers', () async {
      final tester = WidgetTester(screenWidth: 80, screenHeight: 24);
      addTearDown(() => tester.dispose());

      Map<String, dynamic>? completedAnswers;

      Widget app(List<WizardFormStep> steps) => ThemeScope(
        theme: Theme.dark(),
        child: FocusScope(
          child: Wizard(
            steps: steps,
            onCompleted: (answers) {
              completedAnswers = answers;
              return null;
            },
          ),
        ),
      );

      List<WizardFormStep> threeSteps() => [
        WizardFormStep.textInput(key: 'name', prompt: 'Name prompt'),
        WizardFormStep.textInput(key: 'city', prompt: 'City prompt'),
        WizardFormStep.textInput(key: 'zip', prompt: 'Zip prompt'),
      ];

      await tester.pumpWidget(app(threeSteps()));
      tester.sendKey('A');
      tester.sendKey('d');
      tester.sendKey('a');
      tester.sendSpecialKey(terminal_keys.KeyType.enter);
      tester.sendKey('P');
      tester.sendKey('a');
      tester.sendKey('r');
      tester.sendKey('i');
      tester.sendKey('s');
      tester.sendSpecialKey(terminal_keys.KeyType.enter);
      expect(tester.find.text('Zip prompt'), isTrue);

      // Removing the last step clamps the index onto the city step
      // and keeps the answers collected so far.
      await tester.pumpWidget(app(threeSteps().sublist(0, 2)));

      expect(tester.find.text('City prompt'), isTrue);
      expect(tester.view, contains('Paris'));
      tester.sendSpecialKey(terminal_keys.KeyType.enter);

      expect(completedAnswers!['name'], 'Ada');
      expect(completedAnswers!['city'], 'Paris');
      expect(completedAnswers!.containsKey('zip'), isFalse);
    });
  });
}
