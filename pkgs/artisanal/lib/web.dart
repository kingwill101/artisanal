/// Browser-only hosting APIs for Artisanal programs.
///
/// Import this entrypoint from Dart web applications that render a [Model]
/// into an HTML canvas.
library;

import 'src/tui/model.dart' show Model;

export 'src/tui/program_option.dart' show ProgramOption;
export 'src/web/browser_worker.dart' show runBrowserProgramInWorker;
export 'src/web/browser_worker_client.dart' show startBrowserWorkerProgram;
export 'src/web/run_program_web.dart'
    show
        BrowserProgramHandle,
        BrowserRunOptions,
        BrowserTerminalBackend,
        runBrowserProgram,
        startBrowserProgram;
