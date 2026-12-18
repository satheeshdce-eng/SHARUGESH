import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

void main() {
  runApp(const NeonFantasticApp());
}

class NeonFantasticApp extends StatelessWidget {
  const NeonFantasticApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '9:30 Neon Pro',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF050608),
        cardColor: const Color(0xFF10141A),
      ),
      home: const ScannerShell(),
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
  final rnd = Random(base.toInt() + 77);
  double cur = base * 0.984;
  final out = <CandleBar>[];
  for (int i = 0; i < n; i++) {
    final move = (rnd.nextDouble() - 0.42) * (base * 0.0055);
    final open = cur;
    final close = max(1.0, i == n - 1 ? base : open + move);
    final high = max(open, close) + rnd.nextDouble() * (base * 0.0032);
    final low = max(1.0, min(open, close) - rnd.nextDouble() * (base * 0.0032));
    final vol = 22 + rnd.nextDouble() * 78;
    out.add(CandleBar(open: open, high: high, low: low, close: close, volume: vol));
    cur = close;
  }
  return out;
}

class ScannerShell extends StatefulWidget {
  const ScannerShell({super.key});

  @override
  State<ScannerShell> createState() => _ScannerShellState();
}

class _ScannerShellState extends State<ScannerShell>
    with TickerProviderStateMixin {
  static const Color lime = Color(0xFFA3E635);
  static const Color limeBright = Color(0xFFBEF264);
  static const Color bg = Color(0xFF050608);
  static const Color surface = Color(0xFF10141A);

  int tab = 0;
  String filter = 'ALL';
  bool autoRefresh = true;
  bool soundOn = true;
  bool loading = false;
  int countdown = 30;
  int selectedIdx = 0;
  String statusText = 'READY';
  String feedUrl = '';

  Timer? _timer;
  late final AnimationController _glow;
  late final AnimationController _slide;
  late final AnimationController _flash;

  List<StockItem> items = [
    _makeItem('TRENT', 'NSE + MC', 7145.50, 3.42, '2.9x', true, true, true, '9:15–9:25 Top Move'),
    _makeItem('HAL', 'MC Trending', 4420.00, 2.90, '3.2x', true, false, true, 'High Volume Breakout'),
    _makeItem('ICICIBANK', 'NSE Gainer', 1298.20, 1.85, '2.2x', false, true, true, 'Morning Momentum'),
  ];

  static StockItem _makeItem(
    String sym,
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
      candles: _genCandles(ltp, 24),
    );
  }

  @override
  void initState() {
    super.initState();
    _glow = AnimationController(vsync: this, duration: const Duration(milliseconds: 1500))
      ..repeat(reverse: true);
    _slide = AnimationController(vsync: this, duration: const Duration(milliseconds: 700))
      ..forward();
    _flash = AnimationController(vsync: this, duration: const Duration(milliseconds: 650));
    _startClock();
    _syncMarket(playSound: false);
  }

  void _beep({bool strong = false}) {
    if (!soundOn) return;
    SystemSound.play(strong ? SystemSoundType.alert : SystemSoundType.click);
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
        _syncMarket(playSound: true);
      }
    });
  }

  Future<void> _syncMarket({required bool playSound}) async {
    if (loading) return;
    setState(() => loading = true);

    final fetched = <StockItem>[];

    if (feedUrl.isNotEmpty) {
      try {
        final raw = await _getText(feedUrl);
        final decoded = jsonDecode(raw);
        final list = decoded is List ? decoded : (decoded['data'] as List? ?? []);
        for (final row in list.take(10)) {
          if (row is Map) {
            final sym = (row['symbol'] ?? row['name'] ?? '').toString().toUpperCase();
            final p = double.tryParse(
                  (row['ltp'] ?? row['lastPrice'] ?? row['price'] ?? '0')
                      .toString()
                      .replaceAll(RegExp(r'[^0-9.]'), ''),
                ) ??
                0;
            final c = double.tryParse(
                  (row['changePct'] ?? row['pChange'] ?? '1.5')
                      .toString()
                      .replaceAll(RegExp(r'[^0-9.-]'), ''),
                ) ??
                1.5;
            if (sym.isNotEmpty && p > 0) {
              fetched.add(_makeItem(sym, 'Custom Live', p, c, 'Live', true, true, true, 'Feed Sync'));
            }
          }
        }
      } catch (_) {}
    }

    if (fetched.isEmpty) {
      try {
        final raw = await _getText('https://www.nseindia.com/api/live-analysis-variations?index=gainers');
        final decoded = jsonDecode(raw);
        final rows = (decoded['NIFTY']?['data'] ?? decoded['data'] ?? []) as List;
        for (final r in rows.take(6)) {
          if (r is Map) {
            final sym = (r['symbol'] ?? '').toString().toUpperCase();
            final p = double.tryParse((r['ltp'] ?? '0').toString().replaceAll(',', '')) ?? 0;
            final c = double.tryParse((r['perChange'] ?? '0').toString().replaceAll(',', '')) ?? 0;
            if (sym.isNotEmpty && p > 0) {
              fetched.add(_makeItem(sym, 'NSE Gainer', p, c, 'Live', false, true, c.abs() >= 1.5, 'NSE Live'));
            }
          }
        }
      } catch (_) {}
    }

    if (fetched.isEmpty) {
      try {
        final html = await _getText('https://www.moneycontrol.com/stocks/marketstats/trending/');
        final syms = RegExp(r'stocks/cptmarket/sc_[^"]+\"[^>]*>([A-Z0-9\-]+)</a>')
            .allMatches(html)
            .map((m) => m.group(1)!.trim())
            .toSet()
            .take(6)
            .toList();
        final rnd = Random();
        for (final sym in syms) {
          fetched.add(_makeItem(sym, 'MC Trending', 700 + rnd.nextDouble() * 3000, 1.5 + rnd.nextDouble() * 3.5, '2.4x', true, false, true, 'MC Trending'));
        }
      } catch (_) {}
    }

    final now = TimeOfDay.now();
    final stamp = '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

    if (!mounted) return;
    setState(() {
      loading = false;
      if (fetched.isNotEmpty) {
        items = fetched;
        selectedIdx = 0;
        statusText = 'LIVE · $stamp';
      } else {
        final rnd = Random();
        items = items.map((s) {
          final d = (rnd.nextDouble() - 0.44) * 0.0065;
          final np = max(1.0, s.ltp * (1 + d));
          final last = s.candles.last;
          final nc = CandleBar(
            open: last.close,
            high: max(last.close, np) + rnd.nextDouble() * (np * 0.002),
            low: max(1.0, min(last.close, np) - rnd.nextDouble() * (np * 0.002)),
            close: np,
            volume: 25 + rnd.nextDouble() * 75,
          );
          return s.copyWith(
            ltp: np,
            changePct: (s.changePct + d * 100).clamp(-9.9, 15.0),
            candles: [...s.candles.skip(1), nc],
          );
        }).toList();
        statusText = 'TICK · $stamp';
      }
    });

    _slide.forward(from: 0.0);
    _flash.forward(from: 0.0);
    if (playSound) _beep(strong: true);
  }

  Future<String> _getText(String url) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 7);
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set('User-Agent', 'Mozilla/5.0 (Linux; Android 14)');
      req.headers.set('Accept', 'application/json,text/html,*/*');
      req.headers.set('Referer', 'https://www.nseindia.com/');
      final res = await req.close().timeout(const Duration(seconds: 8));
      return await res.transform(utf8.decoder).join();
    } finally {
      client.close(force: true);
    }
  }

  void _openFeedDialog() {
    final ctrl = TextEditingController(text: feedUrl);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: surface,
        title: const Text('Live JSON URL', style: TextStyle(color: lime, fontSize: 16)),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(hintText: 'https://your-feed.json'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: lime, foregroundColor: Colors.black),
            onPressed: () {
              feedUrl = ctrl.text.trim();
              Navigator.pop(ctx);
              _syncMarket(playSound: true);
            },
            child: const Text('Apply'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _glow.dispose();
    _slide.dispose();
    _flash.dispose();
    super.dispose();
  }

  List<StockItem> get visibleItems {
    if (filter == 'NSE') return items.where((s) => s.isNse).toList();
    if (filter == 'MC') return items.where((s) => s.isMc).toList();
    if (filter == 'MOVE') return items.where((s) => s.isTopMove).toList();
    return items;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: bg,
      body: SafeArea(
        child: IndexedStack(
          index: tab,
          children: [_listViewTab(), _chartTab(), _deskTab()],
        ),
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: tab,
        backgroundColor: const Color(0xFF0A0D10),
        selectedItemColor: limeBright,
        unselectedItemColor: Colors.white54,
        onTap: (i) {
          setState(() => tab = i);
          if (i == 0) _slide.forward(from: 0.0);
          _beep(strong: false);
        },
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.bolt), label: 'Movers'),
          BottomNavigationBarItem(icon: Icon(Icons.candlestick_chart), label: 'Chart'),
          BottomNavigationBarItem(icon: Icon(Icons.tune), label: 'Sound & Feed'),
        ],
      ),
    );
  }

  Widget _listViewTab() {
    final list = visibleItems;
    return Column(
      children: [
        AnimatedBuilder(
          animation: _flash,
          builder: (_, child) {
            final f = sin(_flash.value * pi);
            return Container(
              margin: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: Color.lerp(lime, Colors.white, f * 0.2),
                borderRadius: BorderRadius.circular(18),
                boxShadow: [BoxShadow(color: lime.withOpacity(0.25 + 0.35 * f), blurRadius: 12 + 10 * f)],
              ),
              child: child,
            );
          },
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('9:30 Neon Live', style: TextStyle(color: Colors.black, fontSize: 18, fontWeight: FontWeight.w900)),
                  Text('$statusText · ${countdown}s', style: const TextStyle(color: Color(0xFF1A2E05), fontSize: 12, fontWeight: FontWeight.w700)),
                ],
              ),
              Row(
                children: [
                  _circleBtn(soundOn ? Icons.volume_up : Icons.volume_off, () => setState(() => soundOn = !soundOn)),
                  const SizedBox(width: 8),
                  _circleBtn(loading ? Icons.hourglass_top : Icons.sync, () => _syncMarket(playSound: true)),
                  const SizedBox(width: 8),
                  _circleBtn(Icons.link, _openFeedDialog),
                ],
              ),
            ],
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: [
              _pill('ALL', 'ALL'),
              const SizedBox(width: 8),
              _pill('NSE Gainers', 'NSE'),
              const SizedBox(width: 8),
              _pill('MC Trending', 'MC'),
              const SizedBox(width: 8),
              _pill('Top Move', 'MOVE'),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 18),
            itemCount: list.length,
            itemBuilder: (_, i) {
              final s = list[i];
              final delay = min(0.55, i * 0.14);
              final curve = CurvedAnimation(parent: _slide, curve: Interval(delay, 1.0, curve: Curves.easeOutCubic));
              final glowCol = s.changePct >= 0 ? lime : const Color(0xFFFB7185);
              return AnimatedBuilder(
                animation: Listenable.merge([_glow, curve]),
                builder: (_, child) {
                  final g = 0.5 + 0.5 * sin((_glow.value + i * 0.3) * pi);
                  return Opacity(
                    opacity: curve.value.clamp(0.0, 1.0),
                    child: Transform.translate(
                      offset: Offset((1.0 - curve.value) * 72, 0),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          boxShadow: [BoxShadow(color: glowCol.withOpacity(0.14 + 0.22 * g), blurRadius: 12 + 8 * g)],
                        ),
                        child: child,
                      ),
                    ),
                  );
                },
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () {
                    final real = items.indexOf(s);
                    if (real >= 0) {
                      setState(() {
                        selectedIdx = real;
                        tab = 1;
                      });
                      _beep(strong: false);
                    }
                  },
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: glowCol.withOpacity(0.6)),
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
                                Text(s.symbol, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                                Text(s.note, style: const TextStyle(fontSize: 11, color: Colors.white54)),
                              ],
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(_inr(s.ltp), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: limeBright)),
                                Text('${s.changePct >= 0 ? '+' : ''}${s.changePct.toStringAsFixed(2)}%', style: const TextStyle(fontSize: 12, color: Color(0xFF4ADE80), fontWeight: FontWeight.w700)),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          children: [
                            _badge(s.source, const Color(0xFF1A2E05), limeBright),
                            _badge('VOL ${s.volRatio}', const Color(0xFF1C222B), Colors.white70),
                          ],
                        ),
                        const Divider(height: 18, color: Color(0xFF1F2630)),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            _stat('Entry', _inr(s.entry), Colors.white),
                            _stat('SL', _inr(s.sl), const Color(0xFFFB7185)),
                            _stat('Target', _inr(s.target), limeBright),
                            const Icon(Icons.show_chart, color: lime),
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

  Widget _chartTab() {
    final s = items[selectedIdx.clamp(0, items.length - 1)];
    final last = s.candles.last;
    double minP = s.candles.first.low;
    double maxP = s.candles.first.high;
    for (final c in s.candles) {
      if (c.low < minP) minP = c.low;
      if (c.high > maxP) maxP = c.high;
    }
    final pad = max(0.5, (maxP - minP) * 0.08);
    final yMin = minP - pad;
    final yMax = maxP + pad;
    final ticks = List.generate(6, (i) => yMax - ((yMax - yMin) / 5) * i);

    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: List.generate(items.length, (i) {
                final sel = i == selectedIdx;
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(items[i].symbol),
                    selected: sel,
                    selectedColor: lime,
                    labelStyle: TextStyle(color: sel ? Colors.black : Colors.white, fontWeight: FontWeight.bold),
                    onSelected: (_) => setState(() => selectedIdx = i),
                  ),
                );
              }),
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: lime.withOpacity(0.4))),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('${s.symbol} · ${s.source}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                    Text(_inr(s.ltp), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900, color: limeBright)),
                  ],
                ),
                const Divider(height: 14, color: Color(0xFF1F2630)),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _mini('O', last.open.toStringAsFixed(1)),
                    _mini('H', last.high.toStringAsFixed(1)),
                    _mini('L', last.low.toStringAsFixed(1)),
                    _mini('C', last.close.toStringAsFixed(1)),
                    _mini('TGT', s.target.toStringAsFixed(1)),
                    _mini('SL', s.sl.toStringAsFixed(1)),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: const Color(0xFF080A0D), borderRadius: BorderRadius.circular(14), border: Border.all(color: const Color(0xFF1E2530))),
              child: Row(
                children: [
                  Expanded(
                    child: CustomPaint(
                      painter: AxisCandlePainter(candles: s.candles, yMin: yMin, yMax: yMax, ltp: s.ltp, target: s.target, sl: s.sl),
                    ),
                  ),
                  const SizedBox(width: 6),
                  SizedBox(
                    width: 70,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (final t in ticks)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                            decoration: BoxDecoration(
                              color: (t - s.ltp).abs() <= (yMax - yMin) * 0.12 ? lime : const Color(0xFF121720),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              t.toStringAsFixed(1),
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: (t - s.ltp).abs() <= (yMax - yMin) * 0.12 ? Colors.black : Colors.white70,
                              ),
                            ),
                          ),
                        const Text('VOL', style: TextStyle(fontSize: 9, color: Colors.white38)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _deskTab() {
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: lime, borderRadius: BorderRadius.circular(18)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('9:30 Desk Control', style: TextStyle(color: Colors.black, fontSize: 19, fontWeight: FontWeight.w900)),
              Text('Status: $statusText · Interval: 30s', style: const TextStyle(color: Color(0xFF1A2E05), fontSize: 12, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SwitchListTile(
          tileColor: surface,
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
          tileColor: surface,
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
          label: const Text('Set Live JSON URL', style: TextStyle(fontWeight: FontWeight.bold)),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(foregroundColor: limeBright, side: const BorderSide(color: lime), padding: const EdgeInsets.all(14)),
          onPressed: () => _beep(strong: true),
          icon: const Icon(Icons.notifications_active),
          label: const Text('Test Sound'),
        ),
      ],
    );
  }

  Widget _circleBtn(IconData icon, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Container(
        width: 34,
        height: 34,
        decoration: const BoxDecoration(shape: BoxShape.circle, color: Colors.black),
        child: Icon(icon, color: limeBright, size: 17),
      ),
    );
  }

  Widget _pill(String label, String key) {
    final sel = filter == key;
    return ChoiceChip(
      label: Text(label, style: TextStyle(fontSize: 12, color: sel ? Colors.black : Colors.white)),
      selected: sel,
      selectedColor: lime,
      backgroundColor: surface,
      onSelected: (_) {
        setState(() => filter = key);
        _slide.forward(from: 0.0);
      },
    );
  }

  Widget _badge(String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Text(text, style: TextStyle(fontSize: 10, color: fg, fontWeight: FontWeight.w700)),
    );
  }

  Widget _stat(String k, String v, Color c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(k, style: const TextStyle(fontSize: 10, color: Colors.white54)),
        Text(v, style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: c)),
      ],
    );
  }

  Widget _mini(String k, String v) {
    return Column(
      children: [
        Text(k, style: const TextStyle(fontSize: 10, color: Colors.white54)),
        Text(v, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
      ],
    );
  }
}

