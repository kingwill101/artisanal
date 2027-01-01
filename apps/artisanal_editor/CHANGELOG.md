# Changelog

## Unreleased

- Internal cleanup: editor glyphs and ellipses now reference the shared
  Artisanal character constants; rendered output is unchanged.

- Saving a multi-MB buffer streams the document snapshot to
  disk instead of joining and copying the whole text
  (594 MB save: ~3.1 s → ~1.6 s). LSP didOpen/didSave full-text
  sends now respect the same 8M-grapheme limit as change
  sync, and workspace edits apply as local range edits on
  large open buffers.

- Fixed cursor-idle stalls after navigation and typing. Reference
  highlights read only the relevant lines. Automatic hover and reference
  requests respect the large-document language sync limit. Word yanks
  no longer flatten the document. Paste, surround, text objects,
  multi-selection operations, regex selection, and `:tssub` likewise
  apply local range edits instead of flattening the document; see
  `PERFORMANCE.md` for the verified 594 MB end-to-end results and the
  bounded bracket/tag/sentence windows on very large documents.

- Added `fixtures/generate.dart` for on-disk copies of the document
  scaling benchmark at configurable line counts.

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
