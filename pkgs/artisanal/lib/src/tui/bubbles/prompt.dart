import 'dart:async';

import '../cmd.dart';
import '../component.dart';
import '../msg.dart';
import '../view.dart' as tui_view;
import '../program.dart';
import '../program_option.dart';
import '../terminal.dart';
import 'anticipate.dart';
import 'confirm.dart';
import 'data_table.dart';
import 'number_input.dart';
import 'password.dart';
import 'search.dart';
import 'select.dart';
import 'spinner.dart';
import 'suggest.dart';
import 'textinput.dart';
import 'textarea.dart';
import 'wizard.dart';

/// Shared defaults for "artisanal-style" prompts that run a single bubble and
/// return a value.
///
/// Prompts run in inline mode to preserve the artisanal command UX (print output
/// above/between prompts), while still using the Bubble Tea event loop.
///
/// Signal handlers are enabled so that Ctrl+C (SIGINT) is intercepted by the
/// running [Program] rather than killing the Dart process immediately.  Each
/// prompt wrapper handles [InterruptMsg] by completing its controller with
/// `null` and issuing [Cmd.quit()], which triggers [Program._cleanup()] and
/// restores the terminal to a clean state before the process exits.
final promptProgramOptions = ProgramOption.group([
  .inline(),
  .showCursor(),
  .fps(20),
  .noMouse(),
  .bracketedPaste(false),
  .signalHandlers(),
  .sendInterrupt(),
  .keepStdinOpen(),
  .ultravioletRenderer(false),
  .ultravioletInputDecoder(false),
]);

/// Inline prompt with wheel and trackpad support.
final dataTablePromptOptions = ProgramOption.group([
  promptProgramOptions,
  .mouseCellMotion(),
]);

/// Full-screen editor using the UV renderer and decoder.
final textareaPromptOptions = ProgramOption.group([
  .fullScreen(),
  .hideCursor(),
  .fps(60),
  .noMouse(),
  .bracketedPaste(),
  .signalHandlers(),
  .sendInterrupt(),
  .keepStdinOpen(),
  .ultravioletRenderer(true),
  .ultravioletInputDecoder(true),
]);

/// Runs a [PasswordModel] and resolves to the submitted password, or `null` if
/// cancelled.
Future<String?> runPasswordPrompt(
  PasswordModel model,
  Terminal terminal, {
  List<ProgramOption> options = const [],
}) async {
  final controller = _PromptController<String?>();
  final program = Program(
    _PasswordPromptModel(model, controller),
    options: [promptProgramOptions, ...options],
    host: ProgramHost.terminal(terminal),
  );
  await program.run();
  return await controller.future;
}

/// Runs a [PasswordConfirmModel] and resolves to the submitted password, or
/// `null` if cancelled.
Future<String?> runPasswordConfirmPrompt(
  PasswordConfirmModel model,
  Terminal terminal, {
  List<ProgramOption> options = const [],
}) async {
  final controller = _PromptController<String?>();
  final program = Program(
    _PasswordConfirmPromptModel(model, controller),
    options: [promptProgramOptions, ...options],
    host: ProgramHost.terminal(terminal),
  );
  await program.run();
  return await controller.future;
}

/// Runs a [SelectModel] and resolves to the selected item, or `null` if
/// cancelled.
Future<T?> runSelectPrompt<T>(
  SelectModel<T> model,
  Terminal terminal, {
  List<ProgramOption> options = const [],
}) async {
  final controller = _PromptController<T?>();
  final program = Program(
    _SelectPromptModel<T>(model, controller),
    options: [promptProgramOptions, ...options],
    host: ProgramHost.terminal(terminal),
  );
  await program.run();
  return await controller.future;
}

/// Runs a [MultiSelectModel] and resolves to the selected items, or `null` if
/// cancelled.
Future<List<T>?> runMultiSelectPrompt<T>(
  MultiSelectModel<T> model,
  Terminal terminal, {
  List<ProgramOption> options = const [],
}) async {
  final controller = _PromptController<List<T>?>();
  final program = Program(
    _MultiSelectPromptModel<T>(model, controller),
    options: [promptProgramOptions, ...options],
    host: ProgramHost.terminal(terminal),
  );
  await program.run();
  return await controller.future;
}

