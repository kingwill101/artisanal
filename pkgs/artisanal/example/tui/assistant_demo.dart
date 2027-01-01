import 'package:artisanal/style.dart';
import 'package:artisanal/tui.dart';

/// Docs assistant chat demo built on the Artisanal TEA runtime.
///
/// Run with:
///
/// ```sh
/// dart run example/tui/assistant_demo.dart
/// ```
///
/// The demo answers questions from a small, self-contained embedded corpus of
/// documentation pages (`id` / `title` / `keywords` / `body`). Retrieval is
/// deterministic keyword scoring — no network, no LLM, no embeddings, and no
/// reads of the repository's `docs/` tree at runtime, so the example keeps
/// working when packaged.
///
/// Flow:
/// - Press `1`-`3` while the input is empty and idle to ask a suggestion chip
///   (the starter chips are scripted demo questions showing retrieval and
///   citations).
/// - Or type any free-form question and press `enter`.
/// - Answers stream one token per tick, cite the matched doc ids in brackets,
///   and refresh the follow-up suggestion chips when streaming completes.
/// - Unknown questions produce an honest no-match response with the nearest
///   embedded topics instead of inventing an answer.
/// - `ctrl+c`: quit.
/// - Printable keys, arrows, home/end, backspace/delete, and word/line editing
///   shortcuts are delegated to [TextEditingBehavior] for the input line.
///
/// [AssistantSession] is the headless state machine (transcript, retrieval,
/// input editing, streaming); [AssistantDemoModel] is the thin TEA host.
Future<void> main() async {
  final model = AssistantDemoModel();
  final program = Program<AssistantDemoModel>(model, options: [.fullScreen()]);
  await program.run();
}

// ---------------------------------------------------------------------------
// Embedded mini docs corpus
// ---------------------------------------------------------------------------

/// One embedded documentation page shaped like a docs-catalog entry.
final class DocEntry {
  const DocEntry({
    required this.id,
    required this.title,
    required this.keywords,
    required this.body,
  });

  /// Stable docs-style identifier used in citations (for example `guides/tui`).
  final String id;

  /// Page title.
  final String title;

  /// Retrieval keywords associated with the page.
  final List<String> keywords;

  /// Short plain-text page body used for snippets and body scoring.
  final String body;
}

