# Print and prompt from a CLI

`Console` handles the everyday work of talking to someone in a terminal. Use it
for status messages, questions, tables, progress, and errors without managing
ANSI sequences or terminal capabilities yourself.

## Quick start

```dart run main id=quick_start answers=["Ada Lovelace","y"]
import 'package:artisanal/artisanal.dart';

void main() {
  final console = Console();
  
  console.title('My Application');
  console.section('Welcome');
  
  console.info('This is an information message');
  console.success('Operation completed successfully');
  console.warn('This is a warning');
  console.error('An error occurred');
  
  final name = console.ask('What is your name?');
  console.text('Hello, $name!');
  
  if (console.confirm('Do you want to continue?')) {
    console.task('Processing', run: () async {
      // Do some work
      await Future.delayed(Duration(seconds: 2));
      return TaskResult.success;
    });
  }
}
```

## Configure a console

Use `Console()` for the current terminal. To preview a narrow terminal or
disable interactive prompts in a script, set the width and input mode explicitly.

```dart run id=configure_a_console
final console = Console(
  verbosity: Verbosity.verbose,
  interactive: false,
  terminalWidth: 120,
);
```

### Testing Configuration

```dart run id=testing_configuration
final output = <String>[];
final console = Console(
  out: (line) => output.add(line),
  err: (line) => output.add(line),
  readLine: () => 'test input',
  renderer: StringRenderer(colorProfile: ColorProfile.ascii),
);
```

---

## Text Output

### Basic Output

```dart run id=basic_output
console.write('Loading...');
console.writeln(' done');
console.newLine();
console.writelnErr('Missing configuration');
```

### Formatted Output

Group a list under a section heading. Use `info`, `success` and `warn` for
individual status lines.

```dart run main id=release
import 'package:artisanal/artisanal.dart';

void main() {
  final console = Console();
  console.title('Release');
  console.section('Packages');
  console.listing(['artisanal', 'artisanal_widgets']);
  console.success('Checks passed');
}
```

### Alert Boxes

```dart run id=alert_boxes
console.alert('This is an important alert!');

console.alert('''
This is a multi-line alert
with multiple paragraphs.

- Point 1
- Point 2
- Point 3
''');
```

---

## Text Styling

### Console Tags

Use Symfony/Laravel-style tags for inline styling:

```dart run main id=tags
import 'package:artisanal/artisanal.dart';

void main() {
  final console = Console();
  console.writeln('<info>Information message</info>');
  console.writeln('<comment>Comment</comment>');
  console.writeln('<question>Question?</question>');
  console.writeln('<error>Error message</error>');
  console.writeln('<success>Success!</success>');
}
```

Tags automatically map to the active `OutputTheme` semantic colors.

### Custom Styles

```dart run id=custom_styles
console.registerStyle('brand', Style().foreground(BasicColor('#ff5500')).bold());
console.registerStyle('highlight', Style().foreground(Colors.yellow).background(Colors.black));

console.writeln('<brand>My Brand</brand>');
console.writeln('<highlight>Important content</highlight>');
```

### Direct Styling

```dart run id=direct_styling
final style = Style()
    .bold()
    .foreground(Colors.blue)
    .background(Colors.white);

console.writeln(style.render('Styled text'));
```

---

## Interactive Prompts

### Text Input

```dart run id=text_input answers=["Ada Lovelace","ada@example.com"]
final name = console.ask('What is your name?');
final email = console.ask('What is your email?', defaultValue: 'user@example.com');
```

### Confirm Dialogs

```dart run id=confirm_dialogs answers=["y"]
final confirmed = console.confirm('Are you sure?');
final proceed = console.confirm('Do you want to continue?', defaultValue: true);
```

### Selection Prompts

```dart run id=selection_prompts answers=["1",""]
final choice = console.choice(
  'Choose an option:',
  choices: ['Option 1', 'Option 2', 'Option 3'],
);

final selected = console.choice(
  'Pick a color:',
  choices: ['Red', 'Green', 'Blue'],
  defaultIndex: 1,
);

console.info('You chose: $choice');
console.info('Selected color: $selected');
```

### Password Input

```dart run id=password_input answers=["test","y","1"]
final password = await console.secret('Enter your password:');
```

