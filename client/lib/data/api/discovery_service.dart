import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:multicast_dns/multicast_dns.dart';

import '../../domain/models/models.dart';

class DiscoveryService {
  static const serviceType = '_http._tcp.local';
  static const serviceNameHint = 'tillsync-host';
  static const defaultPort = 3000;

  Future<HostEndpoint?> discover({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    HostEndpoint? mdns;
    try {
      mdns = await _mdns(timeout: timeout);
      if (mdns != null && await _isReachable(mdns.baseUrl)) {
        return mdns;
      }
    } catch (_) {
      mdns = null;
    }

    for (final candidate in [
      HostEndpoint(host: '127.0.0.1', port: defaultPort),
      HostEndpoint(host: 'localhost', port: defaultPort),
    ]) {
      if (await _isReachable(candidate.baseUrl)) return candidate;
    }

    return mdns;
  }

  Future<HostEndpoint?> _mdns({required Duration timeout}) async {
    final client = MDnsClient(
      rawDatagramSocketFactory: (
        dynamic host,
        int port, {
        bool? reuseAddress,
        bool? reusePort,
        int? ttl,
      }) {
        return RawDatagramSocket.bind(
          host,
          port,
          reuseAddress: reuseAddress ?? true,
          reusePort: false,
          ttl: ttl ?? 1,
        );
      },
    );

    await client.start();
    try {
      final completer = Completer<HostEndpoint?>();
      late final StreamSubscription<PtrResourceRecord> sub;
      final timer = Timer(timeout, () {
        if (!completer.isCompleted) completer.complete(null);
      });

      sub = client
          .lookup<PtrResourceRecord>(ResourceRecordQuery.serverPointer(serviceType))
          .listen((ptr) async {
        if (!ptr.domainName.toLowerCase().contains(serviceNameHint)) return;
        await for (final srv in client.lookup<SrvResourceRecord>(
          ResourceRecordQuery.service(ptr.domainName),
        )) {
          await for (final ip in client.lookup<IPAddressResourceRecord>(
            ResourceRecordQuery.addressIPv4(srv.target),
          )) {
            if (!completer.isCompleted) {
              completer.complete(
                HostEndpoint(host: ip.address.address, port: srv.port),
              );
            }
            return;
          }
        }
      }, onError: (_) {
        if (!completer.isCompleted) completer.complete(null);
      });

      final result = await completer.future;
      await sub.cancel();
      timer.cancel();
      return result;
    } finally {
      client.stop();
    }
  }

  Future<bool> _isReachable(String baseUrl) async {
    try {
      final dio = Dio(
        BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 2),
          receiveTimeout: const Duration(seconds: 2),
        ),
      );
      final res = await dio.get<dynamic>('/api/health');
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  HostEndpoint parseManual(String input, {int defaultPort = DiscoveryService.defaultPort}) {
    var raw = input.trim();
    raw = raw.replaceFirst(RegExp(r'^https?://'), '');
    raw = raw.split('/').first;
    final parts = raw.split(':');
    if (parts.length == 2) {
      return HostEndpoint(host: parts[0], port: int.parse(parts[1]));
    }
    return HostEndpoint(host: raw, port: defaultPort);
  }
}