/// The embedded mini corpus (~20 docs pages). It is intentionally small and
/// self-contained: the demo never reads the repository's `docs/` directory.
const List<DocEntry> embeddedDocs = <DocEntry>[
  DocEntry(
    id: 'concepts/architecture',
    title: 'Workspace Architecture',
    keywords: <String>[
      'architecture',
      'workspace',
      'packages',
      'boundaries',
      'layers',
    ],
    body:
        'Artisanal is a Dart workspace split into ultraviolet, artisanal, '
        'artisanal_widgets, artisanal_test, and app shells. Keep renderer '
        'internals in ultraviolet and widget APIs in artisanal_widgets.',
  ),
  DocEntry(
    id: 'concepts/renderer',
    title: 'Renderer Pipeline',
    keywords: <String>[
      'renderer',
      'diff',
      'cell buffer',
      'frames',
      'sync output',
    ],
    body:
        'The ultraviolet renderer keeps a cell buffer, diffs each frame '
        'against the previous screen, and emits minimal synchronized updates.',
  ),
  DocEntry(
    id: 'guides/tui',
    title: 'TUI Runtime and Program',
    keywords: <String>[
      'tui',
      'program',
      'model',
      'update',
      'view',
      'cmd',
      'tea',
      'elm',
    ],
    body:
        'A TUI app implements Model with init, update, and view. Messages drive '
        'update, commands perform effects, and Program runs the event loop.',
  ),
  DocEntry(
    id: 'components/style',
    title: 'Style System',
    keywords: <String>[
      'style',
      'color',
      'border',
      'padding',
      'margin',
      'theme',
      'lipgloss',
    ],
    body:
        'Style is an immutable fluent builder for foreground and background '
        'colors, borders, padding, margins, and theme-aware rendering.',
  ),
  DocEntry(
    id: 'components/bubbles',
    title: 'Bubbles Widgets',
    keywords: <String>[
      'bubbles',
      'textinput',
      'textarea',
      'list',
      'table',
      'viewport',
      'spinner',
      'progress',
    ],
    body:
        'Bubbles provides reusable TEA components including text inputs, lists, '
        'tables, viewports, spinners, progress bars, and prompts.',
  ),
  DocEntry(
    id: 'components/markdown',
    title: 'Markdown Rendering',
    keywords: <String>[
      'markdown',
      'glamour',
      'headings',
      'code fences',
      'syntax highlighting',
      'ansi',
    ],
    body:
        'Markdown rendering converts headings, lists, code fences, and inline '
        'formatting into ANSI-styled terminal output through the glamour bridge.',
  ),
  DocEntry(
    id: 'components/charting',
    title: 'Charting Primitives',
    keywords: <String>[
      'chart',
      'charts',
      'sparkline',
      'line',
      'ribbon',
      'histogram',
      'heatmap',
      'pie',
    ],
    body:
        'Charting offers sparklines, line charts, ribbons, histograms, '
        'heatmaps, and pie charts for terminal dashboards.',
  ),
  DocEntry(
    id: 'behaviors/replay',
    title: 'Replay and Macros',
    keywords: <String>[
      'replay',
      'macro',
      'deterministic',
      'trace',
      'scripted input',
      'testing',
    ],
    body:
        'ProgramReplay scripts and streams messages for deterministic tests, '
        'while TuiTrace records structured events and render feeds for debugging.',
  ),
  DocEntry(
    id: 'behaviors/inline_tui',
    title: 'Inline Terminal UI',
    keywords: <String>[
      'inline',
      'scrollback',
      'screenmode',
      'prompt',
      'anchored',
      'fixed viewport',
      'tui',
    ],
    body:
        'Inline screen modes render above the cursor while preserving terminal '
        'scrollback, with anchored top or bottom layouts and fixed viewport '
        'rectangles.',
  ),
  DocEntry(
    id: 'behaviors/animation',
    title: 'Animation and Frame Timing',
    keywords: <String>[
      'animation',
      'frame',
      'tick',
      'fps',
      'easing',
      'harmonica',
      'spinner',
    ],
    body:
        'Frame ticks and the harmonica easing helpers drive spinners, '
        'transitions, and timed animations at a configurable frame rate.',
  ),
  DocEntry(
    id: 'components/terminal',
    title: 'Terminal Abstraction',
    keywords: <String>[
      'terminal',
      'stdio',
      'stringterminal',
      'backend',
      'host',
      'pty',
      'input',
    ],
    body:
        'Terminal abstracts input and output so apps can run on stdio, '
        'StringTerminal in tests, PTY backends, or socket hosts.',
  ),
  DocEntry(
    id: 'components/uv',
    title: 'Ultraviolet Renderer',
    keywords: <String>[
      'ultraviolet',
      'uv',
      'cells',
      'diff',
      'images',
      'kitty',
      'sixel',
      'iterm2',
    ],
    body:
        'Ultraviolet owns the cell-buffer renderer, diffing, terminal '
        'capabilities, and image protocols such as Kitty, iTerm2, Sixel, and '
        'half-block.',
  ),
  DocEntry(
    id: 'guides/testing',
    title: 'Testing Terminal Apps',
    keywords: <String>[
      'testing',
      'test',
      'pty',
      'golden',
      'harness',
      'trace',
      'deterministic',
    ],
    body:
        'Terminal tests inject input and output streams, use StringTerminal or '
        'PTY sessions, capture cells as goldens, and replay scripted message '
        'traces.',
  ),
  DocEntry(
    id: 'guides/widgets',
    title: 'Widget Framework',
    keywords: <String>[
      'widget',
      'widgets',
      'element',
      'state',
      'layout',
      'gestures',
      'navigation',
    ],
    body:
        'The artisanal_widgets package provides a Flutter-inspired Widget and '
        'Element tree with State objects, layout, gestures, scroll, and '
        'navigation.',
  ),
  DocEntry(
    id: 'components/io_components',
    title: 'Console and Prompts',
    keywords: <String>[
      'console',
      'prompt',
      'prompts',
      'task',
      'table',
      'cli',
      'select',
      'confirm',
    ],
    body:
        'High-level Console APIs render styled CLI output, tasks, tables, and '
        'interactive prompts such as text, select, confirm, and multiselect.',
  ),
  DocEntry(
    id: 'components/editors/fundamentals',
    title: 'Editor Core Fundamentals',
    keywords: <String>[
      'editor',
      'cursor',
      'undo',
      'redo',
      'selection',
      'extmark',
      'document',
    ],
    body:
        'Editor core provides text documents, undo and redo history, extmarks, '
        'syntax tokens, selections, and decorations for terminal editors.',
  ),
  DocEntry(
    id: 'reference/unicode',
    title: 'Unicode and Graphemes',
    keywords: <String>[
      'unicode',
      'grapheme',
      'graphemes',
      'width',
      'emoji',
      'cluster',
    ],
    body:
        'Unicode helpers segment grapheme clusters, measure display width for '
        'wide characters and emoji, and keep cell alignment accurate.',
  ),
  DocEntry(
    id: 'components/terminal_graphics',
    title: 'Terminal Graphics',
    keywords: <String>[
      'graphics',
      'image',
      'images',
      'kitty',
      'iterm2',
      'sixel',
      'half-block',
      'protocol',
    ],
    body:
        'Terminal graphics protocols detect and render images using Kitty '
        'graphics, iTerm2 inline images, Sixel, or half-block fallbacks.',
  ),
  DocEntry(
    id: 'components/args',
    title: 'Command Runner',
    keywords: <String>[
      'args',
      'command',
      'commands',
      'runner',
      'namespace',
      'options',
      'completion',
    ],
    body:
        'CommandRunner provides Symfony-style commands with namespaces, typed '
        'options and arguments, and automatic shell completion.',
  ),
  DocEntry(
    id: 'reference/program_status',
    title: 'Program Status and Degradation',
    keywords: <String>[
      'status',
      'startup',
      'benchmark',
      'degradation',
      'capabilities',
      'probe',
    ],
    body:
        'Program status probes terminal capabilities, reports degradation, and '
        'exposes startup benchmarks for diagnostics.',
  ),
];

