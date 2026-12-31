// ignore_for_file: non_constant_identifier_names
import 'dart:io' as io;

import '../renderer/renderer.dart' as r;
import 'writer.dart' show runWithWriter, PrintAll, PrintlnAll, PrintfAll;

r.Renderer createWriter() => r.TerminalRenderer();

int Fprint(io.IOSink sink, Iterable<Object?> values) =>
    runWithWriter(r.TerminalRenderer(output: sink), () => PrintAll(values));

int Fprintln(io.IOSink sink, Iterable<Object?> values) =>
    runWithWriter(r.TerminalRenderer(output: sink), () => PrintlnAll(values));

int Fprintf(io.IOSink sink, String format, List<Object?> args) => runWithWriter(
  r.TerminalRenderer(output: sink),
  () => PrintfAll(format, args),
);
