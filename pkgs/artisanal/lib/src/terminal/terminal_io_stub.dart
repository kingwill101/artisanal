/// Web-safe terminal entrypoints when `dart:io` is not available.
library;

export 'terminal_web_stub.dart'
    if (dart.library.js_interop) 'terminal_web_impl.dart';