/// Runs a [ConfirmModel] and resolves to the selected value, or `null` if
/// cancelled.
Future<bool?> runConfirmPrompt(
  ConfirmModel model,
  Terminal terminal, {
  List<ProgramOption> options = const [],
}) async {
  final controller = _PromptController<bool?>();
  final program = Program(
    _ConfirmPromptModel(model, controller),
    options: [promptProgramOptions, ...options],
    host: ProgramHost.terminal(terminal),
  );
  await program.run();
  return await controller.future;
}

/// Runs a [SearchModel] and resolves to the selected item, or `null` if
/// cancelled.
Future<T?> runSearchPrompt<T>(
  SearchModel<T> model,
  Terminal terminal, {
  List<ProgramOption> options = const [],
}) async {
  final controller = _PromptController<T?>();
  final program = Program(
    _SearchPromptModel<T>(model, controller),
    options: [promptProgramOptions, ...options],
    host: ProgramHost.terminal(terminal),
  );
  await program.run();
  return await controller.future;
}

/// Runs a [MultiSearchModel] and resolves to the selected items, or `null` if
/// cancelled.
Future<List<T>?> runMultiSearchPrompt<T>(
  MultiSearchModel<T> model,
  Terminal terminal, {
  List<ProgramOption> options = const [],
}) async {
  final controller = _PromptController<List<T>?>();
  final program = Program(
    _MultiSearchPromptModel<T>(model, controller),
    options: [promptProgramOptions, ...options],
    host: ProgramHost.terminal(terminal),
  );
  await program.run();
  return await controller.future;
}

/// Runs a [DataTableModel] and resolves to the selected item, or `null` if
/// cancelled.
Future<T?> runDataTablePrompt<T>(
  DataTableModel<T> model,
  Terminal terminal, {
  List<ProgramOption> options = const [],
}) async {
  final controller = _PromptController<T?>();
  final program = Program(
    _DataTablePromptModel<T>(model, controller),
    options: [dataTablePromptOptions, ...options],
    host: ProgramHost.terminal(terminal),
  );
  await program.run();
  return await controller.future;
}

/// Runs an [AnticipateModel] and resolves to the accepted value, or `null` if
/// cancelled.
Future<String?> runAnticipatePrompt(
  AnticipateModel model,
  Terminal terminal, {
  List<ProgramOption> options = const [],
}) async {
  final controller = _PromptController<String?>();
  final program = Program(
    _AnticipatePromptModel(model, controller),
    options: [promptProgramOptions, ...options],
    host: ProgramHost.terminal(terminal),
  );
  await program.run();
  return await controller.future;
}

/// Runs a [TextInputModel] and resolves to the submitted value, or `null` if
/// cancelled.
Future<String?> runTextInputPrompt(
  TextInputModel model,
  Terminal terminal, {
  List<ProgramOption> options = const [],
}) async {
  final controller = _PromptController<String?>();
  final program = Program(
    _TextInputPromptModel(model, controller),
    options: [promptProgramOptions, ...options],
    host: ProgramHost.terminal(terminal),
  );
  await program.run();
  return await controller.future;
}

/// Runs a [TextAreaModel] and resolves to the submitted value, or `null` if
/// cancelled.
///
/// By default, `ctrl+s` submits and `esc` cancels.
Future<String?> runTextAreaPrompt(
  TextAreaModel model,
  Terminal terminal, {
  List<ProgramOption> options = const [],
}) async {
  final controller = _PromptController<String?>();
  final program = Program(
    _TextAreaPromptModel(model, controller),
    options: [textareaPromptOptions, ...options],
    host: ProgramHost.terminal(terminal),
  );
  await program.run();
  return await controller.future;
}

