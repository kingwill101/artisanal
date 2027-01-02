import '../style/style.dart';
import '../tui/bubbles/data_table.dart';
import '../tui/bubbles/number_input.dart';
import '../tui/bubbles/password.dart';
import '../tui/bubbles/prompt.dart'
    show
        runDataTablePrompt,
        runMultiSearchPrompt,
        runMultiSelectPrompt,
        runNumberInputPrompt,
        runPasswordPrompt,
        runSearchPrompt,
        runSelectPrompt,
        runSuggestPrompt;
import '../tui/bubbles/search.dart';
import '../tui/bubbles/select.dart';
import '../tui/bubbles/suggest.dart';
import '../tui/bubbles/table.dart' show Column;
import 'console_context.dart';
import 'console_presentation.dart';
import 'validators.dart';

/// Shared implementation of synchronous console prompts.
///
/// ## Non-TTY line mode
///
/// When [ConsolePromptHost.interactive] is true but the prompt cannot drive a
/// cursor-based TUI (stdin is piped, stdout is redirected, or the terminal has
/// no ANSI support), prompts switch to a plain-text line mode: the question
/// and numbered options are written as plain lines to stderr (so stdout
/// stays machine-readable) and answers are read with
/// [ConsolePromptHost.readConsoleLine]. Detection reuses
/// [supportsInteractivePrompts] (built on [supportsInteractiveConsole] and
/// [ConsoleInputTerminalHost.inputIsTerminal] when the host exposes it)
/// rather than checking environment variables.
///
/// Invalid input re-prompts up to the prompt's retry bound (`attempts`, or 3)
/// and then throws `StateError('Too many invalid attempts.')`, matching [ask].
///
/// ## EOF semantics
///
/// When stdin closes before a valid answer:
/// - [confirm] returns `defaultValue` (its existing invalid-input behavior).
/// - [ask] returns `defaultValue` when it validates; an invalid default throws
///   its validation error, and no default throws `StateError`
///   (`Prompt cancelled: input closed.`).
/// - [secret] returns `fallback` when present; otherwise throws `StateError`
///   (`Password prompt cancelled.`), matching the TUI cancel path.
/// - [choice] returns the choice(s) at `defaultIndex` when valid; otherwise
///   throws `StateError` (`Prompt cancelled: input closed.`).
/// - [number] returns a valid `defaultValue`; an invalid default throws its
///   validation error, and no default throws `StateError`
///   (`Number prompt cancelled.`), matching the TUI cancel path.
/// - [selectChoice], [search], [dataTable], and [suggest] return `null`,
///   matching their TUI cancel results.
/// - [multiSelectChoice] and [multiSearch] return an empty list, matching
///   their existing TUI cancel fallbacks.
final class ConsolePrompts {
  /// Creates prompts backed by [host].
  ConsolePrompts(this.host);

  /// Input, output, and presentation capabilities used by prompts.
  final ConsolePromptHost host;

  /// Default retry bound for line-mode prompts without an `attempts` option.
  static const int _defaultAttempts = 3;

  /// Whether the cursor-driven prompt UI is available.
  ///
  /// Interactive line mode needs only readable stdin; the TUI prompt path also
  /// needs a terminal input stream and an ANSI-capable terminal output.
  bool get _interactiveUi {
    final promptHost = host;
    final inputIsTerminal = promptHost is ConsoleInputTerminalHost
        ? (promptHost as ConsoleInputTerminalHost).inputIsTerminal
        : true;
    return supportsInteractivePrompts(
      host.interactive,
      () => host.promptTerminal,
      inputIsTerminal: inputIsTerminal,
    );
  }

  /// Prompts for a yes/no response.
  bool confirm(String question, {bool defaultValue = true}) {
    if (!host.interactive) return defaultValue;

    final plain = !_interactiveUi;
    final suffix = defaultValue ? '[Y/n]' : '[y/N]';
    if (plain) {
      host.writelnErr('$question $suffix');
    } else {
      host.write('${_promptStyle().render(question)} $suffix ');
    }
    final input = (host.readConsoleLine() ?? '').trim().toLowerCase();
    return switch (input) {
      'y' || 'yes' => true,
      'n' || 'no' => false,
      _ => defaultValue,
    };
  }

