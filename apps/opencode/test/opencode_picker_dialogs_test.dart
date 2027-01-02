/// Widget tests for the DialogSelect-backed picker dialogs.
library;

import 'package:artisanal/terminal.dart' show KeyType;
import 'package:artisanal_widgets/testing.dart';
import 'package:artisanal_widgets/widgets.dart' as w;
import 'package:opencode/src/opencode/models/chat_model.dart';
import 'package:opencode/src/opencode/theme.dart';
import 'package:opencode/src/opencode/widgets/model_list_dialog.dart';
import 'package:opencode/src/opencode/widgets/session_list_dialog.dart';
import 'package:opencode/src/opencode/widgets/theme_list_dialog.dart';
import 'package:test/test.dart';

WidgetTester _tester() => WidgetTester(screenWidth: 80, screenHeight: 24);

const _models = [
  ModelOption(modelName: 'gpt-4o', providerName: 'openai'),
  ModelOption(modelName: 'claude-sonnet', providerName: 'anthropic'),
  ModelOption(modelName: 'llama-3', providerName: 'meta'),
];

void main() {
  group('ModelListDialog', () {
    test(
      'enter selects the current model, arrows move, esc dismisses',
      () async {
        final tester = _tester();
        addTearDown(tester.dispose);
        ModelOption? selected;
        var dismissed = false;
        await tester.pumpWidget(
          w.ThemeScope(
            theme: openCodeTheme(),
            child: ModelListDialog(
              models: _models,
              currentModelName: 'claude-sonnet',
              onSelect: (m) => selected = m,
              onDismiss: () => dismissed = true,
            ),
          ),
        );
        expect(tester.find.text('gpt-4o'), isTrue, reason: tester.view);
        expect(tester.find.text('anthropic'), isTrue, reason: tester.view);

        tester.sendSpecialKey(KeyType.enter);
        tester.pump();
        expect(selected?.modelName, 'claude-sonnet', reason: tester.view);

        selected = null;
        tester.sendSpecialKey(KeyType.down);
        tester.sendSpecialKey(KeyType.enter);
        tester.pump();
        expect(selected?.modelName, 'llama-3', reason: tester.view);

        tester.sendSpecialKey(KeyType.escape);
        tester.pump();
        expect(dismissed, isTrue, reason: tester.view);
      },
    );

    test('search matches provider names', () async {
      final tester = _tester();
      addTearDown(tester.dispose);
      await tester.pumpWidget(
        w.ThemeScope(
          theme: openCodeTheme(),
          child: ModelListDialog(models: _models, currentModelName: ''),
        ),
      );
      tester.typeText('anthropic');
      tester.pump();
      expect(tester.find.text('claude-sonnet'), isTrue, reason: tester.view);
      expect(tester.find.text('gpt-4o'), isFalse, reason: tester.view);
    });
  });

  group('SessionListDialog', () {
    List<SessionSummary> sessions() => [
      SessionSummary(
        id: 'a',
        title: 'First session',
        lastUpdated: DateTime.now(),
      ),
      SessionSummary(
        id: 'b',
        title: 'Second session',
        lastUpdated: DateTime.now(),
        isCurrent: true,
      ),
    ];

    test('delete key reports the highlighted session', () async {
      final tester = _tester();
      addTearDown(tester.dispose);
      final deleted = <SessionSummary>[];
      await tester.pumpWidget(
        w.ThemeScope(
          theme: openCodeTheme(),
          child: SessionListDialog(sessions: sessions(), onDelete: deleted.add),
        ),
      );
      expect(tester.find.text('First session'), isTrue, reason: tester.view);
      expect(
        tester.find.textMatching(RegExp('today', caseSensitive: false)),
        isTrue,
        reason: tester.view,
      );
      expect(tester.find.text('just now'), isTrue, reason: tester.view);

      // Current session is highlighted on open.
      tester.sendSpecialKey(KeyType.delete);
      tester.pump();
      expect(deleted.map((s) => s.id), ['b'], reason: tester.view);

      tester.sendSpecialKey(KeyType.up);
      tester.sendSpecialKey(KeyType.delete);
      tester.pump();
      expect(deleted.map((s) => s.id), ['b', 'a'], reason: tester.view);
    });
  });

  group('ThemeListDialog', () {
    test('labels themes and search matches raw names', () async {
      final tester = _tester();
      addTearDown(tester.dispose);
      String? selected;
      await tester.pumpWidget(
        w.ThemeScope(
          theme: openCodeTheme(),
          child: ThemeListDialog(
            themes: const ['default', 'tokyo-night', 'dracula'],
            currentTheme: 'default',
            onSelect: (name) => selected = name,
          ),
        ),
      );
      expect(
        tester.find.text('Default (built-in)'),
        isTrue,
        reason: tester.view,
      );
      expect(tester.find.text('Tokyo Night'), isTrue, reason: tester.view);
      expect(tester.find.text('tokyo-night'), isTrue, reason: tester.view);

      tester.typeText('dracula');
      tester.pump();
      expect(tester.find.text('Dracula'), isTrue, reason: tester.view);
      expect(tester.find.text('Tokyo Night'), isFalse, reason: tester.view);

      tester.sendSpecialKey(KeyType.enter);
      tester.pump();
      expect(selected, 'dracula', reason: tester.view);
    });
  });
}
