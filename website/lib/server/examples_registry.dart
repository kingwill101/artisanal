import 'dart:convert';

import 'repo_files.dart';

/// One entry of the real `website/scripts/examples.json` registry.
class ExampleEntry {
  ExampleEntry({
    required this.slug,
    required this.title,
    required this.tagline,
    required this.category,
    required this.source,
    this.gif,
    this.run,
    this.order = 0,
    this.browserSupported = false,
    this.browserKind,
    this.entryId,
    this.entrySource,
    this.entrySymbol,
    this.modelFactory,
    this.port,
    this.answers,
    this.frameTick = false,
    this.mouse = false,
    this.browserHeight,
  });

  factory ExampleEntry.fromJson(Map<String, Object?> json) {
    final browser = (json['browser'] as Map<String, Object?>?) ?? const {};
    return ExampleEntry(
      slug: json['slug']! as String,
      title: json['title']! as String,
      tagline: json['tagline'] as String? ?? '',
      category: json['category'] as String? ?? '',
      source: json['source'] as String? ?? '',
      gif: json['gif'] as String?,
      run: json['run'] as String?,
      order: (json['order'] as num?)?.toInt() ?? 0,
      browserSupported: browser['supported'] == true,
      browserKind: browser['kind'] as String?,
      entryId: browser['entryId'] as String?,
      entrySource: browser['entrySource'] as String?,
      entrySymbol: browser['entrySymbol'] as String?,
      modelFactory: browser['modelFactory'] as String?,
      port: browser['port'] as String?,
      answers: (browser['answers'] as List?)?.cast<String>(),
      frameTick: browser['frameTick'] == true,
      mouse: browser['mouse'] == true,
      browserHeight: (browser['height'] as num?)?.toInt(),
    );
  }

  final String slug;
  final String title;
  final String tagline;
  final String category;
  final String source;
  final String? gif;
  final String? run;
  final int order;
  final bool browserSupported;
  final String? browserKind;
  final String? entryId;
  final String? entrySource;
  final String? entrySymbol;

  /// Named constructor or static factory for a TEA model.
  final String? modelFactory;

  /// Corresponding example in the TUI catalog, when present.
  final String? port;

  /// Script for a line-oriented program. Null selects live terminal input.
  final List<String>? answers;
  final bool frameTick;
  final bool mouse;

  /// Optional stage height override from `browser.height` in examples.json.
  final int? browserHeight;

  /// The source file shown on the example page. Browser entries may name a
  /// dedicated browser entry source (e.g. `counter_browser.dart`).
  String get displaySource => entrySource ?? source;

  /// Browser demo id resolved by the native live-demo registries; null when
  /// no live demo.
  String? get liveDemoId => browserSupported ? entryId : null;
}

class ExampleCategory {
  ExampleCategory({required this.id, required this.label, required this.description});

  final String id;
  final String label;
  final String description;
}

/// Parsed view of `website/scripts/examples.json`.
class ExamplesRegistry {
  ExamplesRegistry._(this.categories, this.entries);

  static ExamplesRegistry? _cache;

  static ExamplesRegistry load() {
    return _cache ??= _parse();
  }

  static ExamplesRegistry _parse() {
    final raw = jsonDecode(readRepoText('website/scripts/examples.json')) as Map<String, Object?>;
    final rawCategories = (raw['categories'] as Map<String, Object?>?) ?? const {};
    final categories = [
      for (final MapEntry(:key, :value) in rawCategories.entries)
        if (value is Map<String, Object?>)
          ExampleCategory(
            id: key,
            label: value['label'] as String? ?? key,
            description: value['description'] as String? ?? '',
          ),
    ];
    final entries = [
      for (final item in (raw['entries'] as List<Object?>? ?? const []))
        if (item is Map<String, Object?>) ExampleEntry.fromJson(item),
    ]..sort((a, b) => a.order.compareTo(b.order));
    return ExamplesRegistry._(categories, entries);
  }

  final List<ExampleCategory> categories;
  final List<ExampleEntry> entries;

  int get browserSupportedCount => entries.where((e) => e.browserSupported).length;

  int get gifCount => entries.where((e) => e.gif != null).length;

  ExampleEntry? bySlug(String slug) {
    for (final entry in entries) {
      if (entry.slug == slug) return entry;
    }
    return null;
  }

  ExampleEntry? byCategorySlug(String category, String slug) {
    for (final entry in entries) {
      if (entry.category == category && entry.slug == slug) return entry;
    }
    return null;
  }

  /// The route used for an entry, matching the existing Docusaurus site:
  /// `/docs/examples/<category>/<slug>` (category-qualified because 5 slugs
  /// repeat across categories in the registry).
  String routeFor(ExampleEntry entry) => '/docs/examples/${entry.category}/${entry.slug}';

  List<ExampleEntry> inCategory(String category) => entries.where((e) => e.category == category).toList();

  String categoryLabel(String id) {
    for (final category in categories) {
      if (category.id == id) return category.label;
    }
    return id;
  }

  /// Whether [entry] has a browser demo served by the native live-demo
  /// registries (159 of the 222 entries at the time of the migration).
  bool isBrowserEntry(ExampleEntry entry) => entry.browserSupported;
}
