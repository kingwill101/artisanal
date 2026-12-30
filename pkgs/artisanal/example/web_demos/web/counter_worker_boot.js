// Module Worker bootstrap for the Worker-hosted counter demo.
// The main thread starts this Worker via startBrowserWorkerProgram and
// transfers the OffscreenCanvas after this worker posts its listener-ready
// handshake.
import { compileStreaming } from './counter_worker.mjs';

const app = await compileStreaming(fetch('./counter_worker.wasm'));
const instance = await app.instantiate();
instance.invokeMain();