/// Runs a [WizardModel] and resolves to the final answers, or `null` if
/// cancelled.
Future<Map<String, dynamic>?> runWizardPrompt(
  WizardModel model,
  Terminal terminal, {
  List<ProgramOption> options = const [],
}) async {
  final controller = _PromptController<Map<String, dynamic>?>();
  final program = Program(
    _WizardPromptModel(model, controller),
    options: [promptProgramOptions, ...options],
    host: ProgramHost.terminal(terminal),
  );
  await program.run();
  return await controller.future;
}

/// Runs an animated spinner while executing [task], returning its result.
Future<T> runSpinnerTask<T>({
  required String message,
  required Future<T> Function() task,
  Spinner spinner = Spinners.miniDot,
  required Terminal terminal,
  List<ProgramOption> options = const [],
}) async {
  final controller = _PromptController<T>();
  // Pre-attach an error listener so that if [_SpinnerTaskModel] calls
  // [completeError] while the program is still running (e.g. on InterruptMsg),
  // Dart's async machinery does not flag the future as an unhandled error
  // before [program.run()] returns and we reach the `await controller.future`
  // below.  The separate listener does NOT swallow the error — the `await`
  // below will still throw as expected.
  final resultFuture = controller.future
    ..ignore(); // registers a no-op error listener; original future is intact
  final program = Program(
    _SpinnerTaskModel<T>(
      message: message,
      task: task,
      spinner: spinner,
      controller: controller,
    ),
    options: [promptProgramOptions, ...options],
    host: ProgramHost.terminal(terminal),
  );
  await program.run();
  return await resultFuture;
}

class _PromptController<T> {
  final Completer<T> _completer = Completer<T>();

  bool get isCompleted => _completer.isCompleted;

  Future<T> get future => _completer.future;

  void complete(T value) {
    if (_completer.isCompleted) return;
    _completer.complete(value);
  }

  void completeError(Object error, StackTrace stackTrace) {
    if (_completer.isCompleted) return;
    _completer.completeError(error, stackTrace);
  }
}

class _PasswordPromptModel extends ViewComponent {
  _PasswordPromptModel(this._model, this._controller);

  PasswordModel _model;
  final _PromptController<String?> _controller;

  @override
  Cmd? init() => _model.init();

  @override
  (_PasswordPromptModel, Cmd?) update(Msg msg) {
    if (_controller.isCompleted) return (this, null);

    if (msg is InterruptMsg) {
      _controller.complete(null);
      return (this, Cmd.quit());
    }

    if (msg is PasswordSubmittedMsg) {
      _controller.complete(msg.password);
      return (this, Cmd.quit());
    }

    if (msg is PasswordCancelledMsg) {
      _controller.complete(null);
      return (this, Cmd.quit());
    }

    final (newModel, cmd) = _model.update(msg);
    _model = newModel;
    return (this, cmd);
  }

  @override
  String view() {
    final Object v = _model.view();
    if (v is tui_view.View) return v.content;
    return v.toString();
  }
}

class _PasswordConfirmPromptModel extends ViewComponent {
  _PasswordConfirmPromptModel(this._model, this._controller);

  PasswordConfirmModel _model;
  final _PromptController<String?> _controller;

  @override
  Cmd? init() => _model.init();

  @override
  (_PasswordConfirmPromptModel, Cmd?) update(Msg msg) {
    if (_controller.isCompleted) return (this, null);

    if (msg is InterruptMsg) {
      _controller.complete(null);
      return (this, Cmd.quit());
    }

    if (msg is PasswordSubmittedMsg) {
      _controller.complete(msg.password);
      return (this, Cmd.quit());
    }

    if (msg is PasswordCancelledMsg) {
      _controller.complete(null);
      return (this, Cmd.quit());
    }

    final (newModel, cmd) = _model.update(msg);
    _model = newModel;
    return (this, cmd);
  }

  @override
  String view() {
    final Object v = _model.view();
    if (v is tui_view.View) return v.content;
    return v.toString();
  }
}

class _ConfirmPromptModel extends ViewComponent {
  _ConfirmPromptModel(this._model, this._controller);

  ConfirmModel _model;
  final _PromptController<bool?> _controller;

