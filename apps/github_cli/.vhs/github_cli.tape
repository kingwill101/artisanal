Output apps/github_cli/assets/github_cli.gif

Require dart
Require gh

Set Shell "bash"
Set FontFamily "DejaVu Sans Mono"
Set FontSize 14
Set LetterSpacing 0
Set Width 1200
Set Height 700
Set Theme "Catppuccin Mocha"
Set TypingSpeed 35ms
Set PlaybackSpeed 1.25
Set CursorBlink false

Type "dart run apps/github_cli/bin/github_cli.dart dart-lang/sdk"
Enter
Wait+Screen /PULL REQUESTS/
Sleep 2s
Type "d"
Wait+Screen /Files changed/
Sleep 2s
Type "]"
Sleep 1s
Type "s"
Sleep 1s
Type "F"
Sleep 1s
Type "?"
Wait+Screen /Keyboard shortcuts/
Sleep 2s
Key Escape
Sleep 1s
Type "c"
Sleep 2s
Type "1"
Sleep 2s
