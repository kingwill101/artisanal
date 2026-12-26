/// Whether a terminal identified by [term]/[termProgram] is known to
/// honor OSC 8 hyperlinks.
///
/// Generic ANSI support is not enough: `stdout.supportsAnsiEscapes`
/// only proves SGR/cursor sequences work, and `TERM` values such as
/// `xterm-256color` or `screen-256color` name color capability rather
/// than hyperlink support. Unknown terminals therefore report `false`
/// rather than claiming clickable links they may not render (#20).
/// Callers that know their terminal can show the raw URL alongside the
/// label as a fallback.
///
/// Shared by the io and browser `LinkComponent` variants so both expose
/// identical detection.
bool supportsOsc8Terminal({
  required String term,
  required String termProgram,
  bool hasWtSession = false,
  String? conemuAnsi,
}) {
  if (termProgram == 'iTerm.app') return true;
  if (termProgram == 'vscode') return true;
  if (termProgram == 'Hyper') return true;
  if (termProgram == 'WezTerm') return true;
  if (termProgram == 'ghostty') return true;
  if (hasWtSession) return true;
  if (conemuAnsi == 'ON') return true;
  if (term.contains('kitty') || term.contains('ghostty')) return true;
  if (term == 'foot' || term == 'foot-extra') return true;
  return false;
}