  @override
  Cmd? init() => _model.init();

  @override
  (_ConfirmPromptModel, Cmd?) update(Msg msg) {
    if (_controller.isCompleted) return (this, null);

    if (msg is InterruptMsg) {
      _controller.complete(null);
      return (this, Cmd.quit());
    }

    if (msg is ConfirmResultMsg) {
      _controller.complete(msg.confirmed);
      return (this, Cmd.quit());
    }

    if (msg is ConfirmCancelledMsg) {
      _controller.complete(null);
      return (this, Cmd.quit());
    }

    final (newModel, cmd) = _model.update(msg);
    _model = newModel;
    return (this, cmd);
  }

  @override
  String view() {
    final Object v = _model.view();
    if (v is tui_view.View) return v.content;
    return v.toString();
  }
}

class _SelectPromptModel<T> extends ViewComponent {
  _SelectPromptModel(this._model, this._controller);

  SelectModel<T> _model;
  final _PromptController<T?> _controller;

  @override
  Cmd? init() => _model.init();

  @override
  (_SelectPromptModel<T>, Cmd?) update(Msg msg) {
    if (_controller.isCompleted) return (this, null);

    if (msg is InterruptMsg) {
      _controller.complete(null);
      return (this, Cmd.quit());
    }

    if (msg is SelectionMadeMsg<T>) {
      _controller.complete(msg.item);
      return (this, Cmd.quit());
    }

    if (msg is SelectionCancelledMsg) {
      _controller.complete(null);
      return (this, Cmd.quit());
    }

    final (newModel, cmd) = _model.update(msg);
    _model = newModel;
    return (this, cmd);
  }

  @override
  String view() {
    final Object v = _model.view();
    if (v is tui_view.View) return v.content;
    return v.toString();
  }
}

class _SearchPromptModel<T> extends ViewComponent {
  _SearchPromptModel(this._model, this._controller);

  SearchModel<T> _model;
  final _PromptController<T?> _controller;

  @override
  Cmd? init() => _model.init();

  @override
  (_SearchPromptModel<T>, Cmd?) update(Msg msg) {
    if (_controller.isCompleted) return (this, null);

    if (msg is InterruptMsg) {
      _controller.complete(null);
      return (this, Cmd.quit());
    }

    if (msg is SearchSelectionMadeMsg<T>) {
      _controller.complete(msg.item);
      return (this, Cmd.quit());
    }

    if (msg is SearchCancelledMsg) {
      _controller.complete(null);
      return (this, Cmd.quit());
    }

    final (newModel, cmd) = _model.update(msg);
    _model = newModel;
    return (this, cmd);
  }

  @override
  String view() {
    final Object v = _model.view();
    if (v is tui_view.View) return v.content;
    return v.toString();
  }
}

class _MultiSearchPromptModel<T> extends ViewComponent {
  _MultiSearchPromptModel(this._model, this._controller);

  MultiSearchModel<T> _model;
  final _PromptController<List<T>?> _controller;

  @override
  Cmd? init() => _model.init();

  @override
  (_MultiSearchPromptModel<T>, Cmd?) update(Msg msg) {
    if (_controller.isCompleted) return (this, null);

    if (msg is InterruptMsg) {
      _controller.complete(null);
      return (this, Cmd.quit());
    }

    if (msg is MultiSearchSelectionMadeMsg<T>) {
      _controller.complete(msg.items);
      return (this, Cmd.quit());
    }

    if (msg is SearchCancelledMsg) {
      _controller.complete(null);
      return (this, Cmd.quit());
    }

    final (newModel, cmd) = _model.update(msg);
    _model = newModel;
    return (this, cmd);
  }

  @override
  String view() {
    final Object v = _model.view();
    if (v is tui_view.View) return v.content;
    return v.toString();
  }
}

class _AnticipatePromptModel extends ViewComponent {
  _AnticipatePromptModel(this._model, this._controller);

  AnticipateModel _model;
  final _PromptController<String?> _controller;