  /// Prompts for validated text input.
  String ask(
    String question, {
    String? defaultValue,
    String? Function(String value)? validator,
    int attempts = 3,
  }) {
    if (!host.interactive) {
      if (defaultValue != null) return defaultValue;
      throw StateError('Cannot prompt in non-interactive mode.');
    }

    final plain = !_interactiveUi;
    final (value, ok) = _readLineValue<String>(
      plain: plain,
      attempts: attempts,
      writePrompt: () {
        final suffix = defaultValue == null ? '' : ' [$defaultValue]';
        if (plain) {
          host.writelnErr('$question$suffix:');
        } else {
          host.write('${_promptStyle().render(question)}$suffix: ');
        }
      },
      parse: (raw) {
        final value = raw.isEmpty ? (defaultValue ?? '') : raw;
        final error = validator?.call(value);
        return (value: error == null ? value : null, error: error);
      },
    );
    if (ok) return value!;

    // EOF: return a valid default, otherwise abort with a clear exception.
    if (defaultValue != null) {
      final error = validator?.call(defaultValue);
      if (error == null) return defaultValue;
      throw StateError(error);
    }
    throw StateError('Prompt cancelled: input closed.');
  }

  /// Prompts for secret input without echo.
  Future<String> secret(String question, {String? fallback}) async {
    if (!host.interactive) {
      if (fallback != null) return fallback;
      throw StateError('Cannot prompt in non-interactive mode.');
    }

    final configured = host.readConfiguredSecret(question, fallback: fallback);
    if (configured != null) return configured;

    if (!_interactiveUi) {
      // Non-TTY input cannot suppress echo; read one plain line instead of
      // entering raw mode / waiting for single-character TUI events.
      host.writelnErr(question);
      final line = host.readSecretLine();
      if (line != null) return line;
      if (fallback != null) return fallback;
      throw StateError('Password prompt cancelled.');
    }

    final result = await runPasswordPrompt(
      PasswordModel(
        prompt: question,
        styles: host.componentTheme.passwordStyles(host.renderConfig),
      ),
      host.promptTerminal,
    );
    if (result != null) return result;
    if (fallback != null) return fallback;
    throw StateError('Password prompt cancelled.');
  }

  /// Prompts for one or more choices using numbered text input.
  Object choice(
    String question, {
    required List<String> choices,
    int? defaultIndex,
    bool multiSelect = false,
  }) {
    if (!host.interactive) {
      if (defaultIndex != null &&
          defaultIndex >= 0 &&
          defaultIndex < choices.length) {
        return multiSelect
            ? <String>[choices[defaultIndex]]
            : choices[defaultIndex];
      }
      throw StateError('Cannot prompt in non-interactive mode.');
    }

    final plain = !_interactiveUi;
    final hasDefault =
        defaultIndex != null &&
        defaultIndex >= 0 &&
        defaultIndex < choices.length;
    _writeChoiceList(
      question,
      choices,
      display: (value) => value,
      plain: plain,
    );

    if (!multiSelect) {
      final prompt = hasDefault
          ? 'Select an option [$defaultIndex]'
          : 'Select an option';
      final (selected, ok) = _readLineValue<String>(
        plain: plain,
        attempts: _defaultAttempts,
        writePrompt: () => _writeLinePrompt(prompt, plain: plain),
        parse: (raw) => _parseSingleChoice(
          raw,
          choices,
          defaultIndex: hasDefault ? defaultIndex : null,
        ),
      );
      if (ok) return selected!;
      if (hasDefault) return choices[defaultIndex];
      throw StateError('Prompt cancelled: input closed.');
    }

    final prompt = hasDefault
        ? 'Select options (comma separated) [$defaultIndex]'
        : 'Select options (comma separated)';
    final (selected, ok) = _readLineValue<List<String>>(
      plain: plain,
      attempts: _defaultAttempts,
      writePrompt: () => _writeLinePrompt(prompt, plain: plain),
      parse: (raw) => _parseMultiChoice(
        raw,
        choices,
        defaults: hasDefault ? <int>[defaultIndex] : const <int>[],
      ),
    );
    if (ok) return selected ?? <String>[];
    if (hasDefault) return <String>[choices[defaultIndex]];
    throw StateError('Prompt cancelled: input closed.');
  }