/// Scripted demo questions shown as starter suggestion chips. They exercise
/// retrieval, citation, and deterministic streaming on the embedded corpus.
const List<String> demoQuestions = <String>[
  'How do I build a TUI with Program, Model, and Cmd?',
  'How does the renderer diff the cell buffer?',
  'How do I test a terminal app deterministically?',
];

// ---------------------------------------------------------------------------
// Deterministic keyword retrieval
// ---------------------------------------------------------------------------

/// One scored corpus match.
final class DocMatch {
  const DocMatch({
    required this.doc,
    required this.score,
    required this.matchedTokens,
  });

  /// Matched corpus entry.
  final DocEntry doc;

  /// Deterministic keyword score (higher is better).
  final int score;

  /// Query tokens that matched title, keywords, or body.
  final List<String> matchedTokens;

  /// JSON-safe test/snapshot representation.
  Map<String, Object?> toJson() => <String, Object?>{
    'id': doc.id,
    'score': score,
    'matchedTokens': matchedTokens,
  };
}

/// Retrieval seam: returns ranked corpus entries for a question. The default
/// [KeywordRetriever] is deterministic; a real embedding/LLM retriever could
/// be substituted without touching the session or TEA host.
abstract interface class DocRetriever {
  /// Returns up to [limit] ranked matches for [query].
  List<DocMatch> search(String query, {int limit});
}

/// Deterministic keyword scoring over [corpus].
///
/// Scoring tiers (per query token): title token +20, keyword token +8, and
/// body occurrences +1 each (capped at 3). An exact title match adds a +100
/// bonus, a multi-token title phrase adds +30, and matching every token of a
/// multi-token query adds +10. Ties break by title then id, so results are
/// stable across runs.
final class KeywordRetriever implements DocRetriever {
  KeywordRetriever({List<DocEntry>? corpus, Set<String>? stopwords})
    : corpus = List<DocEntry>.unmodifiable(corpus ?? embeddedDocs),
      stopwords = Set<String>.unmodifiable(stopwords ?? defaultStopwords);

  /// Default number of matches returned when [search] omits [limit].
  static const int defaultLimit = 3;

  /// Bonus for a normalized query that equals the normalized title.
  static const int exactTitleBonus = 100;

  /// Bonus for a multi-token query phrase found in the title.
  static const int titlePhraseBonus = 30;

  /// Score added per query token found in the title.
  static const int titleTokenScore = 20;

  /// Score added per query token found in the keywords.
  static const int keywordTokenScore = 8;

  /// Score added per body occurrence of a query token.
  static const int bodyTokenScore = 1;

  /// Maximum body occurrences counted per query token.
  static const int bodyOccurrenceCap = 3;

  /// Bonus when every query token matches somewhere in the entry.
  static const int allTokensBonus = 10;

  /// Common interrogatives and function words ignored during tokenization.
  static const Set<String> defaultStopwords = <String>{
    'a',
    'about',
    'am',
    'an',
    'and',
    'are',
    'as',
    'at',
    'be',
    'by',
    'can',
    'could',
    'did',
    'do',
    'does',
    'for',
    'from',
    'how',
    'i',
    'if',
    'in',
    'is',
    'it',
    'me',
    'my',
    'of',
    'on',
    'or',
    'please',
    'should',
    'that',
    'the',
    'their',
    'there',
    'then',
    'this',
    'to',
    'was',
    'we',
    'were',
    'what',
    'when',
    'where',
    'which',
    'who',
    'why',
    'with',
    'would',
    'you',
    'your',
  };

  /// Searchable corpus.
  final List<DocEntry> corpus;

  /// Stopwords ignored by [tokenize].
  final Set<String> stopwords;

  /// Lowercased, deduplicated, stopword-filtered tokens for [text].
  List<String> tokenize(String text) {
    final lower = text.toLowerCase();
    final seen = <String>{};
    final tokens = <String>[];
    for (final match in RegExp(r'[a-z0-9_]+').allMatches(lower)) {
      final token = match.group(0)!;
      if (token.length < 2 || stopwords.contains(token)) continue;
      if (seen.add(token)) tokens.add(token);
    }
    return tokens;
  }