  // Guard: init() is called AFTER two startup messages (WindowSizeMsg,
  // ColorProfileMsg) are already dispatched. Without this flag the
  // `!_model.focused` completion check below would fire immediately on
  // those pre-init messages because the model starts unfocused.
  bool _initDone = false;

  @override
  Cmd? init() {
    _model = _model.focus();
    _initDone = true;
    return _model.init();
  }

  @override
  (_AnticipatePromptModel, Cmd?) update(Msg msg) {
    if (_controller.isCompleted) return (this, null);

    if (msg is InterruptMsg) {
      _controller.complete(null);
      return (this, Cmd.quit());
    }

    if (msg is KeyMsg &&
        (msg.key.type == KeyType.escape ||
            (msg.key.ctrl &&
                msg.key.runes.isNotEmpty &&
                msg.key.runes.first == 0x63))) {
      _controller.complete(null);
      return (this, Cmd.quit());
    }

    final (newModel, cmd) = _model.update(msg);
    _model = newModel;

    // Anticipate "completes" when it loses focus — but only after init() has
    // run (the model starts unfocused; init() calls focus() before the first
    // user-visible message).
    if (_initDone && !_model.focused) {
      final value = _model.value.isEmpty ? null : _model.value;
      _controller.complete(value);
      return (this, Cmd.quit());
    }

    return (this, cmd);
  }

  @override
  String view() {
    final Object v = _model.view();
    if (v is tui_view.View) return v.content;
    return v.toString();
  }
}

class _TextInputPromptModel extends ViewComponent {
  _TextInputPromptModel(this._model, this._controller);

  TextInputModel _model;
  final _PromptController<String?> _controller;

  @override
  Cmd? init() => _model.focus();

  @override
  (_TextInputPromptModel, Cmd?) update(Msg msg) {
    if (_controller.isCompleted) return (this, null);

    if (msg is InterruptMsg) {
      _controller.complete(null);
      return (this, Cmd.quit());
    }

    if (msg is KeyMsg) {
      if (msg.key.type == KeyType.enter) {
        _controller.complete(_model.value);
        return (this, Cmd.quit());
      }

      if (msg.key.type == KeyType.escape ||
          (msg.key.ctrl &&
              msg.key.runes.isNotEmpty &&
              msg.key.runes.first == 0x63)) {
        _controller.complete(null);
        return (this, Cmd.quit());
      }
    }

    final (newModel, cmd) = _model.update(msg);
    _model = newModel;
    return (this, cmd);
  }

  @override
  String view() {
    final Object v = _model.view();
    if (v is tui_view.View) return v.content;
    return v.toString();
  }
}

class _MultiSelectPromptModel<T> extends ViewComponent {
  _MultiSelectPromptModel(this._model, this._controller);

  MultiSelectModel<T> _model;
  final _PromptController<List<T>?> _controller;

  @override
  Cmd? init() => _model.init();

  @override
  (_MultiSelectPromptModel<T>, Cmd?) update(Msg msg) {
    if (_controller.isCompleted) return (this, null);

    if (msg is InterruptMsg) {
      _controller.complete(null);
      return (this, Cmd.quit());
    }

    if (msg is MultiSelectionMadeMsg<T>) {
      _controller.complete(msg.items);
      return (this, Cmd.quit());
    }

    if (msg is SelectionCancelledMsg) {
      _controller.complete(null);
      return (this, Cmd.quit());
    }

    final (newModel, cmd) = _model.update(msg);
    _model = newModel;
    return (this, cmd);
  }

  @override
  String view() {
    final Object v = _model.view();
    if (v is tui_view.View) return v.content;
    return v.toString();
  }
}

class _TextAreaPromptModel extends ViewComponent {
  _TextAreaPromptModel(this._model, this._controller);

  TextAreaModel _model;
  final _PromptController<String?> _controller;

  @override
  Cmd? init() => _model.focus();

