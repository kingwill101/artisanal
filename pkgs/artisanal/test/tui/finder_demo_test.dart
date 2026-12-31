import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

import '../../example/tui/finder_demo.dart' as example;

const _escape = KeyMsg(Key(KeyType.escape));
const _enter = KeyMsg(Key(KeyType.enter));
const _down = KeyMsg(Key(KeyType.down));
const _up = KeyMsg(Key(KeyType.up));
const _backspace = KeyMsg(Key(KeyType.backspace));
const _space = KeyMsg(Key(KeyType.space));

void main() {
  group('command registry', () {
    test('is deterministic, sized 150-250, and covers every category', () {
      final first = example.CommandRegistry.standard();
      final second = example.CommandRegistry.standard();
      expect(first.length, inInclusiveRange(150, 250));
      expect(second.length, first.length);

      final ids = <String>{};
      for (var i = 0; i < first.commands.length; i++) {
        final command = first.commands[i];
        final other = second.commands[i];
        expect(command.id, other.id);
        expect(command.title, other.title);
        expect(command.description, other.description);
        expect(command.keybinding, other.keybinding);
        expect(command.keywords, other.keywords);
        expect(command.destructive, other.destructive);
        expect(ids.add(command.id), isTrue, reason: 'duplicate ${command.id}');
        expect(command.id, isNotEmpty);
        expect(command.title, isNotEmpty);
        expect(command.description, isNotEmpty);
        expect(command.keybinding, isNotEmpty);
        expect(command.searchText, contains(command.title));
      }
      for (final category in example.CommandCategory.values) {
        expect(
          first.commands.any((command) => command.category == category),
          isTrue,
          reason: 'missing category ${category.name}',
        );
      }
      expect(
        first.commands.where((command) => command.destructive),
        isNotEmpty,
      );
      expect(first.byId('file.delete')!.destructive, isTrue);
      expect(first.byId('file.save')!.destructive, isFalse);
      expect(first.byId('missing'), isNull);
    });
  });

  group('ranking', () {
    test('orders exact > prefix > word-boundary > subsequence', () {
      final model = _model(<example.FinderCommand>[
        _command('exact', 'Open'),
        _command('prefix', 'Open File'),
        _command('boundary', 'Only Print Entry Now'),
        _command('s1', 'Xopen'),
        _command('s2', 'Chopen'),
        _command('s3', 'Chosen Pencil'),
        _command('none', 'Close Window'),
      ]);
      model.setQuery('open');

      expect(_ids(model), <String>[
        'exact',
        'prefix',
        'boundary',
        's1',
        's2',
        's3',
      ]);
      expect(model.matchAt(0).tier, example.FinderTier.exact);
      expect(model.matchAt(1).tier, example.FinderTier.prefix);
      expect(model.matchAt(2).tier, example.FinderTier.wordBoundary);
      expect(model.matchAt(3).tier, example.FinderTier.subsequence);
      expect(model.matchAt(4).tier, example.FinderTier.subsequence);
      expect(model.matchAt(5).tier, example.FinderTier.subsequence);
      expect(model.indexOfRankedId('none'), -1);

      // Equal tier+field: earlier first index, then shorter span.
      expect(model.matchAt(3).firstIndex, 1);
      expect(model.matchAt(4).firstIndex, 2);
      expect(model.matchAt(4).span, 4);
      expect(model.matchAt(5).span, 8);

      expect(model.matchAt(0).titleRanges, const <TextHighlightRange>[
        TextHighlightRange(startOffset: 0, endOffset: 4),
      ]);
      expect(model.matchAt(2).titleRanges, const <TextHighlightRange>[
        TextHighlightRange(startOffset: 0, endOffset: 1),
        TextHighlightRange(startOffset: 5, endOffset: 6),
        TextHighlightRange(startOffset: 11, endOffset: 12),
        TextHighlightRange(startOffset: 17, endOffset: 18),
      ]);
      expect(model.matchAt(5).titleRanges, const <TextHighlightRange>[
        TextHighlightRange(startOffset: 2, endOffset: 3),
        TextHighlightRange(startOffset: 7, endOffset: 10),
      ]);
    });

    test('token tier matches all tokens in any order and ranks last', () {
      final model = _model(<example.FinderCommand>[
        _command('exact', 'File Open'),
        _command('prefix', 'File Open Recent'),
        _command('between', 'Open File'),
        _command('cross', 'Open Folder'),
        _command('none', 'Close Tab'),
      ]);
      model.setQuery('file open');

      expect(_ids(model), <String>['exact', 'prefix', 'between', 'cross']);
      expect(model.matchAt(0).tier, example.FinderTier.exact);
      expect(model.matchAt(1).tier, example.FinderTier.prefix);
      expect(model.matchAt(2).tier, example.FinderTier.token);
      expect(model.matchAt(2).field, example.FinderField.title);
      expect(model.matchAt(3).tier, example.FinderTier.token);
      expect(model.matchAt(3).field, example.FinderField.search);
      expect(model.indexOfRankedId('none'), -1);

      expect(model.matchAt(2).titleRanges, const <TextHighlightRange>[
        TextHighlightRange(startOffset: 0, endOffset: 4),
        TextHighlightRange(startOffset: 5, endOffset: 9),
      ]);
      // Cross-field token match still highlights the token found in the title.
      expect(model.matchAt(3).titleRanges, const <TextHighlightRange>[
        TextHighlightRange(startOffset: 0, endOffset: 4),
      ]);
    });

    test('field priority and registry order break ties', () {
      final model = _model(<example.FinderCommand>[
        _command('t.exact', 'Deploy'),
        _command('k.exact', 'Ship Build', keywords: <String>['deploy']),
        _command('p.a', 'Deploy Alpha'),
        _command('p.b', 'Deploy Beta'),
      ]);
      model.setQuery('deploy');

      expect(_ids(model), <String>['t.exact', 'k.exact', 'p.a', 'p.b']);
      expect(model.matchAt(0).tier, example.FinderTier.exact);
      expect(model.matchAt(0).field, example.FinderField.title);
      expect(model.matchAt(1).tier, example.FinderTier.exact);
      expect(model.matchAt(1).field, example.FinderField.keyword);
      expect(model.matchAt(2).tier, example.FinderTier.prefix);
      expect(model.matchAt(2).field, example.FinderField.title);
      expect(model.matchAt(3).tier, example.FinderTier.prefix);
    });

    test('empty and whitespace queries browse in registry order', () {
      final model = _model(<example.FinderCommand>[
        _command('a', 'Alpha'),
        _command('b', 'Beta'),
        _command('c', 'Gamma'),
      ]);
      expect(_ids(model), <String>['a', 'b', 'c']);
      for (var i = 0; i < 3; i++) {
        expect(model.matchAt(i).tier, example.FinderTier.browse);
        expect(model.matchAt(i).titleRanges, isEmpty);
      }

      model.setQuery('   ');
      expect(model.normalizedQuery, '');
      expect(_ids(model), <String>['a', 'b', 'c']);
      expect(model.matchAt(0).tier, example.FinderTier.browse);

      model.setQuery('beta');
      expect(_ids(model), <String>['b']);
      model.setQuery('');
      expect(_ids(model), <String>['a', 'b', 'c']);
    });
  });

  group('matcher', () {
    test('subsequence matching agrees with a brute-force reference', () {
      final registry = example.CommandRegistry.standard();
      final texts = <String>{
        '  ',
        '',
        'ABC',
        'alphaBetaGamma',
        'snake_case_word',
      };
      for (final command in registry.commands.take(25)) {
        texts.add(command.title);
        texts.add(command.id);
        texts.add(command.category.label);
        texts.addAll(command.keywords);
        texts.add(command.searchText);
      }
      final queries = <String>[
        'open',
        'op',
        'file new',
        'git push',
        'delete',
        'zzz',
        'ctrl',
        'a',
        'o',
        'open file',
        'file open',
        'sp',
        'reopen',
        'agent',
        'e',
        '  OPEN  ',
      ];
      for (final query in queries) {
        for (final text in texts) {
          final ranges = example.fuzzyCommandFieldRanges(query, text);
          expect(
            ranges.isNotEmpty,
            _referenceMatches(query, text),
            reason: 'query "$query" text "$text"',
          );
          var previousEnd = -1;
          for (final range in ranges) {
            expect(range.startOffset, greaterThanOrEqualTo(0));
            expect(range.startOffset, greaterThan(previousEnd));
            expect(range.startOffset, lessThan(range.endOffset));
            expect(range.endOffset, lessThanOrEqualTo(text.length));
            previousEnd = range.endOffset;
          }
        }
      }
      expect(example.fuzzyCommandFieldRanges('', 'Open File'), isEmpty);
      expect(example.fuzzyCommandFieldRanges('   ', 'Open File'), isEmpty);
    });

    test('model match sets agree with brute force over the full registry', () {
      final registry = example.CommandRegistry.standard();
      final queries = <String>[
        'open',
        'file new',
        'git push',
        'delete',
        'force push',
        'terminal',
        'help',
        'agent stop',
        'zzzz',
        'view panel',
        'new',
        'open file',
      ];
      for (final query in queries) {
        final model = example.FinderModel();
        model.setQuery(query);
        expect(model.filterDone, isTrue, reason: 'query "$query"');
        expect(
          model.candidateCount,
          model.resultCount,
          reason: 'query "$query"',
        );
        final expected = <String>{
          for (final command in registry.commands)
            if (_referenceCommandMatches(command, query)) command.id,
        };
        expect(_ids(model).toSet(), expected, reason: 'query "$query"');
      }
    });

    test('query extensions reuse filter candidates and equal a fresh scan', () {
      final commands = <example.FinderCommand>[
        _command('a', 'File New', category: example.CommandCategory.file),
        _command('b', 'File Open', category: example.CommandCategory.file),
        _command('c', 'Folder New', category: example.CommandCategory.view),
        _command(
          'd',
          'Terminal Run',
          category: example.CommandCategory.terminal,
        ),
        _command('e', 'View Layout', category: example.CommandCategory.view),
      ];
      final model = _model(commands);
      final fresh = _model(commands);
      expect(model.filterWorkUnits, 0);
      expect(model.candidateCount, 5);

      model.setQuery('file');
      expect(model.filterWorkUnits, 5);
      expect(model.candidateCount, 2);
      expect(_ids(model), <String>['a', 'b']);

      // Extension reuses the two previous matches instead of rescanning all 5.
      model.setQuery('file n');
      expect(model.filterWorkUnits, 7);
      expect(model.candidateCount, 2);
      expect(_ids(model), <String>['a', 'b']);
      fresh.setQuery('file n');
      expect(_ids(model), _ids(fresh));

      model.setQuery('file new');
      expect(model.filterWorkUnits, 9);
      expect(model.candidateCount, 1);
      expect(model.candidateCount, model.resultCount);
      expect(_ids(model), <String>['a']);
      fresh.setQuery('file new');
      expect(_ids(model), _ids(fresh));

      // A trailing space normalizes to the same query: no extra scan work.
      model.setQuery('file new ');
      expect(model.normalizedQuery, 'file new');
      expect(model.filterWorkUnits, 9);
      expect(_ids(model), <String>['a']);

      // Shrinking the query is not an extension, so it rescans from zero.
      model.setQuery('file n');
      expect(model.filterWorkUnits, 14);
      expect(_ids(model), <String>['a', 'b']);
      fresh.setQuery('file n');
      expect(_ids(model), _ids(fresh));
    });
  });

  group('selection and preview', () {
    test('selection, preview, and scroll sync while typing and navigating', () {
      final model = _model(<example.FinderCommand>[
        _command('b', 'Open Beta', description: 'Beta description'),
        _command(
          'a',
          'Open Alpha',
          description: 'Alpha description',
          keybinding: 'ctrl+a',
        ),
      ], viewportRows: 1);
      model.setQuery('open');
      expect(_ids(model), <String>['b', 'a']);
      expect(model.selectedIndex, 0);
      expect(model.selectedCommand!.id, 'b');
      expect(model.selectedMatch, same(model.matchAt(0)));
      expect(model.selectedCommand!.description, 'Beta description');
      expect(model.scrollTop, 0);

      model.handleKey(_down);
      expect(model.selectedIndex, 1);
      expect(model.selectedCommand!.id, 'a');
      expect(model.selectedMatch, same(model.matchAt(1)));
      expect(model.selectedCommand!.description, 'Alpha description');
      expect(model.scrollTop, 1);

      model.handleKey(_up);
      expect(model.selectedIndex, 0);
      expect(model.selectedCommand!.id, 'b');
      expect(model.scrollTop, 0);
      model.handleKey(_down);
      expect(model.selectedCommand!.id, 'a');

      // Typing a trailing space keeps the normalized query and selection.
      model.handleKey(_space);
      expect(model.query, 'open ');
      expect(_ids(model), <String>['b', 'a']);
      expect(model.selectedCommand!.id, 'a');

      // Extending moves 'a' to the top; selection survives by stable key.
      _typeRune(model, 0x61); // 'a'
      expect(model.query, 'open a');
      expect(_ids(model), <String>['a', 'b']);
      expect(model.selectedIndex, 0);
      expect(model.selectedCommand!.id, 'a');
      expect(model.selectedMatch!.command.id, 'a');
      expect(model.scrollTop, 0);

      // Select the second result, then narrow until it no longer matches.
      model.handleKey(_down);
      expect(model.selectedCommand!.id, 'b');
      expect(model.selectedIndex, 1);
      _typeRune(model, 0x6c); // 'l'
      expect(model.query, 'open al');
      _typeRune(model, 0x70); // 'p'
      expect(model.query, 'open alp');
      expect(_ids(model), <String>['a']);
      expect(model.selectedIndex, 0);
      expect(model.selectedCommand!.id, 'a');
      expect(model.selectedMatch, same(model.matchAt(0)));
    });

    test('arrow and boundary navigation with empty results stay coherent', () {
      final model = _model(<example.FinderCommand>[
        _command('a', 'Alpha'),
        _command('b', 'Beta'),
        _command('c', 'Gamma'),
        _command('d', 'Delta'),
        _command('e', 'Epsilon'),
      ], viewportRows: 2);
      expect(model.selectedCommand!.id, 'a');
      model.handleKey(_down);
      model.handleKey(_down);
      expect(model.selectedIndex, 2);
      expect(model.scrollTop, 1);
      model.handleKey(const KeyMsg(Key(KeyType.end)));
      expect(model.selectedIndex, 4);
      expect(model.scrollTop, 3);
      model.handleKey(const KeyMsg(Key(KeyType.home)));
      expect(model.selectedIndex, 0);
      expect(model.scrollTop, 0);

      model.setQuery('zzzz');
      expect(model.resultCount, 0);
      expect(model.selectedIndex, -1);
      expect(model.selectedMatch, isNull);
      expect(model.selectedCommand, isNull);
      expect(model.scrollTop, 0);

      model.handleKey(_enter);
      expect(model.statusMessage, 'No matching command');
      expect(model.executionLog, isEmpty);
      model.handleKey(_down);
      expect(model.selectedIndex, -1);
    });
  });

  group('execution and confirmation', () {
    example.FinderModel buildModel() => _model(<example.FinderCommand>[
      _command(
        'file.save',
        'Save File',
        description: 'Save description',
        keybinding: 'ctrl+s',
      ),
      _command(
        'file.delete',
        'Delete File',
        description: 'Delete description',
        keybinding: 'ctrl+shift+d',
        keywords: <String>['remove'],
        destructive: true,
      ),
    ]);

    test('safe commands execute immediately and append to the log', () {
      final model = buildModel();
      expect(model.selectedCommand!.id, 'file.save');
      model.handleKey(_enter);
      expect(model.executionLog, hasLength(1));
      final record = model.executionLog.single;
      expect(record.sequence, 1);
      expect(record.commandId, 'file.save');
      expect(record.title, 'Save File');
      expect(record.category, example.CommandCategory.file);
      expect(record.destructive, isFalse);
      expect(record.confirmed, isFalse);
      expect(model.statusMessage, 'Executed file.save: Save File');
      expect(model.confirmPending, isFalse);
      expect(model.pendingConfirmId, isNull);
      expect(model.selectedCommand!.id, 'file.save');

      model.handleKey(_enter);
      expect(model.executionLog, hasLength(2));
      expect(model.executionLog.last.sequence, 2);
      expect(model.executionLog.last.commandId, 'file.save');
    });

    test('destructive commands require a second enter to execute', () {
      final model = buildModel();
      model.setQuery('delete');
      expect(model.selectedCommand!.id, 'file.delete');

      model.handleKey(_enter);
      expect(model.executionLog, isEmpty);
      expect(model.confirmPending, isTrue);
      expect(model.pendingConfirmId, 'file.delete');
      expect(model.pendingConfirmCommand!.id, 'file.delete');
      expect(model.statusMessage, contains('Confirm file.delete'));
      expect(model.selectedCommand!.id, 'file.delete');

      model.handleKey(_enter);
      expect(model.confirmPending, isFalse);
      expect(model.pendingConfirmId, isNull);
      expect(model.executionLog, hasLength(1));
      final record = model.executionLog.single;
      expect(record.sequence, 1);
      expect(record.commandId, 'file.delete');
      expect(record.destructive, isTrue);
      expect(record.confirmed, isTrue);
      expect(
        model.statusMessage,
        'Executed file.delete: Delete File (confirmed)',
      );
    });

    test('escape, typing, and navigation each cancel pending confirmation', () {
      final model = buildModel();
      model.setQuery('delete');

      model.handleKey(_enter);
      expect(model.confirmPending, isTrue);
      model.handleKey(_escape);
      expect(model.confirmPending, isFalse);
      expect(model.query, 'delete', reason: 'escape cancels confirm first');
      expect(model.executionLog, isEmpty);
      expect(model.statusMessage, 'Cancelled file.delete');

      model.handleKey(_enter);
      expect(model.confirmPending, isTrue);
      _typeRune(model, 0x78); // 'x'
      expect(model.confirmPending, isFalse);
      expect(model.query, 'deletex');
      expect(model.executionLog, isEmpty);
      expect(model.statusMessage, 'Cancelled file.delete');

      model.setQuery('delete');
      model.handleKey(_enter);
      expect(model.confirmPending, isTrue);
      model.handleKey(_down);
      expect(model.confirmPending, isFalse);
      expect(model.query, 'delete');
      expect(model.executionLog, isEmpty);
      expect(model.statusMessage, 'Cancelled file.delete');

      // A fresh pair of enters still executes after cancellation.
      model.handleKey(_enter);
      expect(model.confirmPending, isTrue);
      model.handleKey(_enter);
      expect(model.confirmPending, isFalse);
      expect(model.executionLog, hasLength(1));
      expect(model.executionLog.single.confirmed, isTrue);
    });
  });

  group('escape behaviors', () {
    example.FinderModel buildModel() => _model(<example.FinderCommand>[
      _command('a', 'Alpha'),
      _command('b', 'Beta'),
      _command('c', 'Delete Gamma', destructive: true),
    ]);

    test('escape clears the query, then closes on an empty query', () {
      final model = buildModel();
      expect(model.handleKey(_escape), isTrue, reason: 'empty query closes');

      _typeRune(model, 0x61); // 'a'
      model.handleKey(_down);
      expect(model.selectedCommand!.id, 'b');
      expect(model.handleKey(_escape), isFalse);
      expect(model.query, '');
      expect(model.resultCount, 3);
      expect(model.selectedCommand!.id, 'b');
      expect(model.selectedIndex, model.indexOfRankedId('b'));
      expect(model.handleKey(_escape), isTrue);

      model.setQuery('   ');
      expect(model.handleKey(_escape), isFalse);
      expect(model.query, '');
      expect(model.handleKey(_escape), isTrue);
    });

    test('ctrl+c quits even with query text or a pending confirm', () {
      final model = buildModel();
      model.setQuery('delete');
      model.handleKey(_enter);
      expect(model.confirmPending, isTrue);
      const ctrlC = KeyMsg(Key(KeyType.runes, runes: <int>[0x63], ctrl: true));
      expect(model.handleKey(ctrlC), isTrue);
      expect(model.query, 'delete');
      expect(model.confirmPending, isTrue);
    });

    test('backspace deletes runes and ctrl+u clears the query', () {
      final model = buildModel();
      model.setQuery('beta');
      expect(model.handleKey(_backspace), isFalse);
      expect(model.query, 'bet');
      model.handleKey(
        const KeyMsg(Key(KeyType.runes, runes: <int>[0x75], ctrl: true)),
      );
      expect(model.query, '');
      expect(model.resultCount, 3);
      model.setQuery('');
      model.handleKey(_backspace);
      expect(model.query, '');
    });
  });

  group('render smoke', () {
    test('renders query, ranked list, preview, and execution log', () async {
      final model = example.FinderModel();
      final demo = example.FinderDemoModel(finder: model);

      var renderer = await _render(demo, width: 116, height: 40);
      var screen = _screenText(renderer);
      expect(screen, contains('FINDER'));
      expect(screen, contains('COMMANDS'));
      expect(screen, contains('PREVIEW'));
      expect(screen, contains('EXECUTION LOG'));
      expect(screen, contains('(no commands executed)'));
      expect(screen, contains('id: file.new'));
      expect(screen, contains('category: File'));
      expect(screen, contains('keybinding: ctrl+n'));
      expect(screen, contains('risk: safe'));
      expect(screen, contains('Create an empty file in the active workspace.'));
      expect(screen, contains('esc: clear/close'));
      renderer.dispose();

      model.setQuery('open file');
      renderer = await _render(demo, width: 116, height: 40);
      screen = _screenText(renderer);
      expect(screen, contains('open file'));
      expect(screen, contains('Open File'));
      expect(screen, contains('id: file.open'));
      expect(screen, contains('category: File'));
      expect(screen, contains('keybinding: ctrl+o'));
      expect(screen, contains('risk: safe'));
      renderer.dispose();

      model.handleKey(_enter);
      renderer = await _render(demo, width: 116, height: 40);
      screen = _screenText(renderer);
      expect(screen, contains('Executed file.open: Open File'));
      expect(screen, contains('#1 file.open'));
      renderer.dispose();

      model.setQuery('delete file');
      expect(model.selectedCommand!.id, 'file.delete');
      model.handleKey(_enter);
      renderer = await _render(demo, width: 116, height: 40);
      screen = _screenText(renderer);
      expect(screen, contains('risk: destructive (confirm required)'));
      expect(screen, contains('CONFIRM: press enter again to run'));
      expect(screen, contains('confirm file.delete'));
      expect(screen, contains('#1 file.open'));
      expect(screen, isNot(contains('#2 file.delete')));
      renderer.dispose();

      model.handleKey(_enter);
      renderer = await _render(demo, width: 116, height: 40);
      screen = _screenText(renderer);
      expect(screen, contains('Executed file.delete: Delete File (confirmed)'));
      expect(screen, contains('#2 file.delete'));
      renderer.dispose();

      model.setQuery('zzzzzz');
      renderer = await _render(demo, width: 116, height: 40);
      screen = _screenText(renderer);
      expect(screen, contains('no matching commands'));
      expect(screen, contains('No command selected'));
      expect(screen, contains('No matching commands'));
      renderer.dispose();

      model.setQuery('open file');
      renderer = await _render(demo, width: 72, height: 24);
      screen = _screenText(renderer);
      expect(screen, contains('COMMANDS'));
      expect(screen, contains('PREVIEW'));
      expect(screen, contains('EXECUTION LOG'));
      renderer.dispose();
    });

    test('host updates route keys and resize messages', () {
      final demo = example.FinderDemoModel();
      var result = demo.update(
        const KeyMsg(Key(KeyType.runes, runes: <int>[0x66, 0x69])),
      );
      expect(result.$1, same(demo));
      expect(result.$2, isNull);
      expect(demo.finder.query, 'fi');

      demo.update(const WindowSizeMsg(116, 40));
      expect(demo.finder.viewportRows, example.finderListRows(116, 40));

      demo.finder.setQuery('');
      result = demo.update(_escape);
      expect(result.$2, isNotNull, reason: 'escape on empty query quits');
    });
  });
}

