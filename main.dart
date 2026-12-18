import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

void main() {
  runApp(const SharuYuvaTerminalApp());
}

class SharuYuvaTerminalApp extends StatelessWidget {
  const SharuYuvaTerminalApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SHARU & YUVA',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0B0E14),
        cardColor: const Color(0xFF131722),
      ),
      home: const TerminalHome(),
    );
  }
}

class CandleBar {
  final double open;
  final double high;
  final double low;
  final double close;
  final double volume;

  const CandleBar({
    required this.open,
    required this.high,
    required this.low,
    required this.close,
    required this.volume,
  });
}

class StockItem {
  final String symbol;
  final String yahooSym;
  final String source;
  final double ltp;
  final double changePct;
  final String volRatio;
  final double entry;
  final double sl;
  final double target;
  final bool isMc;
  final bool isNse;
  final bool isTopMove;
  final String note;
  final List<CandleBar> candles;

  const StockItem({
    required this.symbol,
    required this.yahooSym,
    required this.source,
    required this.ltp,
    required this.changePct,
    required this.volRatio,
    required this.entry,
    required this.sl,
    required this.target,
    required this.isMc,
    required this.isNse,
    required this.isTopMove,
    required this.note,
    required this.candles,
  });

  StockItem copyWith({
    double? ltp,
    double? changePct,
    List<CandleBar>? candles,
    String? source,
  }) {
    return StockItem(
      symbol: symbol,
      yahooSym: yahooSym,
      source: source ?? this.source,
      ltp: ltp ?? this.ltp,
      changePct: changePct ?? this.changePct,
      volRatio: volRatio,
      entry: entry,
      sl: sl,
      target: target,
      isMc: isMc,
      isNse: isNse,
      isTopMove: isTopMove,
      note: note,
      candles: candles ?? this.candles,
    );
  }
}

String _inr(double v) {
  final fixed = v.toStringAsFixed(2);
  final parts = fixed.split('.');
  final intPart = parts[0].replaceAllMapped(
    RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'),
    (m) => '${m[1]},',
  );
  return '₹$intPart.${parts[1]}';
}

List<CandleBar> _genCandles(double base, int n) {
  final rnd = Random(base.toInt() + 99);
  double cur = base * 0.982;
  final out = <CandleBar>[];
  for (int i = 0; i < n; i++) {
    final move = (rnd.nextDouble() - 0.44) * (base * 0.006);
    final open = cur;
    final close = max(1.0, i == n - 1 ? base : open + move);
    final high = max(open, close) + rnd.nextDouble() * (base * 0.0035);
    final low = max(1.0, min(open, close) - rnd.nextDouble() * (base * 0.0035));
    final vol = 20 + rnd.nextDouble() * 80;
    out.add(CandleBar(open: open, high: high, low: low, close: close, volume: vol));
    cur = close;
  }
  return out;
}

class TerminalHome extends StatefulWidget {
  const TerminalHome({super.key});

  @override
  State<TerminalHome> createState() => _TerminalHomeState();
}

