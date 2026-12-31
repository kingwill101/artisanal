import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

import '../../example/tui/assistant_demo.dart' as example;

const Duration _streamInterval = example.AssistantSession.defaultStreamInterval;

KeyMsg _charKey(String char) {
  if (char == ' ') return const KeyMsg(Key(KeyType.space));
  return KeyMsg(Key(KeyType.runes, runes: char.runes.toList()));
}

KeyMsg _enterKey() => const KeyMsg(Key(KeyType.enter));

KeyMsg _ctrlCKey() =>
    const KeyMsg(Key(KeyType.runes, runes: <int>[0x63], ctrl: true));

void _drainTurn(
  example.AssistantSession session, {
  Duration delta = _streamInterval,
}) {
  var guard = 0;
  while (session.isTurnActive) {
    if (guard++ > 2000) fail('Stream did not finish');
    session.advance(delta);
  }
}

void main() {
  group('assistant retrieval', () {
    test('ranking prefers exact title, then keyword, then body', () {
      const corpus = <example.DocEntry>[
        example.DocEntry(
          id: 'title-exact',
          title: 'Replay',
          keywords: <String>[],
          body: 'unrelated body text',
        ),
        example.DocEntry(
          id: 'title-token',
          title: 'Replay Engine',
          keywords: <String>[],
          body: 'unrelated body text',
        ),
        example.DocEntry(
          id: 'keyword',
          title: 'Unrelated Guide',
          keywords: <String>['replay'],
          body: 'unrelated body text',
        ),
        example.DocEntry(
          id: 'body',
          title: 'Misc Notes',
          keywords: <String>[],
          body: 'replay replay replay',
        ),
      ];
      final retriever = example.KeywordRetriever(corpus: corpus);
      final matches = retriever.search('replay', limit: 10);
      expect(matches.map((m) => m.doc.id).toList(), <String>[
        'title-exact',
        'title-token',
        'keyword',
        'body',
      ]);
      expect(matches[0].score, greaterThan(matches[1].score));
      expect(matches[1].score, greaterThan(matches[2].score));
      expect(matches[2].score, greaterThan(matches[3].score));
      expect(
        matches[2].score,
        greaterThanOrEqualTo(example.KeywordRetriever.keywordTokenScore),
      );
      expect(
        matches[3].score,
        lessThan(example.KeywordRetriever.keywordTokenScore),
      );
      expect(matches.first.matchedTokens, contains('replay'));
    });

    test('embedded corpus ranks domain queries deterministically', () {
      final retriever = example.KeywordRetriever();
      final rendererMatches = retriever.search(
        'How does the renderer diff the cell buffer?',
      );
      expect(rendererMatches.first.doc.id, 'concepts/renderer');
      expect(rendererMatches.map((m) => m.doc.id), contains('components/uv'));
      final tuiMatches = retriever.search(
        'How do I build a TUI with Program, Model, and Cmd?',
      );
      expect(tuiMatches.first.doc.id, 'guides/tui');

      final repeat = example.KeywordRetriever().search(
        'How does the renderer diff the cell buffer?',
      );
      expect(
        repeat.map((m) => m.toJson()).toList(),
        rendererMatches.map((m) => m.toJson()).toList(),
      );
      expect(example.embeddedDocs.length, inInclusiveRange(18, 22));
      expect(retriever.search('how do i the a'), isEmpty);
      expect(retriever.search('renderer', limit: 1), hasLength(1));
    });
  });

  group('assistant answers', () {
    test('matched answer includes citations and ranked doc ids', () {
      final assistant = example.DocsAssistant();
      final answer = assistant.answer(
        'How do I build a TUI with Program, Model, and Cmd?',
      );
      expect(answer.isNoMatch, isFalse);
      expect(answer.nearestTopicIds, isEmpty);
      expect(answer.citations, isNotEmpty);
      expect(answer.citations.first, 'guides/tui');
      expect(answer.matches.first.doc.id, 'guides/tui');
      expect(answer.text, contains('Based on the embedded docs corpus'));
      for (final id in answer.citations) {
        expect(answer.text, contains('[$id]'));
      }
      expect(answer.text, contains('Sources: ${answer.citations.join(', ')}'));
    });

    test('follow-up suggestions get contiguous keys', () {
      final assistant = example.DocsAssistant();
      expect(assistant.starterSuggestions, hasLength(3));
      expect(assistant.starterSuggestions.map((s) => s.key).toList(), <String>[
        '1',
        '2',
        '3',
      ]);
      const question = 'How does the renderer diff the cell buffer?';
      final answer = assistant.answer(question);
      final suggestions = assistant.suggestionsFor(
        answer,
        askedQuestion: question,
      );
      expect(suggestions, isNotEmpty);
      expect(
        suggestions.length,
        lessThanOrEqualTo(example.DocsAssistant.maxFollowUps),
      );
      expect(suggestions.map((s) => s.key).toList(), <String>[
        for (var i = 0; i < suggestions.length; i++) '${i + 1}',
      ]);
      final questions = suggestions.map((s) => s.question).toList();
      expect(questions, isNot(contains(question)));
      expect(questions, contains('How does Terminal Graphics work?'));
    });

    test('unknown questions return an honest no-match with nearest topics', () {
      final assistant = example.DocsAssistant();
      final answer = assistant.answer(
        'What is the recipe for quantum sourdough bread?',
      );
      expect(answer.isNoMatch, isTrue);
      expect(answer.citations, isEmpty);
      expect(answer.matches, isEmpty);
      expect(answer.nearestTopicIds, isNotEmpty);
      expect(answer.nearestTopicIds.length, lessThanOrEqualTo(3));
      expect(
        answer.text,
        contains('No matching doc found in the embedded 20-doc corpus'),
      );
      expect(answer.text, contains('Nearest topics:'));
      expect(answer.text, contains('no LLM, no web lookup'));
      for (final id in answer.nearestTopicIds) {
        expect(answer.text, contains('[$id]'));
      }
    });

    test('weak body-only matches do not become cited answers', () {
      final assistant = example.DocsAssistant(
        corpus: const <example.DocEntry>[
          example.DocEntry(
            id: 'weak',
            title: 'Misc Notes',
            keywords: <String>[],
            body: 'demo demo',
          ),
          example.DocEntry(
            id: 'strong',
            title: 'Replay Guide',
            keywords: <String>['replay'],
            body: 'replay steps',
          ),
        ],
        starterQuestions: const <String>['What about replay?'],
      );
      final weak = assistant.answer('demo');
      expect(weak.isNoMatch, isTrue);
      expect(weak.citations, isEmpty);
      expect(weak.nearestTopicIds, contains('weak'));
      expect(weak.text, contains('[weak] Misc Notes'));

      final strong = assistant.answer('replay');
      expect(strong.isNoMatch, isFalse);
      expect(strong.citations, <String>['strong']);
    });
  });

  group('assistant headless session', () {
    test('input editing reuses TextEditingBehavior and enter submits', () {
      final session = example.AssistantSession();
      expect(session.entries.single.kind, example.AssistantEntryKind.system);
      expect(session.suggestions, hasLength(3));
      for (final char in 'helo'.split('')) {
        expect(session.handleKey(_charKey(char)), isEmpty);
      }
      expect(session.inputText, 'helo');

      session.handleKey(const KeyMsg(Key(KeyType.left)));
      session.handleKey(_charKey('l'));
      expect(session.inputText, 'hello');

      session.handleKey(const KeyMsg(Key(KeyType.right)));
      session.handleKey(const KeyMsg(Key(KeyType.backspace)));
      expect(session.inputText, 'hell');
      session.handleKey(_charKey('o'));
      expect(session.inputText, 'hello');

      expect(session.handlePaste(' world'), isEmpty);
      expect(session.inputText, 'hello world');
      expect(session.inputCursor, 'hello world'.length);

      expect(session.handleKey(_enterKey()), isEmpty);
      expect(session.inputText, isEmpty);
      expect(session.entries.last.kind, example.AssistantEntryKind.user);
      expect(session.entries.last.text, 'hello world');
      expect(session.isTurnActive, isTrue);
      expect(session.isStreaming, isFalse);

      expect(session.handleKey(_ctrlCKey()), <Matcher>[
        isA<example.AssistantQuitEffect>(),
      ]);
    });

    test(
      'suggestion chip keys ask questions and digits edit non-empty input',
      () {
        final editing = example.AssistantSession();
        editing.handlePaste('a');
        editing.handleKey(_charKey('1'));
        expect(editing.inputText, 'a1');
        expect(editing.entries, hasLength(1));

        final session = example.AssistantSession();
        final first = session.suggestions.first;
        expect(first.key, '1');
        expect(session.handleKey(_charKey('1')), isEmpty);
        expect(session.inputText, isEmpty);
        expect(session.entries.last.kind, example.AssistantEntryKind.user);
        expect(session.entries.last.text, first.question);
        expect(session.isTurnActive, isTrue);
        _drainTurn(session);
        expect(session.entries.last.kind, example.AssistantEntryKind.assistant);
        expect(session.entries.last.citations, isNotEmpty);
        expect(session.suggestions, isNotEmpty);

        final next = session.suggestions.first;
        expect(session.handleKey(_charKey(next.key)), isEmpty);
        expect(session.entries.last.kind, example.AssistantEntryKind.user);
        expect(session.entries.last.text, next.question);
      },
    );

    test('tick-driven streaming is deterministic and interval-gated', () {
      const question = 'How does the renderer diff the cell buffer?';
      final a = example.AssistantSession();
      final b = example.AssistantSession();
      for (final session in <example.AssistantSession>[a, b]) {
        session.handlePaste(question);
        session.handleKey(_enterKey());
      }
      expect(a.isTurnActive, isTrue);
      expect(a.isStreaming, isFalse);
      expect(
        a.entries.where((e) => e.kind == example.AssistantEntryKind.assistant),
        isEmpty,
      );

      a.advance(const Duration(milliseconds: 39));
      b.advance(const Duration(milliseconds: 39));
      expect(
        a.entries.where((e) => e.kind == example.AssistantEntryKind.assistant),
        isEmpty,
      );

      a.advance(const Duration(milliseconds: 1));
      b.advance(const Duration(milliseconds: 1));
      expect(a.entries.last.kind, example.AssistantEntryKind.assistant);
      expect(a.isStreaming, isTrue);
      expect(a.entries.last.text, isNotEmpty);
      expect(a.entries.last.citations, isNotEmpty);
      expect(a.entries.last.citations.first, 'concepts/renderer');
      expect(
        a.entries.map((e) => e.toJson()).toList(),
        b.entries.map((e) => e.toJson()).toList(),
      );

      var guard = 0;
      while (a.isTurnActive) {
        if (guard++ > 2000) fail('Stream did not finish');
        a.advance(_streamInterval);
        b.advance(_streamInterval);
        expect(
          a.entries.map((e) => e.toJson()).toList(),
          b.entries.map((e) => e.toJson()).toList(),
        );
      }
      expect(a.isStreaming, isFalse);
      expect(a.entries.last.text, contains('[concepts/renderer]'));
      expect(a.entries.last.text, contains('Sources:'));

      // One large delta consumes multiple chunks deterministically.
      final c = example.AssistantSession();
      c.handlePaste(question);
      c.handleKey(_enterKey());
      c.advance(_streamInterval * 3);
      final d = example.AssistantSession();
      d.handlePaste(question);
      d.handleKey(_enterKey());
      d.advance(_streamInterval);
      d.advance(_streamInterval);
      d.advance(_streamInterval);
      expect(
        c.entries.map((e) => e.toJson()).toList(),
        d.entries.map((e) => e.toJson()).toList(),
      );
      expect(c.isStreaming, isTrue);

      final before = c.entries.map((e) => e.toJson()).toList();
      c.advance(const Duration(milliseconds: -10));
      expect(c.entries.map((e) => e.toJson()).toList(), before);
    });

    test('unknown question streams honest no-match with empty citations', () {
      final session = example.AssistantSession();
      session.handlePaste('What is the recipe for quantum sourdough bread?');
      session.handleKey(_enterKey());
      _drainTurn(session);
      final entry = session.entries.last;
      expect(entry.kind, example.AssistantEntryKind.assistant);
      expect(entry.isNoMatch, isTrue);
      expect(entry.citations, isEmpty);
      expect(entry.text, contains('No matching doc found'));
      expect(entry.text, contains('Nearest topics:'));
      expect(session.suggestions, isNotEmpty);
      expect(session.renderView(), contains('No matching doc found'));
    });

    test('FrameTickMsg advances streaming through the TEA wrapper', () {
      final model = example.AssistantDemoModel();
      final (_, keyCmd) = model.update(_charKey('1'));
      expect(keyCmd, isNull);
      expect(model.session.isTurnActive, isTrue);

      final (_, firstCmd) = model.update(
        FrameTickMsg(
          time: DateTime.utc(2026, 1, 1),
          frameNumber: 1,
          delta: const Duration(milliseconds: 39),
        ),
      );
      expect(firstCmd, isNull);
      expect(
        model.session.entries.where(
          (e) => e.kind == example.AssistantEntryKind.assistant,
        ),
        isEmpty,
      );

      final (_, secondCmd) = model.update(
        FrameTickMsg(
          time: DateTime.utc(2026, 1, 1),
          frameNumber: 2,
          delta: const Duration(milliseconds: 1),
        ),
      );
      expect(secondCmd, isNull);
      expect(
        model.session.entries.last.kind,
        example.AssistantEntryKind.assistant,
      );
      expect(model.session.isStreaming, isTrue);

      final (_, quitCmd) = model.update(_ctrlCKey());
      expect(quitCmd, isNotNull);
    });
  });

  group('assistant view and render', () {
    test(
      'render smoke shows transcript, citations, chips, and streaming cursor',
      () async {
        final model = example.AssistantDemoModel();
        model.update(_charKey('1'));
        expect(model.view(), contains('assistant is streaming…'));

        model.update(
          FrameTickMsg(
            time: DateTime.utc(2026, 1, 1),
            frameNumber: 1,
            delta: _streamInterval,
          ),
        );
        final streamingView = model.view();
        expect(streamingView, contains('assistant> '));
        expect(streamingView, contains('▌'));
        final streamingScreen = await _render(streamingView);
        expect(streamingScreen, contains('Artisanal Docs Assistant'));
        expect(streamingScreen, contains('▌'));

        var frame = 1;
        while (model.session.isTurnActive) {
          if (frame++ > 2000) fail('Stream did not finish');
          model.update(
            FrameTickMsg(
              time: DateTime.utc(2026, 1, 1),
              frameNumber: frame,
              delta: _streamInterval,
            ),
          );
        }
        final view = model.view();
        expect(view, contains('Artisanal Docs Assistant'));
        expect(
          view,
          contains('you> How do I build a TUI with Program, Model, and Cmd?'),
        );
        expect(view, contains('assistant> '));
        expect(view, contains('[guides/tui]'));
        expect(view, contains('Sources:'));
        expect(view, contains('Ask next:'));
        expect(view, contains('[1]'));
        expect(
          view,
          contains('enter send | 1-3 suggestion chips | ctrl+c quit'),
        );
        expect(view, contains('> '));

        final screen = await _render(view);
        expect(screen, contains('Artisanal Docs Assistant'));
        expect(screen, contains('you> '));
        expect(screen, contains('[guides/tui]'));
        expect(screen, contains('Sources:'));
        expect(screen, contains('[1]'));
      },
    );
  });
}

Future<String> _render(Object view) async {
  final terminal = StringTerminal(terminalWidth: 100, terminalHeight: 40);
  final renderer = UltravioletTuiRenderer(
    terminal: terminal,
    options: const TuiRendererOptions(altScreen: false),
  );
  renderer.render(view);
  await renderer.flush();
  final screen = renderer.screenBuffer!;
  final lines = <String>[];
  for (var y = 0; y < screen.height(); y++) {
    final line = StringBuffer();
    for (var x = 0; x < screen.width(); x++) {
      line.write(screen.cellAt(x, y)?.content ?? ' ');
    }
    lines.add(line.toString());
  }
  renderer.dispose();
  return lines.join('\n');
}