  /// Prompts for a numeric value.
  Future<num> number(
    String question, {
    num? defaultValue,
    num? min,
    num? max,
    num step = 1,
    int attempts = 3,
    String hint = '',
  }) async {
    if (!host.interactive) {
      final validator = Validators.combine([
        Validators.required(),
        Validators.numeric(min: min, max: max),
      ]);
      final raw = defaultValue?.toString();
      if (raw == null) {
        throw StateError('Cannot prompt in non-interactive mode.');
      }
      final error = validator(raw);
      if (error != null) throw StateError(error);
      return num.parse(raw);
    }

    if (!_interactiveUi) {
      final label = defaultValue == null
          ? question
          : '$question [$defaultValue]';
      final hintSuffix = hint.isEmpty ? '' : ' ($hint)';
      final (value, ok) = _readLineValue<num>(
        plain: true,
        attempts: attempts,
        writePrompt: () => host.writelnErr('$label$hintSuffix:'),
        parse: (raw) {
          final input = raw.trim().isEmpty
              ? (defaultValue?.toString() ?? '')
              : raw.trim();
          final error = NumberInputModel.validateInput(
            input,
            min: min,
            max: max,
          );
          if (error != null) return (value: null, error: error);
          return (value: num.tryParse(input), error: null);
        },
      );
      if (ok && value != null) return value;
      if (defaultValue != null) {
        final raw = defaultValue.toString();
        final error = NumberInputModel.validateInput(raw, min: min, max: max);
        if (error != null) throw StateError(error);
        return num.parse(raw);
      }
      throw StateError('Number prompt cancelled.');
    }

    final result = await runNumberInputPrompt(
      NumberInputModel(
        prompt: question,
        defaultValue: defaultValue,
        min: min,
        max: max,
        step: step,
        hint: hint,
        styles: host.componentTheme.numberInputStyles(host.renderConfig),
      ),
      host.promptTerminal,
    );
    if (result != null) return result;
    if (defaultValue != null) return defaultValue;
    throw StateError('Number prompt cancelled.');
  }

  /// Runs an interactive single-select prompt.
  Future<T?> selectChoice<T>(
    String question, {
    required List<T> choices,
    int? defaultIndex,
    String Function(T)? display,
  }) async {
    if (!host.interactive) {
      if (defaultIndex != null &&
          defaultIndex >= 0 &&
          defaultIndex < choices.length) {
        return choices[defaultIndex];
      }
      throw StateError('Cannot prompt in non-interactive mode.');
    }
    if (!_interactiveUi) {
      final itemDisplay = display ?? (item) => item.toString();
      _writeChoiceList(question, choices, display: itemDisplay, plain: true);
      final hasDefault =
          defaultIndex != null &&
          defaultIndex >= 0 &&
          defaultIndex < choices.length;
      final initial = hasDefault ? defaultIndex : (choices.isEmpty ? null : 0);
      final prompt = initial == null
          ? 'Select an option'
          : 'Select an option [$initial]';
      final (value, ok) = _readLineValue<T>(
        plain: true,
        attempts: _defaultAttempts,
        writePrompt: () => host.writelnErr('$prompt:'),
        parse: (raw) => _parseSingleChoice(raw, choices, defaultIndex: initial),
      );
      return ok ? value : null;
    }
    return await runSelectPrompt(
      SelectModel<T>(
        items: choices,
        title: question,
        initialIndex: defaultIndex ?? 0,
        display: display,
        styles: _selectStyles(),
      ),
      host.promptTerminal,
    );
  }

