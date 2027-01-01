import 'package:jaspr_content/jaspr_content.dart';
import 'package:path/path.dart' as p;

/// Rewrites relative `.md` links between docs pages to their clean routes.
///
/// Docusaurus resolves markdown links like `../guides/tui.md` automatically.
/// jaspr_content leaves them as written, so the spike normalizes them at build
/// time using the source page path. Links to files outside `docs/` are left
/// untouched.
class LinkRewriteExtension implements PageExtension {
  const LinkRewriteExtension();

  @override
  Future<List<Node>> apply(Page page, List<Node> nodes) async {
    return [for (final node in nodes) _rewriteNode(page, node)];
  }

  Node _rewriteNode(Page page, Node node) {
    if (node is! ElementNode) return node;
    final attributes = <String, String>{...node.attributes};
    if (node.tag.toLowerCase() == 'a') {
      final href = attributes['href'];
      if (href != null) {
        final rewritten = rewriteHref(page.path, href);
        if (rewritten != null) attributes['href'] = rewritten;
      }
    }
    final children = node.children;
    return ElementNode(
      node.tag,
      attributes,
      children == null ? null : [for (final child in children) _rewriteNode(page, child)],
    );
  }

  /// Returns the rewritten href, or `null` when the link should be left as-is.
  static String? rewriteHref(String pagePath, String href) {
    if (href.isEmpty || href.startsWith('#') || href.startsWith('/')) return null;
    if (RegExp(r'^[a-zA-Z][a-zA-Z0-9+.-]*:').hasMatch(href)) return null;

    final hashIndex = href.indexOf('#');
    final pathPart = hashIndex == -1 ? href : href.substring(0, hashIndex);
    final fragment = hashIndex == -1 ? '' : href.substring(hashIndex);
    if (!pathPart.endsWith('.md')) return null;

    final resolved = p.posix.normalize(p.posix.join(p.posix.dirname(pagePath), pathPart));
    if (!resolved.startsWith('docs/')) return null;
    final rel = resolved.substring('docs/'.length);

    String route;
    if (rel == 'docs_index.md') {
      route = '/docs/docs_index';
    } else if (rel == 'index.md') {
      route = '/docs';
    } else if (rel.endsWith('/index.md')) {
      route = '/docs/${rel.substring(0, rel.length - '/index.md'.length)}';
    } else {
      route = '/docs/${rel.substring(0, rel.length - 3)}';
    }
    return '$route$fragment';
  }
}
