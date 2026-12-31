/// Formats an argv list for verbose diagnostic output.
///
/// This is display-only: child processes always receive the original argument
/// list, never a shell command string.
String formatProcessCommand(String executable, List<String> arguments) {
  return [executable, ...arguments].map(_quoteForDisplay).join(' ');
}

final _plainArgument = RegExp(r'^[A-Za-z0-9_@%+=:,./-]+$');

String _quoteForDisplay(String argument) {
  if (argument.isEmpty) return "''";
  if (_plainArgument.hasMatch(argument)) return argument;
  return "'${argument.replaceAll("'", r"'\''")}'";
}
