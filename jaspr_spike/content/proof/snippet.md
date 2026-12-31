---
title: Proof C — partial snippet, full run
description: A partial slice of a real Dart file, read at build time, beside the full program running live.
---

This page is Proof C. The snippet below is **not hand-copied**: the `<RunSnippet>` component reads `pkgs/artisanal/example/tui/logs_demo.dart` from the repository at build time, shows only lines 1–15, and offers a native "show full source" disclosure. The embedded terminal runs the full `LogDemoModel` from that same file in the browser.

<RunSnippet src="pkgs/artisanal/example/tui/logs_demo.dart" lines="1-15" demo="logs" frameTick="true" title="logs_demo.dart" caption="Running in your browser. Click the terminal, press / to filter, arrows to move, q to quit." />

Because `logs_demo.dart` is tick-driven, the embed passes `frameTick="true"` through to `BrowserRunOptions(frameTick: true)`.
