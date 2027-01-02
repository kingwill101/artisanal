import 'package:artisanal/tui.dart';
import 'package:test/test.dart';

import '../../example/tui/components_demo.dart' as example;

void main() {
  test('deployment rows keep the project column visible', () {
    final model = example.ComponentsDemoModel();
    model.update(const WindowSizeMsg(80, 24));

    final view = model.view();
    for (final project in example.componentsBranches.keys) {
      expect(view, contains(project), reason: project);
    }
  });
}
