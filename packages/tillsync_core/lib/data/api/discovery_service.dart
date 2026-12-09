import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:multicast_dns/multicast_dns.dart';

import '../../domain/models/models.dart';

class DiscoveryService {
  static const serviceType = '_http._tcp.local';
  static const serviceNameHint = 'tillsync-host';
  static const defaultPort = 3000;
  static const udpDiscoverPort = 41234;
  static const udpMagic = 'TILLSYNC_DISCOVER';

  /// Layered discovery: last IP → UDP broadcast → mDNS.
  /// When [expectedHostId] is set, only that host is accepted.
  Future<HostEndpoint?> discover({
    Duration timeout = const Duration(seconds: 5),
    String? lastBaseUrl,
    String? expectedHostId,
  }) async {
    if (lastBaseUrl != null && lastBaseUrl.isNotEmpty) {
      final fromLast = await _probeBaseUrl(lastBaseUrl, expectedHostId: expectedHostId);
      if (fromLast != null) return fromLast;
    }

    try {
      final udp = await _udpDiscover(timeout: timeout, expectedHostId: expectedHostId);
      if (udp != null) return udp;
    } catch (_) {}

    try {
      final mdns = await _mdns(timeout: timeout, expectedHostId: expectedHostId);
      if (mdns != null) return mdns;
    } catch (_) {}

    // Localhost only when we are not looking for a specific remote host id,
    // or when the local host matches that id.
    for (final candidate in [
      HostEndpoint(host: '127.0.0.1', port: defaultPort),
      HostEndpoint(host: 'localhost', port: defaultPort),
    ]) {
      final hit = await _probeEndpoint(candidate, expectedHostId: expectedHostId);
      if (hit != null) return hit;
    }

    return null;
  }

  /// Parse QR / manual input: `tillsync://pair?...` or legacy `ip:port` / `ip`.
  HostEndpoint parseManual(String input, {int defaultPort = DiscoveryService.defaultPort}) {
    final trimmed = input.trim();
    if (trimmed.toLowerCase().startsWith('tillsync://')) {
      final uri = Uri.parse(trimmed);
      final ip = uri.queryParameters['ip'] ?? uri.queryParameters['host'] ?? '';
      final portRaw = uri.queryParameters['port'];
      final port = int.tryParse(portRaw ?? '') ?? defaultPort;
      final hostId = uri.queryParameters['host_id'] ?? uri.queryParameters['hostId'];
      if (ip.isEmpty) {
        throw FormatException('Pairing QR missing ip');
      }
      return HostEndpoint(host: ip, port: port, hostId: hostId?.isEmpty == true ? null : hostId);
    }

    var raw = trimmed.replaceFirst(RegExp(r'^https?://'), '');
    raw = raw.split('/').first;
    final parts = raw.split(':');
    if (parts.length == 2) {
      return HostEndpoint(host: parts[0], port: int.parse(parts[1]));
    }
    return HostEndpoint(host: raw, port: defaultPort);
  }

