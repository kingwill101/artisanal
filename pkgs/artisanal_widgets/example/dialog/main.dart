// Dialog Example
//
// Demonstrates the general-purpose Dialog widget through Dialog.show:
// confirmation dialog (result bool) and form-in-dialog (result String?).
//
// Controls:
//   c = confirmation dialog
//   f = form dialog
//   q = quit
//
// Run with: dart run example/dialog/main.dart

import 'package:artisanal/terminal.dart' show KeyType;
import 'package:artisanal/tui.dart' as tui;
import 'package:artisanal_widgets/widgets.dart' as w;

void main() async {
  final app = w.WidgetApp(DialogExample());
  await tui.runProgram(
    app,
    legacyOptions: const tui.ProgramOptions(
      altScreen: true,
      mouseMode: tui.MouseMode.allMotion,
    ),
  );
}

class DialogExample extends w.StatelessWidget {
  DialogExample({super.key});

  @override
  w.Widget build(w.BuildContext context) {
    return w.Navigator(home: _DialogHomePage());
  }
}

class _DialogHomePage extends w.StatefulWidget {
  _DialogHomePage();

  @override
  w.State<_DialogHomePage> createState() => _DialogHomePageState();
}

class _DialogHomePageState extends w.State<_DialogHomePage> {
  final w.TextEditingController _nameController = w.TextEditingController(
    text: 'artisanal',
  );
  String _lastResult = '(none)';

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _openConfirmation() async {
    final confirmed = await w.Dialog.show<bool>(
      context,
      width: 46,
      titleBuilder: (ctx) =>
          w.Text('Delete session?', style: w.ThemeScope.of(ctx).titleMedium),
      contentBuilder: (ctx) => w.Text(
        'This action cannot be undone.',
        style: w.ThemeScope.of(ctx).bodyMedium,
      ),
      actionsBuilder: (ctx) => [
        w.Button(
          label: 'Cancel',
          variant: w.ButtonVariant.outline,
          onPressed: () {
            w.Navigator.of(ctx).pop(false);
            return null;
          },
        ),
        w.Button(
          label: 'Delete',
          variant: w.ButtonVariant.danger,
          onPressed: () {
            w.Navigator.of(ctx).pop(true);
            return null;
          },
        ),
      ],
    );
    if (!mounted) return;
    setState(() {
      _lastResult = switch (confirmed) {
        true => 'confirmed',
        false => 'cancelled',
        null => 'dismissed',
      };
    });
  }

  Future<void> _openForm() async {
    final name = await w.Dialog.show<String>(
      context,
      width: 46,
      titleBuilder: (ctx) =>
          w.Text('Rename session', style: w.ThemeScope.of(ctx).titleMedium),
      contentBuilder: (ctx) => w.Column(
        crossAxisAlignment: w.CrossAxisAlignment.start,
        gap: 1,
        children: [
          w.Text(
            'Enter a new session name.',
            style: w.ThemeScope.of(ctx).bodySmall,
          ),
          w.TextField(
            controller: _nameController,
            focusId: 'dialog-form-name',
            prompt: 'Session name',
            autofocus: true,
          ),
        ],
      ),
      actionsBuilder: (ctx) => [
        w.Button(
          label: 'Cancel',
          variant: w.ButtonVariant.outline,
          onPressed: () {
            w.Navigator.of(ctx).pop();
            return null;
          },
        ),
        w.Button(
          label: 'Save',
          onPressed: () {
            w.Navigator.of(ctx).pop(_nameController.text);
            return null;
          },
        ),
      ],
    );
    if (!mounted) return;
    setState(() {
      _lastResult = name == null || name.isEmpty
          ? 'form cancelled'
          : 'saved "$name"';
    });
  }

  @override
  tui.Cmd? handleIntercept(tui.Msg msg) {
    if (msg is tui.KeyMsg && msg.key.type == KeyType.runes) {
      switch (msg.key.char) {
        case 'c':
          _openConfirmation();
          return tui.Cmd.none();
        case 'f':
          _openForm();
          return tui.Cmd.none();
        case 'q':
          return tui.Cmd.quit();
      }
    }
    return null;
  }

  @override
  w.Widget build(w.BuildContext context) {
    final theme = w.ThemeScope.of(context);
    return w.Container(
      padding: const w.EdgeInsets.all(2),
      color: theme.background,
      child: w.Column(
        crossAxisAlignment: w.CrossAxisAlignment.start,
        gap: 1,
        children: [
          w.Text('Dialog Example', style: theme.titleLarge),
          w.Text(
            'c: confirmation dialog | f: form dialog | q: quit',
            style: theme.labelSmall,
          ),
          w.Divider(width: 46),
          w.Row(
            gap: 2,
            children: [
              w.Button(
                label: 'Confirmation dialog',
                onPressed: () {
                  _openConfirmation();
                  return null;
                },
              ),
              w.Button(
                label: 'Form dialog',
                variant: w.ButtonVariant.secondary,
                onPressed: () {
                  _openForm();
                  return null;
                },
              ),
            ],
          ),
          w.Text('Last result: $_lastResult', style: theme.bodyMedium),
        ],
      ),
    );
  }
}
