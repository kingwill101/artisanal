import '../models/dashboard_data.dart';
import 'persistence.dart';

/// Web/stub persistence: preferences do not survive reloads.
abstract final class GithubCliPersistence {
  static bool enabled = true;

  static GithubCliSavedState? load() => null;

  static void save(GithubCliSavedState state) {}

  static Map<String, List<String>> loadKeybindings({String? path}) => const {};

  static GithubDashboardData? loadSnapshot({
    String? path,
    required String targetKey,
  }) => null;

  static void saveSnapshot(GithubDashboardData data, {String? path}) {}
}
