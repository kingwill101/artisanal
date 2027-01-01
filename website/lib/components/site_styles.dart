import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

/// Design tokens and site CSS, adapted from vercel-labs/tui + geistdocs.
///
/// The Geist gray scale and alpha borders below are the exact OKLCH values
/// used by `@vercel/geistdocs` (see DESIGN.md). Keeping them in one stylesheet
/// mirrors upstream's token layer while letting jaspr_content's DocsLayout
/// keep its own structural rules.
const String siteCss = r"""
/* Geist webfonts served from web/fonts (see web/fonts/README.md). */
@font-face {
  font-family: "Geist Sans";
  src: url("/fonts/geist-sans/Geist-Regular.woff2") format("woff2");
  font-weight: 400;
  font-style: normal;
  font-display: swap;
}
@font-face {
  font-family: "Geist Sans";
  src: url("/fonts/geist-sans/Geist-Medium.woff2") format("woff2");
  font-weight: 500;
  font-style: normal;
  font-display: swap;
}
@font-face {
  font-family: "Geist Sans";
  src: url("/fonts/geist-sans/Geist-SemiBold.woff2") format("woff2");
  font-weight: 600;
  font-style: normal;
  font-display: swap;
}
@font-face {
  font-family: "Geist Mono";
  src: url("/fonts/geist-mono/GeistMono-Regular.woff2") format("woff2");
  font-weight: 400;
  font-style: normal;
  font-display: swap;
}

:root {
  --ds-font-sans: "Geist Sans", ui-sans-serif, system-ui, -apple-system, "Segoe UI", sans-serif;
  --ds-font-mono: "Geist Mono", ui-monospace, "SFMono-Regular", Menlo, Consolas, monospace;

  --ds-gray-1000: oklch(0.205 0 0);
  --ds-gray-900: oklch(0.42 0 0);
  --ds-gray-700: oklch(0.65 0 0);
  --ds-gray-500: oklch(0.836 0 0);
  --ds-gray-alpha-100: oklch(0 0 0 / 0.05);
  --ds-gray-alpha-200: oklch(0 0 0 / 0.081);
  --ds-gray-alpha-300: oklch(0 0 0 / 0.1);
  --ds-gray-alpha-400: oklch(0 0 0 / 0.08);
  --ds-gray-alpha-500: oklch(0 0 0 / 0.21);
  --ds-background-100: oklch(1 0 0);
  --ds-background-200: oklch(0.984 0 0);

  --site-bg: var(--ds-background-100);
  --site-surface: var(--ds-background-100);
  --site-text: var(--ds-gray-1000);
  --site-muted: var(--ds-gray-900);
  --site-border: var(--ds-gray-alpha-400);
  --site-border-strong: var(--ds-gray-alpha-500);
  --site-code-bg: #0a0a0a;
  --site-code-fg: #ededed;
  /* Dart syntax palette (code windows keep a dark surface in both themes). */
  --tok-com: #8b949e;
  --tok-kw: #ff7b72;
  --tok-str: #a5d6ff;
  --tok-num: #79c0ff;
  --tok-type: #ffa657;
  --tok-ann: #d2a8ff;
  --site-term-bg: #000000;
  --site-radius: 12px;
  --site-header-h: 64px;
  --site-sidebar-w: 300px;
  --site-toc-w: 240px;
  --site-frame: 1448px;
}

:root[data-theme="dark"] {
  --ds-gray-1000: oklch(0.946 0 0);
  --ds-gray-900: oklch(0.706 0 0);
  --ds-gray-700: oklch(0.65 0 0);
  --ds-gray-500: oklch(0.39 0 0);
  --ds-gray-alpha-100: oklch(1 0 0 / 0.07);
  --ds-gray-alpha-200: oklch(1 0 0 / 0.09);
  --ds-gray-alpha-300: oklch(1 0 0 / 0.13);
  --ds-gray-alpha-400: oklch(1 0 0 / 0.14);
  --ds-gray-alpha-500: oklch(1 0 0 / 0.24);
  --ds-background-100: oklch(0 0 0);
  --ds-background-200: oklch(0.027 0 0);
  --site-code-bg: #111111;
  --tok-com: #7d8590;
  --tok-kw: #ff7b72;
  --tok-str: #a5d6ff;
  --tok-num: #79c0ff;
  --tok-type: #ffa657;
  --tok-ann: #d2a8ff;
}

*, *::before, *::after { box-sizing: border-box; }

html, body {
  margin: 0;
  padding: 0;
  background: var(--site-bg) !important;
  color: var(--site-text) !important;
  font-family: var(--ds-font-sans) !important;
  font-feature-settings: "rlig" 1, "calt" 0, "ss11" 1;
  -webkit-font-smoothing: antialiased;
  text-rendering: optimizeLegibility;
}

body { min-height: 100vh; }
a { color: inherit; }

/* ---------- Header (upstream: 64px bar, 1448px frame, 24px gutter) ---------- */
.site-header {
  position: sticky;
  top: 0;
  z-index: 50;
  height: var(--site-header-h);
  background: color-mix(in srgb, var(--site-bg) 88%, transparent);
  backdrop-filter: blur(8px);
  border-bottom: 1px solid var(--site-border);
}
.docs .header-container { background: color-mix(in srgb, var(--site-bg) 88%, transparent); backdrop-filter: blur(8px); border-bottom: 1px solid var(--site-border); }
.site-header-inner {
  max-width: var(--site-frame);
  height: 100%;
  margin: 0 auto;
  padding: 0 24px;
  display: flex;
  align-items: center;
  gap: 24px;
}
.site-brand {
  display: inline-flex;
  align-items: center;
  gap: 8px;
  text-decoration: none;
  color: var(--site-text);
  font-size: 24.4px;
  font-weight: 600;
  letter-spacing: -0.05em;
  line-height: 1;
  flex: 0 0 auto;
}
.site-brand-slash {
  display: inline-block;
  width: 6.2px;
  height: 14.8px;
  margin-left: 1px;
  margin-right: -2.3px;
  background: currentColor;
  clip-path: polygon(83.1% 0, 100% 0, 18.3% 100%, 0 100%);
}
.site-brand-product { font-weight: 500; color: var(--site-muted); font-size: 18px; letter-spacing: -0.04em; }
.site-nav { display: flex; align-items: center; gap: 20px; }
.site-nav-link {
  text-decoration: none;
  color: var(--site-muted);
  font-size: 14px;
  font-weight: 500;
  position: relative;
  padding: 4px 0;
}
.site-nav-link:hover { color: var(--site-text); }
.site-nav-link[aria-current="page"] { color: var(--site-text); }
.site-header-actions { margin-left: 0; display: flex; align-items: center; gap: 6px; }
.site-header .theme-toggle, .site-header .sidebar-toggle-button { color: var(--site-text); border-radius: 8px; }
.site-header .theme-toggle:hover, .site-header .sidebar-toggle-button:hover { background: var(--ds-gray-alpha-100); }

/* ---------- Footer ---------- */
.site-footer { border-top: 1px solid var(--site-border); margin-top: 96px; }
.site-footer-inner {
  max-width: var(--site-frame);
  margin: 0 auto;
  padding: 48px 24px 56px;
  display: grid;
  grid-template-columns: minmax(0, 2fr) repeat(2, minmax(0, 1fr));
  gap: 32px;
}
.site-footer-brand .site-brand { font-size: 20px; }
.site-footer-tagline { margin: 12px 0 0; max-width: 360px; color: var(--site-muted); font-size: 14px; line-height: 20px; }
.site-footer-col h3 { margin: 0 0 12px; font-size: 12px; font-weight: 500; color: var(--site-muted); }
.site-footer-col ul { list-style: none; margin: 0; padding: 0; display: flex; flex-direction: column; gap: 8px; }
.site-footer-col a { text-decoration: none; color: var(--site-muted); font-size: 14px; line-height: 20px; }
.site-footer-col a:hover { color: var(--site-text); }
.site-footer-bottom {
  max-width: var(--site-frame);
  margin: 0 auto;
  padding: 0 24px 32px;
  color: var(--site-muted);
  font-size: 12px;
}

/* ---------- Homepage (upstream: 1440 frame, 96/128px sections, 44->64px h1) ---------- */
.home-main { padding: 0; }
.home-wrap { max-width: 1440px; margin: 0 auto; padding: 0 24px; }
.home-hero { padding: 96px 0 96px; background: radial-gradient(45% 50% at 50% 50%, var(--ds-gray-alpha-200), transparent); }
.home-hero-grid { display: grid; grid-template-columns: minmax(0, 1fr) 400px; align-items: end; gap: 32px; }
.home-hero h1 {
  margin: 0;
  font-size: 64px;
  line-height: 1;
  font-weight: 400;
  letter-spacing: -0.06em;
  color: var(--site-text);
}
.home-statement {
  margin: 0;
  font-size: 24px;
  line-height: 32px;
  font-weight: 450;
  letter-spacing: -0.04em;
  color: var(--site-muted);
  max-width: 460px;
}
.home-statement strong { color: var(--site-text); font-weight: 450; }
.home-command { margin-top: 24px; display: inline-flex; align-items: center; gap: 12px; }
.home-command code {
  display: inline-flex;
  align-items: center;
  gap: 10px;
  height: 40px;
  padding: 0 20px;
  border: 1px solid var(--site-border);
  border-radius: 999px;
  background: var(--site-surface);
  font-family: var(--ds-font-mono);
  font-size: 13px;
  color: var(--site-text);
}
.home-command .prompt-dollar { color: var(--site-muted); }
.home-showcase { margin-top: 64px; }
.home-section { padding: 128px 0; }
.home-section.lit { background: radial-gradient(45% 50% at 50% 50%, var(--ds-gray-alpha-200), transparent); }
.home-section-head { display: grid; grid-template-columns: minmax(0, 3fr) minmax(0, 2fr); gap: 64px; align-items: start; }
.home-section h2 { margin: 0; font-size: 56px; line-height: 1; font-weight: 450; letter-spacing: -0.06em; color: var(--site-text); }
.home-section-head .home-statement { padding-top: 8px; }
.home-link { display: inline-block; margin-top: 20px; font-size: 14px; font-weight: 500; color: var(--site-text); text-decoration: none; text-underline-offset: 4px; }
.home-link:hover { text-decoration: underline; }
.home-grid { display: grid; gap: 20px; margin-top: 64px; grid-template-columns: repeat(4, minmax(0, 1fr)); }
.home-grid-two { display: grid; gap: 20px; margin-top: 64px; grid-template-columns: minmax(0, 3fr) minmax(0, 2fr); align-items: start; }
.home-window-pre { margin: 0; padding: 20px; overflow-x: auto; font-family: var(--ds-font-mono); font-size: 13px; line-height: 28px; color: var(--site-code-fg); background: var(--site-code-bg); }
.home-window-pre .prompt-dollar { color: var(--site-muted); }
.home-stat { display: flex; flex-direction: column; padding: 20px; border: 1px solid var(--site-border); border-radius: var(--site-radius); background: var(--site-surface); }
.home-stat h3 { margin: 0; font-size: 14px; font-weight: 400; color: var(--site-muted); }
.home-stat-value { margin: 32px 0 0; font-size: 64px; line-height: 1; font-weight: 450; letter-spacing: -0.06em; }
.home-stat-value span { margin-left: 6px; font-size: 24px; letter-spacing: -0.04em; color: var(--site-muted); }
.home-stat-bar { margin-top: 32px; height: 6px; border-radius: 999px; background: var(--ds-gray-alpha-400); overflow: hidden; }
.home-stat-bar span { display: block; height: 100%; border-radius: 999px; background: var(--site-text); }
.home-stat-note { margin: 12px 0 0; font-family: var(--ds-font-mono); font-size: 12px; color: var(--site-muted); }
.home-card-grid { display: grid; gap: 20px; margin-top: 64px; grid-template-columns: repeat(3, minmax(0, 1fr)); }
.home-card { display: flex; flex-direction: column; border: 1px solid var(--site-border); border-radius: var(--site-radius); padding: 20px; background: var(--site-surface); }
.home-card-eyebrow { margin: 0 0 20px; font-family: var(--ds-font-mono); font-size: 12px; color: var(--site-muted); }
.home-card h3 { margin: 0 0 8px; font-size: 20px; line-height: 26px; font-weight: 450; letter-spacing: -0.03em; color: var(--site-text); }
.home-card p { margin: 0; font-size: 14px; line-height: 20px; color: var(--site-muted); }
.home-card .home-link { margin-top: auto; padding-top: 20px; }
.home-card-number { font-size: 64px; line-height: 1; font-weight: 450; letter-spacing: -0.06em; color: var(--site-text); margin: 0 0 16px; }
.home-card-meta { display: flex; align-items: baseline; justify-content: space-between; gap: 12px; }
.home-list { list-style: none; margin: 32px 0 0; padding: 0; display: flex; flex-direction: column; gap: 28px; }
.home-list h3 { margin: 0 0 6px; font-size: 20px; font-weight: 450; letter-spacing: -0.03em; color: var(--site-text); }
.home-list p { margin: 0; font-size: 16px; line-height: 24px; color: var(--site-muted); }
.home-cta { display: flex; flex-direction: column; align-items: center; text-align: center; padding: 128px 0 160px; }
.home-cta h2 { margin: 0; font-size: 56px; line-height: 1; font-weight: 450; letter-spacing: -0.06em; }
.home-cta-actions { margin-top: 32px; display: flex; flex-wrap: wrap; align-items: center; justify-content: center; gap: 12px; }
.home-pill {
  display: inline-flex;
  align-items: center;
  height: 40px;
  padding: 0 20px;
  border: 1px solid var(--site-border);
  border-radius: 999px;
  text-decoration: none;
  color: var(--site-text);
  font-size: 16px;
  font-weight: 500;
  transition: background 150ms ease;
}
.home-pill:hover { background: var(--ds-gray-alpha-200); }

/* ---------- Shared window chrome (upstream Window component) ---------- */
.window { overflow: hidden; border: 1px solid var(--site-border); border-radius: var(--site-radius); background: var(--site-surface); }
.window-bar { display: flex; align-items: center; gap: 12px; height: 40px; padding: 0 16px; border-bottom: 1px solid var(--site-border); }
.window-dots { display: inline-flex; gap: 6px; }
.window-dot { display: inline-block; width: 10px; height: 10px; border-radius: 999px; background: var(--ds-gray-alpha-400); }
.window-title { font-family: var(--ds-font-mono); font-size: 12px; color: var(--site-muted); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
.window-meta { margin-left: auto; font-family: var(--ds-font-mono); font-size: 12px; color: var(--site-muted); white-space: nowrap; }

/* ---------- Hero demo browser (tabbed live showcase, upstream Showcase/chrome) ---------- */
.hero-demo-browser { margin: 0; }
.hero-demo-card {
  overflow: hidden;
  border: 1px solid var(--site-border);
  border-radius: var(--site-radius);
  background: var(--site-surface);
}
.hero-demo-chrome {
  display: flex;
  align-items: center;
  gap: 12px;
  min-height: 44px;
  padding: 8px 14px;
  border-bottom: 1px solid var(--site-border);
  background: var(--site-surface);
}
.hero-demo-dots { flex: 0 0 auto; }
.hero-demo-tabs {
  display: flex;
  align-items: center;
  gap: 2px;
  min-width: 0;
  overflow-x: auto;
  scrollbar-width: none;
}
.hero-demo-tabs::-webkit-scrollbar { display: none; }
.hero-demo-tab {
  appearance: none;
  flex: 0 0 auto;
  height: 28px;
  padding: 0 10px;
  border: 1px solid transparent;
  border-radius: 6px;
  background: transparent;
  color: var(--site-muted);
  font-family: var(--ds-font-mono);
  font-size: 12px;
  line-height: 1;
  cursor: pointer;
  white-space: nowrap;
  transition: color 120ms ease, background 120ms ease, border-color 120ms ease;
}
.hero-demo-tab:hover { color: var(--site-text); background: var(--ds-gray-alpha-100); }
.hero-demo-tab:focus-visible { outline: 2px solid var(--site-text); outline-offset: 1px; }
.hero-demo-tab[aria-selected="true"] {
  color: var(--site-text);
  background: var(--ds-gray-alpha-100);
  border-color: var(--site-border);
}
.hero-demo-meta {
  display: flex;
  align-items: center;
  gap: 10px;
  margin-left: auto;
  min-width: 0;
}
.hero-demo-source {
  min-width: 0;
  overflow: hidden;
  text-overflow: ellipsis;
  white-space: nowrap;
  font-family: var(--ds-font-mono);
  font-size: 12px;
  color: var(--site-muted);
}
.hero-demo-source-link {
  flex: 0 0 auto;
  display: inline-flex;
  align-items: center;
  height: 28px;
  padding: 0 12px;
  border: 1px solid var(--site-border);
  border-radius: 999px;
  color: var(--site-text);
  font-size: 12px;
  font-weight: 500;
  text-decoration: none;
  white-space: nowrap;
  transition: background 120ms ease;
}
.hero-demo-source-link:hover { background: var(--ds-gray-alpha-100); }
.hero-demo-source-link:focus-visible { outline: 2px solid var(--site-text); outline-offset: 2px; }
.hero-demo-panel { position: relative; }
.hero-demo-panel .live-demo { margin: 0; }
.hero-demo-panel .live-demo-stage { border: 0; border-radius: 0; }
.hero-demo-caption {
  margin: 10px 0 0;
  color: var(--site-muted);
  font-size: 14px;
  line-height: 20px;
}

/* ---------- Docs sidebar: collapsible groups (base rules mirror
   jaspr_content Sidebar, which DocsSidebar now renders) ---------- */
.sidebar {
  position: relative;
  padding: 0.75rem 0 1.25rem 0.5rem;
  font-size: 0.875rem;
  line-height: 1.25rem;
}
@media (min-width: 1024px) {
  .sidebar { padding-top: 0; }
}
.sidebar-close {
  position: absolute;
  top: 0.75rem;
  right: 0.75rem;
  background: none;
  border: 0;
  font-size: 20px;
  line-height: 1;
  color: inherit;
  cursor: pointer;
}
@media (min-width: 1024px) {
  .sidebar-close { display: none; }
}
.sidebar-group > summary {
  display: flex; align-items: center; justify-content: space-between;
  list-style: none; cursor: pointer; user-select: none; padding: 8px 12px;
  color: var(--site-muted); font-weight: 400; border-radius: 6px;
}
.sidebar-group > summary:hover { background: var(--ds-gray-alpha-100); color: var(--site-text); }
.sidebar-group > summary::-webkit-details-marker { display: none; }
.sidebar-group > summary::after {
  content: ''; width: 6px; height: 6px; border: solid currentColor;
  border-width: 1.5px 1.5px 0 0; transform: rotate(45deg); margin-right: 3px;
}
.sidebar-group[open] > summary { color: var(--site-text); }
.sidebar-group[open] > summary::after { transform: rotate(135deg); }
.sidebar details > ul { border-left: 1px solid var(--site-border); margin: 2px 0 6px 12px; padding-left: 8px; }


/* ---------- Live demo hybrid client wrapper (ported from LiveExample.tsx) ---------- */
.live-demo { margin: 0 0 24px; }
.live-demo-stage {
  position: relative;
  width: 100%;
  overflow: hidden;
  border: 1px solid var(--site-border);
  border-radius: var(--site-radius);
  background: #0b0e14;
  transition: border-color 120ms ease;
}
.live-demo-stage:focus-within { border-color: var(--site-text); }
.live-demo-host { position: absolute; inset: 0; }
.live-demo-stage:has([data-demo="charting"], [data-demo*="editor"], [data-demo="layout"], [data-demo="debug_console"]) {
  overflow: auto;
  overscroll-behavior-x: contain;
}
.live-demo-stage :is([data-demo="charting"], [data-demo*="editor"], [data-demo="layout"], [data-demo="debug_console"]) {
  min-width: 760px;
  /* Taller than the stage so long surfaces (editor playground panes)
     scroll vertically inside the stage instead of clipping. */
  min-height: 1100px;
}
.live-demo-expand.live-demo-restart { right: 46px; font-size: 18px; }
.live-demo-expand.live-demo-backend { right: 82px; width: auto; padding: 0 10px; font-family: var(--ds-font-mono); font-size: 11px; }
.live-demo-host canvas { display: block; }
.live-demo-host canvas:focus { outline: 2px solid var(--site-text); outline-offset: -2px; }
.live-demo-overlay {
  position: absolute;
  inset: 0;
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  gap: 12px;
  padding: 16px;
  background: rgba(11, 14, 20, 0.93);
  color: #9aa4b2;
  font-family: var(--ds-font-mono);
  font-size: 0.9rem;
  text-align: center;
  pointer-events: none;
}
.live-demo-overlay-error { color: #ff7b72; }
.live-demo-retry {
  pointer-events: auto;
  appearance: none;
  padding: 4px 12px;
  border: 1px solid rgba(255, 255, 255, 0.22);
  border-radius: 6px;
  background: rgba(20, 24, 31, 0.9);
  color: #c9d1d9;
  font: inherit;
  cursor: pointer;
}
.live-demo-retry:hover, .live-demo-retry:focus-visible { border-color: var(--site-text); color: #ffffff; }
.live-demo-focus-badge {
  position: absolute;
  right: 10px;
  bottom: 10px;
  padding: 3px 8px;
  border: 1px solid rgba(255, 255, 255, 0.14);
  border-radius: 999px;
  background: rgba(20, 24, 31, 0.82);
  color: #c9d1d9;
  font-family: var(--ds-font-mono);
  font-size: 12px;
  line-height: 1.4;
  pointer-events: none;
}
.live-demo-expand {
  position: absolute;
  /* Above the DOM-backend transparent canvas overlay (z-index: 1),
     which would otherwise swallow clicks aimed at the toolbar. */
  z-index: 2;
  top: 10px;
  right: 10px;
  appearance: none;
  width: 28px;
  height: 28px;
  padding: 0;
  border: 1px solid rgba(255, 255, 255, 0.14);
  border-radius: 6px;
  background: rgba(20, 24, 31, 0.82);
  color: #c9d1d9;
  font-size: 13px;
  line-height: 1;
  cursor: pointer;
}
.live-demo-expand:hover, .live-demo-expand:focus-visible { border-color: var(--site-text); color: #ffffff; }
.live-demo:fullscreen { display: flex; flex-direction: column; margin: 0; background: #0b0e14; }
.live-demo:fullscreen .live-demo-stage { flex: 1; height: auto !important; border: none; border-radius: 0; }
.live-demo-caption { margin-top: 8px; color: var(--site-muted); font-size: 0.85rem; line-height: 20px; }
.html-report { background: #000; padding: 24px; min-height: 210px; overflow: auto; }
.html-report .uv-grid { user-select: text; }
.html-report button { margin-top: 24px; padding: 6px 12px; border: 1px solid #555; border-radius: 6px; color: #eee; background: #202020; cursor: pointer; }
.demo-window { overflow: hidden; border: 1px solid var(--site-border); border-radius: 12px; }
.demo-toolbar, .demo-switch { display: flex; align-items: center; }
.demo-toolbar { padding: 8px 12px; gap: 14px; background: var(--site-surface); border-bottom: 1px solid var(--site-border); }
.demo-filename { flex: 1; font: 12px/20px var(--ds-font-mono); color: var(--site-muted); overflow: hidden; text-overflow: ellipsis; white-space: nowrap; direction: rtl; text-align: left; }
.demo-switch { padding: 3px; background: var(--ds-gray-alpha-100); border-radius: 8px; }
.demo-switch label { position: relative; cursor: pointer; margin: 0; }
.demo-switch input { position: absolute; width: 1px; height: 1px; opacity: 0; }
.demo-switch span { display: block; padding: 4px 11px; border-radius: 6px; font: 500 13px/20px var(--ds-font-sans); color: var(--site-muted); }
.demo-switch input:checked + span { background: var(--site-surface); color: var(--site-text); box-shadow: 0 1px 3px #0002, 0 0 0 1px var(--site-border); }
.demo-switch input:focus-visible + span, .demo-source:focus-visible { outline: 2px solid #3984df; outline-offset: -2px; }
.demo-body { position: relative; }
.demo-body .live-demo { margin: 0; }
.demo-body .live-demo-stage { border: 0; border-radius: 0; }
.demo-body .live-demo-caption { margin: 0; padding: 9px 14px; font-size: 13px; background: var(--site-surface); }
.demo-body .demo-source { display: none; }
.demo-window:has([data-view="Source"]:checked) .demo-source { display: block; }
.demo-window:has([data-view="Source"]:checked) .live-demo, .showing-source .live-demo { visibility: hidden; }
.demo-window .demo-body pre.demo-source, .hero-demo-panel pre.demo-source {
  position: absolute; inset: 0; margin: 0; max-height: 100%; height: 100%; box-sizing: border-box;
  overflow: auto; white-space: pre; border: 0; border-radius: 0; tab-size: 2;
  font: 13px/22px var(--ds-font-mono); background: var(--site-code-bg); color: var(--site-code-fg);
}
.demo-window { container-type: inline-size; }
.demo-window:has([data-view="Split"]:checked) .demo-body {
  display: grid; grid-template-columns: minmax(0, 1fr);
}
.demo-window:has([data-view="Split"]:checked) .demo-body .live-demo {
  grid-area: 2 / 1; min-width: 0;
}
.demo-window:has([data-view="Split"]:checked) .demo-body pre.demo-source {
  display: block; position: relative; grid-area: 1 / 1; min-width: 0;
  height: auto; max-height: 280px; border-bottom: 1px solid var(--site-border);
  font-size: 12px; line-height: 19px;
}
@container (min-width: 700px) {
  .demo-window:has([data-view="Split"]:checked) .demo-body {
    grid-template-columns: minmax(0, 1fr) minmax(0, 1fr);
  }
  .demo-window:has([data-view="Split"]:checked) .demo-body .live-demo { grid-area: 1 / 2; }
  .demo-window:has([data-view="Split"]:checked) .demo-body pre.demo-source {
    height: 100%; max-height: 100%; min-height: 0; contain: size;
    border-bottom: 0; border-right: 1px solid var(--site-border);
  }
}
.demo-source code { white-space: inherit; overflow-wrap: normal; }
button.hero-demo-source-link { cursor: pointer; background: transparent; }
@media(max-width: 600px) {
  .demo-toolbar .window-dots { display: none; }
  .demo-toolbar { gap: 8px; padding: 6px; }
  .demo-switch span { padding: 5px 8px; }
  .demo-filename { padding-left: 4px; }
}

.run-snippet { margin: 24px 0; }
.run-snippet figcaption { margin-top: 12px; font-size: 14px; line-height: 20px; color: var(--site-muted); }
.snippet-code {
  margin: 0;
  padding: 20px;
  overflow-x: auto;
  background: var(--site-code-bg);
  color: var(--site-code-fg);
  font-family: var(--ds-font-mono);
  font-size: 13px;
  line-height: 24px;
  border-radius: 0;
}
.snippet-code code { background: transparent; border: 0; padding: 0; color: inherit; font-size: inherit; }
.content pre.snippet-scroll,
pre.snippet-code.snippet-scroll {
  max-height: 480px;
  overflow: auto;
}
.snippet-window .snippet-code,
.snippet-more .snippet-code {
  margin: 0;
  border: 0;
  border-radius: 0;
}
.snippet-more { border-top: 1px solid var(--ds-gray-alpha-500); background: var(--site-code-bg); color: var(--site-code-fg); }
.snippet-more summary { cursor: pointer; padding: 10px 20px; font-family: var(--ds-font-sans); font-size: 13px; color: var(--site-muted); }
.snippet-more summary:hover { color: var(--site-code-fg); }
.snippet-full { max-height: 480px; overflow: auto; }
.code-block {
  margin: 20px 0;
  overflow: hidden;
  border: 1px solid var(--site-border);
  border-radius: var(--site-radius);
  background: var(--site-code-bg);
}
.code-block pre.snippet-code {
  margin: 0;
  border: 0;
  border-radius: 0;
}

/* ---------- Dart syntax token colors (code_highlight.dart) ---------- */
.tok-kw { color: var(--tok-kw); }
.tok-str { color: var(--tok-str); }
.tok-com { color: var(--tok-com); font-style: italic; }
.tok-num { color: var(--tok-num); }
.tok-type { color: var(--tok-type); }
.tok-ann { color: var(--tok-ann); }

/* ---------- Breadcrumbs, prev/next, related examples ---------- */
.breadcrumbs {
  display: flex;
  flex-wrap: wrap;
  align-items: center;
  gap: 6px;
  margin: 0 0 16px;
  font-size: 13px;
  line-height: 18px;
  color: var(--site-muted);
}
.breadcrumbs a { color: var(--site-muted); text-decoration: none; }
.breadcrumbs a:hover { color: var(--site-text); text-decoration: underline; text-underline-offset: 3px; }
.breadcrumb-sep { color: var(--site-muted); opacity: 0.55; }
.breadcrumb-label { color: var(--site-muted); }
.breadcrumb-current { color: var(--site-text); font-weight: 500; }
.page-nav {
  display: grid;
  grid-template-columns: repeat(2, minmax(0, 1fr));
  gap: 12px;
  margin: 48px 0 0;
  padding-top: 24px;
  border-top: 1px solid var(--site-border);
}
.page-nav-link {
  display: flex;
  flex-direction: column;
  gap: 4px;
  padding: 12px 16px;
  border: 1px solid var(--site-border);
  border-radius: var(--site-radius);
  background: var(--site-surface);
  color: var(--site-text);
  text-decoration: none;
  transition: background 150ms ease, border-color 150ms ease;
}
.page-nav-link:hover { background: var(--ds-gray-alpha-100); border-color: var(--site-border-strong); }
.page-nav-next { grid-column: 2; text-align: right; align-items: flex-end; }
.page-nav-eyebrow {
  font-size: 12px;
  font-weight: 500;
  color: var(--site-muted);
}
.page-nav-title { font-size: 14px; line-height: 20px; font-weight: 500; color: var(--site-text); }
.related-examples {
  margin: 48px 0 0;
  padding-top: 24px;
  border-top: 1px solid var(--site-border);
}
.related-examples-title {
  margin: 0 0 12px;
  font-size: 16px;
  line-height: 24px;
  font-weight: 500;
  letter-spacing: -0.02em;
  color: var(--site-text);
}
.related-examples-grid {
  display: grid;
  grid-template-columns: repeat(2, minmax(0, 1fr));
  gap: 12px;
}
.related-example {
  display: flex;
  flex-direction: column;
  gap: 6px;
  padding: 14px 16px;
  border: 1px solid var(--site-border);
  border-radius: var(--site-radius);
  background: var(--site-surface);
  text-decoration: none;
  transition: background 150ms ease;
}
.related-example:hover { background: var(--ds-gray-alpha-100); }
.related-example-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
}
.related-example-title { font-size: 14px; line-height: 20px; font-weight: 500; color: var(--site-text); }
.related-example-tagline { font-size: 13px; line-height: 19px; color: var(--site-muted); }

.gallery-jump, .showpiece-foot { display: flex; gap: 8px 20px; flex-wrap: wrap; align-items: center; font-size: 14px; }
.gallery-jump { padding: 12px 0 20px; border-bottom: 1px solid var(--site-border); }
.showpiece { margin: 48px 0 78px; scroll-margin-top: 90px; }
.content .showpiece h2 { margin: 0; border: none; font-size: clamp(27px, 4vw, 39px); font-weight: 600; letter-spacing: -.04em; }
.content .showpiece h2 a { color: var(--site-text); text-decoration: none; }
.showpiece > p { color: var(--site-muted); }
.showpiece .run-snippet { margin: 18px 0 10px; }
.showpiece-foot { justify-content: space-between; }
.content .showpiece-foot code { font-size: 12px; max-width: 100%; white-space: nowrap; overflow-x: auto; font-weight: 400; }
.docs main:has(.examples-index, .example-embed) aside.toc { display: none; }
.docs main:has(.examples-index, .example-embed) .content-container { max-width: 980px; width: 100%; margin-inline: auto; }
.examples-index :is(h2, h3) { scroll-margin-top: 90px; }
.port-links, .example-directory { display: grid; grid-template-columns: repeat(auto-fit,minmax(min(100%,210px),1fr)); gap: 0 24px; }
.port-links a, .example-directory a { display: flex; align-items: center; justify-content: space-between; gap: 12px; padding: 10px 0; border-bottom: 1px solid var(--site-border); font-size: 14px; text-decoration: none; }
.port-links a { font-family: var(--ds-font-mono); }
.example-directory small { color: var(--site-muted); }
.example-meta { display: flex; flex-wrap: wrap; align-items: center; gap: 8px; margin: 8px 0 16px; }
.example-embed > .run-snippet { margin-top: 16px; }
.pill {
  display: inline-flex;
  align-items: center;
  height: 24px;
  padding: 0 10px;
  border: 1px solid var(--site-border);
  border-radius: 999px;
  font-size: 12px;
  font-weight: 500;
  color: var(--site-muted);
  white-space: nowrap;
}
.pill-live { color: var(--site-text); background: var(--ds-gray-alpha-100); }
.example-command { display: flex; align-items: center; gap: 8px; margin: 0 0 8px; font-family: var(--ds-font-mono); font-size: 13px; }
.example-command code { background: var(--ds-gray-alpha-100); border: 1px solid var(--site-border); border-radius: 6px; padding: 2px 6px; }
.example-source-note, .example-note { margin: 8px 0; font-size: 14px; line-height: 20px; color: var(--site-muted); }
.example-source-note code { font-family: var(--ds-font-mono); font-size: 12px; }
.example-category-description { color: var(--site-muted); }
.example-grid { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 12px; margin: 12px 0 32px; }
.example-card {
  display: flex;
  flex-direction: column;
  gap: 6px;
  padding: 16px;
  border: 1px solid var(--site-border);
  border-radius: var(--site-radius);
  background: var(--site-surface);
  text-decoration: none;
  transition: background 150ms ease;
}
.example-card:hover { background: var(--ds-gray-alpha-100); }
.example-card-head { display: flex; align-items: center; justify-content: space-between; gap: 12px; }
.example-card-title { font-size: 16px; font-weight: 500; color: var(--site-text); }
.example-card-tagline { font-size: 14px; line-height: 20px; color: var(--site-muted); }

/* ---------- Search (header box + dropdown + /search page) ---------- */
.site-search { position: relative; flex: 0 1 240px; margin-left: auto; }
@media (max-width: 1023px) {
  .site-header-actions { margin-left: auto; }
}
.site-search-form { margin: 0; }
.site-search-input {
  width: 100%;
  height: 34px;
  padding: 0 12px;
  border: 1px solid var(--site-border);
  border-radius: 8px;
  background: var(--site-surface);
  color: var(--site-text);
  font-family: var(--ds-font-sans);
  font-size: 13px;
  outline: none;
}
.site-search-input::placeholder { color: var(--site-muted); }
.site-search-input:focus { border-color: var(--site-border-strong); }
.search-results {
  position: absolute;
  top: calc(100% + 8px);
  right: 0;
  width: min(420px, 88vw);
  max-height: 420px;
  overflow: auto;
  padding: 6px;
  border: 1px solid var(--site-border);
  border-radius: var(--site-radius);
  background: var(--site-surface);
  box-shadow: 0 12px 32px rgba(0, 0, 0, 0.16);
  z-index: 80;
}
.search-result {
  display: block;
  padding: 9px 10px;
  border-radius: 8px;
  text-decoration: none;
  color: var(--site-text);
}
.search-result:hover, .search-result:focus { background: var(--ds-gray-alpha-100); }
.search-result-head { display: flex; align-items: center; gap: 8px; }
.search-result-title { font-size: 13px; font-weight: 500; color: var(--site-text); }
.search-result-kind { font-size: 10px; letter-spacing: 0.04em; text-transform: uppercase; color: var(--site-muted); }
.search-result-desc { display: block; margin-top: 2px; font-size: 12px; line-height: 17px; color: var(--site-muted); }
.search-result-snippet { display: block; margin-top: 4px; font-size: 12px; line-height: 18px; color: var(--site-muted); overflow-wrap: anywhere; }
.search-empty, .search-hint { padding: 10px; font-size: 13px; color: var(--site-muted); }
.search-all-link { display: block; padding: 8px 10px; border-top: 1px solid var(--site-border); margin-top: 4px; font-size: 12px; font-weight: 500; color: var(--site-text); text-decoration: none; }
.search-all-link:hover { background: var(--ds-gray-alpha-100); }
.search-page { max-width: 820px; margin: 0 auto; padding: 64px 24px 96px; }
.search-page h1 { margin: 0 0 8px; font-size: 32px; line-height: 40px; font-weight: 450; letter-spacing: -1.28px; }
.search-page-form { display: flex; gap: 8px; margin: 20px 0 28px; }
.search-page-input {
  flex: 1;
  height: 40px;
  padding: 0 14px;
  border: 1px solid var(--site-border);
  border-radius: 8px;
  background: var(--site-surface);
  color: var(--site-text);
  font-family: var(--ds-font-sans);
  font-size: 15px;
}
.search-page-list { display: flex; flex-direction: column; gap: 4px; }
.search-page-list .search-result { padding: 14px 12px; border: 1px solid var(--site-border); border-radius: var(--site-radius); }
.search-page-list .search-result-title { font-size: 16px; }
.search-page-list .search-result-desc { font-size: 13px; line-height: 20px; margin-top: 4px; }
.search-page-count { font-size: 13px; color: var(--site-muted); margin: 0 0 16px; }
.search-page-submit {
  appearance: none;
  height: 40px;
  padding: 0 18px;
  border: 1px solid var(--site-border);
  border-radius: 8px;
  background: var(--site-text);
  color: var(--site-bg);
  font-family: var(--ds-font-sans);
  font-size: 14px;
  font-weight: 500;
  cursor: pointer;
}

/* ---------- 404 ---------- */
.not-found { max-width: 820px; margin: 0 auto; padding: 96px 24px 128px; }
.not-found-code { margin: 0 0 12px; font-family: var(--ds-font-mono); font-size: 13px; color: var(--site-muted); }
.not-found h1 { margin: 0 0 16px; font-size: 56px; line-height: 1; font-weight: 450; letter-spacing: -0.06em; }
.not-found p { margin: 0 0 24px; font-size: 18px; line-height: 28px; color: var(--site-muted); }

/* ---------- Docs layout overrides (jaspr_content DocsLayout + Sidebar) ---------- */
.docs .main-container { max-width: var(--site-frame); margin: 0 auto; padding-left: 0; padding-right: 0; }
.docs main { padding-top: var(--site-header-h); }
@media all and (min-width: 1024px) {
  .docs .main-container .sidebar-container { width: var(--site-sidebar-w); }
  .docs .main-container main { padding-left: var(--site-sidebar-w); }
}
.docs .main-container main > div { padding: 48px 24px 96px 64px; }
.docs .content-container { max-width: 820px; padding-right: 24px; }
.docs .main-container main > div .content-container .content-header { margin-bottom: 12px; }
.docs .main-container main > div .content-container .content-header h1 {
  margin: 0;
  font-size: clamp(32px, 3vw, 40px);
  line-height: 1.15;
  font-weight: 500;
  letter-spacing: -0.05em;
  color: var(--site-text);
}
.docs .main-container main > div .content-container .content-header p {
  margin: 8px 0 0;
  font-size: 16px;
  line-height: 24px;
  font-weight: 400;
  letter-spacing: 0;
  color: var(--site-muted);
}
.docs .main-container .sidebar-container {
  width: var(--site-sidebar-w);
  top: var(--site-header-h);
  background: var(--site-bg);
  border-right: none;
  padding: 0 16px;
}
.docs .sidebar-barrier { background: var(--site-bg); }
.docs aside.toc { width: var(--site-toc-w); padding-left: 24px; }
.docs aside.toc > div { position: sticky; top: calc(var(--site-header-h) + 32px); max-height: calc(100dvh - var(--site-header-h) - 56px); overflow-y: auto; scrollbar-width: thin; }
.docs aside.toc h3 { margin: 0 0 12px; font-size: 12px; font-weight: 500; letter-spacing: 0; opacity: 1; color: var(--site-muted); }
.docs aside.toc ul { list-style: none; margin: 0; padding: 0; }
.docs aside.toc li { margin-top: 8px; font-size: 13px; line-height: 18px; }
.docs aside.toc a { text-decoration: none; color: var(--site-muted); }
.docs aside.toc a:hover { color: var(--site-text); }

.sidebar { padding: 48px 4px 32px; font-size: 14px; line-height: 21px; }
.sidebar .sidebar-group { padding: 0; }
.sidebar ul { list-style: none; margin: 0; padding: 0; }
.sidebar li div {
  opacity: 1;
  margin-bottom: 1px;
  border-radius: 8px;
  color: var(--site-muted);
  transition: background 120ms ease, color 120ms ease;
}
.sidebar li div:hover { background: var(--ds-gray-alpha-100); opacity: 1; }
.sidebar li div.active { color: var(--site-text) !important; background: var(--ds-gray-alpha-100) !important; font-weight: 500; }
.sidebar li a { display: block; padding: 8px 12px; color: inherit; text-decoration: none; white-space: normal; }
.docs aside.toc ul { border-left: 1px solid var(--site-border); padding-left: 14px; }
.docs aside.toc .back-to-top { display: block; margin-top: 26px; border-top: 1px solid var(--site-border); padding-top: 16px; font-size: 13px; }
.docs aside.toc:has(ul:empty) { display: none; }
.docs .content > p:first-child { color: var(--site-muted); font-size: 18px; line-height: 1.55; margin: 0 0 32px; }
.docs .content .hero-demo-browser { margin: 24px 0 48px; }
.docs .hero-demo-source, .docs .hero-demo-meta a { display: none; }
.docs .hero-demo-tab { border-radius: 99px; font: 500 13px var(--ds-font-sans); height: 34px; padding: 0 12px; }
.docs .hero-demo-tab[aria-selected="true"] { background: var(--site-text); color: var(--site-bg); }
.docs .hero-demo-chrome { padding: 10px 14px; }
.docs .hero-demo-meta { flex: 0 0 auto; }
@media (max-width: 640px) {
  .docs .hero-demo-tabs { flex-wrap: wrap; justify-content: space-between; }
  .docs .hero-demo-tab { padding: 0 7px; font-size: 12px; }
  .docs .hero-demo-chrome { gap: 4px; padding: 8px; }
  .docs .hero-demo-dots { padding: 0; }
  .docs .hero-demo-meta { margin-left: auto; }
}
.docs .hero-demo-caption { color: var(--site-muted); font-size: 14px; }
.docs .content #choose-a-starting-point + ul {
  display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); list-style: none; padding: 0;
  border: solid var(--site-border); border-width: 1px 0 0 1px;
}
.docs .content #choose-a-starting-point + ul li {
  position: relative; margin: 0; padding: 20px; color: var(--site-muted);
  font-size: 14px; line-height: 1.55; border: solid var(--site-border); border-width: 0 1px 1px 0;
}
.docs .content #choose-a-starting-point + ul li:hover { background: var(--ds-gray-alpha-100); }
.docs .content #choose-a-starting-point + ul a { display: block; margin-bottom: 6px; text-decoration: none; font-weight: 500; font-size: 16px; }
.docs .content #choose-a-starting-point + ul a::before { content: ''; position: absolute; inset: 0; }
.docs .content #choose-a-starting-point + ul a::after { content: '→'; float: right; }
.docs .page-nav-link { border: 0; padding: 6px 0; }
.docs .page-nav-next .page-nav-title::after { content: '  ›'; }
@media (max-width: 640px) {
  .docs .content #choose-a-starting-point + ul { grid-template-columns: 1fr; }
  .docs .main-container .sidebar-container { max-width: 90vw; }
}
@media (min-width: 1024px) {
  .docs .content-container { min-width: 0; container-type: inline-size; }
  @container (max-width: 620px) {
    .docs .hero-demo-chrome { flex-wrap: wrap; }
    .docs .hero-demo-tabs { order: 3; width: 100%; }
  }
}

/* ---------- Markdown prose (geistdocs typography scale) ---------- */
.content { font-size: 16px; line-height: 28px; color: var(--site-text); }
.content > section > *:first-child { margin-top: 0; }
.content h1, .content h2, .content h3, .content h4, .content h5, .content h6 {
  color: var(--site-text);
  font-weight: 450;
  font-family: var(--ds-font-sans);
}
.content h1 { font-size: 32px; line-height: 40px; letter-spacing: -1.28px; margin: 40px 0 16px; }
.content h2 { font-size: 24px; line-height: 32px; letter-spacing: -0.96px; margin: 40px 0 12px; }
.content h3 { font-size: 20px; line-height: 26px; letter-spacing: -0.4px; margin: 32px 0 10px; }
.content h4 { font-size: 16px; line-height: 24px; letter-spacing: -0.32px; margin: 24px 0 8px; }
.content h2 a, .content h3 a, .content h1 a { text-decoration: none; color: inherit; }
.content h2 a:last-child, .content h3 a:last-child { color: var(--site-muted); padding-left: 6px; font-size: 0.8em; }
.content p { margin: 16px 0; color: var(--site-text); }
.content a { color: var(--site-text); text-decoration: underline; text-underline-offset: 3px; text-decoration-color: var(--site-border-strong); }
.content a:hover { text-decoration-color: var(--site-text); }
.content ul, .content ol { padding-left: 24px; margin: 16px 0; }
.content li { margin: 6px 0; }
.content li > p { margin: 6px 0; }
.content hr { border: 0; border-top: 1px solid var(--site-border); margin: 32px 0; }
.content blockquote { margin: 20px 0; padding: 4px 16px; border-left: 2px solid var(--site-border-strong); color: var(--site-muted); }
.content img { max-width: 100%; height: auto; border-radius: 8px; }
.content code {
  font-family: var(--ds-font-mono);
  font-size: 13px;
  background: var(--ds-gray-alpha-100);
  border: 1px solid var(--site-border);
  border-radius: 6px;
  padding: 1px 5px;
  color: var(--site-text);
}
.content pre {
  margin: 20px 0;
  padding: 20px;
  overflow-x: auto;
  background: var(--site-code-bg);
  color: var(--site-code-fg);
  border: 1px solid var(--site-border);
  border-radius: var(--site-radius);
  font-family: var(--ds-font-mono);
  font-size: 13px;
  line-height: 24px;
}
.content pre code { background: transparent; border: 0; border-radius: 0; padding: 0; color: inherit; font-size: inherit; }
.content table { width: 100%; margin: 24px 0; border-collapse: collapse; font-size: 14px; line-height: 22px; }
.content th, .content td { padding: 10px 12px; border-bottom: 1px solid var(--site-border); text-align: left; vertical-align: top; }
.content th { font-weight: 500; color: var(--site-text); }
.content td { color: var(--site-muted); }
.content kbd {
  font-family: var(--ds-font-mono);
  font-size: 12px;
  padding: 2px 6px;
  border: 1px solid var(--site-border);
  border-radius: 5px;
  background: var(--site-surface);
  box-shadow: 0 1px 0 var(--site-border);
}

@media (max-width: 1023px) {
  .home-hero-grid, .home-section-head, .home-grid-two { grid-template-columns: minmax(0, 1fr); }
  .home-hero h1 { font-size: 44px; }
  .home-section h2, .home-cta h2 { font-size: 40px; }
  .home-grid { grid-template-columns: repeat(2, minmax(0, 1fr)); }
  .home-card-grid { grid-template-columns: minmax(0, 1fr); }
  .site-footer-inner { grid-template-columns: minmax(0, 1fr); }
  .site-nav { display: none; }
  .site-search { flex-basis: 200px; margin-left: auto; }
  .home-hero { padding: 64px 0 80px; }
  .home-section { padding: 96px 0; }
  .hero-demo-chrome { flex-wrap: wrap; row-gap: 8px; padding: 10px 12px; }
  .hero-demo-tabs { order: 3; width: 100%; }
  .hero-demo-source { max-width: 55vw; }
  .docs .main-container main > div { padding: 32px 16px 64px; }
  .docs .content-container { padding-right: 0; }
}
@media (max-width: 640px) {
  .home-grid, .home-card-grid, .example-grid, .related-examples-grid { grid-template-columns: minmax(0, 1fr); }
  .page-nav { grid-template-columns: minmax(0, 1fr); }
  .page-nav-next { grid-column: 1; }
  .related-example-head { align-items: flex-start; }
  .hero-demo-dots { padding-top: 6px; }
  .hero-demo-meta { flex: 1 1 100%; justify-content: space-between; }
  .hero-demo-source { max-width: none; flex: 1 1 auto; }
  .home-stat-value { font-size: 48px; }
  .site-header-inner { gap: 12px; padding: 0 16px; }
  .home-wrap { padding: 0 16px; }
  .site-search { flex: 1 1 120px; }
  .site-search-input { height: 32px; }
  .not-found h1 { font-size: 40px; }
}
""";

/// Injects [siteCss] into the document head.
///
/// Rendered as part of [SiteHeader], so every layout gets it exactly once.
class SiteStyles extends StatelessComponent {
  const SiteStyles({super.key});

  @override
  Component build(BuildContext context) {
    return Document.head(
      children: [
        Component.element(
          tag: 'style',
          attributes: {'id': 'artisanal-site-css'},
          children: [RawText(siteCss)],
        ),
      ],
    );
  }
}
