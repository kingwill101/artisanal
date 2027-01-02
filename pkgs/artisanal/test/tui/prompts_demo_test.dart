import 'package:artisanal/artisanal.dart';
import 'package:test/test.dart';

import '../../example/tui/prompts_demo.dart' as example;

/// Backend that always reports non-terminal input so [Console] takes its
/// plain line-mode fallback even when the test runner has a TTY.
class _PipeConsoleBackend extends ConsoleBackend {
  const _PipeConsoleBackend();
}

Console _pipeConsole({
  required Iterable<String?> input,
  required StringBuffer output,
  required StringBuffer errors,
}) {
  final previousBackend = ConsoleDefaults.backend;
  ConsoleDefaults.backend = const _PipeConsoleBackend();
  addTearDown(() => ConsoleDefaults.backend = previousBackend);
  final iterator = input.iterator;
  return Console(
    interactive: true,
    renderer: StringRenderer(colorProfile: ColorProfile.ascii),
    readLine: () => iterator.moveNext() ? iterator.current : null,
    out: output.writeln,
    err: errors.writeln,
    outRaw: output.write,
    errRaw: errors.write,
  );
}

void main() {
  group('prompts demo line mode', () {
    test(
      'reads text, select, confirm, secret, number, and multi from piped lines',
      () async {
        final output = StringBuffer();
        final errors = StringBuffer();
        final console = _pipeConsole(
          input: const <String?>['', '1', 'y', 's3cr3t', '5', '0, 2'],
          output: output,
          errors: errors,
        );
        expect(console.inputIsTerminal, isFalse);

        final answers = await example.PromptsShowcase(console).run();

        expect(answers.project, 'artisanal');
        expect(answers.environment, 'production');
        expect(answers.confirmed, isTrue);
        expect(answers.registryToken, 's3cr3t');
        expect(answers.replicas, 5);
        expect(answers.features, <String>['metrics', 'backups']);

        // Plain prompts go to stderr; stdout stays machine-readable.
        final text = errors.toString();
        expect(text, contains('Project name [artisanal]:'));
        expect(text, contains('Target environment'));
        expect(text, contains('[0] staging'));
        expect(text, contains('[1] production'));
        expect(text, contains('Select an option [0]:'));
        expect(text, contains('Deploy to production? [Y/n]'));
        expect(text, contains('Registry token'));
        expect(text, contains('Replicas [3] (1-20):'));
        expect(text, contains('Features'));
        expect(text, contains('[0] metrics'));
        expect(text, contains('[2] backups'));
        expect(text, contains('Select options (comma separated) [0]:'));
        expect(text, isNot(contains('\x1b[')));
        expect(output.toString(), isNot(contains('Project name')));

        expect(answers.toJson()['registryTokenLength'], 6);
        final summary = answers.summaryLines().join('\n');
        expect(summary, contains('project: artisanal'));
        expect(summary, contains('environment: production'));
        expect(summary, contains('confirmed: true'));
        expect(summary, contains('replicas: 5'));
        expect(summary, contains('features: metrics, backups'));
        expect(summary, isNot(contains('s3cr3t')));
        console.dispose();
      },
    );

    test(
      're-prompts invalid text and number lines with plain errors',
      () async {
        final output = StringBuffer();
        final errors = StringBuffer();
        final console = _pipeConsole(
          input: const <String?>[
            '   ',
            'demo app',
            'demo',
            '0',
            'n',
            'tok',
            '21',
            '7',
            '',
          ],
          output: output,
          errors: errors,
        );

        final answers = await example.PromptsShowcase(console).run();

        expect(answers.project, 'demo');
        expect(answers.environment, 'staging');
        expect(answers.confirmed, isFalse);
        expect(answers.registryToken, 'tok');
        expect(answers.replicas, 7);
        expect(answers.features, <String>['metrics']);

        final errorText = errors.toString();
        expect(errorText, contains('Error: Project name cannot be empty'));
        expect(
          errorText,
          contains('Error: Project name cannot contain spaces'),
        );
        expect(errorText, contains('Error: Must be at most 20.'));
        expect(errors.toString(), contains('Project name [artisanal]:'));
        expect(
          errors.toString().split('Project name [artisanal]:').length - 1,
          3,
          reason: 'invalid answers re-prompt',
        );
        console.dispose();
      },
    );

    test('EOF falls back to defaults and cancels select prompts', () async {
      final output = StringBuffer();
      final errors = StringBuffer();
      final console = _pipeConsole(
        input: const <String?>[],
        output: output,
        errors: errors,
      );

      // EOF before the secret prompt: ask/select/confirm take defaults, then
      // secret aborts because it has no fallback.
      await expectLater(
        example.PromptsShowcase(console).run(),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('Password prompt cancelled'),
          ),
        ),
      );
      expect(errors.toString(), contains('Project name [artisanal]:'));
      expect(errors.toString(), contains('Deploy to staging? [Y/n]'));
      console.dispose();
    });
  });
}
