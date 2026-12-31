/// Server-side stand-ins for the hero tab keyboard helpers. The browser
/// implementation in `hero_demo_browser_dom_web.dart` reads the key event and
/// moves DOM focus.
String? heroTabNavigationKey(Object event) => null;

void focusHeroElement(String id) {}

Future<String> fetchDemoSource(String route) async => '';
