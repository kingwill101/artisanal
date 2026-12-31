import React from 'react';
import ComponentCreator from '@docusaurus/ComponentCreator';

export default [
  {
    path: '/search',
    component: ComponentCreator('/search', '822'),
    exact: true
  },
  {
    path: '/docs',
    component: ComponentCreator('/docs', 'e2c'),
    routes: [
      {
        path: '/docs',
        component: ComponentCreator('/docs', '036'),
        routes: [
          {
            path: '/docs',
            component: ComponentCreator('/docs', '5cf'),
            routes: [
              {
                path: '/docs/behaviors/',
                component: ComponentCreator('/docs/behaviors/', '0ec'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/behaviors/animation',
                component: ComponentCreator('/docs/behaviors/animation', 'de7'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/behaviors/colorprofile',
                component: ComponentCreator('/docs/behaviors/colorprofile', '0f7'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/behaviors/inline_tui',
                component: ComponentCreator('/docs/behaviors/inline_tui', '1a4'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/behaviors/replay',
                component: ComponentCreator('/docs/behaviors/replay', '341'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/components/args',
                component: ComponentCreator('/docs/components/args', 'd21'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/components/bubbles',
                component: ComponentCreator('/docs/components/bubbles', '9d1'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/components/charting',
                component: ComponentCreator('/docs/components/charting', '4a2'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/components/console',
                component: ComponentCreator('/docs/components/console', '8b4'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/components/editors/',
                component: ComponentCreator('/docs/components/editors/', '67d'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/components/editors/editing',
                component: ComponentCreator('/docs/components/editors/editing', '3e5'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/components/editors/fundamentals',
                component: ComponentCreator('/docs/components/editors/fundamentals', 'c92'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/components/editors/integration',
                component: ComponentCreator('/docs/components/editors/integration', '26b'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/components/editors/language-tooling',
                component: ComponentCreator('/docs/components/editors/language-tooling', 'e9a'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/components/editors/presentation',
                component: ComponentCreator('/docs/components/editors/presentation', '648'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/components/io_components',
                component: ComponentCreator('/docs/components/io_components', '7ef'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/components/layout',
                component: ComponentCreator('/docs/components/layout', '4c4'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/components/markdown',
                component: ComponentCreator('/docs/components/markdown', 'b1e'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/components/style',
                component: ComponentCreator('/docs/components/style', '499'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/components/terminal',
                component: ComponentCreator('/docs/components/terminal', '060'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/components/terminal_graphics',
                component: ComponentCreator('/docs/components/terminal_graphics', '65d'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/components/uv',
                component: ComponentCreator('/docs/components/uv', 'cf3'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/concepts/',
                component: ComponentCreator('/docs/concepts/', 'f0e'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/concepts/architecture',
                component: ComponentCreator('/docs/concepts/architecture', '099'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/concepts/renderer',
                component: ComponentCreator('/docs/concepts/renderer', '53a'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/concepts/widget_layout',
                component: ComponentCreator('/docs/concepts/widget_layout', 'e8d'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/docs_index',
                component: ComponentCreator('/docs/docs_index', '89e'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/',
                component: ComponentCreator('/docs/examples/', '2ee'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/core/charting-demo',
                component: ComponentCreator('/docs/examples/core/charting-demo', 'd1f'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/core/compositor-image-demo',
                component: ComponentCreator('/docs/examples/core/compositor-image-demo', '57a'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/core/counter',
                component: ComponentCreator('/docs/examples/core/counter', '6eb'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/core/devtools-demo',
                component: ComponentCreator('/docs/examples/core/devtools-demo', '5c8'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/core/editor-core-demo',
                component: ComponentCreator('/docs/examples/core/editor-core-demo', '839'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/core/fluent-style-example',
                component: ComponentCreator('/docs/examples/core/fluent-style-example', 'f58'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/core/inline-animation-demo',
                component: ComponentCreator('/docs/examples/core/inline-animation-demo', '9c4'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/core/kitty-image-demo',
                component: ComponentCreator('/docs/examples/core/kitty-image-demo', 'cad'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/core/lipgloss-console-tags',
                component: ComponentCreator('/docs/examples/core/lipgloss-console-tags', '8c1'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/core/lipgloss-layout',
                component: ComponentCreator('/docs/examples/core/lipgloss-layout', '421'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/core/lipgloss-list',
                component: ComponentCreator('/docs/examples/core/lipgloss-list', '926'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/core/lipgloss-table',
                component: ComponentCreator('/docs/examples/core/lipgloss-table', 'd2e'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/core/lipgloss-tree',
                component: ComponentCreator('/docs/examples/core/lipgloss-tree', '40e'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/core/markdown-showcase',
                component: ComponentCreator('/docs/examples/core/markdown-showcase', '248'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/core/multi-search-demo',
                component: ComponentCreator('/docs/examples/core/multi-search-demo', '3d5'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/core/render-recorder-demo',
                component: ComponentCreator('/docs/examples/core/render-recorder-demo', '9d2'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/core/scanner-demo',
                component: ComponentCreator('/docs/examples/core/scanner-demo', '38e'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/core/theme-integration-demo',
                component: ComponentCreator('/docs/examples/core/theme-integration-demo', 'e0d'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/core/uv-tui-demo',
                component: ComponentCreator('/docs/examples/core/uv-tui-demo', '027'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/agent',
                component: ComponentCreator('/docs/examples/tui/agent', 'aee'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/agent-chat',
                component: ComponentCreator('/docs/examples/tui/agent-chat', '166'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/agent-counter',
                component: ComponentCreator('/docs/examples/tui/agent-counter', '240'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/altscreen-toggle',
                component: ComponentCreator('/docs/examples/tui/altscreen-toggle', '8d1'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/assistant',
                component: ComponentCreator('/docs/examples/tui/assistant', '675'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/autocomplete',
                component: ComponentCreator('/docs/examples/tui/autocomplete', 'c00'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/border_showcase',
                component: ComponentCreator('/docs/examples/tui/border_showcase', '554'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/bridge-host',
                component: ComponentCreator('/docs/examples/tui/bridge-host', 'b50'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/bridge-json',
                component: ComponentCreator('/docs/examples/tui/bridge-json', '4cf'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/browser-websocket',
                component: ComponentCreator('/docs/examples/tui/browser-websocket', '270'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/capability-probe',
                component: ComponentCreator('/docs/examples/tui/capability-probe', '588'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/cellbuffer',
                component: ComponentCreator('/docs/examples/tui/cellbuffer', 'af9'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/chat',
                component: ComponentCreator('/docs/examples/tui/chat', 'f4b'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/component-host',
                component: ComponentCreator('/docs/examples/tui/component-host', 'cec'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/components-host',
                component: ComponentCreator('/docs/examples/tui/components-host', 'e71'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/composable-views',
                component: ComponentCreator('/docs/examples/tui/composable-views', 'a3c'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/credit-card-form',
                component: ComponentCreator('/docs/examples/tui/credit-card-form', '033'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/dashboard',
                component: ComponentCreator('/docs/examples/tui/dashboard', 'f83'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/debounce',
                component: ComponentCreator('/docs/examples/tui/debounce', '8c7'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/deploy',
                component: ComponentCreator('/docs/examples/tui/deploy', '53b'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/disk',
                component: ComponentCreator('/docs/examples/tui/disk', '0e6'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/driven',
                component: ComponentCreator('/docs/examples/tui/driven', 'bb7'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/earth',
                component: ComponentCreator('/docs/examples/tui/earth', '712'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/ember-lite',
                component: ComponentCreator('/docs/examples/tui/ember-lite', '1b9'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/events',
                component: ComponentCreator('/docs/examples/tui/events', '5c7'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/evidence-logging',
                component: ComponentCreator('/docs/examples/tui/evidence-logging', 'e92'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/exec',
                component: ComponentCreator('/docs/examples/tui/exec', '1f5'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/eyes',
                component: ComponentCreator('/docs/examples/tui/eyes', '4b6'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/file-picker',
                component: ComponentCreator('/docs/examples/tui/file-picker', '9c0'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/finder',
                component: ComponentCreator('/docs/examples/tui/finder', '7ab'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/fireworks',
                component: ComponentCreator('/docs/examples/tui/fireworks', '63f'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/fluid',
                component: ComponentCreator('/docs/examples/tui/fluid', '493'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/focus-blur',
                component: ComponentCreator('/docs/examples/tui/focus-blur', '8bb'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/frame-dashboard',
                component: ComponentCreator('/docs/examples/tui/frame-dashboard', 'bda'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/frame-glide',
                component: ComponentCreator('/docs/examples/tui/frame-glide', 'd85'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/frame-view',
                component: ComponentCreator('/docs/examples/tui/frame-view', '173'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/fullscreen',
                component: ComponentCreator('/docs/examples/tui/fullscreen', 'e6d'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/game-room',
                component: ComponentCreator('/docs/examples/tui/game-room', 'df5'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/git-diff',
                component: ComponentCreator('/docs/examples/tui/git-diff', '340'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/glamour',
                component: ComponentCreator('/docs/examples/tui/glamour', '086'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/globe',
                component: ComponentCreator('/docs/examples/tui/globe', '12f'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/golden-demo',
                component: ComponentCreator('/docs/examples/tui/golden-demo', '894'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/graph',
                component: ComponentCreator('/docs/examples/tui/graph', 'b8c'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/harness_demo',
                component: ComponentCreator('/docs/examples/tui/harness_demo', '8ec'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/help',
                component: ComponentCreator('/docs/examples/tui/help', 'a9f'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/hot_reload_test',
                component: ComponentCreator('/docs/examples/tui/hot_reload_test', 'afd'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/http',
                component: ComponentCreator('/docs/examples/tui/http', 'f23'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/ink',
                component: ComponentCreator('/docs/examples/tui/ink', '92a'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/keymap-hub',
                component: ComponentCreator('/docs/examples/tui/keymap-hub', '016'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/kitchen-sink',
                component: ComponentCreator('/docs/examples/tui/kitchen-sink', '2f4'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/koi',
                component: ComponentCreator('/docs/examples/tui/koi', '24f'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/layout',
                component: ComponentCreator('/docs/examples/tui/layout', '75b'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/layout-breakpoints',
                component: ComponentCreator('/docs/examples/tui/layout-breakpoints', '565'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/layout-splits',
                component: ComponentCreator('/docs/examples/tui/layout-splits', 'c88'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/list-default',
                component: ComponentCreator('/docs/examples/tui/list-default', '128'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/list-fancy',
                component: ComponentCreator('/docs/examples/tui/list-fancy', '275'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/list-simple',
                component: ComponentCreator('/docs/examples/tui/list-simple', '92a'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/logs',
                component: ComponentCreator('/docs/examples/tui/logs', 'b03'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/macro-recorder',
                component: ComponentCreator('/docs/examples/tui/macro-recorder', 'd96'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/markdown',
                component: ComponentCreator('/docs/examples/tui/markdown', 'e90'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/metadata',
                component: ComponentCreator('/docs/examples/tui/metadata', '329'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/million',
                component: ComponentCreator('/docs/examples/tui/million', '60e'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/mouse',
                component: ComponentCreator('/docs/examples/tui/mouse', 'f85'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/package-manager',
                component: ComponentCreator('/docs/examples/tui/package-manager', 'f90'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/pager',
                component: ComponentCreator('/docs/examples/tui/pager', 'b42'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/paginator',
                component: ComponentCreator('/docs/examples/tui/paginator', 'ab5'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/pipe',
                component: ComponentCreator('/docs/examples/tui/pipe', 'd8c'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/prevent-quit',
                component: ComponentCreator('/docs/examples/tui/prevent-quit', '3f1'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/progress-animated',
                component: ComponentCreator('/docs/examples/tui/progress-animated', '37b'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/progress-download',
                component: ComponentCreator('/docs/examples/tui/progress-download', '823'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/progress-static',
                component: ComponentCreator('/docs/examples/tui/progress-static', '633'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/prompts',
                component: ComponentCreator('/docs/examples/tui/prompts', '10d'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/radar',
                component: ComponentCreator('/docs/examples/tui/radar', '26a'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/realtime',
                component: ComponentCreator('/docs/examples/tui/realtime', '33e'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/regions',
                component: ComponentCreator('/docs/examples/tui/regions', 'f52'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/result',
                component: ComponentCreator('/docs/examples/tui/result', '511'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/ridgeline',
                component: ComponentCreator('/docs/examples/tui/ridgeline', '46b'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/rollout',
                component: ComponentCreator('/docs/examples/tui/rollout', '410'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/runner',
                component: ComponentCreator('/docs/examples/tui/runner', '13a'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/selection',
                component: ComponentCreator('/docs/examples/tui/selection', '53f'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/send-msg',
                component: ComponentCreator('/docs/examples/tui/send-msg', 'd10'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/sequence',
                component: ComponentCreator('/docs/examples/tui/sequence', '612'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/set-window-title',
                component: ComponentCreator('/docs/examples/tui/set-window-title', '415'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/shader',
                component: ComponentCreator('/docs/examples/tui/shader', 'dc4'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/shooter',
                component: ComponentCreator('/docs/examples/tui/shooter', '0d9'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/simple',
                component: ComponentCreator('/docs/examples/tui/simple', 'cb0'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/socket-host',
                component: ComponentCreator('/docs/examples/tui/socket-host', 'd76'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/spinner',
                component: ComponentCreator('/docs/examples/tui/spinner', '008'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/spinners',
                component: ComponentCreator('/docs/examples/tui/spinners', 'f3d'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/split-editors',
                component: ComponentCreator('/docs/examples/tui/split-editors', '419'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/stopwatch',
                component: ComponentCreator('/docs/examples/tui/stopwatch', '9fb'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/suspend',
                component: ComponentCreator('/docs/examples/tui/suspend', '7d9'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/table',
                component: ComponentCreator('/docs/examples/tui/table', '4d5'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/table-resize',
                component: ComponentCreator('/docs/examples/tui/table-resize', 'c76'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/tabs',
                component: ComponentCreator('/docs/examples/tui/tabs', 'b65'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/textarea',
                component: ComponentCreator('/docs/examples/tui/textarea', 'd2e'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/textinput',
                component: ComponentCreator('/docs/examples/tui/textinput', '2ff'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/textinputs',
                component: ComponentCreator('/docs/examples/tui/textinputs', '6db'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/timer',
                component: ComponentCreator('/docs/examples/tui/timer', '35d'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/trace',
                component: ComponentCreator('/docs/examples/tui/trace', '3b9'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/tui-daemon-combo',
                component: ComponentCreator('/docs/examples/tui/tui-daemon-combo', '7be'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/unicode',
                component: ComponentCreator('/docs/examples/tui/unicode', 'f42'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/uv-effects',
                component: ComponentCreator('/docs/examples/tui/uv-effects', '849'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/uv-input',
                component: ComponentCreator('/docs/examples/tui/uv-input', 'd72'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/views',
                component: ComponentCreator('/docs/examples/tui/views', '030'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/window-size',
                component: ComponentCreator('/docs/examples/tui/window-size', '2bd'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/tui/zone',
                component: ComponentCreator('/docs/examples/tui/zone', 'c4a'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/action_chip',
                component: ComponentCreator('/docs/examples/widgets/action_chip', '723'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/animated_tint',
                component: ComponentCreator('/docs/examples/widgets/animated_tint', 'aa8'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/artisanal_app',
                component: ComponentCreator('/docs/examples/widgets/artisanal_app', '65f'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/ascii_text',
                component: ComponentCreator('/docs/examples/widgets/ascii_text', '290'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/badge_showcase',
                component: ComponentCreator('/docs/examples/widgets/badge_showcase', '2a0'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/block_focus',
                component: ComponentCreator('/docs/examples/widgets/block_focus', '177'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/builder',
                component: ComponentCreator('/docs/examples/widgets/builder', '7b9'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/buttons',
                component: ComponentCreator('/docs/examples/widgets/buttons', 'aa6'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/card_panel_frame',
                component: ComponentCreator('/docs/examples/widgets/card_panel_frame', '053'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/charting',
                component: ComponentCreator('/docs/examples/widgets/charting', '8b6'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/chip',
                component: ComponentCreator('/docs/examples/widgets/chip', '389'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/choice_chip',
                component: ComponentCreator('/docs/examples/widgets/choice_chip', '216'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/circular_progress_indicator',
                component: ComponentCreator('/docs/examples/widgets/circular_progress_indicator', '50d'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/clip_rect',
                component: ComponentCreator('/docs/examples/widgets/clip_rect', '9d7'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/code-editor',
                component: ComponentCreator('/docs/examples/widgets/code-editor', '6d8'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/colored_box',
                component: ComponentCreator('/docs/examples/widgets/colored_box', '1c1'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/command_palette',
                component: ComponentCreator('/docs/examples/widgets/command_palette', 'c99'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/container_align',
                component: ComponentCreator('/docs/examples/widgets/container_align', '434'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/data_table',
                component: ComponentCreator('/docs/examples/widgets/data_table', '9e9'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/dataviz',
                component: ComponentCreator('/docs/examples/widgets/dataviz', 'b0f'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/debug_console',
                component: ComponentCreator('/docs/examples/widgets/debug_console', '7be'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/debug_overlay',
                component: ComponentCreator('/docs/examples/widgets/debug_overlay', 'ad7'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/decision_card',
                component: ComponentCreator('/docs/examples/widgets/decision_card', 'fd4'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/decorated_box',
                component: ComponentCreator('/docs/examples/widgets/decorated_box', '635'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/decoration',
                component: ComponentCreator('/docs/examples/widgets/decoration', '7a9'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/drag',
                component: ComponentCreator('/docs/examples/widgets/drag', 'bac'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/dropdown_button',
                component: ComponentCreator('/docs/examples/widgets/dropdown_button', '9a1'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/editor-core-playground',
                component: ComponentCreator('/docs/examples/widgets/editor-core-playground', '5f9'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/error_recovery',
                component: ComponentCreator('/docs/examples/widgets/error_recovery', 'fc7'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/error_widget',
                component: ComponentCreator('/docs/examples/widgets/error_widget', 'f07'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/fade_modal_barrier',
                component: ComponentCreator('/docs/examples/widgets/fade_modal_barrier', '83a'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/file-picker',
                component: ComponentCreator('/docs/examples/widgets/file-picker', 'ded'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/filter_chip',
                component: ComponentCreator('/docs/examples/widgets/filter_chip', '659'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/flex_layout',
                component: ComponentCreator('/docs/examples/widgets/flex_layout', '795'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/focus',
                component: ComponentCreator('/docs/examples/widgets/focus', 'fbd'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/gesture',
                component: ComponentCreator('/docs/examples/widgets/gesture', '5c0'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/git-diff',
                component: ComponentCreator('/docs/examples/widgets/git-diff', '66d'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/help-view',
                component: ComponentCreator('/docs/examples/widgets/help-view', '1fe'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/history_panel',
                component: ComponentCreator('/docs/examples/widgets/history_panel', '8ff'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/hot_reload_test',
                component: ComponentCreator('/docs/examples/widgets/hot_reload_test', '429'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/hyperlink_text',
                component: ComponentCreator('/docs/examples/widgets/hyperlink_text', 'b04'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/image',
                component: ComponentCreator('/docs/examples/widgets/image', '7c9'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/image_probe',
                component: ComponentCreator('/docs/examples/widgets/image_probe', '17c'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/implicitly_animated',
                component: ComponentCreator('/docs/examples/widgets/implicitly_animated', 'abd'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/inherited-widget',
                component: ComponentCreator('/docs/examples/widgets/inherited-widget', '726'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/inline_build_monitor',
                component: ComponentCreator('/docs/examples/widgets/inline_build_monitor', '849'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/inline_status_dashboard',
                component: ComponentCreator('/docs/examples/widgets/inline_status_dashboard', '38d'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/input_chip',
                component: ComponentCreator('/docs/examples/widgets/input_chip', '24b'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/inputs',
                component: ComponentCreator('/docs/examples/widgets/inputs', 'aa3'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/layout',
                component: ComponentCreator('/docs/examples/widgets/layout', '3af'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/layout_builder',
                component: ComponentCreator('/docs/examples/widgets/layout_builder', '2dc'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/limited_box',
                component: ComponentCreator('/docs/examples/widgets/limited_box', '8a7'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/linear_progress_indicator',
                component: ComponentCreator('/docs/examples/widgets/linear_progress_indicator', '272'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/list_accordion',
                component: ComponentCreator('/docs/examples/widgets/list_accordion', '2fa'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/markdown_text',
                component: ComponentCreator('/docs/examples/widgets/markdown_text', 'aec'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/markdown-editor',
                component: ComponentCreator('/docs/examples/widgets/markdown-editor', '023'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/metric_display',
                component: ComponentCreator('/docs/examples/widgets/metric_display', 'a18'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/modal_drawer',
                component: ComponentCreator('/docs/examples/widgets/modal_drawer', 'a2f'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/navigator',
                component: ComponentCreator('/docs/examples/widgets/navigator', '324'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/opencode',
                component: ComponentCreator('/docs/examples/widgets/opencode', 'd15'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/overflow_box',
                component: ComponentCreator('/docs/examples/widgets/overflow_box', '7ff'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/overlay',
                component: ComponentCreator('/docs/examples/widgets/overlay', '151'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/popup_menu_button',
                component: ComponentCreator('/docs/examples/widgets/popup_menu_button', 'e06'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/progress_styles',
                component: ComponentCreator('/docs/examples/widgets/progress_styles', '751'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/progress-spinner',
                component: ComponentCreator('/docs/examples/widgets/progress-spinner', 'b59'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/range_slider',
                component: ComponentCreator('/docs/examples/widgets/range_slider', 'eaa'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/reload',
                component: ComponentCreator('/docs/examples/widgets/reload', '332'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/rich_text',
                component: ComponentCreator('/docs/examples/widgets/rich_text', '1a1'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/row_column',
                component: ComponentCreator('/docs/examples/widgets/row_column', '9e4'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/scroll',
                component: ComponentCreator('/docs/examples/widgets/scroll', 'ea9'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/scroll_area',
                component: ComponentCreator('/docs/examples/widgets/scroll_area', '76c'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/scrollbar',
                component: ComponentCreator('/docs/examples/widgets/scrollbar', 'df0'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/selection',
                component: ComponentCreator('/docs/examples/widgets/selection', 'fa0'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/slider',
                component: ComponentCreator('/docs/examples/widgets/slider', '6d7'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/sparkline_enhancements',
                component: ComponentCreator('/docs/examples/widgets/sparkline_enhancements', 'af1'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/splitview_sidebar',
                component: ComponentCreator('/docs/examples/widgets/splitview_sidebar', '278'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/stack',
                component: ComponentCreator('/docs/examples/widgets/stack', 'a7e'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/status_line',
                component: ComponentCreator('/docs/examples/widgets/status_line', '421'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/step_indicator',
                component: ComponentCreator('/docs/examples/widgets/step_indicator', '93b'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/tabs-nav',
                component: ComponentCreator('/docs/examples/widgets/tabs-nav', '0e6'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/text',
                component: ComponentCreator('/docs/examples/widgets/text', '405'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/text_style',
                component: ComponentCreator('/docs/examples/widgets/text_style', '011'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/text-area',
                component: ComponentCreator('/docs/examples/widgets/text-area', '339'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/text-editor',
                component: ComponentCreator('/docs/examples/widgets/text-editor', '302'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/text-field',
                component: ComponentCreator('/docs/examples/widgets/text-field', '4c1'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/theme',
                component: ComponentCreator('/docs/examples/widgets/theme', 'ea4'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/tint',
                component: ComponentCreator('/docs/examples/widgets/tint', '29f'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/tooltip_trace',
                component: ComponentCreator('/docs/examples/widgets/tooltip_trace', '93e'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/transform',
                component: ComponentCreator('/docs/examples/widgets/transform', '026'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/tree-view',
                component: ComponentCreator('/docs/examples/widgets/tree-view', 'd78'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/uv_effects',
                component: ComponentCreator('/docs/examples/widgets/uv_effects', 'f72'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/vertical_divider',
                component: ComponentCreator('/docs/examples/widgets/vertical_divider', 'fc1'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/widget_features',
                component: ComponentCreator('/docs/examples/widgets/widget_features', '302'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/widget-app',
                component: ComponentCreator('/docs/examples/widgets/widget-app', '0df'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/wizard',
                component: ComponentCreator('/docs/examples/widgets/wizard', '199'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/examples/widgets/wrap_divider',
                component: ComponentCreator('/docs/examples/widgets/wrap_divider', 'cf9'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/guides/capture',
                component: ComponentCreator('/docs/guides/capture', '398'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/guides/experimental/liquid',
                component: ComponentCreator('/docs/guides/experimental/liquid', 'f62'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/guides/testing',
                component: ComponentCreator('/docs/guides/testing', 'cc0'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/guides/tui',
                component: ComponentCreator('/docs/guides/tui', '699'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/guides/widgets',
                component: ComponentCreator('/docs/guides/widgets', 'd01'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/reference/diff_rebuild',
                component: ComponentCreator('/docs/reference/diff_rebuild', 'c30'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/reference/math_rendering_design',
                component: ComponentCreator('/docs/reference/math_rendering_design', 'f0c'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/reference/program_status',
                component: ComponentCreator('/docs/reference/program_status', 'ec1'),
                exact: true,
                sidebar: "docsSidebar"
              },
              {
                path: '/docs/reference/unicode',
                component: ComponentCreator('/docs/reference/unicode', '8ed'),
                exact: true,
                sidebar: "docsSidebar"
              }
            ]
          }
        ]
      }
    ]
  },
  {
    path: '/',
    component: ComponentCreator('/', 'e5f'),
    exact: true
  },
  {
    path: '*',
    component: ComponentCreator('*'),
  },
];
