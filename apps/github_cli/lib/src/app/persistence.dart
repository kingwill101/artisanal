export 'persistence_stub.dart'
    if (dart.library.io) 'persistence_io.dart'
    show GithubCliPersistence;

/// Persisted dashboard preferences (native only; no-op on web).
final class GithubCliSavedState {
  const GithubCliSavedState({
    this.themeIndex,
    this.repository,
    this.owner,
    this.savedSearches = const <String>[],
  });

  final int? themeIndex;
  final String? repository;
  final String? owner;
  final List<String> savedSearches;
}
