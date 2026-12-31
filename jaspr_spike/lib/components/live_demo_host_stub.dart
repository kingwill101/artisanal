/// Server-side stand-in for the browser demo host.
///
/// The server renders the same markup as the client component, but never
/// touches the DOM or starts a runtime.
abstract interface class DemoHandle {
  void stop();
}

DemoHandle? startLiveDemo({
  required String demoId,
  required String containerId,
  required bool frameTick,
  required bool mouse,
}) {
  return null;
}
