import '../client/json.dart';
import 'display_item.dart';

/// One GitHub notifications inbox thread (REST `/notifications` item).
final class GithubNotificationItem {
  const GithubNotificationItem({
    required this.id,
    required this.repository,
    required this.reason,
    required this.unread,
    required this.updatedAt,
    required this.subjectTitle,
    required this.subjectType,
    this.subjectNumber,
    this.subjectUrl = '',
  });

  /// Thread id used by the read/done endpoints.
  final String id;
  final String repository;
  final String reason;
  final bool unread;
  final DateTime? updatedAt;
  final String subjectTitle;

  /// REST subject type: `Issue`, `PullRequest`, `Release`, …
  final String subjectType;
  final int? subjectNumber;

  /// API subject URL converted to a web URL when possible.
  final String subjectUrl;

  static GithubNotificationItem fromJson(Map<String, Object?> json) {
    final subject = ghMap(json['subject']);
    final subjectApiUrl = ghString(subject['url']);
    return GithubNotificationItem(
      id: ghString(json['id']),
      repository: ghString(ghMap(json['repository'])['full_name']),
      reason: ghString(json['reason'], fallback: 'subscribed'),
      unread: json['unread'] == true,
      updatedAt: ghDate(json['updated_at']),
      subjectTitle: ghString(subject['title']),
      subjectType: ghString(subject['type']),
      subjectNumber: _subjectNumber(subjectApiUrl),
      subjectUrl: _webUrl(subjectApiUrl),
    );
  }

  static int? _subjectNumber(String apiUrl) {
    final match = RegExp(r'/(?:issues|pull)/(\d+)$').firstMatch(apiUrl);
    if (match == null) return null;
    return int.tryParse(match.group(1)!);
  }

  static String _webUrl(String apiUrl) {
    return apiUrl.replaceFirst(
      'https://api.github.com/repos/',
      'https://github.com/',
    );
  }

  /// Maps issue/PR notifications onto the shared queue/detail machinery.
  /// Returns null for subjects the dashboard cannot open (releases,
  /// commits, …); those still count toward the unread total.
  GithubDisplayItem? toDisplayItem() {
    final number = subjectNumber;
    if (number == null) return null;
    final GithubDisplayTarget target;
    final String kind;
    if (subjectType == 'PullRequest') {
      target = GithubDisplayTarget.pullRequest;
      kind = 'pr';
    } else if (subjectType == 'Issue') {
      target = GithubDisplayTarget.issue;
      kind = 'issue';
    } else {
      return null;
    }
    return GithubDisplayItem(
      target: target,
      kind: kind,
      number: number,
      title: subjectTitle,
      body: subjectTitle,
      url: subjectUrl,
      repository: repository,
      author: '',
      status: reason,
      updatedAt: updatedAt,
      footer: '$subjectType · $reason',
      commentCount: 0,
      unread: unread,
      notificationId: id,
    );
  }
}