### Prompt Validators

```dart run main id=prompt_validators answers=["ada@example.com","8080","Ada Lovelace"]
import 'package:artisanal/artisanal.dart';
import 'package:acanthis/acanthis.dart';

void main() {
  final console = Console();
  final email = console.ask('Email', validator: Validators.email());
  final port = console.ask('Port', validator: Validators.integer(min: 1, max: 65535));

  final schema = string().min(3).max(20);
  final name = console.ask('Name', validator: Validators.fromSchema(schema));

  console.info('Email: $email');
  console.info('Port: $port');
  console.info('Name: $name');
}
```

---

## Tasks and Progress

### Simple Tasks

```dart run id=simple_tasks
console.task('Processing files', run: () async {
  await Future.delayed(Duration(seconds: 1));
  return TaskResult.success;
});
```

### Complex Tasks

```dart run id=complex_tasks
final result = await console.task('Deploying application', run: () async {
  console.text('Step 1: Preparing');
  await Future.delayed(Duration(milliseconds: 500));
  
  console.text('Step 2: Deploying');
  await Future.delayed(Duration(milliseconds: 1000));
  
  console.text('Step 3: Verifying');
  await Future.delayed(Duration(milliseconds: 500));
  
  return TaskResult.success;
});
```

### Task Group

```dart run id=task_group
final tasks = await console.taskGroup(
  title: 'Setup',
  tasks: [
    ('Install dependencies', () async {
      await Future.delayed(Duration(seconds: 1));
    }),
    ('Configure environment', () async {
      await Future.delayed(Duration(milliseconds: 500));
    }),
    ('Start server', () async {
      await Future.delayed(Duration(seconds: 1));
    }),
  ],
);

if (tasks.success) {
  console.success('All tasks completed successfully');
} else {
  console.error('${tasks.failed.length} tasks failed');
}
```

---

## Components

### Tables

```dart run main id=table
import 'package:artisanal/artisanal.dart';

void main() {
  final console = Console();
  console.table(
    headers: ['Package', 'Tests'],
    rows: [
      ['Core', 42],
      ['Widgets', 18],
    ],
  );
}
```

### Trees

```dart run id=trees
console.tree({
  'Folder 1': {
    'File 1.txt': null,
    'File 2.txt': null,
    'Subfolder': {
      'File 3.txt': null,
    },
  },
  'Folder 2': {
    'Image.png': null,
  },
});
```

### Progress Bars

```dart run id=progress_bars
await console.progress(
  'Downloading',
  run: (setProgress) async {
    for (var i = 10; i <= 100; i += 10) {
      await Future.delayed(Duration(milliseconds: 100));
      setProgress(i / 100);
    }
  },
  doneMessage: '100% complete',
);
```

### Listings

```dart run id=listings
console.listing([
  'Item 1',
  'Item 2',
  'Item 3',
]);

console.listing([
  'First level',
  {
    'Second level': [
      'Third level 1',
      'Third level 2',
    ],
  },
]);
```

### Components Helper

```dart run id=components_helper
final console = Console();

console.components.alert('Heads up!');
console.components.twoColumnDetail('Version', '1.2.3');
console.components.definitionList({
  'Host': 'localhost',
  'Port': 5432,
});
console.components.horizontalTable({'Env': 'prod', 'Region': 'us-east'});
```

---

## Advanced Features

### Verbosity Control

```dart run id=verbosity_control
console.verbose('This is only shown in verbose mode');
console.debug('This is only shown in debug mode');

// Output only when the current verbosity is very verbose or higher
console.info('Detailed info', verbosity: Verbosity.veryVerbose);

// Check verbosity level
if (console.verbosity.index >= Verbosity.verbose.index) {
  console.writeln('Verbose output');
}

// Create console with specific verbosity
final verboseConsole = Console(verbosity: Verbosity.veryVerbose);
```

### Interactive Mode

```dart run id=interactive_mode answers=["test","y","1"]
final console = Console(interactive: false);

// Check if interactive
if (console.interactive) {
  final response = console.ask('Enter input:');
} else {
  console.info('Using default settings');
}
```

### Terminal Detection