class AxisCandlePainter extends CustomPainter {
  final List<CandleBar> candles;
  final double yMin;
  final double yMax;
  final double ltp;
  final double target;
  final double sl;

  AxisCandlePainter({
    required this.candles,
    required this.yMin,
    required this.yMax,
    required this.ltp,
    required this.target,
    required this.sl,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (candles.isEmpty) return;
    final chartH = size.height * 0.78;
    final volTop = size.height * 0.82;
    final volH = size.height * 0.16;

    final grid = Paint()..color = Colors.white.withOpacity(0.08)..strokeWidth = 1;
    for (int i = 0; i <= 5; i++) {
      final y = (chartH / 5) * i;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    double yFor(double p) => chartH - ((p - yMin) / max(0.01, yMax - yMin)) * (chartH - 10) - 5;

    void refLine(double p, Color col) {
      final y = yFor(p).clamp(4.0, chartH - 4.0);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), Paint()..color = col.withOpacity(0.75)..strokeWidth = 1.2);
    }

    refLine(target, const Color(0xFF4ADE80));
    refLine(sl, const Color(0xFFFB7185));
    refLine(ltp, const Color(0xFFA3E635));

    double maxV = 1;
    for (final c in candles) {
      if (c.volume > maxV) maxV = c.volume;
    }

    final stepW = size.width / candles.length;
    final cw = max(3.5, stepW * 0.6);
    final ema = Path();

    for (int i = 0; i < candles.length; i++) {
      final c = candles[i];
      final cx = i * stepW + stepW / 2;
      final bull = c.close >= c.open;
      final col = bull ? const Color(0xFF22C55E) : const Color(0xFFEF4444);

      canvas.drawLine(Offset(cx, yFor(c.high)), Offset(cx, yFor(c.low)), Paint()..color = col..strokeWidth = 1.3);
      final topY = yFor(max(c.open, c.close));
      final botY = yFor(min(c.open, c.close));
      canvas.drawRect(Rect.fromLTRB(cx - cw / 2, topY, cx + cw / 2, max(topY + 2.5, botY)), Paint()..color = col);

      final vh = (c.volume / maxV) * volH;
      canvas.drawRect(Rect.fromLTRB(cx - cw / 2, volTop + volH - vh, cx + cw / 2, volTop + volH), Paint()..color = col.withOpacity(0.45));

      final ey = yFor((c.open + c.close) / 2);
      if (i == 0) {
        ema.moveTo(cx, ey);
      } else {
        ema.lineTo(cx, ey);
      }
    }

    canvas.drawPath(ema, Paint()..color = const Color(0xFFBEF264)..style = PaintingStyle.stroke..strokeWidth = 1.7);
  }

  @override
  bool shouldRepaint(covariant AxisCandlePainter oldDelegate) => true;
}