  @override
  List<DocMatch> search(String query, {int limit = defaultLimit}) {
    if (limit <= 0) return const <DocMatch>[];
    final normalizedQuery = _normalizePhrase(query);
    final tokens = tokenize(query);
    if (tokens.isEmpty) return const <DocMatch>[];
    final scored = <DocMatch>[];
    for (final doc in corpus) {
      final lowerTitle = _normalizePhrase(doc.title);
      final lowerKeywords = <String>[
        for (final keyword in doc.keywords) keyword.toLowerCase(),
      ];
      final lowerBody = doc.body.toLowerCase();
      var score = 0;
      final matched = <String>[];
      if (lowerTitle == normalizedQuery) {
        score += exactTitleBonus;
      } else if (tokens.length > 1 && lowerTitle.contains(normalizedQuery)) {
        score += titlePhraseBonus;
      }
      for (final token in tokens) {
        var tokenMatched = false;
        if (lowerTitle.contains(token)) {
          score += titleTokenScore;
          tokenMatched = true;
        }
        if (lowerKeywords.any((keyword) => keyword.contains(token))) {
          score += keywordTokenScore;
          tokenMatched = true;
        }
        final occurrences = _countOccurrences(
          lowerBody,
          token,
          cap: bodyOccurrenceCap,
        );
        if (occurrences > 0) {
          score += occurrences * bodyTokenScore;
          tokenMatched = true;
        }
        if (tokenMatched) matched.add(token);
      }
      if (matched.isEmpty) continue;
      if (tokens.length > 1 && matched.length == tokens.length) {
        score += allTokensBonus;
      }
      scored.add(
        DocMatch(
          doc: doc,
          score: score,
          matchedTokens: List<String>.unmodifiable(matched),
        ),
      );
    }
    scored.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      if (byScore != 0) return byScore;
      final byTitle = a.doc.title.toLowerCase().compareTo(
        b.doc.title.toLowerCase(),
      );
      if (byTitle != 0) return byTitle;
      return a.doc.id.compareTo(b.doc.id);
    });
    return scored.length > limit
        ? List<DocMatch>.unmodifiable(scored.sublist(0, limit))
        : List<DocMatch>.unmodifiable(scored);
  }

  static String _normalizePhrase(String text) => text
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9_]+'), ' ')
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ');

  static int _countOccurrences(
    String haystack,
    String needle, {
    required int cap,
  }) {
    if (needle.isEmpty) return 0;
    var count = 0;
    var cursor = 0;
    while (count < cap) {
      final index = haystack.indexOf(needle, cursor);
      if (index < 0) break;
      count++;
      cursor = index + needle.length;
    }
    return count;
  }
}

// ---------------------------------------------------------------------------
// Deterministic answer composition
// ---------------------------------------------------------------------------

/// A follow-up suggestion chip: [key] selects [question] while idle.
final class FollowUpSuggestion {
  const FollowUpSuggestion({required this.key, required this.question});

  /// Single-character key (`1`, `2`, `3`).
  final String key;

  /// Question submitted when the key is pressed.
  final String question;

  /// JSON-safe snapshot representation.
  Map<String, Object?> toJson() => <String, Object?>{
    'key': key,
    'question': question,
  };
}

/// Deterministic answer draft produced by [DocsAssistant.answer].
final class DocAnswer {
  const DocAnswer({
    required this.text,
    required this.citations,
    required this.matches,
    required this.nearestTopicIds,
    required this.isNoMatch,
  });

  /// Full answer text streamed token by token by [AssistantSession].
  final String text;

  /// Cited doc ids in ranked order (empty for a no-match answer).
  final List<String> citations;

  /// Confident matches, or empty for a no-match answer.
  final List<DocMatch> matches;

  /// Nearest topic doc ids offered when no confident match exists.
  final List<String> nearestTopicIds;

  /// Whether retrieval found no confident match and answered honestly.
  final bool isNoMatch;
}

/// Deterministic docs-assistant engine: retrieves snippets from the embedded
/// corpus and composes answers with citations or an honest no-match reply.
final class DocsAssistant {
  DocsAssistant({
    List<DocEntry>? corpus,
    DocRetriever? retriever,
    List<String>? starterQuestions,
    this.minAnswerScore = defaultMinAnswerScore,
  }) : corpus = List<DocEntry>.unmodifiable(corpus ?? embeddedDocs),
       starterQuestions = List<String>.unmodifiable(
         starterQuestions ?? demoQuestions,
       ) {
    if (this.corpus.isEmpty) {
      throw ArgumentError.value(this.corpus, 'corpus', 'must not be empty');
    }
    this.retriever = retriever ?? KeywordRetriever(corpus: this.corpus);
  }

  /// Minimum top score required to answer with citations; weaker body-only
  /// hits fall back to a no-match answer that lists them as nearest topics.
  static const int defaultMinAnswerScore = 4;

  /// Maximum citations included in one answer.
  static const int maxCitations = 3;

  /// Maximum follow-up suggestion chips shown at once.
  static const int maxFollowUps = 3;

  /// Maximum body snippet length in an answer bullet.
  static const int snippetLength = 96;

  /// Fallback topics used for no-match replies when retrieval has no signal.
  static const List<String> defaultNearestTopicIds = <String>[
    'guides/tui',
    'concepts/renderer',
    'guides/testing',
  ];