```dart run id=terminal_detection
final console = Console();

// Check terminal capabilities
print(console.renderConfig.colorProfile); // ColorProfile.trueColor
print(console.renderConfig.hasDarkBackground); // true/false
print(console.terminalWidth); // 80/120/etc.
```

### Desktop Notifications

```dart run id=desktop_notifications
final accepted = await console.notify(
  'Build finished',
  body: 'All checks passed',
  silent: true,
);

console.info('Notification accepted: $accepted');
if (!accepted) {
  console.warn('Grant browser notification permission or enable a desktop notifier.');
}
```

Notifications are best-effort on Linux and macOS and use the Web Notifications
API in browsers. The returned boolean reports whether a notification was shown
(native command success or a granted browser notification), not proof that the
operating system displayed a banner. Missing tools, denied browser permission,
unsupported platforms, command failures, and commands exceeding the ten-second
exit timeout return `false` without printing subprocess output. Executable
discovery and process startup are outside that exit timeout.

`silent: true` overrides a supplied macOS `sound`, requests suppression of
Linux notification sounds, and maps to the Web Notifications `silent` option.
Linux silent delivery requires `notify-send`; it does not use the `kdialog`
provider, which cannot guarantee this policy. The operating system ultimately
controls notification presentation.

Applications still own focus policy, event deduplication, notification consent,
and independent audio playback. This one-shot helper is not a lifecycle-managed
attention service and does not supply audio volume or cancellation controls.

### Inline Animations

```dart run main id=inline_animations
import 'package:artisanal/artisanal.dart';

Future<void> main() async {
  final console = Console();
  final animation = InlineAnimation(terminal: console.promptTerminal);

  await animation.spin(
    message: 'Connecting',
    task: () async => Future.delayed(const Duration(milliseconds: 200)),
    clearOnDone: true,
  );

  await animation.progress(
    message: 'Downloading',
    task: (setProgress) async {
      for (var i = 0; i <= 100; i++) {
        await Future.delayed(const Duration(milliseconds: 10));
        setProgress(i / 100);
      }
    },
  );
}
```

### Diff Comments

`GitDiffModel` renders unified diffs with comment anchors, and `DiffReviewModel` adds selection exposure for interactive diff browsing. These features are useful for code review tools, CLI git clients, and any application that needs to display or interact with unified diffs.

#### Diff Comment Anchors

Diff comment anchors are source positions attached to diff lines. They enable direct navigation to exact changes, making them ideal for code review systems where users need to reference or comment on specific modifications.

`GitDiffModel` renders a unified diff with line numbers and exposes a comment anchor for each commentable line. Each anchor records its file path, side, and line number so applications can build links or review tools on top of it.

**Example: Rendering a unified diff with line number anchors**

```dart run setup=git id=diff_comment_anchors
final unifiedDiff = '''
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

final model = GitDiffModel(width: 80, height: 10).setDiff(unifiedDiff);
print(model.view());
for (final anchor in model.commentAnchors) {
  print('${anchor.path}:${anchor.side.name} line ${anchor.line}');
}
```

The rendered diff includes line numbers for changed lines, while `commentAnchors` exposes an anchor for each commentable line. Each anchor encodes file path, side (left/right), and line number, enabling other tools to parse and link back to those exact locations.

**Programmatic anchor access**

If you need to retrieve or work with the anchors programmatically (e.g., to build custom UI or generate external links), you can access them via the underlying model:

```dart run setup=diff id=programmatic_anchor_access
final model = GitDiffModel(width: 80, height: 10).setDiff(unifiedDiff);
final anchors = model.commentAnchors;

for (final anchor in anchors) {
  print('${anchor.path}:${anchor.side.name} line ${anchor.line}');
  // anchor.key provides a stable DiffCommentLineKey for identification
}
```

#### Diff Comment Selection

`DiffReviewModel` exposes selected diff hunks or lines for further processing. This allows building interactive diff viewers where users can select a region and perform actions like adding a review comment, copying the selected text, or applying a patch.

Use `review.selectedAnchor` or `review.commentTarget` to retrieve the currently selected line or range. A `DiffCommentAnchor` contains the selected file path, line number, side, and text.

**Example: Selecting a diff line and getting its content**

