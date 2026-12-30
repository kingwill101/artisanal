import 'dart:io';

import 'package:artisanal_editor/src/settings/editor_settings.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  group('EditorSettings', () {
    test('defaults match the historical editor behavior', () {
      const settings = EditorSettings();
      expect(settings.showLineNumbers, isTrue);
      expect(settings.softWrap, isFalse);
      expect(settings.theme, 'ayu');
    });

    test('fromJson tolerates missing and wrong-typed fields', () {
      final settings = EditorSettings.fromJson({
        'showLineNumbers': false,
        'softWrap': 'yes',
        'theme': 42,
      });
      expect(settings.showLineNumbers, isFalse);
      expect(settings.softWrap, isFalse);
      expect(settings.theme, 'ayu');
    });

    test('unknown theme names fall back, known names canonicalize', () {
      expect(EditorSettings.fromJson({'theme': 'nope'}).theme, 'ayu');
      expect(
        EditorSettings.fromJson({'theme': 'DRACULA'}).theme,
        'dracula',
      );
      expect(
        EditorSettings.fromJson({'theme': 'catppuccinfrappe'}).theme,
        'catppuccinFrappe',
      );
    });

    test('round-trips through JSON and disk', () async {
      final sandbox = await Directory.systemTemp.createTemp('settings-');
      addTearDown(() async => sandbox.delete(recursive: true));
      final path = EditorSettings.pathFor(sandbox.path);
      expect(path, p.join(sandbox.path, '.artisanal', 'settings.json'));

      const written = EditorSettings(
        showLineNumbers: false,
        softWrap: true,
        theme: 'nord',
        languages: {
          'dart': EditorLanguageSettings(
            lspCommand: 'dart language-server',
            debugAdapter: 'dart debug_adapter',
            debugLaunchArguments: {
              'type': 'codelldb',
              'console': 'internalConsole',
              'stopOnEntry': false,
            },
          ),
        },
      );
      await written.save(path);
      expect(EditorSettings.load(path), written);
    });

    test('per-language overrides parse tolerantly', () {
      final settings = EditorSettings.fromJson({
        'languages': {
          'dart': {
            'lspCommand': 'my-lsp --flag',
            'debugAdapter': 42,
            'debugLaunchArguments': {'type': 'codelldb', 'retries': 2},
          },
          'rust': 'not-a-map',
          7: {'lspCommand': 'x'},
        },
      });
      expect(settings.languages['dart']?.lspCommand, 'my-lsp --flag');
      expect(settings.languages['dart']?.debugAdapter, isNull);
      expect(settings.languages['dart']?.debugLaunchArguments, {
        'type': 'codelldb',
        'retries': 2,
      });
      expect(settings.languages.containsKey('rust'), isFalse);
      expect(settings.languages.length, 1);
    });

    test('load yields defaults for missing or corrupt files', () async {
      final sandbox = await Directory.systemTemp.createTemp('settings-');
      addTearDown(() async => sandbox.delete(recursive: true));
      expect(
        EditorSettings.load(p.join(sandbox.path, 'missing.json')),
        const EditorSettings(),
      );
      final corrupt = File(p.join(sandbox.path, 'bad.json'));
      await corrupt.writeAsString('{not json');
      expect(EditorSettings.load(corrupt.path), const EditorSettings());
    });
  });
}