  /// Embedded docs corpus used for snippets and suggestions.
  final List<DocEntry> corpus;

  /// Retrieval implementation; defaults to [KeywordRetriever].
  late final DocRetriever retriever;

  /// Scripted starter questions exposed as suggestion chips.
  final List<String> starterQuestions;

  /// Confidence threshold above which a match becomes a cited answer.
  final int minAnswerScore;

  /// Starter suggestion chips built from [starterQuestions].
  List<FollowUpSuggestion> get starterSuggestions =>
      _suggestionsFromQuestions(starterQuestions);

  /// Builds the deterministic answer draft for [question].
  DocAnswer answer(String question) {
    final asked = question.trim();
    final matches = retriever.search(asked, limit: 8);
    final confident = matches
        .where((match) => match.score >= minAnswerScore)
        .take(maxCitations)
        .toList(growable: false);
    if (confident.isEmpty) return _noMatchAnswer(asked, matches);
    final citations = List<String>.unmodifiable(
      confident.map((match) => match.doc.id),
    );
    final buffer = StringBuffer()
      ..writeln('Based on the embedded docs corpus (${corpus.length} docs):');
    for (final match in confident) {
      buffer.writeln(
        '• [${match.doc.id}] ${match.doc.title} — '
        '${_snippet(match.doc.body)}',
      );
    }
    buffer.write('Sources: ${citations.join(', ')}');
    return DocAnswer(
      text: buffer.toString(),
      citations: citations,
      matches: List<DocMatch>.unmodifiable(confident),
      nearestTopicIds: const <String>[],
      isNoMatch: false,
    );
  }

  /// Follow-up chips for [answer]: related corpus pages first, then starter
  /// questions, excluding [askedQuestion] and capped at [maxFollowUps].
  List<FollowUpSuggestion> suggestionsFor(
    DocAnswer answer, {
    String? askedQuestion,
  }) {
    final asked = askedQuestion?.trim();
    final questions = <String>[];
    void add(String question) {
      final trimmed = question.trim();
      if (trimmed.isEmpty || trimmed == asked || questions.contains(trimmed)) {
        return;
      }
      questions.add(trimmed);
    }

    if (answer.matches.isNotEmpty) {
      final citedIds = answer.matches.map((match) => match.doc.id).toSet();
      final sharedKeywords = <String>{
        for (final match in answer.matches)
          for (final keyword in match.doc.keywords) keyword.toLowerCase(),
      };
      final related = <({DocEntry doc, int shared})>[];
      for (final doc in corpus) {
        if (citedIds.contains(doc.id)) continue;
        var shared = 0;
        for (final keyword in doc.keywords) {
          if (sharedKeywords.contains(keyword.toLowerCase())) shared++;
        }
        if (shared > 0) related.add((doc: doc, shared: shared));
      }
      related.sort((a, b) {
        final byShared = b.shared.compareTo(a.shared);
        if (byShared != 0) return byShared;
        final byTitle = a.doc.title.toLowerCase().compareTo(
          b.doc.title.toLowerCase(),
        );
        if (byTitle != 0) return byTitle;
        return a.doc.id.compareTo(b.doc.id);
      });
      for (final entry in related) {
        add('How does ${entry.doc.title} work?');
      }
    }
    for (final question in starterQuestions) {
      add(question);
    }
    return _suggestionsFromQuestions(questions);
  }

  DocAnswer _noMatchAnswer(String question, List<DocMatch> matches) {
    final topics = _nearestTopics(matches);
    final topicText = topics.isEmpty
        ? '(no topics in corpus)'
        : topics.map((doc) => '[${doc.id}] ${doc.title}').join('; ');
    final text = StringBuffer()
      ..writeln(
        'No matching doc found in the embedded ${corpus.length}-doc corpus '
        'for "${_quoteSafe(question)}".',
      )
      ..writeln('Nearest topics: $topicText.')
      ..write(
        'I only answer from this embedded mini corpus — no LLM, no web lookup, '
        'and no repo docs are read at runtime.',
      );
    return DocAnswer(
      text: text.toString(),
      citations: const <String>[],
      matches: const <DocMatch>[],
      nearestTopicIds: List<String>.unmodifiable(topics.map((doc) => doc.id)),
      isNoMatch: true,
    );
  }

  List<DocEntry> _nearestTopics(List<DocMatch> weakMatches) {
    final topics = <DocEntry>[];
    void add(DocEntry doc) {
      if (topics.length >= maxCitations) return;
      if (topics.any((existing) => existing.id == doc.id)) return;
      topics.add(doc);
    }

    for (final match in weakMatches) {
      add(match.doc);
    }
    for (final id in defaultNearestTopicIds) {
      for (final doc in corpus) {
        if (doc.id == id) add(doc);
      }
    }
    for (final doc in corpus) {
      add(doc);
    }
    return topics;
  }

