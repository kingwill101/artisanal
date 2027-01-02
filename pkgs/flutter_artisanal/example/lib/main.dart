import 'package:flutter/foundation.dart';
import 'package:flutter_artisanal/flutter_artisanal.dart' as uv;
import 'package:marionette_flutter/marionette_flutter.dart';

import 'widget_app_example.dart';

void main() {
  // Debug-only Marionette MCP bridge: lets an agent connect to the
  // running app (screenshots, taps, logs) over the VM service.
  // Initialized before runFlutterApp so its WidgetsFlutterBinding
  // call returns this binding instance.
  if (kDebugMode) {
    MarionetteBinding.ensureInitialized();
  }
  uv.runFlutterApp(const ArtisanalAppExample());
}
