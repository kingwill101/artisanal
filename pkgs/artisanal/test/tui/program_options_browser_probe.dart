/// Platform-selected access to the browser runner's [BrowserRunOptions].
///
/// `pkgs/artisanal/lib/src/web/run_program_web.dart` imports
/// `dart:js_interop` and `package:web`, so it cannot be compiled by the VM test
/// runner. The VM build of the characterization suite still pins everything
/// else; running the same suite with `-p chrome` swaps in the real
/// `BrowserRunOptions` defaults.
library;

export 'program_options_browser_probe_stub.dart'
    if (dart.library.js_interop) 'program_options_browser_probe_web.dart';
