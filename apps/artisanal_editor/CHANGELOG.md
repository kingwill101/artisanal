# Changelog

## Unreleased

- Scrolling and cursor movement reuse the Markdown preview when its
  inputs are unchanged. Editing the document still refreshes the preview.
- Clicking an already focused editor no longer rebuilds the workbench
  when there is nothing to dismiss. The status line updates independently
  as the cursor moves or diagnostics change.
