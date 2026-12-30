import '../client/json.dart';

final class GithubCommentItem {
  const GithubCommentItem({
    required this.author,
    required this.body,
    required this.url,
    required this.createdAt,
    this.avatarUrl = '',
    this.databaseId = 0,
    this.reactions = const <String, int>{},
    this.eventText,
  });

  final String author;
  final String body;
  final String url;
  final DateTime? createdAt;
  final String avatarUrl;

  /// REST database id (0 when unknown, e.g. fakes); needed for
  /// reaction toggle calls.
  final int databaseId;

  /// Reaction counts by content key (`+1`, `-1`, `heart`, ...).
  final Map<String, int> reactions;

  /// When non-null, this item is a timeline event (labelled,
  /// assigned, closed, ...) rendered as a muted event line instead
  /// of a comment card; [body] is unused then.
  final String? eventText;

  static GithubCommentItem fromJson(Map<String, Object?> json) {
    final author = ghMap(json['author']);
    final user = ghMap(json['user']);
    return GithubCommentItem(
      author: ghString(author['login'] ?? user['login'], fallback: 'unknown'),
      body: ghString(json['body']),
      url: ghString(json['html_url'] ?? json['url']),
      createdAt: ghDate(json['createdAt'] ?? json['created_at']),
      avatarUrl: ghString(
        author['avatarUrl'] ??
            author['avatar_url'] ??
            user['avatarUrl'] ??
            user['avatar_url'],
      ),
      databaseId: ghInt(json['id']),
      reactions: _reactionsFromJson(json['reactions']),
    );
  }
}

Map<String, int> _reactionsFromJson(Object? value) {
  final reactions = ghMap(value);
  return {
    for (final entry in reactions.entries)
      if (entry.key != 'url' &&
          entry.key != 'total_count' &&
          entry.value is num &&
          (entry.value as num) > 0)
        entry.key: (entry.value as num).toInt(),
  };
}