```dart run setup=diff id=diff_comment_selection
var review = DiffReviewModel(
  documentId: 'example',
  revision: 'working-tree',
  diff: GitDiffModel(width: 80, height: 10).setDiff(unifiedDiff),
);

// Select a commentable line (an interactive host drives this with messages)
(review, _) = review.update(
  const DiffReviewSelectMsg(
    DiffCommentLineKey(
      path: 'lib/example.dart',
      line: 13,
      side: DiffCommentSide.right,
    ),
  ),
);

final selected = review.selectedAnchor;
if (selected != null) {
  console.info('Selected line in ${selected.path}:');
  console.text(selected.content);
}
```

The selection updates as the review model handles navigation messages. You can also set the selection programmatically for custom navigation controls:

```dart run setup=diff id=diff_set_selection
var review = DiffReviewModel(
  documentId: 'example',
  revision: 'working-tree',
  diff: GitDiffModel(width: 80, height: 10).setDiff(unifiedDiff),
);

// Jump to a specific line
(review, _) = review.update(
  const DiffReviewSelectMsg(
    DiffCommentLineKey(
      path: 'lib/example.dart',
      line: 12,
      side: DiffCommentSide.right,
    ),
  ),
);

console.info('Selected line ${review.selected?.line}');
```

**Selection state access**

For more control, the review model exposes the selection state through properties:

```dart run setup=diff id=diff_selection_state
var review = DiffReviewModel(
  documentId: 'example',
  revision: 'working-tree',
  diff: GitDiffModel(width: 80, height: 10).setDiff(unifiedDiff),
);

(review, _) = review.update(
  const DiffReviewSelectMsg(
    DiffCommentLineKey(
      path: 'lib/example.dart',
      line: 12,
      side: DiffCommentSide.right,
    ),
  ),
);

// Check if a selection exists
if (review.selected != null) {
  final anchor = review.selectedAnchor;
  final range = review.selection;
  console.info(
    'Anchor: ${anchor?.label}, range: ${range?.start.line}-${range?.end.line}',
  );
}

// Clear current selection
(review, _) = review.update(const DiffReviewClearSelectionMsg());
console.info('Selected after clear: ${review.selected}');
```

#### Interactive Diff Navigation

When `interactive: true`, the diff viewer supports full keyboard navigation:

| Key | Action |
|-----|--------|
| `↑` / `↓` | Move between commentable lines |
| `←` / `→` | Jump between hunk boundaries |
| `Enter` | Select the current line/hunk |
| `Space` | Toggle multi-line range selection |
| `Esc` | Cancel selection / exit |
| `?` | Show key binding help |
| `v` | Cycle view mode (unified / side-by-side / pretty) |

Navigation state is maintained in the `GitDiffModel`'s viewport and can be queried or controlled via the model's properties and methods.

#### Diff Display Modes

The diff viewer supports multiple display modes, configurable on `GitDiffModel` via `viewMode`:

- **Unified** — Traditional `git diff` format with `+`/`-` markers in a single column.
- **Side-by-side** — Old version on left, new version on right, separated by `│`.
- **Pretty** — Clean layout with single line-number column and minimal noise.

```dart run setup=diff id=diff_display_modes
// Set globally
final sideBySide = GitDiffModel(
  width: 80,
  height: 10,
  viewMode: DiffViewMode.sideBySide,
).setDiff(unifiedDiff);

// Or per call
final pretty = GitDiffModel(
  width: 80,
  height: 10,
  viewMode: DiffViewMode.pretty,
).setDiff(diffText);

print(sideBySide.view());
print(pretty.view());
```

#### Customizing Diff Appearance

Diff styling can be customized via `DiffStyles`. `GitDiffModel` uses theme-aware defaults, but you can override specific elements:

```dart run setup=diff id=diff_custom_styles
final styles = DiffStyles(
  addedLine: Style().foreground(Colors.green).bold(),
  removedLine: Style().foreground(Colors.red),
  selectedCommentLine: Style().background(Colors.blue).foreground(Colors.white),
);

final model = GitDiffModel(
  width: 80,
  height: 10,
  styles: styles,
).setDiff(unifiedDiff);

print(model.view());
```

The `DiffStyles.fromColors()` factory maps semantic colors from your theme:

