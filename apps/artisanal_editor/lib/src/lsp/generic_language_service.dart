import 'dart:io';

import 'package:pro_lsp/pro_lsp.dart' show LanguageKind;

import 'dart_language_service.dart';

/// A language service for an arbitrary LSP server over stdio,
/// configured per language via settings (`languages.<id>.lspCommand`).
///
/// Reuses [DartLanguageService]'s session machinery (document
/// lifecycle, diagnostics, completion/hover/formatting/rename/
/// symbols/code actions/signature help/inlay hints mappings) with
/// the server command, language id, and labels parameterized.
final class GenericLanguageService extends DartLanguageService {
  GenericLanguageService({
    required super.workspaceRoot,
    required this.languageId,
    required this.commandParts,
    super.changeDebounce,
    super.snippetVariables = const {},
    super.clipboardProvider,
    this.processStarter,
  });

  /// Test seam: replaces spawning [commandParts] when set.
  final Future<Process> Function()? processStarter;

  /// The language id this service owns (e.g. `python`, `go`).
  final String languageId;

  /// Server command line (executable first), whitespace-split from
  /// the `lspCommand` setting.
  final List<String> commandParts;

  @override
  String get serviceLanguageId => languageId;

  @override
  LanguageKind get documentLanguageKind => LanguageKind(languageId);

  @override
  String get serviceLabel => languageId;

  @override
  String get diagnosticSourceFallback => languageId;

  @override
  Future<Process> startLanguageServerProcess() =>
      processStarter?.call() ??
      Process.start(
    commandParts.first,
    commandParts.sublist(1),
    workingDirectory: workspaceRoot,
  );
}