example.FinderModel _model(
  List<example.FinderCommand> commands, {
  int viewportRows = 5,
}) => example.FinderModel(
  registry: example.CommandRegistry(commands),
  viewportRows: viewportRows,
);

example.FinderCommand _command(
  String id,
  String title, {
  example.CommandCategory category = example.CommandCategory.file,
  List<String> keywords = const <String>[],
  bool destructive = false,
  String description = 'Test command description.',
  String keybinding = 'ctrl+k',
}) => example.FinderCommand(
  id: id,
  title: title,
  category: category,
  description: description,
  keybinding: keybinding,
  keywords: keywords,
  destructive: destructive,
);

List<String> _ids(example.FinderModel model) => <String>[
  for (var i = 0; i < model.resultCount; i++) model.commandAt(i).id,
];

void _typeRune(example.FinderModel model, int rune) {
  model.handleKey(KeyMsg(Key(KeyType.runes, runes: <int>[rune])));
}

bool _isSubsequenceRef(String needle, String haystack) {
  var matched = 0;
  var index = 0;
  while (matched < needle.length && index < haystack.length) {
    if (haystack.codeUnitAt(index) == needle.codeUnitAt(matched)) matched++;
    index++;
  }
  return matched == needle.length;
}

bool _referenceMatches(String query, String text) {
  final normalized = query.trim().toLowerCase();
  if (normalized.isEmpty || text.isEmpty) return false;
  final haystack = text.toLowerCase();
  if (_isSubsequenceRef(normalized, haystack)) return true;
  final tokens = normalized
      .split(RegExp(r'\s+'))
      .where((token) => token.isNotEmpty)
      .toList();
  if (tokens.length <= 1) return false;
  return tokens.every((token) => _isSubsequenceRef(token, haystack));
}

bool _referenceCommandMatches(example.FinderCommand command, String query) {
  final normalized = query.trim().toLowerCase();
  if (normalized.isEmpty) return true;
  final fields = <String>[
    command.title,
    command.id,
    ...command.keywords,
    command.category.label,
    command.searchText,
  ];
  for (final field in fields) {
    if (_referenceMatches(query, field)) return true;
  }
  return false;
}

Future<UltravioletTuiRenderer> _render(
  example.FinderDemoModel model, {
  required int width,
  required int height,
}) async {
  final terminal = StringTerminal(terminalWidth: width, terminalHeight: height);
  final renderer = UltravioletTuiRenderer(
    terminal: terminal,
    options: const TuiRendererOptions(altScreen: false),
  );
  renderer.render(model.view());
  await renderer.flush();
  return renderer;
}

String _screenText(UltravioletTuiRenderer renderer) {
  final screen = renderer.screenBuffer!;
  final lines = <String>[];
  for (var y = 0; y < screen.height(); y++) {
    final line = StringBuffer();
    for (var x = 0; x < screen.width(); x++) {
      line.write(screen.cellAt(x, y)?.content ?? ' ');
    }
    lines.add(line.toString());
  }
  return lines.join('\n');
}
