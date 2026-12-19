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
    } catch (e) {
      if (!mounted) return;
      // DB wipe / host rebuild invalidates the stored display token — force re-pair
      // instead of sitting on empty boards forever.
      if (e is ApiException && e.statusCode == 401) {
        await ref.read(sessionProvider.notifier).clearDisplayToken();
        ref.read(apiClientProvider).setDisplayToken(null);
        return;
      }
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
    final scale = displayTypeScale(context);
    final pad = isPhoneLayout(context) ? 16.0 : 36.0;
    final wide = isHallDisplayWide(context);

    return Scaffold(
      backgroundColor: TsColors.kdsBg,
      body: TillWallpaper(
        child: SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(pad, pad * 0.7, pad, pad * 0.55),
            child: Column(
              children: [
                _Header(
                  restaurant: _queue.restaurantName,
                  clock: clock,
                  reconnecting: _reconnecting,
                  scale: scale,
                ),
                SizedBox(height: 12 * scale),
                Expanded(
                  child: _loading
                      ? const Center(
                          child: CircularProgressIndicator(color: TsColors.accent),
                        )
                      : wide
                          ? Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: _ColumnBoard(
                                    title: 'Now preparing',
                                    items: _queue.preparing,
                                    accentReady: false,
                                    highlightNo: null,
                                    typeLabel: _typeLabel,
                                    scale: scale,
                                  ),
                                ),
                                SizedBox(width: 16 * scale),
                                Expanded(
                                  child: _ColumnBoard(
                                    title: 'Ready to collect',
                                    items: _queue.ready,
                                    accentReady: true,
                                    highlightNo: _highlightNo,
                                    typeLabel: _typeLabel,
                                    scale: scale,
                                  ),
                                ),
                              ],
                            )
                          : Column(
                              children: [
                                Expanded(
                                  child: _ColumnBoard(
                                    title: 'Now preparing',
                                    items: _queue.preparing,
                                    accentReady: false,
                                    highlightNo: null,
                                    typeLabel: _typeLabel,
                                    scale: scale,
                                  ),
                                ),
                                SizedBox(height: 12 * scale),
                                Expanded(
                                  child: _ColumnBoard(
                                    title: 'Ready to collect',
                                    items: _queue.ready,
                                    accentReady: true,
                                    highlightNo: _highlightNo,
                                    typeLabel: _typeLabel,
                                    scale: scale,
                                  ),
                                ),
                              ],
                            ),
                ),
                SizedBox(height: 12 * scale),
                _Footer(message: _queue.message, clock: clock, scale: scale),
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
    required this.scale,
  });

  final String restaurant;
  final String clock;
  final bool reconnecting;
  final double scale;

  @override
  Widget build(BuildContext context) {
    final logo = 56.0 * scale.clamp(0.75, 1.2);
    return Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.asset(
            'assets/logo.png',
            width: logo,
            height: logo,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => Container(
              width: logo,
              height: logo,
              color: TsColors.accent,
              alignment: Alignment.center,
              child: Text(
                'T',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 28 * scale,
                  fontWeight: FontWeight.w800,
                  color: TsColors.onAccent,
                ),
              ),
            ),
          ),
        ),
        SizedBox(width: 12 * scale),
        Expanded(
          child: Text(
            restaurant,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 40 * scale,
              fontWeight: FontWeight.w800,
              color: Colors.white,
              letterSpacing: -0.5,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (reconnecting)
          Container(
            margin: EdgeInsets.only(right: 12 * scale),
            padding: EdgeInsets.symmetric(horizontal: 12 * scale, vertical: 6 * scale),
            decoration: BoxDecoration(
              color: const Color(0x33F2A541),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: TsColors.accent.withValues(alpha: 0.5)),
            ),
            child: Text(
              'Reconnecting',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 14 * scale,
                fontWeight: FontWeight.w600,
                color: TsColors.accent,
              ),
            ),
          ),
        Text(
          clock,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 32 * scale,
            fontWeight: FontWeight.w600,
            color: Colors.white70,
            fontFeatures: const [FontFeature.tabularFigures()],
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
    required this.scale,
  });

  final String title;
  final List<DisplayQueueItem> items;
  final bool accentReady;
  final int? highlightNo;
  final String Function(String) typeLabel;
  final double scale;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(16 * scale, 14 * scale, 16 * scale, 14 * scale),
      decoration: BoxDecoration(
        color: TsColors.wallBase.withValues(alpha: 0.45),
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
              fontSize: 28 * scale,
              fontWeight: FontWeight.w700,
              color: accentReady ? TsColors.accent : Colors.white,
            ),
          ),
          SizedBox(height: 10 * scale),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Text(
                      accentReady ? 'Waiting for ready orders' : 'Kitchen is clear',
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 20 * scale,
                        color: Colors.white.withValues(alpha: 0.4),
                      ),
                    ),
                  )
                : Column(
                    children: [
                      _QueueTableHeader(scale: scale, showReadyAt: accentReady),
                      SizedBox(height: 6 * scale),
                      Expanded(
                        child: ListView.separated(
                          itemCount: items.length,
                          separatorBuilder: (_, __) => SizedBox(height: 6 * scale),
                          itemBuilder: (context, i) {
                            final item = items[i];
                            final highlight =
                                accentReady && highlightNo == item.displayNo;
                            return _QueueTableRow(
                              item: item,
                              typeLabel: typeLabel(item.orderType),
                              accentReady: accentReady,
                              highlight: highlight,
                              scale: scale,
                            );
                          },
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

class _QueueTableHeader extends StatelessWidget {
  const _QueueTableHeader({
    required this.scale,
    required this.showReadyAt,
  });

  final double scale;
  final bool showReadyAt;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontFamily: 'Inter',
      fontSize: 13 * scale,
      fontWeight: FontWeight.w600,
      letterSpacing: 0.4,
      color: Colors.white.withValues(alpha: 0.45),
    );
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: 14 * scale, vertical: 4 * scale),
      child: Row(
        children: [
          SizedBox(
            width: 72 * scale,
            child: Text('#', style: style),
          ),
          Expanded(flex: 3, child: Text('CUSTOMER', style: style)),
          Expanded(flex: 2, child: Text('TYPE', style: style)),
          Expanded(flex: 2, child: Text('TABLE', style: style)),
          if (showReadyAt)
            SizedBox(
              width: 72 * scale,
              child: Text('READY', style: style, textAlign: TextAlign.end),
            ),
        ],
      ),
    );
  }
}

