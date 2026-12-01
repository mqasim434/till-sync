import 'host_process.dart';

/// Host process stub for apps that must never start the Node host (waiter, KDS…).
class NoOpHostProcess implements HostProcess {
  @override
  int get port => 3000;

  @override
  String get localBaseUrl => 'http://127.0.0.1:$port';

  @override
  bool get isDesktopHostMachine => false;

  @override
  String? get lastError => null;

  @override
  String? get lastServerDir => null;

  @override
  String? get lastNodePath => null;

  @override
  Future<bool> ensureRunning() async => false;

  @override
  void stopWatchdog() {}
}