```dart run setup=diff id=diff_styles_from_colors
final styles = DiffStyles.fromColors(
  success: Colors.green,        // added (+) lines
  error: Colors.red,            // removed (-) lines
  muted: Colors.gray,           // line numbers, gutters
  surface: Colors.gray800,      // panel background
  onSurface: Colors.white,      // file headers
  onBackground: Colors.gray200, // context lines
  border: Colors.gray600,       // separators
);

final model = GitDiffModel(
  width: 80,
  height: 10,
  styles: styles,
).setDiff(unifiedDiff);

console.info('Theme-aware diff styles applied: ${model.viewMode.name}');
```

#### Diff Model API

When working with diffs programmatically, you can access the underlying `GitDiffModel` directly:

```dart run setup=diff id=diff_model_api
final model = GitDiffModel(width: 80, height: 10).setDiff(unifiedDiff);

// Parse diff without rendering
final files = model.files;
for (final file in files) {
  print('File: ${file.oldPath} → ${file.newPath}');
  print('  +${file.additions} -${file.deletions}');
}

// Get rendered output (useful for testing or custom rendering)
final output = model.view();

// Programmatic navigation
final scrolled = model.viewport.setYOffset(10);
final anchor = model.nearestCommentAnchor(5);
final lineCount = output.split('\n').length;
console.info(
  'Rendered $lineCount lines, scrolled to ${scrolled.yOffset}, nearest anchor ${anchor?.label}',
);
```

#### Non-Interactive Mode

In non-interactive environments (CI/CD, logging), render the parsed diff directly without interactive prompts:

```dart run setup=diff id=diff_non_interactive_mode
final model = GitDiffModel(width: 80, height: 10).setDiff(diffText);
print(model.view());
```

The rendering remains fully styled with ANSI colors and contains no terminal-specific hyperlink OSC sequences.

---

## Configuration

### Renderer Options

```dart run id=renderer_options_string_renderer
final console = Console(
  renderer: StringRenderer(colorProfile: ColorProfile.ansi256),
);
```

```dart run id=renderer_options_terminal_renderer
final console = Console(
  renderer: TerminalRenderer(forceProfile: ColorProfile.ascii),
);
```

### Route output from concurrent tasks

For concurrent tasks, use `ConsoleDefaults.runWithBackend(backend, body)`
to scope the defaults for consoles created inside `body`, including after
an `await`. Existing consoles keep their original callbacks. For styled
helpers such as `Println`, use `runWithWriter(renderer, body)` from
`package:artisanal/style.dart`. Both scopes can be nested.

### Compare standard output and errors

Capture each stream separately to test which messages a shell pipeline
receives. Here the filename goes to standard output and the diagnostic goes
to standard error.

```dart run main id=stream_routing
import 'package:artisanal/artisanal.dart';

void main() {
  final out = StringBuffer();
  final err = StringBuffer();
  final console = Console(out: out.write, err: err.write);
  console.writeln('report.csv');
  console.writelnErr('Skipped row 3');
  print('stdout: ${out.toString().trim()}');
  print('stderr: ${err.toString().trim()}');
}
```

### Compare status messages

```dart run main id=status_messages
import 'package:artisanal/artisanal.dart';

void main() {
  final console = Console();
  console.info('Checking release');
  console.success('Tests passed');
  console.warn('Missing changelog');
  console.error('Publish cancelled');
}
```

## Integration with Args

Commands automatically get a Console instance:

```dart run main id=integration_with_args answers=["test","y","1"]
import 'package:artisanal/args.dart';

class MyCommand extends Command<void> {
  @override
  String get name => 'my-command';
  
  @override
  String get description => 'My command description';
  
  @override
  void run() {
    io.title('My Command');
    io.text('This command uses the console');
    
    final name = io.ask('What is your name?');
    io.success('Hello, $name!');
  }
}

void main() {
  MyCommand().run();
}
```

---

## Related guides

- [Build commands and subcommands](args.md)
- [Style terminal output](style.md)
- [Build a TUI with the TEA runtime](../guides/tui.md)
- [How Artisanal fits together](../concepts/architecture.md)
- [Use higher-level console components](io_components.md)
