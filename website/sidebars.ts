import type { SidebarsConfig } from '@docusaurus/plugin-content-docs';

const sidebars: SidebarsConfig = {
  docsSidebar: [
    {
      type: 'category',
      label: 'Getting Started',
      collapsed: false,
      items: [
        { type: 'doc', id: 'docs_index', label: 'Start here' },
      ],
    },
    {
      type: 'category',
      label: 'Concepts',
      items: [
        { type: 'doc', id: 'concepts/index', label: 'Concepts overview' },
        {
          type: 'doc',
          id: 'concepts/architecture',
          label: 'How it fits together',
        },
        {
          type: 'doc',
          id: 'concepts/renderer',
          label: 'Choose where output goes',
        },
        {
          type: 'doc',
          id: 'concepts/widget_layout',
          label: 'Predictable widget layout',
        },
      ],
    },
    {
      type: 'category',
      label: 'Behaviors',
      items: [
        { type: 'doc', id: 'behaviors/index', label: 'Behaviors overview' },
        { type: 'doc', id: 'behaviors/animation', label: 'Add animation' },
        {
          type: 'doc',
          id: 'behaviors/colorprofile',
          label: 'Adapt terminal colors',
        },
        {
          type: 'doc',
          id: 'behaviors/inline_tui',
          label: 'Share the terminal screen',
        },
        {
          type: 'doc',
          id: 'behaviors/replay',
          label: 'Replay and trace sessions',
        },
      ],
    },
    {
      type: 'category',
      label: 'Components',
      items: [
        { type: 'doc', id: 'components/console', label: 'Print and prompt' },
        {
          type: 'doc',
          id: 'components/args',
          label: 'Commands and arguments',
        },
        {
          type: 'doc',
          id: 'components/terminal',
          label: 'Work with the terminal',
        },
        {
          type: 'doc',
          id: 'components/style',
          label: 'Style terminal output',
        },
        { type: 'doc', id: 'components/layout', label: 'Arrange content' },
        {
          type: 'doc',
          id: 'components/bubbles',
          label: 'Add interactive components',
        },
        {
          type: 'doc',
          id: 'components/io_components',
          label: 'Use console components',
        },
        { type: 'doc', id: 'components/uv', label: 'Draw with Ultraviolet' },
        {
          type: 'doc',
          id: 'components/terminal_graphics',
          label: 'Show terminal images',
        },
        {
          type: 'doc',
          id: 'components/markdown',
          label: 'Render Markdown',
        },
        { type: 'doc', id: 'components/charting', label: 'Draw charts' },
        {
          type: 'category',
          label: 'Editor core',
          collapsed: true,
          items: [
            {
              type: 'doc',
              id: 'components/editors/index',
              label: 'Editor core overview',
            },
            {
              type: 'doc',
              id: 'components/editors/fundamentals',
              label: 'Fundamentals',
            },
            {
              type: 'doc',
              id: 'components/editors/editing',
              label: 'Editing and commands',
            },
            {
              type: 'doc',
              id: 'components/editors/presentation',
              label: 'Editor presentation',
            },
            {
              type: 'doc',
              id: 'components/editors/language-tooling',
              label: 'Language tooling',
            },
            {
              type: 'doc',
              id: 'components/editors/integration',
              label: 'Host integration',
            },
          ],
        },
      ],
    },
    {
      type: 'category',
      label: 'Guides',
      items: [
        { type: 'doc', id: 'guides/tui', label: 'Use the TEA runtime' },
        {
          type: 'doc',
          id: 'guides/widgets',
          label: 'Build with widgets',
        },
        { type: 'doc', id: 'guides/testing', label: 'Test widget apps' },
        {
          type: 'doc',
          id: 'guides/capture',
          label: 'Capture terminal snapshots',
        },
        {
          type: 'category',
          label: 'Try experimental APIs',
          collapsed: true,
          items: [
            {
              type: 'doc',
              id: 'guides/experimental/liquid',
              label: 'Build with Liquid',
            },
          ],
        },
      ],
    },
    {
      type: 'category',
      label: 'Reference',
      items: [
        {
          type: 'doc',
          id: 'reference/unicode',
          label: 'Measure terminal text',
        },
        {
          type: 'doc',
          id: 'reference/program_status',
          label: 'Program status (OSC 7501)',
        },
        {
          type: 'doc',
          id: 'reference/math_rendering_design',
          label: 'Terminal math rendering',
        },
        {
          type: 'doc',
          id: 'reference/diff_rebuild',
          label: 'Diff review rebuild',
        },
      ],
    },
    {
      type: 'category',
      label: 'Examples',
      items: [
        { type: 'doc', id: 'examples/index', label: 'Example gallery' },
        {
          type: 'category',
          label: 'Core runtime examples',
          collapsed: true,
          items: [
            { type: 'autogenerated', dirName: 'examples/core' },
            { type: 'autogenerated', dirName: 'examples/tui' },
          ],
        },
        {
          type: 'category',
          label: 'Widget examples',
          collapsed: true,
          items: [
            { type: 'autogenerated', dirName: 'examples/widgets' },
          ],
        },
      ],
    },
  ],
};

export default sidebars;
