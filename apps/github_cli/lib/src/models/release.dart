import '../client/json.dart';

/// One repository release (REST `/releases` item).
final class GithubRelease {
  const GithubRelease({
    required this.tagName,
    this.name = '',
    this.publishedAt,
    this.isPrerelease = false,
    this.isDraft = false,
    this.htmlUrl = '',
  });

  final String tagName;
  final String name;
  final DateTime? publishedAt;
  final bool isPrerelease;
  final bool isDraft;
  final String htmlUrl;

  String get displayName => name.isNotEmpty ? name : tagName;

  static GithubRelease fromJson(Map<String, Object?> json) {
    return GithubRelease(
      tagName: ghString(json['tag_name']),
      name: ghString(json['name']),
      publishedAt: ghDate(json['published_at']),
      isPrerelease: json['prerelease'] == true,
      isDraft: json['draft'] == true,
      htmlUrl: ghString(json['html_url']),
    );
  }
}
