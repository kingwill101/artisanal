import 'dart:convert';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import '../search/search_core.dart';

Future<List<SearchEntry>> fetchSearchIndex() async {
  final response = await web.window
      .fetch('/search-index.json'.toJS, web.RequestInit(cache: 'no-store'))
      .toDart;
  if (!response.ok) {
    throw Exception('Search index failed to load (${response.status})');
  }
  final text = (await response.text().toDart).toDart;
  final decoded = jsonDecode(text);
  final rawEntries = decoded is Map ? decoded['entries'] : null;
  if (rawEntries is! List) return const [];
  return [
    for (final item in rawEntries)
      if (item is Map) SearchEntry.fromJson(Map<String, Object?>.from(item)),
  ];
}

String readSearchQuery() {
  try {
    return Uri.parse(web.window.location.href).queryParameters['q'] ?? '';
  } catch (_) {
    return '';
  }
}