  List<FollowUpSuggestion> _suggestionsFromQuestions(
    Iterable<String> questions,
  ) {
    final selected = <String>[];
    for (final question in questions) {
      final trimmed = question.trim();
      if (trimmed.isEmpty || selected.contains(trimmed)) continue;
      selected.add(trimmed);
      if (selected.length >= maxFollowUps) break;
    }
    return List<FollowUpSuggestion>.unmodifiable(<FollowUpSuggestion>[
      for (var i = 0; i < selected.length; i++)
        FollowUpSuggestion(key: '${i + 1}', question: selected[i]),
    ]);
  }

  static String _snippet(String body) {
    final collapsed = body.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (collapsed.length <= snippetLength) return collapsed;
    return '${collapsed.substring(0, snippetLength).trimRight()}…';
  }

  static String _quoteSafe(String text) =>
      text.replaceAll(RegExp(r'\s+'), ' ').trim();
}

// ---------------------------------------------------------------------------
// Transcript DTOs and headless session
// ---------------------------------------------------------------------------

/// Kind of one transcript entry.
enum AssistantEntryKind {
  /// Prompt submitted by the user.
  user,

  /// Streamed assistant answer or no-match reply.
  assistant,

  /// Local system guidance or corpus status.
  system,
}

/// One immutable transcript entry.
final class AssistantEntry {
  const AssistantEntry({
    required this.id,
    required this.kind,
    required this.text,
    this.citations = const <String>[],
    this.isNoMatch = false,
  });

  /// Monotonic entry identifier.
  final int id;

  /// Entry kind.
  final AssistantEntryKind kind;

  /// Rendered text (assistant text accumulates tokens while streaming).
  final String text;

  /// Cited doc ids for assistant entries (empty for user/system/no-match).
  final List<String> citations;

  /// Whether an assistant entry is an honest no-match response.
  final bool isNoMatch;

  /// Returns a copy with [text] and/or metadata replaced.
  AssistantEntry copyWith({
    String? text,
    List<String>? citations,
    bool? isNoMatch,
  }) {
    return AssistantEntry(
      id: id,
      kind: kind,
      text: text ?? this.text,
      citations: citations ?? this.citations,
      isNoMatch: isNoMatch ?? this.isNoMatch,
    );
  }

  /// JSON-safe snapshot representation.
  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'kind': kind.name,
    'text': text,
    'citations': citations,
    'noMatch': isNoMatch,
  };
}

/// Side effect requested by the headless [AssistantSession].
sealed class AssistantEffect {
  const AssistantEffect();
}

/// Request the TEA wrapper to quit.
final class AssistantQuitEffect extends AssistantEffect {
  const AssistantQuitEffect();
}

/// Headless assistant state machine: transcript, input editing via
/// [TextEditingBehavior], deterministic retrieval, and tick-driven streaming.
/// It is independent of any terminal or Program loop.
final class AssistantSession {
  AssistantSession({
    DocsAssistant? assistant,
    this.streamInterval = defaultStreamInterval,
  }) : assistant = assistant ?? DocsAssistant() {
    if (streamInterval <= Duration.zero) {
      throw ArgumentError.value(
        streamInterval,
        'streamInterval',
        'must be positive',
      );
    }
    final chips = this.assistant.starterSuggestions;
    _entries.add(
      AssistantEntry(
        id: _nextEntryId++,
        kind: AssistantEntryKind.system,
        text:
            'Embedded docs corpus ready (${this.assistant.corpus.length} docs). '
            '${chips.isEmpty ? 'Ask a question below.' : 'Ask freely or press 1-${chips.length} for a demo question.'}',
      ),
    );
    _suggestions = chips;
  }

  /// Default time between streamed answer chunks (one token per tick).
  static const Duration defaultStreamInterval = Duration(milliseconds: 40);

  /// Retrieval + answer engine over the embedded corpus.
  final DocsAssistant assistant;

  /// Time between streamed answer chunks.
  final Duration streamInterval;

  final List<AssistantEntry> _entries = <AssistantEntry>[];
  final TextEditingBehavior _editing = TextEditingBehavior();
  List<String> _pendingChunks = <String>[];
  List<String> _pendingCitations = const <String>[];
  bool _pendingNoMatch = false;
  List<FollowUpSuggestion> _pendingSuggestions = const <FollowUpSuggestion>[];
  List<FollowUpSuggestion> _suggestions = const <FollowUpSuggestion>[];
  int? _openAssistantEntryId;
  int _nextEntryId = 1;
  bool _turnActive = false;
  Duration _streamAccumulator = Duration.zero;

  /// Immutable view of transcript entries in order.
  List<AssistantEntry> get entries =>
      List<AssistantEntry>.unmodifiable(_entries);

  /// Current input line text.
  String get inputText => _editing.text;

  /// Cursor position in graphemes for the input line.
  int get inputCursor => _editing.cursor;

  /// Current suggestion chips (starter or follow-ups).
  List<FollowUpSuggestion> get suggestions =>
      List<FollowUpSuggestion>.unmodifiable(_suggestions);

