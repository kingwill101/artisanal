// Worker-side entrypoint for the browser counter demo.
// Compiled to wasm and loaded by web/counter_worker_boot.js inside a dedicated
// module Worker; the page drives it through startBrowserWorkerProgram.
import 'package:artisanal/web.dart';

import 'counter_model.dart';

Future<void> main() async {
  await runBrowserProgramInWorker(const CounterModel());
}
