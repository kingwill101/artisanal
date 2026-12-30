// IO entry point for the SVG platform rasterizer.
//
// Selected only when `dart.library.io` holds (see image_renderer.dart);
// this second gate then requires dart:nativewrappers (via pure_ui's
// dart:ffi) so dart2wasm and similar targets fall back to the stub
// instead of failing to compile. Conditional imports cannot AND two
// library checks, hence the nested entry file.
export 'image_renderer_platform_stub.dart'
    if (dart.library.nativewrappers) 'image_renderer_platform_io.dart';
