import '../tui/bubbles/list.dart';
import '../tui/cmd.dart';
import '../tui/key_binding.dart';
import '../tui/model.dart';
import '../tui/msg.dart';
import '../tui/program.dart';
import 'cli_environment.dart';
import 'example_runner.dart';
import 'examples_registry.dart';

/// One selectable row in the examples picker.
///
/// [filterValue] exposes id, kind, title, and summary so the existing
/// [ListModel] default filter (backed by `IncrementalFilter`) searches all of
/// them without a separate list engine.
class ExamplePickerItem implements ListItem {
  /// Creates a picker row for [entry].
  ExamplePickerItem(this.entry);

  /// The registry entry represented by this row.
  final ExampleEntry entry;

  @override
  String filterValue() =>
      '${entry.id}  [${entry.kind.name}] ${entry.title} - ${entry.summary}';

  @override
  String toString() => entry.id;
}

/// TEA model for the interactive examples picker.
///
/// The model delegates listing, filtering, pagination, selection, status, and
/// help rendering to [ListModel]. It adds only the picker state machine:
/// activation records a run request and quits the current Program so the
/// caller can release the terminal, run the child with inherited stdio, and
/// re-enter a fresh Program with the same model (preserving query, selection,
/// and status).
class ExamplesPickerModel implements Model {
  /// Creates a picker model over [entries].
  ExamplesPickerModel({required List<ExampleEntry> entries, String? title})
    : entries = List.unmodifiable(entries),
      list = ListModel(
        keyMap: ListKeyMap(
          quit: KeyBinding(
            keys: const ['q', 'esc'],
            help: const Help(key: 'q/esc', desc: 'quit'),
          ),
          // Esc quits while browsing; while filtering it still cancels the
          // filter through `cancelWhileFiltering`.
          clearFilter: KeyBinding(keys: const []),
          filter: KeyBinding(
            keys: const ['/'],
            help: const Help(key: '/', desc: 'search'),
          ),
        ),
        title: title ?? 'Artisanal examples',
        itemNameSingular: 'example',
        itemNamePlural: 'examples',
      ) {
    list.items = [for (final entry in entries) ExamplePickerItem(entry)];
    list.onActivate = (index, item) {
      if (item is ExamplePickerItem) {
        _pendingRun = item.entry;
        return Cmd.quit();
      }
      return null;
    };
  }

  /// Entries shown by the picker.
  final List<ExampleEntry> entries;

  /// The reused Bubble Tea list component (filtering + navigation + view).
  final ListModel list;

  ExampleEntry? _pendingRun;
  bool _exitRequested = false;

  /// Whether the user explicitly quit the picker (q, Esc, Ctrl+C, Interrupt).
  bool get exitRequested => _exitRequested;

  /// The entry selected for execution by the latest activation, if any.
  ExampleEntry? get pendingRun => _pendingRun;

  /// Current filter query (empty when no filter has been entered).
  String get filterValue => list.filterValue;

  /// The entry currently under the cursor, if any.
  ExampleEntry? get selectedEntry {
    final item = list.selectedItem;
    return item is ExamplePickerItem ? item.entry : null;
  }

  /// Index of the highlighted row in the visible list.
  int get selectedIndex => list.index;

  /// Current picker status message (child exit result or error).
  String get statusMessage => list.statusMessage;

  /// Sets a persistent status message shown in the picker title bar.
  void showStatus(String message) {
    list.newStatusMessage(message);
  }

  /// Consumes and returns the entry selected for execution.
  ExampleEntry? takePendingRun() {
    final entry = _pendingRun;
    _pendingRun = null;
    return entry;
  }

  @override
  Cmd? init() => null;

  @override
  (Model, Cmd?) update(Msg msg) {
    if (msg is InterruptMsg) {
      _exitRequested = true;
      return (this, Cmd.quit());
    }
    if (msg is KeyMsg) {
      // Ctrl+C always exits the picker; q/Esc exits while browsing or with an
      // accepted filter. Inside the filter input those keys edit/cancel.
      if (keyMatches(msg.key, [list.keyMap.forceQuit])) {
        _exitRequested = true;
        return (this, Cmd.quit());
      }
      if (!list.settingFilter && keyMatches(msg.key, [list.keyMap.quit])) {
        _exitRequested = true;
        return (this, Cmd.quit());
      }
    }
    if (msg is WindowSizeMsg) {
      list.setSize(msg.width, msg.height);
      return (this, null);
    }

    final (_, cmd) = list.update(msg);
    return (this, cmd);
  }

  @override
  String view() => list.view();
}

/// Runs the picker Program -> child process -> picker Program loop.
///
/// Each picker Program exits cleanly before a child runs, so only one owner
/// reads stdin at a time and the child inherits a restored terminal. The same
/// [ExamplesPickerModel] (and therefore [ListModel] query and selection) is
/// passed to the next Program instance.
class ExamplesPickerSession {
  /// Creates a session over [registry] at [location].
  ExamplesPickerSession({
    required this.environment,
    required this.registry,
    required this.location,
    InteractiveProgramRunner? runInteractive,
  }) : _runInteractive =
           runInteractive ??
           environment.runInteractive ??
           _defaultRunInteractive;

  /// Host environment and child-process seam.
  final CliEnvironment environment;

  /// Validated examples registry.
  final ExamplesRegistry registry;

  /// Registry location used as the working directory for example runs.
  final ExamplesRegistryLocation location;

  final InteractiveProgramRunner _runInteractive;

  static Future<void> _defaultRunInteractive(Model model) =>
      runProgram<Model>(model);

  /// Runs the picker until the user quits; returns the CLI exit code.
  ///
  /// A child's non-zero exit code is surfaced as picker status and does not
  /// terminate the picker or the CLI.
  Future<int> run() async {
    final model = ExamplesPickerModel(entries: registry.entries);
    while (true) {
      await _runInteractive(model);
      final selected = model.takePendingRun();
      if (selected == null) return 0;

      final result = await runExampleEntry(
        environment: environment,
        location: location,
        entry: selected,
      );
      if (result.error != null) {
        final reason = result.error!.split('\n').first;
        model.showStatus('${selected.id}: $reason');
      } else if (result.exitCode == 0) {
        model.showStatus('Ran ${selected.id}');
      } else {
        model.showStatus('${selected.id} exited with code ${result.exitCode}');
      }
    }
  }
}
