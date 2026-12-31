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
