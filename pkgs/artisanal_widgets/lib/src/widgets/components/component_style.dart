import 'package:artisanal/style.dart';
import 'package:artisanal/runtime.dart' show Cmd;

/// Callback that may return a command.
typedef CmdCallback = Cmd? Function();

/// Callback that receives a value and may return a command.
typedef ValueCmdCallback<T> = Cmd? Function(T value);

/// Copies [base] (or a fresh [Style]) and stamps [Style.hasDarkBackground]
/// with [hasDarkBackground] so adaptive colors in the copy resolve for the
/// caller's background brightness.
Style copyStyle(Style? base, {required bool hasDarkBackground}) {
  final style = (base ?? Style()).copy();
  style.hasDarkBackground = hasDarkBackground;
  return style;
}