class _QueueTableRow extends StatelessWidget {
  const _QueueTableRow({
    required this.item,
    required this.typeLabel,
    required this.accentReady,
    required this.highlight,
    required this.scale,
  });

  final DisplayQueueItem item;
  final String typeLabel;
  final bool accentReady;
  final bool highlight;
  final double scale;

  String _readyClock() {
    final raw = item.readyAt;
    if (raw == null || raw.isEmpty) return '—';
    final parsed = DateTime.tryParse(raw)?.toLocal();
    if (parsed == null) return '—';
    return DateFormat('HH:mm').format(parsed);
  }

  @override
  Widget build(BuildContext context) {
    final customer = (item.customerName ?? '').trim();
    final table = (item.tableNumber ?? '').trim();
    final numberStyle = TextStyle(
      fontFamily: 'Inter',
      fontSize: 28 * scale,
      fontWeight: FontWeight.w800,
      height: 1.1,
      color: accentReady ? TsColors.accent : Colors.white,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final primaryStyle = TextStyle(
      fontFamily: 'Inter',
      fontSize: 20 * scale,
      fontWeight: FontWeight.w600,
      color: Colors.white,
    );
    final mutedStyle = TextStyle(
      fontFamily: 'Inter',
      fontSize: 16 * scale,
      fontWeight: FontWeight.w500,
      color: Colors.white.withValues(alpha: 0.65),
    );

    return AnimatedContainer(
      duration: const Duration(milliseconds: 350),
      constraints: BoxConstraints(minHeight: 56 * scale),
      padding: EdgeInsets.symmetric(horizontal: 14 * scale, vertical: 10 * scale),
      decoration: BoxDecoration(
        color: highlight
            ? TsColors.accent.withValues(alpha: 0.22)
            : Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: highlight
              ? TsColors.accent
              : TsColors.glassBorderSoft,
          width: highlight ? 2 : 1,
        ),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 72 * scale,
            child: Text('${item.displayNo}', style: numberStyle),
          ),
          Expanded(
            flex: 3,
            child: Text(
              customer.isEmpty ? '—' : customer,
              style: customer.isEmpty ? mutedStyle : primaryStyle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              typeLabel,
              style: mutedStyle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(
              table.isEmpty ? '—' : table,
              style: table.isEmpty ? mutedStyle : primaryStyle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (accentReady)
            SizedBox(
              width: 72 * scale,
              child: Text(
                _readyClock(),
                style: mutedStyle.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
                textAlign: TextAlign.end,
              ),
            ),
        ],
      ),
    );
  }
}

class _Footer extends StatelessWidget {
  const _Footer({
    required this.message,
    required this.clock,
    required this.scale,
  });

  final String message;
  final String clock;
  final double scale;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            message.isEmpty ? 'Please collect your order when ready' : message,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 20 * scale,
              color: Colors.white.withValues(alpha: 0.75),
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
        Text(
          clock,
          style: TextStyle(
            fontFamily: 'Inter',
            fontSize: 18 * scale,
            color: Colors.white.withValues(alpha: 0.45),
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
