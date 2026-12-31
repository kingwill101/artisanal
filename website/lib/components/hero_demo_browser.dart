import 'dart:convert';

import 'package:jaspr/jaspr.dart';

import '../server/examples_registry.dart';
import '../server/live_demos.dart';
import '../server/repo_files.dart';
import 'hero_demo_browser_client.dart';
import 'hero_demo_browser_tab.dart';

/// Server-side entry point for the homepage tabbed live-demo browser.
///
/// Resolves the curated featured demos from `examples.json` and the generated
/// native-demo metadata at build time (including source paths and line counts),
/// then hands typed [HeroDemoTab] data to the [HeroDemoBrowserClient] island.
/// Jaspr pre-renders the island during the static build, so the window chrome,
/// tablist, first source label, and host markup are present in the HTML.
class HeroDemoBrowser extends StatelessComponent {
  const HeroDemoBrowser({this.height = heroDemoBrowserHeight, super.key});

  /// Stage height in CSS pixels; the hero default is taller than docs embeds.
  final int height;

  @override
  Component build(BuildContext context) {
    return HeroDemoBrowserClient(
      tabs: _resolveFeaturedTabs(),
      height: height,
    );
  }
}

class _CuratedDemo {
  const _CuratedDemo(this.entryId, this.label, this.fallbacks);

  final String entryId;
  final String label;
  final List<String> fallbacks;
}

/// Featured lineup: dashboard, globe, maze, fluid sim, assistant, logs. The first
/// available id (verified in both the registry and the native-demo metadata) is
/// used, so a missing demo falls back to a nearest neighbour.
const List<_CuratedDemo> _curatedDemos = [
  _CuratedDemo('dashboard', 'Dashboard', ['uv_tui_demo']),
  _CuratedDemo('earth', 'Earth', ['globe']),
  _CuratedDemo('maze', 'Maze', ['shooter']),
  _CuratedDemo('fluid', 'Fluid', ['fireworks', 'koi']),
  _CuratedDemo('assistant', 'Assistant', ['agent_chat']),
  _CuratedDemo('logs', 'Logs', ['events']),
];

/// Curated instruction lines; fallback tabs use the registry tagline.
const Map<String, String> _captionsByDemoId = {
  'dashboard': 'Press Space to pause or resume the dashboard.',
  'assistant': 'Press 1, 2 or 3 for a suggestion, or type a question and press Enter.',
  'maze': 'Walk with W and S, turn with A and D, and press M for the map.',
  'uv_tui_demo': 'Click it, then press [ or ] to flip telemetry pages; ? shows all shortcuts.',
  'earth': 'Click it, then turn the globe with the arrow keys; space toggles auto-rotation.',
  'fluid': 'Click it, then drag to stir the dye; space pauses and f cycles the field.',
  'logs': 'Click it, then press / to filter; space pauses ingestion and f toggles follow.',
  'finder': 'Click it, then type to filter commands; arrows move and enter runs.',
  'agent_chat': 'Click it, then press enter to send; y approves a pending tool call.',
};

List<HeroDemoTab> _resolveFeaturedTabs() {
  final registry = ExamplesRegistry.load();
  final demoIds = liveDemoMetaIndex().keys.toSet();
  final tabs = <HeroDemoTab>[];
  for (final curated in _curatedDemos) {
    final candidates = [curated.entryId, ...curated.fallbacks];
    ExampleEntry? selected;
    String? selectedId;
    for (final id in candidates) {
      if (!demoIds.contains(id)) continue;
      final entry = _findEntry(registry, id);
      if (entry == null) continue;
      selected = entry;
      selectedId = id;
      break;
    }
    if (selected == null || selectedId == null) {
      throw StateError(
        'HeroDemoBrowser: none of ${candidates.join(', ')} exist in examples.json and the native-demo metadata.',
      );
    }
    final sourcePath = selected.entrySource ?? selected.source;
    tabs.add(
      HeroDemoTab(
        demoId: selectedId,
        label: selectedId == curated.entryId ? curated.label : selected.title,
        title: selected.title,
        caption: _captionsByDemoId[selectedId] ?? selected.tagline,
        sourcePath: sourcePath,
        lineCount: _countLines(sourcePath),
        sourceHref: registry.routeFor(selected),
        frameTick: selected.frameTick,
        mouse: selected.mouse,
      ),
    );
  }
  if (tabs.length < 5) {
    throw StateError('HeroDemoBrowser: expected at least 5 featured demos, resolved ${tabs.length}.');
  }
  return tabs;
}

ExampleEntry? _findEntry(ExamplesRegistry registry, String entryId) {
  for (final entry in registry.entries) {
    if (entry.browserSupported && entry.entryId == entryId) return entry;
  }
  return null;
}

int _countLines(String relativePath) {
  final text = readRepoText(relativePath);
  return const LineSplitter().convert(text).length;
}
