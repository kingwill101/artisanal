import 'dart:async';
import 'dart:io';

import 'package:artisanal_editor/src/lsp/dart_language_service.dart';
import 'package:artisanal_editor/src/lsp/editor_language_service.dart';
import 'package:artisanal_editor/src/lsp/generic_language_service.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

bool _rustAnalyzerAvailable() {
  try {
    final result = Process.runSync('rust-analyzer', ['--version']);
    // A rustup proxy without the component exits 1 with this text.
    return result.exitCode == 0 &&
        !'${result.stdout}${result.stderr}'.contains('Unknown binary');
  } catch (_) {
    return false;
  }
}

bool _dartAvailable() {
  try {
    return Process.runSync('dart', ['--version']).exitCode == 0;
  } catch (_) {
    return false;
  }
}

bool _clangdAvailable() {
  try {
    return Process.runSync('clangd', ['--version']).exitCode == 0;
  } catch (_) {
    return false;
  }
}

/// End-to-end check of [GenericLanguageService] against a real
/// rust-analyzer process (skipped when it is not installed).
void main() {
  test(
    'generic service talks to a real rust-analyzer',
    () async {
      final sandbox = await Directory.systemTemp.createTemp('generic-lsp-');
      addTearDown(() async => sandbox.delete(recursive: true));
      await Directory(p.join(sandbox.path, 'src')).create();
      await File(p.join(sandbox.path, 'Cargo.toml')).writeAsString(
        '[package]\nname = "probe"\nversion = "0.1.0"\nedition = "2021"\n',
      );
      final mainPath = p.join(sandbox.path, 'src', 'main.rs');
      const source = 'fn main() {\n'
          '    let greeting = "hello";\n'
          '    println!("{}", greeting);\n'
          '}\n';
      await File(mainPath).writeAsString(source);

      final service = GenericLanguageService(
        workspaceRoot: sandbox.path,
        languageId: 'rust',
        commandParts: const ['rust-analyzer'],
      );
      addTearDown(service.dispose);
      final ready = Completer<void>();
      service.events.listen((event) {
        if (event is EditorLanguageStatus &&
            event.ready == true &&
            !ready.isCompleted) {
          ready.complete();
        }
      });
      service.openDocument(
        path: mainPath,
        languageId: 'rust',
        text: source,
      );
      await ready.future.timeout(const Duration(minutes: 2));

      // Hover the `greeting` usage; rust-analyzer needs a moment
      // to finish analysis, so poll until it answers.
      final usageOffset = source.indexOf('greeting);');
      EditorLanguageHover? hover;
      for (var attempt = 0; attempt < 60 && hover == null; attempt++) {
        hover = await service.provideHover(
          path: mainPath,
          documentText: source,
          cursorOffset: usageOffset + 1,
        );
        if (hover == null) {
          await Future<void>.delayed(const Duration(seconds: 1));
        }
      }
      expect(hover, isNotNull, reason: 'rust-analyzer should answer hover');
      expect(hover!.contents, contains('greeting'));

      EditorLanguageLocation? definition;
      for (var attempt = 0; attempt < 60 && definition == null; attempt++) {
        definition = await service.provideDefinition(
          path: mainPath,
          documentText: source,
          cursorOffset: usageOffset + 1,
        );
        if (definition == null) {
          await Future<void>.delayed(const Duration(seconds: 1));
        }
      }
      expect(definition, isNotNull);
      expect(
        File(definition!.path).resolveSymbolicLinksSync(),
        File(mainPath).resolveSymbolicLinksSync(),
      );
      expect(definition.line, 1);
    },
    skip: _rustAnalyzerAvailable() ? false : 'rust-analyzer not installed',
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'generic service talks to a real clangd',
    () async {
      final sandbox = await Directory.systemTemp.createTemp('generic-clangd-');
      addTearDown(() async => sandbox.delete(recursive: true));
      final mainPath = p.join(sandbox.path, 'main.cpp');
      const source = 'int main() {\n'
          '  int greeting = 42;\n'
          '  return greeting;\n'
          '}\n';
      await File(mainPath).writeAsString(source);

      final service = GenericLanguageService(
        workspaceRoot: sandbox.path,
        languageId: 'cpp',
        commandParts: const ['clangd'],
      );
      addTearDown(service.dispose);
      final ready = Completer<void>();
      service.events.listen((event) {
        if (event is EditorLanguageStatus &&
            event.ready == true &&
            !ready.isCompleted) {
          ready.complete();
        }
      });
      service.openDocument(
        path: mainPath,
        languageId: 'cpp',
        text: source,
      );
      await ready.future.timeout(const Duration(minutes: 2));

      final usageOffset = source.indexOf('greeting;');
      EditorLanguageHover? hover;
      for (var attempt = 0; attempt < 60 && hover == null; attempt++) {
        hover = await service.provideHover(
          path: mainPath,
          documentText: source,
          cursorOffset: usageOffset + 1,
        );
        if (hover == null) {
          await Future<void>.delayed(const Duration(seconds: 1));
        }
      }
      expect(hover, isNotNull, reason: 'clangd should answer hover');
      expect(hover!.contents, contains('greeting'));

      final definition = await service.provideDefinition(
        path: mainPath,
        documentText: source,
        cursorOffset: usageOffset + 1,
      );
      expect(definition, isNotNull);
      expect(
        File(definition!.path).resolveSymbolicLinksSync(),
        File(mainPath).resolveSymbolicLinksSync(),
      );
      expect(definition.line, 1);
    },
    skip: _clangdAvailable() ? false : 'clangd not installed',
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'dart service answers call hierarchy from the real server',
    () async {
      final sandbox = await Directory.systemTemp.createTemp('dart-hier-');
      addTearDown(() async => sandbox.delete(recursive: true));
      await File(p.join(sandbox.path, 'pubspec.yaml')).writeAsString(
        'name: probe\nenvironment:\n  sdk: ^3.0.0\n',
      );
      final mainPath = p.join(sandbox.path, 'main.dart');
      const source =
          'int helper(int x) => x + 1;\n'
          'void main() {\n'
          '  print(helper(41));\n'
          '}\n';
      await File(mainPath).writeAsString(source);

      final service = DartLanguageService(workspaceRoot: sandbox.path);
      addTearDown(service.dispose);
      final ready = Completer<void>();
      service.events.listen((event) {
        if (event is EditorLanguageStatus &&
            event.ready == true &&
            !ready.isCompleted) {
          ready.complete();
        }
      });
      service.openDocument(
        path: mainPath,
        languageId: 'dart',
        text: source,
      );
      await ready.future.timeout(const Duration(minutes: 2));

      // Poll until analysis settles and hierarchy answers.
      List<EditorCallHierarchyItem> incoming = const [];
      final helperOffset = source.indexOf('helper');
      for (var attempt = 0; attempt < 60 && incoming.isEmpty; attempt++) {
        incoming = await service.provideCallHierarchy(
          path: mainPath,
          documentText: source,
          cursorOffset: helperOffset,
          direction: EditorCallHierarchyDirection.incoming,
        );
        if (incoming.isEmpty) {
          await Future<void>.delayed(const Duration(seconds: 1));
        }
      }
      expect(incoming, hasLength(1), reason: 'helper should have a hierarchy');
      expect(incoming.single.name, 'helper');
      expect(incoming.single.location.line, 0);
      expect(incoming.single.children.map((c) => c.name), ['main']);

      final outgoing = await service.provideCallHierarchy(
        path: mainPath,
        documentText: source,
        cursorOffset: source.indexOf('main()'),
        direction: EditorCallHierarchyDirection.outgoing,
      );
      expect(outgoing.single.name, 'main');
      expect(
        outgoing.single.children.map((c) => c.name),
        containsAll(['print', 'helper']),
      );
    },
    skip: _dartAvailable() ? false : 'dart not installed',
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