  /// Whether an answer turn is in flight.
  bool get isTurnActive => _turnActive;

  /// Whether an assistant entry is currently receiving streamed tokens.
  bool get isStreaming => _openAssistantEntryId != null;

  /// JSON-safe state snapshot for tests/diagnostics.
  Map<String, Object?> toSnapshotState() => <String, Object?>{
    'transcript': <Map<String, Object?>>[
      for (final entry in _entries) entry.toJson(),
    ],
    'suggestions': <Map<String, Object?>>[
      for (final suggestion in _suggestions) suggestion.toJson(),
    ],
    'input': inputText,
    'streaming': isStreaming,
    'turnActive': _turnActive,
  };

  /// Handles one key message and returns any resulting effects.
  List<AssistantEffect> handleKey(KeyMsg msg) {
    final key = msg.key;
    if (_isCtrlC(key)) return const <AssistantEffect>[AssistantQuitEffect()];
    final plain = _plainRuneChar(key);
    if (!_turnActive && inputText.isEmpty && plain != null) {
      for (final suggestion in _suggestions) {
        if (suggestion.key == plain) {
          _submitQuestion(suggestion.question);
          return const <AssistantEffect>[];
        }
      }
    }
    final context = ModelBehaviorContext(ownerId: 'assistant-input');
    final result = _editing.onKey(msg, context);
    if (result is! Handled) return const <AssistantEffect>[];
    _collectInputSubmit(result, context);
    return const <AssistantEffect>[];
  }

  /// Inserts pasted text into the input line (newlines become spaces).
  List<AssistantEffect> handlePaste(String text) {
    final sanitized = text.replaceAll(RegExp(r'[\r\n]+'), ' ');
    if (sanitized.isEmpty) return const <AssistantEffect>[];
    final context = ModelBehaviorContext(ownerId: 'assistant-input');
    final result = _editing.insertText(sanitized, context);
    if (result is! Handled) return const <AssistantEffect>[];
    _collectInputSubmit(result, context);
    return const <AssistantEffect>[];
  }

  /// Advances scripted answer streaming by [delta].
  ///
  /// One token chunk is consumed per [streamInterval] elapsed; partial time is
  /// carried across ticks. Streaming stops once the answer is fully delivered
  /// and the follow-up suggestion chips are refreshed.
  List<AssistantEffect> advance(Duration delta) {
    final elapsed = delta.isNegative ? Duration.zero : delta;
    if (!_turnActive || _pendingChunks.isEmpty) {
      return const <AssistantEffect>[];
    }
    _streamAccumulator += elapsed;
    var steps = 0;
    while (_turnActive &&
        _pendingChunks.isNotEmpty &&
        _streamAccumulator >= streamInterval &&
        steps < 1000) {
      _streamAccumulator -= streamInterval;
      _consumeChunk();
      steps++;
    }
    if (_turnActive && _pendingChunks.isEmpty) _finishTurn();
    return const <AssistantEffect>[];
  }

  /// Plain-text transcript (header + entries), used for view and screenText.
  String renderTranscript() {
    final header = Style()
        .foreground(Colors.cyan)
        .bold()
        .render(
          'Artisanal Docs Assistant — embedded mini corpus '
          '(${assistant.corpus.length} docs, keyword retrieval, no LLM)',
        );
    final rule = Style()
        .foreground(Colors.gray)
        .render('────────────────────────────────────────────────────────────');
    final buffer = StringBuffer()
      ..writeln(header)
      ..writeln(rule);
    for (final entry in _entries) {
      final suffix = _openAssistantEntryId == entry.id ? '▌' : '';
      buffer.writeln(_formatEntry(entry, suffix));
    }
    return buffer.toString().trimRight();
  }

  /// Full plain-text view: transcript, streaming status or suggestion chips,
  /// footer, and input line.
  String renderView() {
    final buffer = StringBuffer()..writeln(renderTranscript());
    if (_turnActive) {
      buffer.writeln(
        Style().foreground(Colors.green).render('assistant is streaming…'),
      );
    } else if (_suggestions.isNotEmpty) {
      buffer.writeln(Style().foreground(Colors.gray).render('Ask next:'));
      for (final suggestion in _suggestions) {
        final key = Style()
            .foreground(Colors.yellow)
            .bold()
            .render('[${suggestion.key}]');
        buffer.writeln('  $key ${suggestion.question}');
      }
    }
    buffer
      ..writeln(
        Style()
            .foreground(Colors.gray)
            .render('enter send | 1-3 suggestion chips | ctrl+c quit'),
      )
      ..write('> $inputText');
    return buffer.toString();
  }

  void _collectInputSubmit(Handled result, ModelBehaviorContext context) {
    final submitted = <String>[];
    for (final effect in result.effects) {
      if (effect is Emit && effect.message is TextSubmittedMsg) {
        submitted.add((effect.message as TextSubmittedMsg).text);
      }
    }
    for (final effect in context.effects) {
      if (effect is Emit && effect.message is TextSubmittedMsg) {
        submitted.add((effect.message as TextSubmittedMsg).text);
      }
    }
    for (final text in submitted) {
      _submitQuestion(text);
    }
  }