  Future<HostHealth?> fetchHealth(String baseUrl) async {
    try {
      final dio = Dio(
        BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 2),
          receiveTimeout: const Duration(seconds: 2),
        ),
      );
      final res = await dio.get<Map<String, dynamic>>('/api/health');
      final data = res.data;
      if (res.statusCode != 200 || data == null) return null;
      return HostHealth.fromJson(data);
    } catch (_) {
      return null;
    }
  }

  Future<HostEndpoint?> _probeBaseUrl(String baseUrl, {String? expectedHostId}) async {
    final uri = Uri.tryParse(baseUrl);
    if (uri == null || uri.host.isEmpty) return null;
    final port = uri.hasPort ? uri.port : defaultPort;
    return _probeEndpoint(
      HostEndpoint(host: uri.host, port: port),
      expectedHostId: expectedHostId,
    );
  }

  Future<HostEndpoint?> _probeEndpoint(
    HostEndpoint endpoint, {
    String? expectedHostId,
  }) async {
    final health = await fetchHealth(endpoint.baseUrl);
    if (health == null || !health.ok) return null;
    if (expectedHostId != null &&
        expectedHostId.isNotEmpty &&
        health.hostId != null &&
        health.hostId != expectedHostId) {
      return null;
    }
    return HostEndpoint(
      host: endpoint.host,
      port: endpoint.port,
      hostId: health.hostId ?? endpoint.hostId,
    );
  }

  Future<HostEndpoint?> _udpDiscover({
    required Duration timeout,
    String? expectedHostId,
  }) async {
    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    socket.broadcastEnabled = true;
    final completer = Completer<HostEndpoint?>();
    final magic = utf8.encode(udpMagic);
    HostEndpoint? bestAny;

    late final StreamSubscription<RawSocketEvent> sub;
    final timer = Timer(timeout, () {
      if (!completer.isCompleted) {
        completer.complete(
          expectedHostId == null || expectedHostId.isEmpty ? bestAny : null,
        );
      }
    });

    // Android often rejects UDP broadcast/multicast (errno=1). Those surface as
    // socket stream errors — swallow so they don't become "Uncaught async error".
    sub = socket.listen(
      (event) {
        if (event != RawSocketEvent.read) return;
        final dg = socket.receive();
        if (dg == null) return;
        try {
          final map = jsonDecode(utf8.decode(dg.data));
          if (map is! Map) return;
          if (map['service'] != 'tillsync-host') return;
          final hostId = map['host_id']?.toString();
          final lanIp = map['lan_ip']?.toString();
          final port = (map['port'] as num?)?.toInt() ?? defaultPort;
          if (lanIp == null || lanIp.isEmpty) return;
          final endpoint = HostEndpoint(host: lanIp, port: port, hostId: hostId);
          if (expectedHostId != null &&
              expectedHostId.isNotEmpty &&
              hostId != null &&
              hostId != expectedHostId) {
            return;
          }
          if (expectedHostId != null &&
              expectedHostId.isNotEmpty &&
              hostId == expectedHostId) {
            if (!completer.isCompleted) completer.complete(endpoint);
            return;
          }
          bestAny ??= endpoint;
          if ((expectedHostId == null || expectedHostId.isEmpty) &&
              !completer.isCompleted) {
            completer.complete(endpoint);
          }
        } catch (_) {}
      },
      onError: (_) {},
      cancelOnError: false,
    );

    void sendTo(InternetAddress addr) {
      try {
        socket.send(magic, addr, udpDiscoverPort);
      } catch (_) {}
    }

    sendTo(InternetAddress('255.255.255.255'));
    // Common LAN broadcast guesses from local interfaces.
    try {
      for (final iface in await NetworkInterface.list(type: InternetAddressType.IPv4)) {
        for (final addr in iface.addresses) {
          if (addr.isLoopback) continue;
          final parts = addr.address.split('.');
          if (parts.length == 4) {
            sendTo(InternetAddress('${parts[0]}.${parts[1]}.${parts[2]}.255'));
          }
        }
      }
    } catch (_) {}

    try {
      final result = await completer.future;
      if (result == null) return null;
      // Verify HTTP before accepting (UDP can be spoofed on LAN).
      return await _probeEndpoint(result, expectedHostId: expectedHostId) ?? result;
    } finally {
      timer.cancel();
      await sub.cancel();
      socket.close();
    }
  }

  Future<HostEndpoint?> _mdns({
    required Duration timeout,
    String? expectedHostId,
  }) async {
    // mDNS send failures on Android often escape as uncaught async errors;
    // zone them so pairing via saved IP still works quietly.
    HostEndpoint? found;
    await runZonedGuarded(() async {
      found = await _mdnsInner(timeout: timeout, expectedHostId: expectedHostId);
    }, (_, __) {});
    return found;
  }

  Future<HostEndpoint?> _mdnsInner({
    required Duration timeout,
    String? expectedHostId,
  }) async {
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

        String? txtHostId;
        try {
          await for (final txt in client.lookup<TxtResourceRecord>(
            ResourceRecordQuery.text(ptr.domainName),
          )) {
            final match = RegExp(r'host_id=([^\s]+)').firstMatch(txt.text);
            if (match != null) txtHostId = match.group(1);
          }
        } catch (_) {}

        if (expectedHostId != null &&
            expectedHostId.isNotEmpty &&
            txtHostId != null &&
            txtHostId != expectedHostId) {
          return;
        }

        await for (final srv in client.lookup<SrvResourceRecord>(
          ResourceRecordQuery.service(ptr.domainName),
        )) {
          await for (final ip in client.lookup<IPAddressResourceRecord>(
            ResourceRecordQuery.addressIPv4(srv.target),
          )) {
            final candidate = HostEndpoint(
              host: ip.address.address,
              port: srv.port,
              hostId: txtHostId,
            );
            final verified =
                await _probeEndpoint(candidate, expectedHostId: expectedHostId);
            if (verified != null && !completer.isCompleted) {
              completer.complete(verified);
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
}

class HostHealth {
  const HostHealth({
    required this.ok,
    this.hostId,
    this.apiVersion = 0,
  });

  final bool ok;
  final String? hostId;
  final int apiVersion;

  factory HostHealth.fromJson(Map<String, dynamic> json) {
    return HostHealth(
      ok: json['ok'] == true,
      hostId: json['host_id']?.toString(),
      apiVersion: (json['api_version'] as num?)?.toInt() ?? 0,
    );
  }
}
