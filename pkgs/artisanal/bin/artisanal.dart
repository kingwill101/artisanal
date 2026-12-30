#!/usr/bin/env dart

import 'package:artisanal/src/cli/artisanal_cli.dart';

Future<void> main(List<String> arguments) async {
  final runner = buildArtisanalRunner();
  await runner.run(arguments);
}
