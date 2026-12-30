import 'persistence.dart';

/// Web/stub persistence: preferences do not survive reloads.
abstract final class GithubCliPersistence {
  static bool enabled = true;

  static GithubCliSavedState? load() => null;

  static void save(GithubCliSavedState state) {}

  static Map<String, List<String>> loadKeybindings({String? path}) => const {};
}