  /// Runs an interactive multi-select prompt.
  Future<List<T>> multiSelectChoice<T>(
    String question, {
    required List<T> choices,
    List<int> defaultSelected = const [],
    String Function(T)? display,
  }) async {
    final defaults = defaultSelected
        .where((index) => index >= 0 && index < choices.length)
        .toSet();
    if (!host.interactive) {
      return defaults.map((index) => choices[index]).toList();
    }
    if (!_interactiveUi) {
      final itemDisplay = display ?? (item) => item.toString();
      _writeChoiceList(question, choices, display: itemDisplay, plain: true);
      final defaultList = defaults.toList();
      final suffix = defaultList.isEmpty ? '' : ' [${defaultList.join(', ')}]';
      final (value, ok) = _readLineValue<List<T>>(
        plain: true,
        attempts: _defaultAttempts,
        writePrompt: () =>
            host.writelnErr('Select options (comma separated)$suffix:'),
        parse: (raw) => _parseMultiChoice(raw, choices, defaults: defaultList),
      );
      if (!ok) return <T>[];
      return value ?? <T>[];
    }
    final result = await runMultiSelectPrompt(
      MultiSelectModel<T>(
        items: choices,
        title: question,
        initialIndex: defaults.isNotEmpty ? defaults.first : 0,
        initialSelected: defaults,
        display: display,
        styles: _multiSelectStyles(),
      ),
      host.promptTerminal,
    );
    return result ?? [];
  }

  /// Runs an interactive fuzzy-search prompt.
  Future<T?> search<T>(
    String question, {
    required List<T> items,
    String Function(T)? display,
    String placeholder = 'Type to search...',
    String noResultsText = 'No matches found',
  }) async {
    if (!host.interactive) {
      return items.isNotEmpty ? items.first : null;
    }
    if (!_interactiveUi) {
      final itemDisplay = display ?? (item) => item.toString();
      _writeChoiceList(question, items, display: itemDisplay, plain: true);
      if (items.isEmpty) return null;
      final (value, ok) = _readLineValue<T>(
        plain: true,
        attempts: _defaultAttempts,
        writePrompt: () => host.writelnErr('Select an option [0]:'),
        parse: (raw) => _parseSingleChoice(raw, items, defaultIndex: 0),
      );
      return ok ? value : null;
    }
    return await runSearchPrompt(
      SearchModel<T>(
        items: items,
        title: question,
        display: display,
        placeholder: placeholder,
        noResultsText: noResultsText,
        styles: _searchStyles(),
      ),
      host.promptTerminal,
    );
  }

  /// Runs an interactive multi-selection fuzzy-search prompt.
  Future<List<T>> multiSearch<T>(
    String question, {
    required List<T> items,
    String Function(T)? display,
    String placeholder = 'Type to search...',
    String noResultsText = 'No matches found',
    String? hint,
  }) async {
    if (!host.interactive) return [];
    if (!_interactiveUi) {
      final itemDisplay = display ?? (item) => item.toString();
      _writeChoiceList(question, items, display: itemDisplay, plain: true);
      final (value, ok) = _readLineValue<List<T>>(
        plain: true,
        attempts: _defaultAttempts,
        writePrompt: () => host.writelnErr('Select options (comma separated):'),
        parse: (raw) => _parseMultiChoice(raw, items),
      );
      if (!ok) return <T>[];
      return value ?? <T>[];
    }
    final result = await runMultiSearchPrompt(
      MultiSearchModel<T>(
        items: items,
        title: question,
        display: display,
        placeholder: placeholder,
        noResultsText: noResultsText,
        hint: hint ?? '(Space to toggle, ^a to toggle all, Enter to confirm)',
        styles: _searchStyles(),
      ),
      host.promptTerminal,
    );
    return result ?? [];
  }

