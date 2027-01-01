# Review a Git diff and attach comments

Use `DiffReviewModel` to select lines in a patch and attach comments to
source locations. A source line keeps its identity when a narrow terminal
wraps it across several rows or the reader switches to a split view.

## Select a range

This patch replaces one line. Select lines 20–22 on the new side to
include the surrounding context. Use the path on that side of the diff
and the file’s line numbers, even when the displayed rows wrap.

```dart
import 'package:artisanal/git_diff.dart';

void main() {
  const patch = '''
diff --git a/example.dart b/example.dart
--- a/example.dart
+++ b/example.dart
@@ -10,3 +20,3 @@
 void greet() {
-  print('Hi');
+  print('Hello');
 }
''';

  DiffCommentLineKey line(int number) => DiffCommentLineKey(
    path: 'example.dart',
    line: number,
    side: DiffCommentSide.right,
  );

  var review = DiffReviewModel(
    documentId: 'pull-request-42',
    revision: 'base-sha..head-sha',
    diff: GitDiffModel(width: 100, height: 30).setDiff(patch),
  );

  (review, _) = review.update(DiffReviewSelectMsg(line(20)));
  (review, _) = review.update(const DiffReviewToggleRangeMsg());
  (review, _) = review.update(DiffReviewSelectMsg(line(22)));
  final target = review.commentTarget;
  if (target == null) return;

  final thread = DiffReviewThread(id: 'comment-1', range: target);
  (review, _) = review.update(DiffReviewThreadsMsg(
    documentId: review.document.id,
    revision: review.document.revision,
    threads: [...review.threads.values, thread],
  ));
  print(review.threads.keys.single); // comment-1
}
```

Check `commentTarget` before submitting a comment. A selection can span
lines omitted from the patch, in which case the target is null. Moving to a
different file or side cancels an incompatible range.

## Keep drafts attached to the right revision

`DiffReviewThreadsMsg` replaces the entire thread list. Include existing
threads when adding a new one, as in the example above.

Give each thread a stable ID, a source range and an outdated flag. Keep
drafts and fetched bodies in the host, keyed by document ID, revision and
thread ID. Scrolling can unmount a thread widget while the draft is open.

Changing the document ID or revision resets selection and expansion.
Refreshing the same revision preserves selections and expanded threads
that still exist. Tag asynchronous responses with the document ID and
revision so the model can ignore stale results.

## Display comments alongside code

`package:artisanal_widgets/widgets.dart` exports `DiffReviewController` and
`DiffReviewViewport`. The controller hosts the TEA review model and owns one
`WidgetScrollController`: its offsets include both code and comment rows.
Do not combine these offsets with the base patch model's viewport offsets.

Supply expanded comments through `threadBuilder(context, placement)`.
The viewport mounts visible threads on demand. It estimates one row for an
unmeasured thread and adjusts the scroll extent when its body is measured.

| Keys | Action |
| --- | --- |
| Arrow keys, Page Up, Page Down, Home, End | Scroll through code and comments |
| `j` / `k` | Move the source selection |
| `h` / `l` | Switch sides |
| `v` | Toggle range selection |

Set `handleKeys: false` while a comment editor owns the keyboard.
