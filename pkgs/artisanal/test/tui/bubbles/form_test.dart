import 'package:artisanal/src/io/validators.dart' show Validators;
import 'package:artisanal/src/terminal/ansi.dart';
import 'package:artisanal/src/tui/bubbles/form.dart';
import 'package:artisanal/tui.dart' show Key, KeyMsg, KeyType;
import 'package:test/test.dart';

KeyMsg _key(KeyType type) => KeyMsg(Key(type));
const KeyMsg _tab = KeyMsg(Key(KeyType.tab));
const KeyMsg _shiftTab = KeyMsg(Key(KeyType.tab, shift: true));

KeyMsg _ctrlS() => KeyMsg(const Key(KeyType.runes, runes: [0x73], ctrl: true));

void _type(FormModel form, String text) {
  for (final rune in text.runes) {
    form.update(KeyMsg(Key(KeyType.runes, runes: [rune])));
  }
}

/// Runs [cmd] and returns the emitted [Msg], or null if none.
Future<Object?> _exec(Object? cmd) async {
  if (cmd == null) return null;
  final c = cmd as dynamic;
  return await (c.execute() as Future);
}

void main() {
  group('FormModel', () {
    group('construction', () {
      test('seeds defaults and focuses first field', () {
        final form = FormModel(
          title: 'Profile',
          fields: [
            const FormField(name: 'name', label: 'Name', defaultValue: 'Alice'),
            const FormField(
              name: 'bio',
              label: 'Bio',
              type: FormFieldType.textarea,
            ),
          ],
        );

        expect(form.focusedFieldName, 'name');
        expect(form.values, {'name': 'Alice', 'bio': ''});
        expect(form.inputFor('bio')!.multiline, isTrue);
        expect(form.inputFor('name')!.multiline, isFalse);
        expect(Ansi.stripAnsi(form.view()), contains('Name'));
        expect(Ansi.stripAnsi(form.view()), contains('Alice'));
        expect(Ansi.stripAnsi(form.view()), contains('Profile'));
        expect(form.init(), isNotNull); // first focus starts the cursor blink
      });

      test('rejects empty and duplicate field names', () {
        expect(
          () => FormModel(
            fields: [const FormField(name: '', label: 'Empty')],
          ),
          throwsArgumentError,
        );
        expect(
          () => FormModel(
            fields: [
              const FormField(name: 'name', label: 'One'),
              const FormField(name: 'name', label: 'Two'),
            ],
          ),
          throwsArgumentError,
        );
      });
    });

    group('tab order', () {
      test('Tab and Shift-Tab cycle through fields and wrap', () {
        final form = FormModel(
          fields: [
            const FormField(name: 'a', label: 'A'),
            const FormField(name: 'b', label: 'B'),
            const FormField(name: 'c', label: 'C'),
          ],
        );

        expect(form.focusedFieldName, 'a');
        form.update(_tab);
        expect(form.focusedFieldName, 'b');
        form.update(_tab);
        expect(form.focusedFieldName, 'c');
        form.update(_tab);
        expect(form.focusedFieldName, 'a');
        form.update(_shiftTab);
        expect(form.focusedFieldName, 'c');
        form.update(_shiftTab);
        expect(form.focusedFieldName, 'b');
      });

      test('typing updates only the focused field', () {
        final form = FormModel(
          fields: [
            const FormField(name: 'a', label: 'A'),
            const FormField(name: 'b', label: 'B'),
          ],
        );

        _type(form, 'hello');
        form.update(_tab);
        _type(form, 'world');

        expect(form.values, {'a': 'hello', 'b': 'world'});
        expect(form.focusedFieldName, 'b');
      });

      test('disabled and read-only fields are skipped in tab order', () {
        final form = FormModel(
          fields: [
            const FormField(name: 'a', label: 'A'),
            const FormField(
              name: 'disabled',
              label: 'Disabled',
              defaultValue: 'D',
              enabled: false,
            ),
            const FormField(
              name: 'readonly',
              label: 'ReadOnly',
              defaultValue: 'R',
              readOnly: true,
            ),
            const FormField(name: 'b', label: 'B'),
          ],
        );

        expect(form.focusedFieldName, 'a');
        form.update(_tab);
        expect(form.focusedFieldName, 'b');
        form.update(_tab);
        expect(form.focusedFieldName, 'a');
        form.update(_shiftTab);
        expect(form.focusedFieldName, 'b');
        expect(form.focusField('disabled'), isNull);
        expect(form.focusField('readonly'), isNull);
        expect(form.values['disabled'], 'D');
        expect(form.values['readonly'], 'R');
        expect(Ansi.stripAnsi(form.view()), contains('D'));
        expect(Ansi.stripAnsi(form.view()), contains('R'));
      });

      test('initial focus skips a leading disabled field', () {
        final form = FormModel(
          fields: [
            const FormField(name: 'a', label: 'A', enabled: false),
            const FormField(name: 'b', label: 'B'),
          ],
        );
        expect(form.focusedFieldName, 'b');
      });
    });

    group('validation', () {
      FormModel buildForm() => FormModel(
        fields: [
          FormField(
            name: 'name',
            label: 'Name',
            defaultValue: 'Alice',
            validate: Validators.required(),
          ),
          FormField(
            name: 'email',
            label: 'Email',
            validate: Validators.combine([
              Validators.required(),
              Validators.email(),
            ]),
          ),
          FormField(
            name: 'bio',
            label: 'Bio',
            validate: (value) => value.trim().isEmpty ? 'Say something' : null,
          ),
        ],
      );

      test('does not validate until submit is attempted', () {
        final form = buildForm();
        expect(form.errorFor('email'), isNull);
        expect(form.errorFor('bio'), isNull);
        form.setValue('email', 'not-an-email');
        expect(form.errorFor('email'), isNull);
        expect(Ansi.stripAnsi(form.view()), isNot(contains('Say something')));
      });

      test('invalid submit shows all errors and focuses first invalid', () {
        final form = buildForm();
        expect(form.focusedFieldName, 'name');

        form.update(_key(KeyType.enter));

        expect(form.focusedFieldName, 'email');
        expect(form.errorFor('name'), isNull);
        expect(form.errorFor('email'), 'This field is required.');
        expect(form.errorFor('bio'), 'Say something');
        final view = Ansi.stripAnsi(form.view());
        expect(view, contains('This field is required.'));
        expect(view, contains('Say something'));
      });

      test('fix-and-resubmit clears errors and emits values map', () async {
        final form = buildForm();
        form.update(_key(KeyType.enter));
        expect(form.focusedFieldName, 'email');
        expect(form.errorFor('email'), isNotNull);

        _type(form, 'alice@example.com');
        expect(form.errorFor('email'), isNull);
        expect(form.errorFor('bio'), 'Say something');

        form.update(_tab);
        expect(form.focusedFieldName, 'bio');
        _type(form, 'Engineer');
        expect(form.errorFor('bio'), isNull);
        expect(form.errors, isEmpty);
        expect(Ansi.stripAnsi(form.view()), isNot(contains('Say something')));

        final (_, cmd) = form.update(_key(KeyType.enter));
        final msg = await _exec(cmd);
        expect(msg, isA<FormSubmittedMsg>());
        expect((msg as FormSubmittedMsg).values, {
          'name': 'Alice',
          'email': 'alice@example.com',
          'bio': 'Engineer',
        });
      });

      test('error updates while correcting after failed submit', () {
        final form = FormModel(
          fields: [
            FormField(
              name: 'email',
              label: 'Email',
              validate: Validators.combine([
                Validators.required(),
                Validators.email(),
              ]),
            ),
          ],
        );
        form.update(_key(KeyType.enter));
        expect(form.errorFor('email'), 'This field is required.');
        _type(form, 'a');
        expect(form.errorFor('email'), 'Please enter a valid email address.');
        form.setValue('email', 'a@b.co');
        expect(form.errorFor('email'), isNull);
      });

      test(
        'disabled and read-only fields skip validation but keep values',
        () async {
          final form = FormModel(
            fields: [
              FormField(
                name: 'disabled',
                label: 'Disabled',
                enabled: false,
                validate: Validators.required(),
              ),
              FormField(
                name: 'readonly',
                label: 'ReadOnly',
                defaultValue: 'fixed',
                readOnly: true,
                validate: Validators.required(),
              ),
              const FormField(name: 'ok', label: 'OK', defaultValue: 'yes'),
            ],
          );

          final (_, cmd) = form.update(_key(KeyType.enter));
          final msg = await _exec(cmd);
          expect(msg, isA<FormSubmittedMsg>());
          expect((msg as FormSubmittedMsg).values, {
            'disabled': '',
            'readonly': 'fixed',
            'ok': 'yes',
          });
        },
      );
    });

    group('cancel', () {
      test('Escape emits FormCancelledMsg distinct from submit', () async {
        final form = FormModel(
          fields: [const FormField(name: 'name', label: 'Name')],
        );
        _type(form, 'Alice');

        final (_, cmd) = form.update(_key(KeyType.escape));
        final msg = await _exec(cmd);
        expect(msg, isA<FormCancelledMsg>());
        expect(msg, isNot(isA<FormSubmittedMsg>()));
        expect(form.values['name'], 'Alice');
      });
    });

    group('textarea fields', () {
      test('Enter inserts newline; Ctrl+S submits', () async {
        final form = FormModel(
          fields: [
            const FormField(
              name: 'bio',
              label: 'Bio',
              type: FormFieldType.textarea,
            ),
          ],
        );
        expect(form.inputFor('bio')!.multiline, isTrue);

        _type(form, 'hi');
        form.update(_key(KeyType.enter));
        expect(form.values['bio'], 'hi\n');

        final (_, cmd) = form.update(_ctrlS());
        final msg = await _exec(cmd);
        expect(msg, isA<FormSubmittedMsg>());
        expect((msg as FormSubmittedMsg).values['bio'], 'hi\n');
      });
    });
  });
}