  /// Runs an interactive searchable data-table prompt.
  Future<T?> dataTable<T>(
    String question, {
    required List<Column> columns,
    required List<T> items,
    required List<String> Function(T) rowBuilder,
    int pageSize = 10,
  }) async {
    if (!host.interactive) {
      return items.isNotEmpty ? items.first : null;
    }
    if (!_interactiveUi) {
      host.writelnErr(question);
      final header = columns.map((column) => column.title).join(' | ');
      if (header.isNotEmpty) host.writelnErr(header);
      for (var index = 0; index < items.length; index++) {
        host.writelnErr('  [$index] ${rowBuilder(items[index]).join(' | ')}');
      }
      if (items.isEmpty) return null;
      final (value, ok) = _readLineValue<T>(
        plain: true,
        attempts: _defaultAttempts,
        writePrompt: () => host.writelnErr('Select a row [0]:'),
        parse: (raw) => _parseSingleChoice(raw, items, defaultIndex: 0),
      );
      return ok ? value : null;
    }
    final themed = host.componentTheme.dataTableStyles(host.renderConfig);
    return await runDataTablePrompt<T>(
      DataTableModel<T>(
        items: items,
        columns: columns,
        rowBuilder: rowBuilder,
        title: question,
        pageSize: pageSize,
        styles: DataTableStyles(
          title: _resolve(themed.title, 'question'),
          prompt: _resolve(themed.prompt, 'info'),
          tableHeader: _resolve(themed.tableHeader, 'info'),
          tableCell: themed.tableCell,
          tableSelected: _resolve(themed.tableSelected, 'alert'),
          dimmed: _resolve(themed.dimmed, 'muted'),
          noResults: themed.noResults,
        ),
      ),
      host.promptTerminal,
    );
  }

  /// Runs an interactive suggestion prompt.
  Future<String?> suggest(
    String question, {
    required List<String> options,
    String placeholder = '',
    String? defaultValue,
    int scroll = 5,
    String hint = '',
  }) async {
    if (!host.interactive) return defaultValue;
    if (!_interactiveUi) {
      host.writelnErr(question);
      if (options.isNotEmpty) {
        host.writelnErr('Options:');
        for (final option in options) {
          host.writelnErr('  - $option');
        }
      }
      if (hint.isNotEmpty) host.writelnErr(hint);
      final suffix = defaultValue == null || defaultValue.isEmpty
          ? ''
          : ' [$defaultValue]';
      host.writelnErr('Value$suffix:');
      final raw = host.readConsoleLine();
      if (raw == null) return null;
      if (raw.trim().isEmpty) return defaultValue ?? '';
      return raw;
    }
    return await runSuggestPrompt(
      SuggestModel(
        prompt: question,
        options: options,
        placeholder: placeholder,
        defaultValue: defaultValue ?? '',
        scroll: scroll,
        hint: hint,
        styles: _suggestStyles(),
      ),
      host.promptTerminal,
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Line-mode helpers
  // ───────────────────────────────────────────────────────────────────────────

  /// Reads and parses one line, re-prompting up to [attempts] times.
  ///
  /// Returns `(value, true)` on success and `(null, false)` when the input
  /// source reaches EOF before a valid line. Throws [StateError] after all
  /// attempts fail validation, matching [ask]'s bounded retry semantics.
  (T?, bool) _readLineValue<T>({
    required bool plain,
    required void Function() writePrompt,
    required ({T? value, String? error}) Function(String raw) parse,
    required int attempts,
  }) {
    for (var attempt = 0; attempt < attempts; attempt++) {
      writePrompt();
      final raw = host.readConsoleLine();
      if (raw == null) return (null, false);
      final result = parse(raw);
      if (result.error == null) return (result.value, true);
      _writeLineError(result.error!, plain: plain);
    }
    throw StateError('Too many invalid attempts.');
  }

  void _writeLinePrompt(String label, {required bool plain}) {
    if (plain) {
      host.writelnErr('$label:');
    } else {
      host.write('${_promptStyle().render(label)}: ');
    }
  }

  void _writeLineError(String message, {required bool plain}) {
    if (plain) {
      host.writelnErr('Error: $message');
    } else {
      host.writelnErr(_styleFor('error').render('Error: $message'));
    }
  }

  void _writeChoiceList<T>(
    String question,
    List<T> choices, {
    required String Function(T) display,
    required bool plain,
  }) {
    final title = plain ? question : _promptStyle().render(question);
    if (plain) {
      host.writelnErr(title);
      for (var index = 0; index < choices.length; index++) {
        host.writelnErr('  [$index] ${display(choices[index])}');
      }
      return;
    }
    host.writeln(title);
    for (var index = 0; index < choices.length; index++) {
      host.writeln('  [$index] ${display(choices[index])}');
    }
  }

  ({T? value, String? error}) _parseSingleChoice<T>(
    String raw,
    List<T> choices, {
    int? defaultIndex,
  }) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty && defaultIndex != null) {
      if (defaultIndex >= 0 && defaultIndex < choices.length) {
        return (value: choices[defaultIndex], error: null);
      }
      return (value: null, error: 'Invalid selection: $raw');
    }
    final index = int.tryParse(trimmed);
    if (index == null || index < 0 || index >= choices.length) {
      return (value: null, error: 'Invalid selection: $raw');
    }
    return (value: choices[index], error: null);
  }

