/// Browser/WASM fallback: there is no script path, so return a stable name.
String detectExecutableName() => 'artisanal';

/// Browsers have no ANSI-capable process stdout by default.
bool get stdoutSupportsAnsiEscapes => false;

/// Browsers have no process terminal width.
int? get stdoutTerminalColumns => null;

/// Browsers have no process exit code; explicit callbacks still work.
void setProcessExitCode(int code) {}
