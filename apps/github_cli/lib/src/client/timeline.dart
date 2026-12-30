import '../models/comment.dart';
import 'json.dart';

/// GraphQL timeline query shared by the CLI and HTTP clients.
///
/// Fetches conversation items in timeline order: comments (with
/// reaction groups) interleaved with label/assign/close/reopen/
/// cross-reference/milestone events, which surface as
/// [GithubCommentItem.eventText] rows. Unknown event types are
/// skipped. `$cursor` is nullable for first-page queries.
const githubTimelineQuery = '''
query(\$owner: String!, \$name: String!, \$number: Int!, \$cursor: String) {
  repository(owner: \$owner, name: \$name) {
    issueOrPullRequest: issue(number: \$number) {
      timelineItems(first: 100, after: \$cursor) {
        pageInfo { hasNextPage endCursor }
        nodes {
          __typename
          ... on IssueComment {
            createdAt
            databaseId
            body
            url
            author { login avatarUrl }
            reactionGroups { content reactors { totalCount } }
          }
          ... on LabeledEvent {
            createdAt
            actor { login }
            label { name }
          }
          ... on UnlabeledEvent {
            createdAt
            actor { login }
            label { name }
          }
          ... on AssignedEvent {
            createdAt
            actor { login }
            assignee {
              ... on User { login }
              ... on Bot { login }
            }
          }
          ... on UnassignedEvent {
            createdAt
            actor { login }
            assignee {
              ... on User { login }
              ... on Bot { login }
            }
          }
          ... on ClosedEvent {
            createdAt
            actor { login }
            stateReason
          }
          ... on ReopenedEvent {
            createdAt
            actor { login }
          }
          ... on CrossReferencedEvent {
            createdAt
            actor { login }
            source {
              __typename
              ... on Issue { number title }
              ... on PullRequest { number title }
            }
          }
          ... on ReferencedEvent {
            createdAt
            actor { login }
            commit { message }
          }
          ... on MilestonedEvent {
            createdAt
            actor { login }
            milestoneTitle
          }
          ... on DemilestonedEvent {
            createdAt
            actor { login }
            milestoneTitle
          }
          ... on LockedEvent {
            createdAt
            actor { login }
          }
          ... on UnlockedEvent {
            createdAt
            actor { login }
          }
        }
      }
    }
  }
}''';

const _prTimelineQuery = '''
query(\$owner: String!, \$name: String!, \$number: Int!, \$cursor: String) {
  repository(owner: \$owner, name: \$name) {
    pullRequest(number: \$number) {
      timelineItems(first: 100, after: \$cursor) {
        pageInfo { hasNextPage endCursor }
        nodes {
          __typename
          ... on IssueComment {
            createdAt
            databaseId
            body
            url
            author { login avatarUrl }
            reactionGroups { content reactors { totalCount } }
          }
          ... on LabeledEvent {
            createdAt
            actor { login }
            label { name }
          }
          ... on UnlabeledEvent {
            createdAt
            actor { login }
            label { name }
          }
          ... on AssignedEvent {
            createdAt
            actor { login }
            assignee {
              ... on User { login }
              ... on Bot { login }
            }
          }
          ... on UnassignedEvent {
            createdAt
            actor { login }
            assignee {
              ... on User { login }
              ... on Bot { login }
            }
          }
          ... on ClosedEvent {
            createdAt
            actor { login }
            stateReason
          }
          ... on ReopenedEvent {
            createdAt
            actor { login }
          }
          ... on CrossReferencedEvent {
            createdAt
            actor { login }
            source {
              __typename
              ... on Issue { number title }
              ... on PullRequest { number title }
            }
          }
          ... on ReferencedEvent {
            createdAt
            actor { login }
            commit { message }
          }
          ... on MilestonedEvent {
            createdAt
            actor { login }
            milestoneTitle
          }
          ... on DemilestonedEvent {
            createdAt
            actor { login }
            milestoneTitle
          }
          ... on LockedEvent {
            createdAt
            actor { login }
          }
          ... on UnlockedEvent {
            createdAt
            actor { login }
          }
        }
      }
    }
  }
}''';

/// The timeline query for an issue or PR conversation.
String githubTimelineQueryFor({required bool isPullRequest}) =>
    isPullRequest ? _prTimelineQuery : githubTimelineQuery;

/// Parses one GraphQL timeline response page [data] (the decoded
/// `data` object) into ordered comment/event items.
List<GithubCommentItem> parseGithubTimelinePage(
  Map<String, Object?> data, {
  required bool isPullRequest,
}) {
  final repository = ghMap(data['repository']);
  final subject = ghMap(
    repository[isPullRequest ? 'pullRequest' : 'issueOrPullRequest'],
  );
  final timeline = ghMap(subject['timelineItems']);
  final items = <GithubCommentItem>[];
  for (final raw in ghList(timeline['nodes'])) {
    final node = ghMap(raw);
    final item = _timelineNode(node, isPullRequest: isPullRequest);
    if (item != null) items.add(item);
  }
  return items;
}

