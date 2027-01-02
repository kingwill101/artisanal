export 'git.dart';

const unifiedDiff = '''
diff --git a/lib/example.dart b/lib/example.dart
--- a/lib/example.dart
+++ b/lib/example.dart
@@ -10,6 +10,7 @@ void main() {
   print('Hello');
   print('World');
   print('Foo');
+  print('Bar');
   print('Baz');
 }
''';
const diffText = unifiedDiff;
