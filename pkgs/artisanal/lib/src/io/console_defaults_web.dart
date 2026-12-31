import 'console_backend.dart';

/// Creates the browser/WASM default [ConsoleBackend].
///
/// The base backend discards writes, reports EOF for reads, returns `false`
/// for notifications, and exposes a non-terminal prompt facade. Hosts install
/// their own backend through `ConsoleDefaults.backend`.
ConsoleBackend createDefaultConsoleBackend() => const ConsoleBackend();
