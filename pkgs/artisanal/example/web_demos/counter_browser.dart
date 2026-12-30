// Browser live-demo adapter for the shared counter model.
//
// The docs-site dispatcher imports this file deferred and calls
// `createBrowserModel()` (named in website/scripts/examples.json). The
// standalone browser entrypoint lives in `counter.dart` and remains unchanged
// for `tool/build.sh`.
import 'package:artisanal/tui.dart' show Model;

import 'counter_model.dart' show CounterModel;

/// Factory convention for browser-hosted TEA live demos.
Model createBrowserModel() => const CounterModel();
