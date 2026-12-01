/// Abstraction for starting/watching the local Node host.
///
/// The concrete process launcher lives in the counter app; SyncController in
/// this package only needs these members.
abstract class HostProcess {
  int get port;

  String get localBaseUrl;

  bool get isDesktopHostMachine;

  String? get lastError;

  String? get lastServerDir;

  String? get lastNodePath;

  Future<bool> ensureRunning();

  void stopWatchdog();
}
