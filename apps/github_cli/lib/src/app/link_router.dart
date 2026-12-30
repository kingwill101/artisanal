/// Classifies a markdown link URL for contextual in-app handling:
/// GitHub issue/PR/commit/file links open inside the app, everything
/// else falls back to the system browser.
sealed class GithubLinkDestination {
  const GithubLinkDestination();
}

final class GithubIssueLinkDestination extends GithubLinkDestination {
  const GithubIssueLinkDestination({
    required this.repository,
    required this.number,
    required this.isPullRequest,
  });

  final String repository;
  final int number;
  final bool isPullRequest;
}

final class GithubCommitLinkDestination extends GithubLinkDestination {
  const GithubCommitLinkDestination({
    required this.repository,
    required this.sha,
  });

  final String repository;
  final String sha;
}

final class GithubFileLinkDestination extends GithubLinkDestination {
  const GithubFileLinkDestination({
    required this.repository,
    required this.path,
    required this.isDirectory,
  });

  final String repository;
  final String path;
  final bool isDirectory;
}

final class GithubExternalLinkDestination extends GithubLinkDestination {
  const GithubExternalLinkDestination(this.url);

  final String url;
}

GithubLinkDestination resolveGithubLink(String rawUrl) {
  final url = rawUrl.trim();
  final uri = Uri.tryParse(url);
  if (uri == null ||
      (uri.scheme != 'https' && uri.scheme != 'http') ||
      uri.host != 'github.com') {
    return GithubExternalLinkDestination(url);
  }
  final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
  if (segments.length < 2) return GithubExternalLinkDestination(url);
  final repository = '${segments[0]}/${segments[1]}';
  if (segments.length >= 4) {
    final section = segments[2];
    if (section == 'issues' || section == 'pull') {
      final number = int.tryParse(segments[3]);
      if (number != null) {
        return GithubIssueLinkDestination(
          repository: repository,
          number: number,
          isPullRequest: section == 'pull',
        );
      }
    }
    if (section == 'commit') {
      return GithubCommitLinkDestination(
        repository: repository,
        sha: segments[3],
      );
    }
    if (section == 'blob' && segments.length >= 5) {
      return GithubFileLinkDestination(
        repository: repository,
        path: segments.sublist(4).join('/'),
        isDirectory: false,
      );
    }
    if (section == 'tree' && segments.length >= 5) {
      return GithubFileLinkDestination(
        repository: repository,
        path: segments.sublist(4).join('/'),
        isDirectory: true,
      );
    }
  }
  return GithubExternalLinkDestination(url);
}
