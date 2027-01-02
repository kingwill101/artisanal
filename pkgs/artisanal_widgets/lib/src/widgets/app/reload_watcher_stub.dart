import 'reload.dart';

final class ReloadFileWatcher {
  static Future<ReloadFileWatcher> watch({
    required ReloadController controller,
    required Iterable<String> roots,
    ReloadMode mode = ReloadMode.reload,
    Duration debounce = const Duration(milliseconds: 150),
    bool recursive = true,
    bool ignoreHidden = true,
    Iterable<String> extensions = const <String>[],
  }) async {
    throw UnsupportedError(
      'ReloadFileWatcher is not supported on this platform',
    );
  }

  ReloadFileWatcher._();

  ReloadController get controller => throw UnsupportedError('Not supported');

  ReloadMode get mode => throw UnsupportedError('Not supported');

  Duration get debounce => throw UnsupportedError('Not supported');

  bool get recursive => throw UnsupportedError('Not supported');

  bool get ignoreHidden => throw UnsupportedError('Not supported');

  List<String> get roots => throw UnsupportedError('Not supported');

  List<String> get pendingPaths => throw UnsupportedError('Not supported');

  Future<void> dispose() async {}
}