  ({List<T>? value, String? error}) _parseMultiChoice<T>(
    String raw,
    List<T> choices, {
    List<int> defaults = const <int>[],
  }) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      final selected = <T>[];
      for (final index in defaults) {
        if (index >= 0 && index < choices.length) {
          selected.add(choices[index]);
        }
      }
      return (value: selected, error: null);
    }
    final selected = <T>[];
    for (final part in trimmed.split(',')) {
      final token = part.trim();
      if (token.isEmpty) continue;
      final index = int.tryParse(token);
      if (index == null || index < 0 || index >= choices.length) {
        return (value: null, error: 'Invalid selection: $token');
      }
      selected.add(choices[index]);
    }
    return (value: selected, error: null);
  }

  Style _promptStyle() => _styleFor(
    'question',
    themed: host.componentTheme.promptStyle(host.renderConfig),
  );

  Style _styleFor(String role, {Style? themed}) => resolveConsoleComponentStyle(
    themed ?? host.componentTheme.errorStyle(host.renderConfig),
    host.getStyle(role),
  );

  Style _resolve(Style themed, String role) =>
      resolveConsoleComponentStyle(themed, host.getStyle(role));

  SelectStyles _selectStyles() {
    final themed = host.componentTheme.selectStyles(host.renderConfig);
    return SelectStyles(
      title: _resolve(themed.title, 'question'),
      item: themed.item,
      selectedItem: themed.selectedItem,
      cursor: themed.cursor,
      dimmed: _resolve(themed.dimmed, 'muted'),
      cursorPrefix: themed.cursorPrefix,
      itemPrefix: themed.itemPrefix,
    );
  }

  MultiSelectStyles _multiSelectStyles() {
    final themed = host.componentTheme.multiSelectStyles(host.renderConfig);
    return MultiSelectStyles(
      title: _resolve(themed.title, 'question'),
      item: themed.item,
      highlightedItem: themed.highlightedItem,
      selectedIcon: themed.selectedIcon,
      unselectedIcon: themed.unselectedIcon,
      dimmed: _resolve(themed.dimmed, 'muted'),
      cursorPrefix: themed.cursorPrefix,
      selectedIconChar: themed.selectedIconChar,
      unselectedIconChar: themed.unselectedIconChar,
    );
  }

  SearchStyles _searchStyles() {
    final themed = host.componentTheme.searchStyles(host.renderConfig);
    return SearchStyles(
      title: _resolve(themed.title, 'question'),
      prompt: _resolve(themed.prompt, 'info'),
      item: themed.item,
      selectedItem: themed.selectedItem,
      matchHighlight: themed.matchHighlight,
      cursor: themed.cursor,
      dimmed: _resolve(themed.dimmed, 'muted'),
      noResults: themed.noResults,
      selectedIcon: themed.selectedIcon,
      unselectedIcon: themed.unselectedIcon,
      selectedIconChar: themed.selectedIconChar,
      unselectedIconChar: themed.unselectedIconChar,
      cursorPrefix: themed.cursorPrefix,
      itemPrefix: themed.itemPrefix,
    );
  }

  SuggestStyles _suggestStyles() {
    final themed = host.componentTheme.suggestStyles(host.renderConfig);
    return SuggestStyles(
      title: _resolve(themed.title, 'question'),
      value: themed.value,
      placeholder: themed.placeholder,
      highlighted: themed.highlighted,
      suggestion: themed.suggestion,
      hint: themed.hint,
      dimmed: _resolve(themed.dimmed, 'muted'),
      pointer: themed.pointer,
    );
  }
}
