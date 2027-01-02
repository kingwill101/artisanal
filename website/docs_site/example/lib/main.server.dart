import 'dart:io';

import 'package:jaspr/server.dart';
import 'package:jaspr_docs_shell/docs_site.dart';

import 'main.server.options.dart';

void main() {
  Jaspr.initializeApp(options: defaultServerOptions);
  runApp(docsSite(title: 'Field Notes', content: Directory('manual')));
}