  @override
  (_TextAreaPromptModel, Cmd?) update(Msg msg) {
    if (_controller.isCompleted) return (this, null);

    if (msg is InterruptMsg) {
      _controller.complete(null);
      return (this, Cmd.quit());
    }

    if (msg is KeyMsg) {
      if (msg.key.type == KeyType.escape ||
          (msg.key.ctrl &&
              msg.key.runes.isNotEmpty &&
              msg.key.runes.first == 0x63)) {
        _controller.complete(null);
        return (this, Cmd.quit());
      }

      // Ctrl+S to submit (mirrors common editor save shortcut).
      if (msg.key.runes.isNotEmpty &&
          (msg.key.runes.first == 0x73 || msg.key.runes.first == 0x13) &&
          (msg.key.ctrl || msg.key.runes.first == 0x13)) {
        _controller.complete(_model.value);
        return (this, Cmd.quit());
      }
    }

    final (newModel, cmd) = _model.update(msg);
    _model = newModel;
    return (this, cmd);
  }

  @override
  String view() {
    final Object v = _model.view();
    if (v is tui_view.View) return v.content;
    return v.toString();
  }
}

class _WizardPromptModel extends ViewComponent {
  _WizardPromptModel(this._model, this._controller);

  WizardModel _model;
  final _PromptController<Map<String, dynamic>?> _controller;

  @override
  Cmd? init() => _model.init();

  @override
  (_WizardPromptModel, Cmd?) update(Msg msg) {
    if (_controller.isCompleted) return (this, null);

    if (msg is InterruptMsg) {
      _controller.complete(null);
      return (this, Cmd.quit());
    }

    if (msg is WizardCompletedMsg) {
      _controller.complete(msg.answers);
      return (this, Cmd.quit());
    }

    if (msg is WizardCancelledMsg) {
      _controller.complete(null);
      return (this, Cmd.quit());
    }

    final (newModel, cmd) = _model.update(msg);
    _model = newModel;
    return (this, cmd);
  }

  @override
  String view() => _model.view();
}

class _SpinnerTaskDoneMsg<T> extends Msg {
  const _SpinnerTaskDoneMsg(this.result);

  final T result;
}

class _SpinnerTaskErrorMsg extends Msg {
  const _SpinnerTaskErrorMsg(this.error, this.stackTrace);

  final Object error;
  final StackTrace stackTrace;
}

class _SpinnerTaskModel<T> extends ViewComponent {
  _SpinnerTaskModel({
    required this.message,
    required this.task,
    required Spinner spinner,
    required this._controller,
  }) : _spinner = SpinnerModel(spinner: spinner);

  final String message;
  final Future<T> Function() task;

  SpinnerModel _spinner;
  final _PromptController<T> _controller;

  @override
  Cmd? init() {
    // Use ParallelCmd to run both commands through Program's command execution.
    // This ensures both commands start independently rather than Cmd.batch
    // waiting for all to complete before returning any messages.
    //
    // The spinner uses chained tick commands (each tick schedules the next)
    // while the task runs in parallel. When the task completes and Cmd.quit()
    // is returned, the program stops and pending tick commands are discarded.
    return ParallelCmd([
      // Start spinner animation - uses chained ticks internally
      _spinner.tick(),
      // Task runs in parallel
      Cmd.perform<T>(
        task,
        onSuccess: (result) => _SpinnerTaskDoneMsg<T>(result),
        onError: (error, stack) => _SpinnerTaskErrorMsg(error, stack),
      ),
    ]);
  }

  @override
  (_SpinnerTaskModel<T>, Cmd?) update(Msg msg) {
    if (_controller.isCompleted) return (this, null);

    if (msg is InterruptMsg) {
      _controller.completeError(ProgramCancelledError(), StackTrace.empty);
      return (this, Cmd.quit());
    }

    if (msg is _SpinnerTaskDoneMsg<T>) {
      _controller.complete(msg.result);
      return (this, Cmd.quit());
    }

    if (msg is _SpinnerTaskErrorMsg) {
      _controller.completeError(msg.error, msg.stackTrace);
      return (this, Cmd.quit());
    }

    // Update spinner - this returns the next tick command to continue animation
    final (newSpinner, cmd) = _spinner.update(msg);
    _spinner = newSpinner;
    return (this, cmd);
  }

