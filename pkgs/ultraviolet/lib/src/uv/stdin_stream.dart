export 'stdin_stream_shared.dart' show SharedInputStream;

export 'stdin_stream_stub.dart'
    if (dart.library.io) 'stdin_stream_io.dart'
    if (dart.library.js_interop) 'stdin_stream_web.dart';
