# Changelog

## Unreleased

- Added `tool/document_scaling.dart` to measure document construction,
  edits and visual row counts separately across large-file thresholds.

- Very large documents (sampled at 618MB/18M lines) open and
  edit without freezing: open ~6s, first frame ~0.3s, typing
  ~40ms/keystroke, wheel/jump ~30ms. Buffer change tracking now
  uses storage snapshots and the model's exact change records
  instead of re-diffing whole texts per keystroke; pattern
  diagnostics, LSP sync, inlay hints, and syntax folds skip
  above 8M characters (checked by grapheme length, without
  materializing the text), and the editor no longer passes an
  `onChanged` that forced whole-text joins per keystroke.

- Scrolling and cursor movement reuse the Markdown preview when its
  inputs are unchanged. Editing the document still refreshes the preview.
- Clicking an already focused editor no longer rebuilds the workbench
  when there is nothing to dismiss. The status line updates independently
  as the cursor moves or diagnostics change.