  void _submitQuestion(String raw) {
    final question = raw.trim();
    if (question.isEmpty || _turnActive) return;
    _editing.setText('');
    _appendEntry(AssistantEntryKind.user, question);
    final answer = assistant.answer(question);
    _pendingChunks = _tokenizeForStream(answer.text);
    _pendingCitations = List<String>.unmodifiable(answer.citations);
    _pendingNoMatch = answer.isNoMatch;
    _pendingSuggestions = assistant.suggestionsFor(
      answer,
      askedQuestion: question,
    );
    _turnActive = true;
    _streamAccumulator = Duration.zero;
    if (_pendingChunks.isEmpty) _finishTurn();
  }

  void _consumeChunk() {
    final chunk = _pendingChunks.removeAt(0);
    final openId = _openAssistantEntryId;
    if (openId == null) {
      final entry = _appendEntry(
        AssistantEntryKind.assistant,
        chunk,
        citations: _pendingCitations,
        isNoMatch: _pendingNoMatch,
      );
      _openAssistantEntryId = entry.id;
    } else {
      _updateEntry(openId, (entry) => entry.copyWith(text: entry.text + chunk));
    }
    if (_pendingChunks.isEmpty) _finishTurn();
  }

  void _finishTurn() {
    _openAssistantEntryId = null;
    _turnActive = false;
    _streamAccumulator = Duration.zero;
    _pendingChunks = <String>[];
    _suggestions = List<FollowUpSuggestion>.unmodifiable(_pendingSuggestions);
    _pendingSuggestions = const <FollowUpSuggestion>[];
  }

  AssistantEntry _appendEntry(
    AssistantEntryKind kind,
    String text, {
    List<String> citations = const <String>[],
    bool isNoMatch = false,
  }) {
    final entry = AssistantEntry(
      id: _nextEntryId++,
      kind: kind,
      text: text,
      citations: List<String>.unmodifiable(citations),
      isNoMatch: isNoMatch,
    );
    _entries.add(entry);
    return entry;
  }

  void _updateEntry(
    int id,
    AssistantEntry Function(AssistantEntry entry) update,
  ) {
    final index = _entries.indexWhere((entry) => entry.id == id);
    if (index >= 0) _entries[index] = update(_entries[index]);
  }

  static List<String> _tokenizeForStream(String text) =>
      RegExp(r'\S+\s*')
          .allMatches(text)
          .map((match) => match.group(0)!)
          .toList();

  static String _formatEntry(AssistantEntry entry, String suffix) {
    final prefix = switch (entry.kind) {
      AssistantEntryKind.user => 'you> ',
      AssistantEntryKind.assistant => 'assistant> ',
      AssistantEntryKind.system => 'system> ',
    };
    final lines = entry.text.split('\n');
    final buffer = StringBuffer()..write(prefix);
    for (var i = 0; i < lines.length; i++) {
      if (i > 0) buffer.write('\n  ');
      buffer.write(lines[i]);
    }
    if (suffix.isNotEmpty) buffer.write(suffix);
    return buffer.toString();
  }

  static bool _isCtrlC(Key key) =>
      key.ctrl &&
      !key.alt &&
      !key.meta &&
      !key.hyper &&
      !key.superKey &&
      key.type == KeyType.runes &&
      key.runes.length == 1 &&
      key.runes.first == 0x63;

  static String? _plainRuneChar(Key key) {
    if (key.type != KeyType.runes || key.runes.length != 1) return null;
    if (key.ctrl || key.alt || key.meta || key.hyper || key.superKey) {
      return null;
    }
    return String.fromCharCode(key.runes.first).toLowerCase();
  }
}

// ---------------------------------------------------------------------------
// Thin TEA host
// ---------------------------------------------------------------------------

/// Thin TEA wrapper around the headless [AssistantSession].
final class AssistantDemoModel implements Model, FrameTickModel {
  AssistantDemoModel({AssistantSession? session})
    : session = session ?? AssistantSession();

  /// Headless assistant state machine.
  final AssistantSession session;

  Cmd? _cmdForEffects(List<AssistantEffect> effects) {
    for (final effect in effects) {
      if (effect is AssistantQuitEffect) return Cmd.quit();
    }
    return null;
  }

  @override
  bool get wantsFrameTicks => true;

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    List<AssistantEffect> effects = const <AssistantEffect>[];
    switch (msg) {
      case FrameTickMsg(:final delta):
        effects = session.advance(delta);
      case KeyMsg keyMsg:
        effects = session.handleKey(keyMsg);
      case PasteTextMsg(:final content):
        effects = session.handlePaste(content);
      case _:
        break;
    }
    return (this, _cmdForEffects(effects));
  }

  @override
  String view() => session.renderView();
}