  @override
  String view() => '${_spinner.view()} $message';
}

class _DataTablePromptModel<T> extends ViewComponent {
  _DataTablePromptModel(this._model, this._controller);

  DataTableModel<T> _model;
  final _PromptController<T?> _controller;

  @override
  Cmd? init() => _model.init();

  @override
  (_DataTablePromptModel<T>, Cmd?) update(Msg msg) {
    if (_controller.isCompleted) return (this, null);

    if (msg is InterruptMsg) {
      _controller.complete(null);
      return (this, Cmd.quit());
    }

    if (msg is DataTableSelectionMadeMsg<T>) {
      _controller.complete(msg.item);
      return (this, Cmd.quit());
    }

    if (msg is SearchCancelledMsg) {
      _controller.complete(null);
      return (this, Cmd.quit());
    }

    final (newModel, cmd) = _model.update(msg);
    _model = newModel;
    return (this, cmd);
  }

  @override
  String view() {
    final Object v = _model.view();
    if (v is tui_view.View) return v.content;
    return v.toString();
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// NumberInput prompt
// ─────────────────────────────────────────────────────────────────────────────

/// Runs a [NumberInputModel] and resolves to the submitted number, or `null`
/// if the user cancels.
Future<num?> runNumberInputPrompt(
  NumberInputModel model,
  Terminal terminal, {
  List<ProgramOption> options = const [],
}) async {
  final controller = _PromptController<num?>();
  final program = Program(
    _NumberInputPromptModel(model, controller),
    options: [promptProgramOptions, ...options],
    host: ProgramHost.terminal(terminal),
  );
  await program.run();
  return await controller.future;
}

class _NumberInputPromptModel extends ViewComponent {
  _NumberInputPromptModel(this._model, this._controller);

  NumberInputModel _model;
  final _PromptController<num?> _controller;

  @override
  Cmd? init() => _model.init();

  @override
  (_NumberInputPromptModel, Cmd?) update(Msg msg) {
    if (_controller.isCompleted) return (this, null);

    if (msg is InterruptMsg) {
      _controller.complete(null);
      return (this, Cmd.quit());
    }

    if (msg is NumberSubmittedMsg) {
      _controller.complete(msg.value);
      return (this, Cmd.quit());
    }

    if (msg is NumberCancelledMsg) {
      _controller.complete(null);
      return (this, Cmd.quit());
    }

    final (newModel, cmd) = _model.update(msg);
    _model = newModel;
    return (this, cmd);
  }

  @override
  String view() => _model.view();
}

// ─────────────────────────────────────────────────────────────────────────────
// Suggest prompt
// ─────────────────────────────────────────────────────────────────────────────

/// Runs a [SuggestModel] and resolves to the accepted value, or `null` if
/// the user cancels.
Future<String?> runSuggestPrompt(
  SuggestModel model,
  Terminal terminal, {
  List<ProgramOption> options = const [],
}) async {
  final controller = _PromptController<String?>();
  final program = Program(
    _SuggestPromptModel(model, controller),
    options: [promptProgramOptions, ...options],
    host: ProgramHost.terminal(terminal),
  );
  await program.run();
  return await controller.future;
}

class _SuggestPromptModel extends ViewComponent {
  _SuggestPromptModel(this._model, this._controller);

  SuggestModel _model;
  final _PromptController<String?> _controller;

  @override
  Cmd? init() => _model.init();

  @override
  (_SuggestPromptModel, Cmd?) update(Msg msg) {
    if (_controller.isCompleted) return (this, null);

    if (msg is InterruptMsg) {
      _controller.complete(null);
      return (this, Cmd.quit());
    }

    if (msg is SuggestSubmittedMsg) {
      _controller.complete(msg.value);
      return (this, Cmd.quit());
    }

    if (msg is SuggestCancelledMsg) {
      _controller.complete(null);
      return (this, Cmd.quit());
    }

    final (newModel, cmd) = _model.update(msg);
    _model = newModel;
    return (this, cmd);
  }

  @override
  String view() => _model.view();
}
