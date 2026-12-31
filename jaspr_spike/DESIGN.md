# DESIGN.md — vercel-labs/tui homepage + docs design, mapped to Jaspr

Source used: [`vercel-labs/tui`](https://github.com/vercel-labs/tui) at commit
`908ff8e08622523a56d7da4afe9beafde61723d7` (2026-12-29), `apps/docs` (Next
16.5, Fumadocs 16.2.2, `@vercel/geistdocs` 2.7.5). Token values come from the
published `@vercel/geistdocs@2.7.5` CSS (`public-foundation.css`,
`shared-theme.css`) and the app's `src/app/globals.css` / `src/lib/geistdocs/config.tsx`.
The temporary scratch clone was deleted after extracting these facts; no
upstream code or assets are copied into the spike.

## 1. Layout structure

### Global shell

- **Header / navbar**: 64px tall (`h-16` / `4rem`), full-width, border-bottom
  1px `gray-alpha-400` (transparent over the home hero until scrolled), brand
  lockup on the left (`tui` at 24.4px, weight 600, tracking −0.05em, plus a
  Vercel Labs slash), nav links (`Docs`, `Examples`, npm, GitHub) at 14px
  weight 500, theme toggle on the right. Geistdocs docs frame max width
  `1448px` (`containerProps={{ className: "mx-auto max-w-[1448px]" }}`).
- **Footer**: full-width border-top, multi-column product directory on the
  home app (`Footer` from geistdocs); the spike uses a compact three-column
  variant with the same border/spacing rhythm.
- **Home content frame**: `max-w-[1440px] mx-auto px-6` (1440px max, 24px
  gutters).
- **Docs layout** (`GeistdocsDocsLayout` → Fumadocs docs layout):
  - sidebar fixed/left rail, **300px** (`--fd-sidebar-width: 300px` in
    geistdocs' `internal/sidebar.js`), background `background-200`, border
    `gray-alpha-400`, scrollbar hidden, 40px fade mask at top/bottom, 150ms
    `cubic-bezier(.175,.885,.32,1.1)` mobile pane transition;
  - content column `#nd-page` with breadcrumb, title, description, article
    body, page actions/footer;
  - sticky table of contents `#nd-toc` on the right (300px at ≥1280px in
    Fumadocs, links `gray-900` → `gray-1000` when active);
  - mobile (container < 1200px): `#nd-page` gets `px-6 pt-6`, a sticky
    mobile docs bar and a 44×44 TOC trigger; sidebar becomes a sheet.

### Homepage

The upstream homepage (`apps/docs/src/app/[lang]/(home)/page.tsx`) is a
single column of alternating sections inside the 1440px frame:

1. **Hero**: `pt-16 pb-24 sm:pt-24` (64/96px top, 96px bottom), two-column
   grid `minmax(0,1fr) 400px` aligned end, gap 32px. H1: 44px mobile → 64px
   `sm`, line-height 1, weight 400, tracking −0.06em, three lines. Statement:
   24px/32px weight 450 tracking −0.04em in `gray-900`, lead phrase in
   `gray-1000`. Command toggle/pill below (40px high, full radius, border
   `gray-alpha-400`, monospace 13–17px, copy button). Soft radial light behind
   sections: `radial-gradient(45% 50% at 50% 50%, var(--color-gray-alpha-200), transparent)`.
   Live showcase window (`real` terminals) below the hero copy.
2. **Proof/feature sections**: alternating `py-24 sm:py-32` (96/128px),
   optional lit gradient. Section head grid `3fr / 2fr` gap 64px: h2 is
   40px → 56px, line-height 1, weight 450, tracking −0.06em; right column has
   a statement and a 14px underlined link. Example content grid: 4 columns at
   `xl`, gap 20px; cards `rounded-xl` (12px), 1px `gray-alpha-400` border,
   `background-100` surface, 20px padding, large 64px numerals weight 450
   tracking −0.06em, 6px rounded metric bar.
3. **Agent section**: live terminal window + 3fr/2fr code/terminal windows and
   a 3-item list of 20px headings with 16px body copy.
4. **Gallery**: 3-column grid of square (aspect-square) black terminal
   windows (`rounded-xl border gray-alpha-400 bg-black p-2`) with title +
   14px description links.
5. **Final CTA**: centered `py-24 sm:py-40`, 56px h2, 40px command pill and
   pill link.

### Window / terminal chrome (shared)

`Window`: `overflow-hidden rounded-xl border border-gray-alpha-400
bg-background-100`; 40px header (`h-10 px-4 gap-3 border-b`); three 10px
circular dots with 6px gap in `gray-alpha-400`; title in `font-mono text-xs`
`gray-900`. Body for terminals: `bg-black p-2` (8px padding).

### Key component inventory (upstream → Jaspr)

| Upstream component | Jaspr mechanism | Spike implementation |
|---|---|---|
| Root layout, navbar, footer | `PageLayoutBase` (home) / jaspr_content `DocsLayout` + custom header/sidebar | `lib/layouts/home_layout.dart`, `lib/components/site_header.dart`, `site_footer.dart` |
| Theme tokens, light/dark | `ContentTheme` + CSS custom properties; `ThemeToggle` client component | `lib/theme/site_theme.dart`, `lib/components/site_styles.dart`, jaspr_content `ThemeToggle` |
| Homepage hero/sections/cards | Server component under `layout: home` invoked from Markdown as `<HomePage />` | `lib/components/home_page.dart`, `content/index.md` |
| Docs page (`#nd-page`, sidebar, TOC) | `DocsLayout(header:, sidebar: Sidebar(groups:))`, `HeadingAnchorsExtension`, `TableOfContentsExtension` | `lib/main.server.dart`; sidebar groups derived from real `docs/` H1s |
| Markdown pages | `MarkdownParser`, `MustacheTemplateEngine`, `FilesystemDataLoader`; custom `PageExtension` for `.md` link rewrite | `lib/main.server.dart`, `lib/components/link_rewrite_extension.dart` |
| Shared window chrome | CSS classes used by SSR components | `.window`, `.window-bar`, `.window-dots` in `site_styles.dart` |
| `LiveExample` / `LiveTerminal` | `@client` Jaspr component hydrating a `startBrowserProgram` canvas; props serialized into hydration markers | `lib/components/live_demo.dart`, `live_demo_host*.dart` |
| `Code` / syntax highlighting | plain `<pre><code>` in spike; jaspr_content `CodeBlock` (syntax_highlight_lite, dart grammar only) available | `lib/components/run_snippet.dart` (plain) |
| `Showcase` (tabs + source overlay) | server `ExamplesIndex` gallery; registry-driven routes; source is always shown on entry pages | `lib/components/examples_index.dart`, `example_embed.dart` |
| `Cards` / `Card` | CSS grid + anchor cards (`.example-grid`, `.example-card`) | `site_styles.dart`, `examples_index.dart` |
| `Gallery` / `Measures` | metric cards computed from `examples.json` + `docs/` counts | `home_page.dart` |
| FAQ/MCP/OG routes, page actions, search | not ported in spike | gaps; see MIGRATION.md |

## 2. Design tokens

### Typography

- **Sans**: Geist Sans (`geist/font/sans`); **Mono**: Geist Mono. Feature
  settings: `"rlig" 1, "calt" 0, "ss11" 1`. Spike falls back to a system
  stack because Geist fonts are not bundled; add `@font-face`/`web/fonts`
  in a real migration.
- **Docs prose** (geistdocs `shared-theme.css`):
  - h1 32px / 40px, tracking −1.28px, weight 450
  - h2 24px / 32px, tracking −0.96px, weight 450
  - h3 20px / 26px, tracking −0.4px, weight 450
  - h4 16px / 24px, tracking −0.32px, weight 450
  - h5/h6 14px / 20px, tracking −0.28px, weight 450
  - list padding-left 1.25rem, li padding-left 0.5rem
  - body text 16px/28px in the spike; muted text `gray-900`
- **Home**: h1 44–64px / 1 (−0.06em, 400); h2 40–56px / 1 (−0.06em, 450);
  statement 24px/32px (−0.04em, 450); metric numerals 64px (−0.06em, 450);
  mono code 13px, line-height 24–28px.

### Color tokens (geistdocs `--ds-*`, OKLCH)

| Token | Light | Dark |
|---|---|---|
| `--ds-background-100` | `oklch(1 0 0)` | `oklch(0 0 0)` |
| `--ds-background-200` | `oklch(0.984 0 0)` | `oklch(0.027 0 0)` |
| `--ds-gray-1000` | `oklch(0.205 0 0)` | `oklch(0.946 0 0)` |
| `--ds-gray-900` | `oklch(0.42 0 0)` | `oklch(0.706 0 0)` |
| `--ds-gray-700` | `oklch(0.65 0 0)` | `oklch(0.65 0 0)` |
| `--ds-gray-500` | `oklch(0.836 0 0)` | `oklch(0.39 0 0)` |
| `--ds-gray-alpha-100` | `oklch(0 0 0 / 0.05)` | `oklch(1 0 0 / 0.07)` |
| `--ds-gray-alpha-200` | `oklch(0 0 0 / 0.081)` | `oklch(1 0 0 / 0.09)` |
| `--ds-gray-alpha-300` | `oklch(0 0 0 / 0.1)` | `oklch(1 0 0 / 0.13)` |
| `--ds-gray-alpha-400` | `oklch(0 0 0 / 0.08)` | `oklch(1 0 0 / 0.14)` |
| `--ds-gray-alpha-500` | `oklch(0 0 0 / 0.21)` | `oklch(1 0 0 / 0.24)` |

- geistdocs switches dark values with `.dark, .dark-theme` classes; jaspr_content's `ThemeToggle` and the spike use `:root[data-theme="dark"]` (tokens below in the same light/dark pairs).
- Page background uses `background-200` (template override in
  `globals.css`); cards and windows use `background-100`; borders are 1px
  `gray-alpha-400`; text primary `gray-1000`, secondary `gray-900`.
- Terminal code surfaces are black (`#000` for live terminals, `#0a0a0a` for
  code blocks) with `#ededed` foreground and monospace type.
- Focus ring: `--ds-focus-ring` in geistdocs (blue utility ring); spike uses
  a 1px inset `gray-alpha-500` focus ring on canvases.

### Spacing, radius, misc

- 4px spacing base (Tailwind): gutter 24px (`px-6`), gap 20px (`gap-5`),
  card padding 20px (`p-5`), window header 40px (`h-10`), window padding 8px
  (`p-2`), section padding 96/128px, header 64px.
- Radius: cards/windows 12px (`rounded-xl`); command pills full radius
  (height 40px); theme toggle/small buttons 8px.
- Borders: 1px; no drop shadows in the content areas; soft radial light
  gradients behind lit sections.
- Breakpoints: 768px (header padding 40px), 1024px (sidebar shown),
  1280px (TOC shown), 1440/1448px frame width.

## 3. How the spike applies the design

- `lib/components/site_styles.dart` carries the extracted tokens as CSS
  variables (`--ds-*`, `--site-*`) and the layout/component CSS (header,
  homepage grids, window chrome, docs prose, sidebar/TOC overrides). It is
  injected once per page through `SiteHeader`'s `Document.head`.
- `lib/theme/site_theme.dart` configures jaspr_content's `ContentTheme` with
  the same background/primary/text values so `DocsLayout` and `Sidebar`
  built-in rules (like `.sidebar-barrier` and active link color) resolve to
  the right tokens.
- Docs structure uses jaspr_content's `DocsLayout` with our `SiteHeader` and
  `Sidebar`; CSS overrides set the sidebar to the upstream 300px, the header
  bar to 64px, content column to 820px, and TOC to 240px.
- `SiteHeader` and `SiteFooter` implement the navbar/footer with the same
  64px bar, 1448px frame, brand lockup, nav hit targets, and border rhythm.
- `HomePage` mirrors the upstream section order and grids; all numbers are
  read from the real repository (`examples.json` entries, 159 browser demos,
  36 published docs) instead of invented claims.
- `LiveDemo` and `SnippetView` render the upstream window chrome around real
  artisanal canvases / repository source.

### Deltas worth knowing (intentional for the spike)

- Geist Sans/Mono are not bundled; CSS lists them first and falls back to the
  system UI/mono stack.
- Upstream has search, mobile TOC sheet, page actions (copy/ask AI), a large
  footer directory, syntax-highlighted Shiki code blocks, WebGL/DOM terminals
  and `Showcase` tabs with a source overlay. The spike omits these; most are
  independent components that can be layered onto the same hooks
  (`Document.head`, `CustomComponent`, `PageLayoutBase`, `@client`).
- Upstream docs default to system/dark theme handling; the spike uses
  jaspr_content's `ThemeToggle` (localStorage + `prefers-color-scheme`),
  backed by the same token pairs.
- The spike intentionally adds a compact "Spike proofs" sidebar group so
  reviewers can reach Proof A–D from any docs page.
