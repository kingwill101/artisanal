// IO entry point for the markdown image-bytes loader.
//
// Selected only when `dart.library.io` holds (see renderer.dart); this
// second gate then requires dart:nativewrappers (via pure_svg/pure_ui)
// so dart2wasm falls back to the stub. Conditional imports cannot AND
// two library checks, hence the nested entry file.
export 'image_bytes_loader_stub.dart'
    if (dart.library.nativewrappers) 'image_bytes_loader_io.dart';
