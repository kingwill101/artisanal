---
title: Proof B — live counter embed
description: A Jaspr client component hosting artisanal's CounterModel through startBrowserProgram.
---

This page is Proof B of the Jaspr spike: a [client component](https://docs.jaspr.site) that directly imports artisanal's `startBrowserProgram` and `CounterModel` (via path dependencies to the workspace packages), sizes the canvas from its container, and only receives keyboard input while focused.

Click inside the terminal below, then press <kbd>↑</kbd> / <kbd>k</kbd> / <kbd>+</kbd> to increment, <kbd>↓</kbd> / <kbd>j</kbd> / <kbd>-</kbd> to decrement, <kbd>r</kbd> to reset, and <kbd>q</kbd> to quit.

<LiveDemo demo="counter" label="counter.dart · dart compile wasm" height="280" />

The **Stop** button unmounts the inner host surface, which calls `BrowserProgramHandle.stop()` from `State.dispose()`; **Run** mounts a fresh host. The container drives the terminal size through artisanal's `ResizeObserver` sizing path.
