// ignore_for_file: non_constant_identifier_names
import '../renderer/renderer.dart' as r;
import 'writer.dart' show SprintAll, SprintlnAll, SprintfAll;

r.Renderer createWriter() => r.NullRenderer();

int _write(StringSink sink, String text) {
  sink.write(text);
  return text.length;
}

/// Writes formatted values to an in-memory sink.
int Fprint(StringSink sink, Iterable<Object?> values) =>
    _write(sink, SprintAll(values));

/// Writes a formatted line to an in-memory sink.
int Fprintln(StringSink sink, Iterable<Object?> values) =>
    _write(sink, SprintlnAll(values));

/// Writes formatted arguments to an in-memory sink.
int Fprintf(StringSink sink, String format, List<Object?> args) =>
    _write(sink, SprintfAll(format, args));