/// Extracts `(hasNextPage, endCursor)` from a timeline response.
({bool hasNextPage, String? endCursor}) githubTimelinePageInfo(
  Map<String, Object?> data, {
  required bool isPullRequest,
}) {
  final repository = ghMap(data['repository']);
  final subject = ghMap(
    repository[isPullRequest ? 'pullRequest' : 'issueOrPullRequest'],
  );
  final pageInfo = ghMap(ghMap(subject['timelineItems'])['pageInfo']);
  final cursor = ghString(pageInfo['endCursor']);
  return (
    hasNextPage: pageInfo['hasNextPage'] == true,
    endCursor: cursor.isEmpty ? null : cursor,
  );
}

GithubCommentItem? _timelineNode(
  Map<String, Object?> node, {
  required bool isPullRequest,
}) {
  final type = ghString(node['__typename']);
  final actor = ghString(ghMap(node['actor'])['login'], fallback: 'someone');
  final createdAt = ghDate(node['createdAt']);
  final kindWord = isPullRequest ? 'pull request' : 'issue';

  GithubCommentItem event(String text) => GithubCommentItem(
    author: actor,
    body: '',
    url: '',
    createdAt: createdAt,
    eventText: text,
  );

  switch (type) {
    case 'IssueComment':
    case 'PullRequestReviewComment':
      final author = ghMap(node['author']);
      return GithubCommentItem(
        author: ghString(author['login'], fallback: 'unknown'),
        body: ghString(node['body']),
        url: ghString(node['url']),
        createdAt: createdAt,
        avatarUrl: ghString(author['avatarUrl']),
        databaseId: ghInt(node['databaseId']),
        reactions: _reactionGroups(node['reactionGroups']),
      );
    case 'LabeledEvent':
      return event('$actor labelled ${ghString(ghMap(node['label'])['name'])}');
    case 'UnlabeledEvent':
      return event(
        '$actor unlabelled ${ghString(ghMap(node['label'])['name'])}',
      );
    case 'AssignedEvent':
      return event(
        '$actor assigned ${ghString(ghMap(node['assignee'])['login'])} '
        'to this $kindWord',
      );
    case 'UnassignedEvent':
      return event(
        '$actor unassigned ${ghString(ghMap(node['assignee'])['login'])} '
        'from this $kindWord',
      );
    case 'ClosedEvent':
      final reason = ghString(node['stateReason']).toUpperCase();
      return event(
        reason == 'COMPLETED' || reason.isEmpty
            ? '$actor closed this $kindWord'
            : '$actor closed this $kindWord as ${reason.toLowerCase().replaceAll('_', ' ')}',
      );
    case 'ReopenedEvent':
      return event('$actor reopened this $kindWord');
    case 'CrossReferencedEvent':
      final source = ghMap(node['source']);
      final number = ghInt(source['number']);
      final title = _truncate(ghString(source['title']), 60);
      return event(
        number > 0
            ? '$actor referenced this in #$number $title'
            : '$actor referenced this in another issue or PR',
      );
    case 'ReferencedEvent':
      final message = _truncate(
        ghString(ghMap(node['commit'])['message']).split('\n').first,
        60,
      );
      return event(
        message.isEmpty
            ? '$actor referenced this in a commit'
            : '$actor referenced a commit: $message',
      );
    case 'MilestonedEvent':
      return event(
        '$actor added this to the ${ghString(node['milestoneTitle'])} milestone',
      );
    case 'DemilestonedEvent':
      return event(
        '$actor removed this from the ${ghString(node['milestoneTitle'])} milestone',
      );
    case 'LockedEvent':
      return event('$actor locked this conversation');
    case 'UnlockedEvent':
      return event('$actor unlocked this conversation');
    default:
      return null;
  }
}

String _truncate(String text, int max) =>
    text.length <= max ? text : '${text.substring(0, max - 1)}…';

Map<String, int> _reactionGroups(Object? reactionGroups) {
  const contentKeys = {
    'THUMBS_UP': '+1',
    'THUMBS_DOWN': '-1',
    'LAUGH': 'laugh',
    'HOORAY': 'hooray',
    'CONFUSED': 'confused',
    'HEART': 'heart',
    'ROCKET': 'rocket',
    'EYES': 'eyes',
  };
  final result = <String, int>{};
  for (final raw in ghList(reactionGroups)) {
    final group = ghMap(raw);
    final key = contentKeys[ghString(group['content']).toUpperCase()];
    final count = ghInt(ghMap(group['reactors'])['totalCount']);
    if (key != null && count > 0) result[key] = count;
  }
  return result;
}