class _TerminalHomeState extends State<TerminalHome>
    with TickerProviderStateMixin {
  static const Color lime = Color(0xFFA3E635);
  static const Color tvGreen = Color(0xFF26A69A);
  static const Color tvRed = Color(0xFFEF5350);
  static const Color tvBlue = Color(0xFF2962FF);
  static const Color panelBg = Color(0xFF131722);
  static const Color canvasBg = Color(0xFF0C0F16);

  int tab = 0; // 0: Watchlist, 1: TV Chart, 2: Feed & Sound
  String filter = 'ALL';
  String tf = '5m';
  bool showToolsRail = true;
  bool showLevels = true;
  bool autoRefresh = true;
  bool soundOn = true;
  bool syncing = false;
  int countdown = 30;
  int activeIdx = 0;
  String feedTag = 'INIT';
  String customFeedUrl = '';

  Timer? _timer;
  late final AnimationController _slide;
  late final AnimationController _glow;

  List<StockItem> stocks = [
    _seed('TRENT', 'TRENT.NS', 'NSE + MC', 7145.50, 3.42, '2.9x', true, true, true, '9:15–9:25 Breakout'),
    _seed('HAL', 'HAL.NS', 'MC Trending', 4420.00, 2.90, '3.2x', true, false, true, 'High Vol Momentum'),
    _seed('ICICIBANK', 'ICICIBANK.NS', 'NSE Gainer', 1298.20, 1.85, '2.2x', false, true, true, 'ORB 5m Ready'),
    _seed('RELIANCE', 'RELIANCE.NS', 'NSE + MC', 2945.00, 1.48, '2.0x', true, true, false, 'VWAP Support'),
  ];

  static StockItem _seed(
    String sym,
    String ySym,
    String src,
    double ltp,
    double chg,
    String vol,
    bool mc,
    bool nse,
    bool top,
    String note,
  ) {
    return StockItem(
      symbol: sym,
      yahooSym: ySym,
      source: src,
      ltp: ltp,
      changePct: chg,
      volRatio: vol,
      entry: ltp * 1.002,
      sl: ltp * 0.991,
      target: ltp * 1.022,
      isMc: mc,
      isNse: nse,
      isTopMove: top,
      note: note,
      candles: _genCandles(ltp, 36),
    );
  }

  @override
  void initState() {
    super.initState();
    _slide = AnimationController(vsync: this, duration: const Duration(milliseconds: 550))
      ..forward();
    _glow = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))
      ..repeat(reverse: true);
    _startClock();
    _fetchLive(playSound: false);
  }

  void _beep({bool alert = false}) {
    if (!soundOn) return;
    SystemSound.play(alert ? SystemSoundType.alert : SystemSoundType.click);
  }

  void _startClock() {
    _timer?.cancel();
    countdown = 30;
    if (!autoRefresh) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (countdown > 1) {
        setState(() => countdown--);
      } else {
        setState(() => countdown = 30);
        _fetchLive(playSound: true);
      }
    });
  }

  Future<void> _fetchLive({required bool playSound}) async {
    if (syncing) return;
    setState(() => syncing = true);

    bool gotAnyReal = false;
    final updated = <StockItem>[];

    // 1) Custom JSON feed if provided
    if (customFeedUrl.isNotEmpty) {
      try {
        final raw = await _httpGet(customFeedUrl);
        final decoded = jsonDecode(raw);
        final rows = decoded is List ? decoded : (decoded['data'] as List? ?? []);
        for (final r in rows.take(10)) {
          if (r is Map) {
            final sym = (r['symbol'] ?? r['name'] ?? '').toString().toUpperCase();
            final p = double.tryParse(
                  (r['ltp'] ?? r['lastPrice'] ?? r['price'] ?? '0')
                      .toString()
                      .replaceAll(RegExp(r'[^0-9.]'), ''),
                ) ??
                0;
            final c = double.tryParse(
                  (r['changePct'] ?? r['pChange'] ?? '1.5')
                      .toString()
                      .replaceAll(RegExp(r'[^0-9.-]'), ''),
                ) ??
                1.5;
            if (sym.isNotEmpty && p > 0) {
              updated.add(_seed(sym, '$sym.NS', 'LIVE FEED', p, c, 'Live', true, true, true, 'Custom Live'));
              gotAnyReal = true;
            }
          }
        }
      } catch (_) {}
    }

    // 2) Yahoo Finance Chart API per stock (real candles + live LTP)
    if (!gotAnyReal) {
      final interval = tf == '15m' ? '15m' : (tf == '1h' ? '60m' : '5m');
      final range = tf == '1h' ? '5d' : '1d';

      for (final s in stocks) {
        try {
          final url =
              'https://query1.finance.yahoo.com/v8/finance/chart/${s.yahooSym}?interval=$interval&range=$range';
          final raw = await _httpGet(url);
          final j = jsonDecode(raw);
          final res = (j['chart']?['result'] as List?)?.first;
          if (res is Map) {
            final meta = res['meta'] as Map? ?? {};
            final quote = ((res['indicators']?['quote'] as List?)?.first as Map?) ?? {};
            final opens = (quote['open'] as List?) ?? [];
            final highs = (quote['high'] as List?) ?? [];
            final lows = (quote['low'] as List?) ?? [];
            final closes = (quote['close'] as List?) ?? [];
            final vols = (quote['volume'] as List?) ?? [];

            final bars = <CandleBar>[];
            final len = closes.length;
            for (int i = 0; i < len; i++) {
              final o = (opens[i] as num?)?.toDouble();
              final h = (highs[i] as num?)?.toDouble();
              final l = (lows[i] as num?)?.toDouble();
              final c = (closes[i] as num?)?.toDouble();
              final v = (vols[i] as num?)?.toDouble() ?? 1000;
              if (o != null && h != null && l != null && c != null) {
                bars.add(CandleBar(open: o, high: h, low: l, close: c, volume: v));
              }
            }

            final lastPrice = (meta['regularMarketPrice'] as num?)?.toDouble() ??
                (bars.isNotEmpty ? bars.last.close : s.ltp);
            final prevClose = (meta['chartPreviousClose'] as num?)?.toDouble() ??
                (lastPrice / (1 + s.changePct / 100));
            final pct = prevClose > 0 ? ((lastPrice - prevClose) / prevClose) * 100 : s.changePct;

            if (bars.length >= 5) {
              gotAnyReal = true;
              updated.add(s.copyWith(
                ltp: lastPrice,
                changePct: pct,
                source: 'NSE LIVE',
                candles: bars.length > 48 ? bars.sublist(bars.length - 48) : bars,
              ));
              continue;
            }
          }
        } catch (_) {}
        updated.add(s);
      }
    }

    final now = TimeOfDay.now();
    final stamp = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

    if (!mounted) return;
    setState(() {
      syncing = false;
      if (gotAnyReal && updated.isNotEmpty) {
        stocks = updated;
        feedTag = 'LIVE · $stamp';
      } else {
        final rnd = Random();
        stocks = stocks.map((s) {
          final d = (rnd.nextDouble() - 0.45) * 0.005;
          final np = max(1.0, s.ltp * (1 + d));
          final last = s.candles.last;
          final nc = CandleBar(
            open: last.close,
            high: max(last.close, np) + rnd.nextDouble() * (np * 0.0018),
            low: max(1.0, min(last.close, np) - rnd.nextDouble() * (np * 0.0018)),
            close: np,
            volume: 30 + rnd.nextDouble() * 70,
          );
          return s.copyWith(
            ltp: np,
            changePct: (s.changePct + d * 100).clamp(-9.9, 15.0),
            candles: [...s.candles.skip(1), nc],
          );
        }).toList();
        feedTag = 'TICK · $stamp';
      }
    });

    _slide.forward(from: 0.0);
    if (playSound) _beep(alert: true);
  }

  Future<String> _httpGet(String url) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 6);
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set('User-Agent', 'Mozilla/5.0 (Linux; Android 14)');
      req.headers.set('Accept', 'application/json,*/*');
      final res = await req.close().timeout(const Duration(seconds: 7));
      return await res.transform(utf8.decoder).join();
    } finally {
      client.close(force: true);
    }
  }

  void _openFeedDialog() {
    final ctrl = TextEditingController(text: customFeedUrl);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: panelBg,
        title: const Text('Live JSON Endpoint', style: TextStyle(color: lime, fontSize: 16)),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(hintText: 'https://your-live-feed.json'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: lime, foregroundColor: Colors.black),
            onPressed: () {
              customFeedUrl = ctrl.text.trim();
              Navigator.pop(ctx);
              _fetchLive(playSound: true);
            },
            child: const Text('Sync'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _slide.dispose();
    _glow.dispose();
    super.dispose();
  }

  List<StockItem> get filtered {
    if (filter == 'NSE') return stocks.where((s) => s.isNse).toList();
    if (filter == 'MC') return stocks.where((s) => s.isMc).toList();
    if (filter == 'MOVE') return stocks.where((s) => s.isTopMove).toList();
    return stocks;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: canvasBg,
        body: SafeArea(
          child: IndexedStack(
            index: tab,
            children: [_watchlistScreen(), _tvChartScreen(), _settingsScreen()],
          ),
        ),
        bottomNavigationBar: BottomNavigationBar(
          currentIndex: tab,
          backgroundColor: const Color(0xFF0A0D12),
          selectedItemColor: lime,
          unselectedItemColor: Colors.white54,
          onTap: (i) {
            setState(() => tab = i);
            if (i == 0) _slide.forward(from: 0.0);
            _beep(alert: false);
          },
          items: const [
            BottomNavigationBarItem(icon: Icon(Icons.bolt), label: 'Scanner'),
            BottomNavigationBarItem(icon: Icon(Icons.candlestick_chart), label: 'TV Chart'),
            BottomNavigationBarItem(icon: Icon(Icons.tune), label: 'Feed'),
          ],
        ),
      ),
    );
  }

  Widget _watchlistScreen() {
    final list = filtered;
    return Column(
      children: [
        Container(
          margin: const EdgeInsets.fromLTRB(10, 8, 10, 6),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            gradient: const LinearGradient(colors: [lime, Color(0xFF84CC16)]),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'SHARU & YUVA',
                    style: TextStyle(color: Colors.black, fontSize: 19, fontWeight: FontWeight.w900),
                  ),
                  Text(
                    '$feedTag · ${countdown}s',
                    style: const TextStyle(color: Color(0xFF1A2E05), fontSize: 12, fontWeight: FontWeight.w800),
                  ),
                ],
              ),
              Row(
                children: [
                  _roundBtn(soundOn ? Icons.volume_up : Icons.volume_off, () => setState(() => soundOn = !soundOn)),
                  const SizedBox(width: 8),
                  _roundBtn(syncing ? Icons.hourglass_top : Icons.refresh, () => _fetchLive(playSound: true)),
                  const SizedBox(width: 8),
                  _roundBtn(Icons.link, _openFeedDialog),
                ],
              ),
            ],
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          child: Row(
            children: [
              _chip('ALL', 'ALL'),
              const SizedBox(width: 6),
              _chip('NSE Gainers', 'NSE'),
              const SizedBox(width: 6),
              _chip('MC Trending', 'MC'),
              const SizedBox(width: 6),
              _chip('Top Move', 'MOVE'),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 16),
            itemCount: list.length,
            itemBuilder: (_, i) {
              final s = list[i];
              final pos = s.changePct >= 0;
              final curve = CurvedAnimation(
                parent: _slide,
                curve: Interval(min(0.5, i * 0.12), 1.0, curve: Curves.easeOutCubic),
              );
              return AnimatedBuilder(
                animation: Listenable.merge([curve, _glow]),
                builder: (_, child) {
                  final g = 0.5 + 0.5 * sin((_glow.value + i * 0.4) * pi);
                  return Opacity(
                    opacity: curve.value.clamp(0.0, 1.0),
                    child: Transform.translate(
                      offset: Offset((1 - curve.value) * 48, 0),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          boxShadow: [
                            BoxShadow(
                              color: (pos ? lime : tvRed).withOpacity(0.12 + 0.18 * g),
                              blurRadius: 12,
                            ),
                          ],
                        ),
                        child: child,
                      ),
                    ),
                  );
                },
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () {
                    final idx = stocks.indexOf(s);
                    if (idx >= 0) {
                      setState(() {
                        activeIdx = idx;
                        tab = 1;
                      });
                      _beep(alert: false);
                    }
                  },
                  child: Container(
                    padding: const EdgeInsets.all(13),
                    decoration: BoxDecoration(
                      color: panelBg,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: (pos ? lime : tvRed).withOpacity(0.5)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(s.symbol, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                                Text(s.note, style: const TextStyle(fontSize: 11, color: Colors.white54)),
                              ],
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(_inr(s.ltp), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: Colors.white)),
                                Text(
                                  '${pos ? '+' : ''}${s.changePct.toStringAsFixed(2)}%',
                                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: pos ? tvGreen : tvRed),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          children: [
                            _tag(s.source, const Color(0xFF1D2939), lime),
                            _tag('VOL ${s.volRatio}', const Color(0xFF1F2430), const Color(0xFF60A5FA)),
                          ],
                        ),
                        const Divider(height: 16, color: Color(0xFF222938)),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _lvl('Entry', _inr(s.entry), Colors.white),
                            _lvl('SL', _inr(s.sl), tvRed),
                            _lvl('Target', _inr(s.target), tvGreen),
                            const Icon(Icons.candlestick_chart, color: lime, size: 20),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _tvChartScreen() {
    final s = stocks[activeIdx.clamp(0, stocks.length - 1)];
    final last = s.candles.last;
    final pos = s.changePct >= 0;

    double minP = s.candles.first.low;
    double maxP = s.candles.first.high;
    for (final c in s.candles) {
      if (c.low < minP) minP = c.low;
      if (c.high > maxP) maxP = c.high;
    }
    final pad = max(0.5, (maxP - minP) * 0.08);
    final yMin = minP - pad;
    final yMax = maxP + pad;
    final axisPrices = List.generate(9, (i) => yMax - ((yMax - yMin) / 8) * i);

    final now = TimeOfDay.now();
    final clockStr = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')} IST';

    return Column(
      children: [
        // Top multi-tab strip like TradingView
        Container(
          height: 46,
          color: panelBg,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemCount: stocks.length,
            itemBuilder: (_, i) {
              final item = stocks[i];
              final sel = i == activeIdx;
              return InkWell(
                onTap: () => setState(() => activeIdx = i),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: sel ? const Color(0xFF1E2433) : Colors.transparent,
                    border: Border(bottom: BorderSide(color: sel ? tvBlue : Colors.transparent, width: 2.5)),
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.symbol, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800)),
                      Text(
                        '${item.ltp.toStringAsFixed(2)} (${item.changePct >= 0 ? '+' : ''}${item.changePct.toStringAsFixed(2)}%)',
                        style: TextStyle(fontSize: 10, color: item.changePct >= 0 ? tvGreen : tvRed),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        // Timeframe & toolbar row
        Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: const BoxDecoration(
            color: Color(0xFF10141D),
            border: Border(bottom: BorderSide(color: Color(0xFF1F2636))),
          ),
          child: Row(
            children: [
              for (final t in ['5m', '15m', '1h'])
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: InkWell(
                    onTap: () {
                      setState(() => tf = t);
                      _fetchLive(playSound: false);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: tf == t ? tvBlue.withOpacity(0.25) : Colors.transparent,
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text(t, style: TextStyle(fontSize: 12, color: tf == t ? Colors.white : Colors.white60, fontWeight: FontWeight.bold)),
                    ),
                  ),
                ),
              const Spacer(),
              IconButton(
                icon: Icon(showToolsRail ? Icons.edit_off : Icons.edit, size: 18, color: lime),
                onPressed: () => setState(() => showToolsRail = !showToolsRail),
              ),
              IconButton(
                icon: Icon(Icons.layers, size: 18, color: showLevels ? tvGreen : Colors.white54),
                onPressed: () => setState(() => showLevels = !showLevels),
              ),
              IconButton(
                icon: const Icon(Icons.sync, size: 18, color: Colors.white70),
                onPressed: () => _fetchLive(playSound: true),
              ),
            ],
          ),
        ),
        // Main chart + left drawing rail + right price axis
        Expanded(
          child: Row(
            children: [
              if (showToolsRail)
                Container(
                  width: 38,
                  color: const Color(0xFF10141D),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: const [
                      Icon(Icons.add, size: 17, color: Colors.white70),
                      Icon(Icons.timeline, size: 17, color: Colors.white70),
                      Icon(Icons.horizontal_rule, size: 17, color: tvGreen),
                      Icon(Icons.show_chart, size: 17, color: tvBlue),
                      Icon(Icons.straighten, size: 17, color: Colors.white70),
                      Icon(Icons.zoom_in, size: 17, color: Colors.white70),
                    ],
                  ),
                ),
              Expanded(
                child: Stack(
                  children: [
                    CustomPaint(
                      size: Size.infinite,
                      painter: TvCandlesPainter(
                        candles: s.candles,
                        yMin: yMin,
                        yMax: yMax,
                        ltp: s.ltp,
                        entry: s.entry,
                        sl: s.sl,
                        target: s.target,
                        showLevels: showLevels,
                      ),
                    ),
                    Positioned(
                      top: 8,
                      left: 10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.55),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${s.symbol} · $tf · ${s.source}',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
                            ),
                            Text(
                              'O ${last.open.toStringAsFixed(1)}  H ${last.high.toStringAsFixed(1)}  L ${last.low.toStringAsFixed(1)}  C ${last.close.toStringAsFixed(1)}',
                              style: TextStyle(fontSize: 10, color: pos ? tvGreen : tvRed, fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // Right Price Axis column
              Container(
                width: 68,
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
                decoration: const BoxDecoration(
                  color: Color(0xFF10141D),
                  border: Border(left: BorderSide(color: Color(0xFF1F2636))),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    for (final p in axisPrices)
                      Text(p.toStringAsFixed(1), style: const TextStyle(fontSize: 9.5, color: Colors.white60)),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                      decoration: BoxDecoration(
                        color: pos ? tvGreen : tvRed,
                        borderRadius: BorderRadius.circular(3),
                      ),
                      child: Column(
                        children: [
                          Text(s.ltp.toStringAsFixed(1), style: const TextStyle(fontSize: 9.5, color: Colors.black, fontWeight: FontWeight.w900)),
                          Text('00:${countdown.toString().padLeft(2, '0')}', style: const TextStyle(fontSize: 8, color: Colors.black, fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        // Bottom IST / Feed status bar
        Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          color: const Color(0xFF0E121A),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text('$feedTag · $clockStr', style: const TextStyle(fontSize: 10, color: lime, fontWeight: FontWeight.w700)),
              Text('TGT ${s.target.toStringAsFixed(1)} · SL ${s.sl.toStringAsFixed(1)}', style: const TextStyle(fontSize: 10, color: Colors.white70)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _settingsScreen() {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: lime, borderRadius: BorderRadius.circular(18)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('SHARU & YUVA TERMINAL', style: TextStyle(color: Colors.black, fontSize: 19, fontWeight: FontWeight.w900)),
              Text('Feed: $feedTag · Interval: 30s', style: const TextStyle(color: Color(0xFF1A2E05), fontSize: 12, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SwitchListTile(
          tileColor: panelBg,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: const Text('30s Auto Refresh'),
          activeColor: lime,
          value: autoRefresh,
          onChanged: (v) {
            setState(() => autoRefresh = v);
            _startClock();
          },
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          tileColor: panelBg,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          title: const Text('Alert Sound'),
          activeColor: lime,
          value: soundOn,
          onChanged: (v) => setState(() => soundOn = v),
        ),
        const SizedBox(height: 12),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(backgroundColor: lime, foregroundColor: Colors.black, padding: const EdgeInsets.all(14)),
          onPressed: _openFeedDialog,
          icon: const Icon(Icons.link),
          label: const Text('Set Custom Live JSON URL', style: TextStyle(fontWeight: FontWeight.bold)),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(foregroundColor: lime, side: const BorderSide(color: lime), padding: const EdgeInsets.all(14)),
          onPressed: () => _beep(alert: true),
          icon: const Icon(Icons.notifications_active),
          label: const Text('Test Alert Sound'),
        ),
      ],
    );
  }

  Widget _roundBtn(IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Container(
        width: 34,
        height: 34,
        decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.black),
        child: Icon(icon, color: lime, size: 17),
      ),
    );
  }

  Widget _chip(String label, String k) {
    final sel = filter == k;
    return ChoiceChip(
      label: Text(label, style: TextStyle(fontSize: 11, color: sel ? Colors.black : Colors.white)),
      selected: sel,
      selectedColor: lime,
      backgroundColor: panelBg,
      onSelected: (_) {
        setState(() => filter = k);
        _slide.forward(from: 0.0);
      },
    );
  }

  Widget _tag(String t, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(5)),
      child: Text(t, style: TextStyle(fontSize: 10, color: fg, fontWeight: FontWeight.w700)),
    );
  }

  Widget _lvl(String l, String v, Color c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l, style: const TextStyle(fontSize: 10, color: Colors.white54)),
        Text(v, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: c)),
      ],
    );
  }
}

class TvCandlesPainter extends CustomPainter {
  final List<CandleBar> candles;
  final double yMin;
  final double yMax;
  final double ltp;
  final double entry;
  final double sl;
  final double target;
  final bool showLevels;

  TvCandlesPainter({
    required this.candles,
    required this.yMin,
    required this.yMax,
    required this.ltp,
    required this.entry,
    required this.sl,
    required this.target,
    required this.showLevels,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (candles.isEmpty) return;
    final chartH = size.height * 0.80;
    final volTop = size.height * 0.83;
    final volH = size.height * 0.16;

    final grid = Paint()..color = Colors.white.withOpacity(0.05)..strokeWidth = 1;
    for (int i = 0; i <= 8; i++) {
      final y = (chartH / 8) * i;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    double yFor(double p) => chartH - ((p - yMin) / max(0.01, yMax - yMin)) * (chartH - 12) - 6;

    if (showLevels) {
      void hLine(double p, Color c) {
        final y = yFor(p).clamp(4.0, chartH - 4.0);
        canvas.drawLine(Offset(0, y), Offset(size.width, y), Paint()..color = c.withOpacity(0.45)..strokeWidth = 1);
      }

      hLine(target, const Color(0xFF26A69A));
      hLine(sl, const Color(0xFFEF5350));
      hLine(entry, const Color(0xFFA3E635));
    }

    double maxV = 1;
    for (final c in candles) {
      if (c.volume > maxV) maxV = c.volume;
    }

    final stepW = size.width / candles.length;
    final cw = max(3.0, stepW * 0.62);
    final ema9 = Path();
    final ema21 = Path();
    double? e9;
    double? e21;

    for (int i = 0; i < candles.length; i++) {
      final c = candles[i];
      final cx = i * stepW + stepW / 2;
      final bull = c.close >= c.open;
      final col = bull ? const Color(0xFF26A69A) : const Color(0xFFEF5350);

      canvas.drawLine(Offset(cx, yFor(c.high)), Offset(cx, yFor(c.low)), Paint()..color = col..strokeWidth = 1.2);
      final topY = yFor(max(c.open, c.close));
      final botY = yFor(min(c.open, c.close));
      canvas.drawRect(Rect.fromLTRB(cx - cw / 2, topY, cx + cw / 2, max(topY + 2, botY)), Paint()..color = col);

      final vh = (c.volume / maxV) * volH;
      canvas.drawRect(Rect.fromLTRB(cx - cw / 2, volTop + volH - vh, cx + cw / 2, volTop + volH), Paint()..color = col.withOpacity(0.35));

      e9 = e9 == null ? c.close : (c.close * 0.2 + e9 * 0.8);
      e21 = e21 == null ? c.close : (c.close * 0.09 + e21 * 0.91);
      final y9 = yFor(e9);
      final y21 = yFor(e21);
      if (i == 0) {
        ema9.moveTo(cx, y9);
        ema21.moveTo(cx, y21);
      } else {
        ema9.lineTo(cx, y9);
        ema21.lineTo(cx, y21);
      }
    }

    canvas.drawPath(ema9, Paint()..color = const Color(0xFF66BB6A)..style = PaintingStyle.stroke..strokeWidth = 1.4);
    canvas.drawPath(ema21, Paint()..color = const Color(0xFF2962FF)..style = PaintingStyle.stroke..strokeWidth = 1.4);

    final ltpY = yFor(ltp).clamp(4.0, chartH - 4.0);
    canvas.drawLine(Offset(0, ltpY), Offset(size.width, ltpY), Paint()..color = const Color(0xFFA3E635)..strokeWidth = 1.2);
  }

  @override
  bool shouldRepaint(covariant TvCandlesPainter oldDelegate) => true;
}
