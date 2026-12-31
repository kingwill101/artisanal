import 'dart:js_interop';
import 'package:web/web.dart' as web;

/// Returns the navigation key for a tab keydown event and prevents the
/// browser's default handling (scrolling / focus jump) for handled keys.
String? heroTabNavigationKey(Object event) {
  final keyEvent = event as web.KeyboardEvent;
  final key = keyEvent.key;
  if (key == 'ArrowLeft' || key == 'ArrowRight' || key == 'Home' || key == 'End') {
    keyEvent.preventDefault();
    return key;
  }
  return null;
}

void focusHeroElement(String id) {
  final element = web.document.getElementById(id);
  (element as web.HTMLElement?)?.focus();
}

/// Read the source that the canonical example page renders. Only use text.
Future<String> fetchDemoSource(String route) async {
  try {
    final response = await web.window.fetch(route.toJS).toDart;
    if (response.ok) {
      final html = await response.text().toDart;
      final doc = web.DOMParser().parseFromString(html, 'text/html');
      final source = doc.querySelector('.demo-source code')?.textContent;
      if (source != null) return source;
    }
  } catch (_) {
    // Keep the link to the full page available if the fetch fails.
  }
  return '// Source unavailable. Open the example page to try again.';
}
