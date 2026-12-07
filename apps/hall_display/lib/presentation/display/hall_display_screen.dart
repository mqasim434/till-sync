import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:tillsync_core/tillsync_core.dart';
import 'package:tillsync_ui/tillsync_ui.dart';
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class HallDisplayScreen extends ConsumerStatefulWidget {
  const HallDisplayScreen({super.key});

  @override
  ConsumerState<HallDisplayScreen> createState() => _HallDisplayScreenState();
}

class _HallDisplayScreenState extends ConsumerState<HallDisplayScreen> {
  DisplayQueue _queue = const DisplayQueue(
    restaurantName: 'TillSync',
    message: '',
    showMinutes: 10,
  );
  bool _loading = true;
  bool _reconnecting = false;
  DateTime? _offlineSince;
  DateTime _now = DateTime.now();
  Set<int> _knownReady = {};
  int? _highlightNo;
  Timer? _clock;
  Timer? _poll;
  Timer? _highlightClear;
  Timer? _reconnectTimer;
  WebSocketChannel? _channel;
  StreamSubscription? _wsSub;
  int _backoffSeconds = 1;
  bool _wsOpen = false;
  final _chime = OrderAlertPlayer();

  @override
  void initState() {
    super.initState();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _now = DateTime.now());
      _updateReconnectingFlag();
    });
    _poll = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) unawaited(_refreshQueue());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
  }

  @override
  void dispose() {
    _clock?.cancel();
    _poll?.cancel();
    _highlightClear?.cancel();
    _reconnectTimer?.cancel();
    unawaited(_wsSub?.cancel() ?? Future.value());
    unawaited(_channel?.sink.close() ?? Future.value());
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    unawaited(_chime.dispose());
    super.dispose();
  }

  Future<void> _bootstrap() async {
    final session = ref.read(sessionProvider);
    final host = session.hostBaseUrl;
    final token = session.displayToken;
    if (host == null || token == null) return;
    ref.read(apiClientProvider)
      ..setBaseUrl(host)
      ..setDisplayToken(token);
    await _refreshQueue(initial: true);
    _connectWs();
  }

  void _updateReconnectingFlag() {
    final offline = _offlineSince;
    final show = offline != null &&
        DateTime.now().difference(offline) > const Duration(seconds: 30);
    if (show != _reconnecting && mounted) {
      setState(() => _reconnecting = show);
    }
  }

  Future<void> _refreshQueue({bool initial = false}) async {
    try {
      final api = ref.read(apiClientProvider);
      final queue = await api.fetchDisplayQueue();
      if (!mounted) return;
      final readyNos = queue.ready.map((e) => e.displayNo).toSet();
      if (!initial) {
        final newcomers = readyNos.difference(_knownReady);
        if (newcomers.isNotEmpty) {
          final newest = newcomers.reduce((a, b) => a > b ? a : b);
          _highlightClear?.cancel();
          setState(() => _highlightNo = newest);
          _highlightClear = Timer(const Duration(seconds: 8), () {
            if (mounted) setState(() => _highlightNo = null);
          });
          unawaited(_chime.playTicketChime());
        }
      }
      setState(() {
        _queue = queue;
        _knownReady = readyNos;
        _loading = false;
        _offlineSince = null;
        _reconnecting = false;
      });
    } catch (_) {
      if (!mounted) return;
      _offlineSince ??= DateTime.now();
      setState(() => _loading = false);
      _updateReconnectingFlag();
    }
  }

  void _connectWs() {
    final session = ref.read(sessionProvider);
    final host = session.hostBaseUrl;
    if (host == null || _wsOpen) return;
    final prefs = ref.read(appPrefsProvider);
    final deviceId = prefs.ensureDeviceId();
    final uri = Uri.parse(host);
    final port = uri.hasPort ? uri.port : 3000;
    final wsUrl =
        'ws://${uri.host}:$port/ws?device_id=${Uri.encodeComponent(deviceId)}&app=display';

    try {
      final channel = IOWebSocketChannel.connect(
        Uri.parse(wsUrl),
        pingInterval: const Duration(seconds: 10),
      );
      _channel = channel;
      _wsSub?.cancel();
      _wsSub = channel.stream.listen(
        (raw) {
          _wsOpen = true;
          _backoffSeconds = 1;
          _offlineSince = null;
          if (_reconnecting && mounted) setState(() => _reconnecting = false);
          try {
            final msg = jsonDecode(raw as String) as Map<String, dynamic>;
            if (msg['type'] == 'order.kitchen') {
              unawaited(_refreshQueue());
            }
          } catch (_) {}
        },
        onDone: _onWsDisconnected,
        onError: (_) => _onWsDisconnected(),
      );
      channel.sink.add(jsonEncode({
        'type': 'device.hello',
        'device_id': deviceId,
        'app': 'display',
      }));
      channel.sink.add(jsonEncode({'type': 'heartbeat.ping'}));
      _wsOpen = true;
    } catch (_) {
      _onWsDisconnected();
    }
  }

  void _onWsDisconnected() {
    _wsOpen = false;
    _offlineSince ??= DateTime.now();
    _updateReconnectingFlag();
    _reconnectTimer?.cancel();
    final wait = _backoffSeconds;
    _backoffSeconds = (_backoffSeconds * 2).clamp(1, 30);
    _reconnectTimer = Timer(Duration(seconds: wait), () {
      if (mounted) _connectWs();
    });
  }

  String _typeLabel(String type) {
    return switch (type) {
      'takeaway' => 'Takeaway',
      'delivery' => 'Delivery',
      _ => 'Dine-in',
    };
  }

  @override
  Widget build(BuildContext context) {
    final clock = DateFormat('HH:mm').format(_now);

    return Scaffold(
      backgroundColor: TsColors.kdsBg,
      body: TillWallpaper(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(36, 24, 36, 20),
            child: Column(
              children: [
                _Header(
                  restaurant: _queue.restaurantName,
                  clock: clock,
                  reconnecting: _reconnecting,
                ),
                const SizedBox(height: 20),
                Expanded(
                  child: _loading
                      ? const Center(
                          child: CircularProgressIndicator(color: TsColors.accent),
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: _ColumnBoard(
                                title: 'Now preparing',
                                items: _queue.preparing,
                                accentReady: false,
                                highlightNo: null,
                                typeLabel: _typeLabel,
                              ),
                            ),
                            const SizedBox(width: 24),
                            Expanded(
                              child: _ColumnBoard(
                                title: 'Ready to collect',
                                items: _queue.ready,
                                accentReady: true,
                                highlightNo: _highlightNo,
                                typeLabel: _typeLabel,
                              ),
                            ),
                          ],
                        ),
                ),
                const SizedBox(height: 16),
                _Footer(message: _queue.message, clock: clock),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.restaurant,
    required this.clock,
    required this.reconnecting,
  });

  final String restaurant;
  final String clock;
  final bool reconnecting;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.asset(
            'assets/logo.png',
            width: 56,
            height: 56,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => Container(
              width: 56,
              height: 56,
              color: TsColors.accent,
              alignment: Alignment.center,
              child: const Text(
                'T',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  color: TsColors.onAccent,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            restaurant,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 40,
              fontWeight: FontWeight.w800,
              color: Colors.white,
              letterSpacing: -0.5,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (reconnecting)
          Container(
            margin: const EdgeInsets.only(right: 16),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0x33F2A541),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: TsColors.accent.withValues(alpha: 0.5)),
            ),
            child: const Text(
              'Reconnecting',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: TsColors.accent,
              ),
            ),
          ),
        Text(
          clock,
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 32,
            fontWeight: FontWeight.w600,
            color: Colors.white70,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _ColumnBoard extends StatelessWidget {
  const _ColumnBoard({
    required this.title,
    required this.items,
    required this.accentReady,
    required this.highlightNo,
    required this.typeLabel,
  });

  final String title;
  final List<DisplayQueueItem> items;
  final bool accentReady;
  final int? highlightNo;
  final String Function(String) typeLabel;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
      decoration: BoxDecoration(
        color: const Color(0x3308181A),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: TsColors.glassBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 28,
              fontWeight: FontWeight.w700,
              color: accentReady ? TsColors.accent : Colors.white,
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Text(
                      accentReady ? 'Waiting for ready orders' : 'Kitchen is clear',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 20,
                        color: Colors.white.withValues(alpha: 0.4),
                      ),
                    ),
                  )
                : GridView.builder(
                    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      mainAxisSpacing: 16,
                      crossAxisSpacing: 16,
                      childAspectRatio: 1.15,
                    ),
                    itemCount: items.length,
                    itemBuilder: (context, i) {
                      final item = items[i];
                      final highlight =
                          accentReady && highlightNo == item.displayNo;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 350),
                        decoration: BoxDecoration(
                          color: highlight
                              ? TsColors.accent.withValues(alpha: 0.22)
                              : const Color(0x22FFFFFF),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(
                            color: highlight
                                ? TsColors.accent
                                : Colors.white.withValues(alpha: 0.12),
                            width: highlight ? 2.5 : 1,
                          ),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(
                              '${item.displayNo}',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 64,
                                fontWeight: FontWeight.w800,
                                height: 1,
                                color: accentReady ? TsColors.accent : Colors.white,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              typeLabel(item.orderType),
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 14,
                                fontWeight: FontWeight.w500,
                                color: Colors.white.withValues(alpha: 0.65),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({required this.message, required this.clock});

  final String message;
  final String clock;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            message.isEmpty ? 'Please collect your order when ready' : message,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 20,
              color: Colors.white.withValues(alpha: 0.75),
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Text(
          clock,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 18,
            color: Colors.white.withValues(alpha: 0.45),
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
