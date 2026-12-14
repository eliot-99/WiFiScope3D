import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

void main() => runApp(const WiFiScopeApp());

const _bg = Color(0xFF050807);
const _panel = Color(0xFF0B100E);
const _line = Color(0xFF29332F);
const _neon = Color(0xFF39FF6A);
const _cyan = Color(0xFF22D3EE);
const _pink = Color(0xFFFF4D8D);
const _yellow = Color(0xFFFFD23F);
const _text = Color(0xFFFAFBF7);
const _muted = Color(0xFF9FB3A8);

class WiFiScopeApp extends StatelessWidget {
  const WiFiScopeApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'WiFiScope 3D',
        debugShowCheckedModeBanner: false,
        theme: ThemeData.dark().copyWith(
          scaffoldBackgroundColor: _bg,
          colorScheme: const ColorScheme.dark(primary: _neon, surface: _panel),
        ),
        home: const HomePage(),
      );
}

// ---------- Data ----------
class Ap {
  final String ssid, bssid, caps;
  final int rssi, freq;
  final bool rtt;
  double? rttMeters;
  Ap(this.ssid, this.bssid, this.rssi, this.freq, this.caps, this.rtt);
  String get band => freq >= 5000 ? '5 GHz' : '2.4 GHz';
  int get channel => freq >= 5000 ? ((freq - 5000) ~/ 5) : ((freq - 2407) ~/ 5);
  // FSPL distance estimate: d = 10^((27.55 - 20log10(fMHz) + |rssi|)/20)
  double get estMeters {
    final v = (27.55 - 20 * (math.log(freq) / math.ln10) + rssi.abs()) / 20;
    return math.pow(10, v).toDouble().clamp(0.3, 120);
  }
}

class Sample {
  final double x, y; // room coords 0..1
  final int rssi;
  Sample(this.x, this.y, this.rssi);
}

class Block {
  String name;
  double x, y, w, h, height, atten; // 0..1 room coords, height m, attenuation dB
  Color color;
  Block(this.name, this.x, this.y, this.w, this.h, this.height, this.atten, this.color);
}

class WallSeg {
  double x1, y1, x2, y2, atten;
  WallSeg(this.x1, this.y1, this.x2, this.y2, this.atten);
}

// ---------- Signal model ----------
double segCross(double ax, double ay, double bx, double by,
    double cx, double cy, double dx, double dy) {
  double d(double px, double py, double qx, double qy, double rx, double ry) =>
      (qx - px) * (ry - py) - (qy - py) * (rx - px);
  final d1 = d(cx, cy, dx, dy, ax, ay), d2 = d(cx, cy, dx, dy, bx, by);
  final d3 = d(ax, ay, bx, by, cx, cy), d4 = d(ax, ay, bx, by, dx, dy);
  return ((d1 > 0) != (d2 > 0) && (d3 > 0) != (d4 > 0)) ? 1 : 0;
}

class RoomModel {
  double widthM = 6, depthM = 4.5, heightM = 3;
  Offset router = const Offset(0.18, 0.22);
  List<WallSeg> walls = [];
  List<Block> blocks = [];
  List<Sample> samples = [];

  void preset(String name) {
    walls = []; blocks = [];
    if (name == 'Bedroom') {
      widthM = 4.5; depthM = 3.6;
      blocks = [
        Block('Bed', .55, .55, .38, .38, .55, 3, const Color(0xFF3B5BDB)),
        Block('Wardrobe', .04, .62, .18, .34, 2.1, 6, const Color(0xFF8D6E63)),
        Block('TV', .78, .06, .18, .07, 1.1, 2, const Color(0xFF212529)),
        Block('Table', .06, .08, .2, .14, .75, 1.5, const Color(0xFFA1887F)),
      ];
      walls = [WallSeg(.48, 0, .48, .42, 12)];
    } else if (name == 'Living') {
      widthM = 6.5; depthM = 4.5;
      blocks = [
        Block('Sofa', .58, .6, .36, .2, .85, 3, const Color(0xFF2F9E44)),
        Block('TV Unit', .6, .05, .34, .1, .6, 2.5, const Color(0xFF343A40)),
        Block('Fridge', .03, .78, .13, .16, 1.8, 10, const Color(0xFFADB5BD)),
        Block('Dining', .08, .35, .26, .2, .78, 1.5, const Color(0xFFB08968)),
        Block('Shelf', .9, .3, .07, .4, 1.9, 5, const Color(0xFF795548)),
      ];
      walls = [WallSeg(.45, .45, .45, 1, 12), WallSeg(.45, .45, .72, .45, 12)];
    } else {
      widthM = 8; depthM = 6;
      blocks = [
        Block('Desk', .08, .1, .24, .14, .76, 1.5, const Color(0xFF4DABF7)),
        Block('Desk', .08, .42, .24, .14, .76, 1.5, const Color(0xFF4DABF7)),
        Block('Desk', .62, .1, .24, .14, .76, 1.5, const Color(0xFF4DABF7)),
        Block('Server', .88, .7, .09, .24, 2.0, 12, const Color(0xFF212529)),
        Block('Sofa', .4, .78, .3, .14, .85, 3, const Color(0xFF2F9E44)),
      ];
      walls = [WallSeg(.5, 0, .5, .62, 14)];
    }
  }

  /// Predicted RSSI at room point (0..1) for router Tx -30 dBm @1m, path-loss exp 3.
  double predict(double x, double y, double zM, int txRssiAt1m) {
    final dx = (x - router.dx) * widthM, dy = (y - router.dy) * depthM;
    final dz = zM - 1.4;
    final dist = math.max(0.4, math.sqrt(dx * dx + dy * dy + dz * dz));
    var rssi = txRssiAt1m - 30 * (math.log(dist) / math.ln10);
    for (final w in walls) {
      rssi -= w.atten * segCross(router.dx, router.dy, x, y, w.x1, w.y1, w.x2, w.y2);
    }
    for (final b in blocks) {
      // ray enters block rect?
      final steps = 24;
      for (var i = 1; i < steps; i++) {
        final t = i / steps;
        final px = router.dx + (x - router.dx) * t;
        final py = router.dy + (y - router.dy) * t;
        if (px >= b.x && px <= b.x + b.w && py >= b.y && py <= b.y + b.h && zM < b.height) {
          rssi -= b.atten;
          break;
        }
      }
    }
    return rssi;
  }

  /// Blend model with walk-scan samples (IDW interpolation of residuals).
  double field(double x, double y, double zM, int tx) {
    final base = predict(x, y, zM, tx);
    if (samples.isEmpty) return base;
    var wSum = 0.0, rSum = 0.0;
    for (final s in samples) {
      final d = math.sqrt(math.pow((x - s.x) * widthM, 2) + math.pow((y - s.y) * depthM, 2)) + 0.15;
      final w = 1 / (d * d);
      final residual = s.rssi - predict(s.x, s.y, 1.2, tx);
      wSum += w; rSum += w * residual;
    }
    final corr = (rSum / wSum).clamp(-25, 25);
    // fade correction far from samples
    var nearest = 99.0;
    for (final s in samples) {
      nearest = math.min(nearest,
          math.sqrt(math.pow((x - s.x) * widthM, 2) + math.pow((y - s.y) * depthM, 2)));
    }
    final fade = math.exp(-nearest / 3.5);
    return base + corr * fade;
  }
}

Color rssiColor(double rssi) {
  // -40 neon green -> -55 cyan -> -67 yellow -> -80 pink/red
  final t = ((rssi + 85) / 45).clamp(0.0, 1.0);
  if (t > 0.72) return Color.lerp(_cyan, _neon, (t - .72) / .28)!;
  if (t > 0.42) return Color.lerp(_yellow, _cyan, (t - .42) / .30)!;
  return Color.lerp(const Color(0xFFFF2222), _yellow, t / .42)!;
}

// ---------- Home ----------
class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with SingleTickerProviderStateMixin {
  static const _ch = MethodChannel('wifiscope/wifi');
  final room = RoomModel()..preset('Living');
  List<Ap> aps = [];
  Ap? selected;
  Map<String, dynamic>? conn;
  bool perm = false, scanning = false, autoRotate = true, volume = true;
  int tab = 0;
  double yaw = -0.65, pitch = 0.92, zoom = 1.0;
  double _lastScale = 1;
  Timer? _timer;
  late final AnimationController _anim;
  String presetName = 'Living';
  DateTime? lastScan;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(vsync: this, duration: const Duration(seconds: 24))
      ..addListener(() {
        if (autoRotate && tab == 0) setState(() => yaw += 0.0035);
      })
      ..repeat();
    _init();
    _timer = Timer.periodic(const Duration(seconds: 4), (_) => _refresh());
  }

  @override
  void dispose() { _timer?.cancel(); _anim.dispose(); super.dispose(); }

  Future<void> _init() async {
    try { perm = await _ch.invokeMethod('hasPermissions') ?? false; } catch (_) {}
    if (!perm) { try { await _ch.invokeMethod('requestPermissions'); } catch (_) {} }
    await _refresh();
  }

  Future<void> _refresh() async {
    if (scanning) return;
    scanning = true;
    try {
      perm = await _ch.invokeMethod('hasPermissions') ?? perm;
      final raw = await _ch.invokeMethod<List<dynamic>>('scan');
      final c = await _ch.invokeMethod<Map<dynamic, dynamic>>('connection');
      final list = (raw ?? []).map((e) {
        final m = Map<String, dynamic>.from(e as Map);
        return Ap(m['ssid'] ?? '', m['bssid'] ?? '', m['rssi'] ?? -99,
            m['frequency'] ?? 2412, m['capabilities'] ?? '', m['rttResponder'] == true);
      }).where((a) => a.ssid.isNotEmpty).toList();
      // RTT distances
      try {
        final rtt = await _ch.invokeMethod<List<dynamic>>('rtt');
        for (final e in rtt ?? []) {
          final m = Map<String, dynamic>.from(e as Map);
          for (final a in list) {
            if (a.bssid.toLowerCase() == (m['bssid'] as String).toLowerCase()) {
              a.rttMeters = (m['distanceMm'] as num) / 1000.0;
            }
          }
        }
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        aps = list;
        conn = c == null ? null : Map<String, dynamic>.from(c);
        lastScan = DateTime.now();
        selected ??= list.isEmpty ? null : list.first;
        if (selected != null) {
          final match = list.where((a) => a.bssid == selected!.bssid);
          if (match.isNotEmpty) selected = match.first;
        }
      });
    } catch (_) {} finally { scanning = false; }
  }

  int get txAt1m {
    // calibrate: if connected AP selected, back out Tx from live RSSI at est distance
    final s = selected;
    if (s == null) return -30;
    return -30;
  }

  void _addSample(Offset p) {
    final rssi = (conn?['rssi'] as int?) ?? selected?.rssi ?? -70;
    setState(() => room.samples.add(Sample(p.dx.clamp(0, 1), p.dy.clamp(0, 1), rssi)));
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      backgroundColor: _panel, duration: const Duration(seconds: 1),
      content: Text('Sample saved: $rssi dBm — 3D field updated',
          style: const TextStyle(color: _neon))));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          _header(),
          Expanded(child: tab == 0 ? _view3d() : tab == 1 ? _floorPlan() : _apList()),
          _bottomBar(),
        ]),
      ),
    );
  }

  Widget _header() {
    final c = conn;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 8),
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _line))),
      child: Row(children: [
        const Icon(Icons.wifi_tethering, color: _neon, size: 26),
        const SizedBox(width: 8),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('WiFiScope 3D', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: .4)),
          Text(c == null || (c['ssid'] as String).isEmpty
                  ? 'Not connected • ${aps.length} APs seen'
                  : '${c['ssid']} • ${c['rssi']} dBm • ${c['linkSpeed']} Mbps',
              style: const TextStyle(color: _muted, fontSize: 12), overflow: TextOverflow.ellipsis),
        ])),
        IconButton(icon: const Icon(Icons.info_outline, color: _cyan), onPressed: _info),
        IconButton(icon: const Icon(Icons.refresh, color: _neon), onPressed: _refresh),
      ]),
    );
  }

  Widget _view3d() {
    return Column(children: [
      Expanded(
        child: GestureDetector(
          onScaleStart: (_) => _lastScale = 1,
          onScaleUpdate: (d) => setState(() {
            yaw += d.focalPointDelta.dx * 0.008;
            pitch = (pitch + d.focalPointDelta.dy * 0.006).clamp(0.25, 1.45);
            zoom = (zoom * d.scale / _lastScale).clamp(0.55, 2.4);
            _lastScale = d.scale;
          }),
          child: RepaintBoundary(
            child: CustomPaint(
              size: Size.infinite,
              painter: ScenePainter(room, yaw, pitch, zoom, volume, txAt1m,
                  selected?.ssid ?? 'Router', DateTime.now().millisecondsSinceEpoch / 1000),
            ),
          ),
        ),
      ),
      _legend(),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(children: [
          Flexible(child: _chip(autoRotate ? Icons.pause : Icons.play_arrow, 'Rotate',
              () => setState(() => autoRotate = !autoRotate), autoRotate)),
          const SizedBox(width: 8),
          Flexible(child: _chip(Icons.layers, 'Volume', () => setState(() => volume = !volume), volume)),
          const SizedBox(width: 8),
          Flexible(child: _chip(Icons.my_location, 'Reset',
              () => setState(() { yaw = -0.65; pitch = 0.92; zoom = 1; }), false)),
          const Spacer(),
          Text('${room.samples.length} smp', style: const TextStyle(color: _muted, fontSize: 12)),
        ]),
      ),
      if (!perm) _permBanner(),
    ]);
  }

  Widget _chip(IconData icon, String label, VoidCallback onTap, bool active) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: active ? _neon.withOpacity(.16) : _panel,
            border: Border.all(color: active ? _neon : _line),
            borderRadius: BorderRadius.circular(20)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 16, color: active ? _neon : _muted),
            const SizedBox(width: 5),
            Flexible(child: Text(label, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: active ? _neon : _muted))),
          ]),
        ),
      );

  Widget _legend() => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          const Text('-85', style: TextStyle(color: _muted, fontSize: 11)),
          const SizedBox(width: 6),
          Expanded(child: Container(height: 8, decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(4),
            gradient: const LinearGradient(colors: [Color(0xFFFF2222), _yellow, _cyan, _neon])))),
          const SizedBox(width: 6),
          const Text('-40 dBm', style: TextStyle(color: _muted, fontSize: 11)),
          const SizedBox(width: 10),
          const Flexible(child: Text('red = dead', overflow: TextOverflow.ellipsis, style: TextStyle(color: _pink, fontSize: 11))),
        ]),
      );

  Widget _permBanner() => Container(
        margin: const EdgeInsets.all(12), padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: _pink.withOpacity(.12),
            border: Border.all(color: _pink), borderRadius: BorderRadius.circular(10)),
        child: Row(children: [
          const Icon(Icons.location_off, color: _pink),
          const SizedBox(width: 8),
          const Expanded(child: Text(
              'Android needs Location / Nearby Wi-Fi permission to scan APs. Location ON bhi lagbe.',
              style: TextStyle(fontSize: 12.5))),
          TextButton(onPressed: _init, child: const Text('Allow')),
        ]),
      );

  // ---- Floor plan editor + walk scan ----
  Widget _floorPlan() {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          for (final p in ['Bedroom', 'Living', 'Office'])
            Padding(padding: const EdgeInsets.only(right: 8),
              child: _chip(Icons.meeting_room, p,
                  () => setState(() { presetName = p; room.preset(p); }), presetName == p)),
          const Spacer(),
          if (room.samples.isNotEmpty)
            TextButton.icon(
              onPressed: () => setState(() => room.samples.clear()),
              icon: const Icon(Icons.delete_outline, size: 16, color: _pink),
              label: const Text('Clear samples', style: TextStyle(color: _pink, fontSize: 12))),
        ]),
      ),
      const Padding(
        padding: EdgeInsets.symmetric(horizontal: 16),
        child: Text('Walk-scan: jekhane dariye acho, floor plan e sei jaygay tap koro — live RSSI sample save hobe, 3D field real data diye update hobe. Router drag kore sorano jay.',
            style: TextStyle(color: _muted, fontSize: 12.5)),
      ),
      const SizedBox(height: 10),
      Expanded(child: Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(builder: (ctx, cons) {
          final w = cons.maxWidth, h = cons.maxHeight;
          Offset toRoom(Offset p) => Offset(p.dx / w, p.dy / h);
          return GestureDetector(
            onTapDown: (d) {
              final p = toRoom(d.localPosition);
              if ((p - room.router).distance > 0.07) _addSample(p);
            },
            onPanUpdate: (d) {
              final p = toRoom(d.localPosition);
              if ((p - room.router).distance < 0.12) {
                setState(() => room.router = Offset(p.dx.clamp(.03, .97), p.dy.clamp(.03, .97)));
              }
            },
            child: CustomPaint(size: Size(w, h),
                painter: FloorPainter(room, txAt1m)),
          );
        }),
      )),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        child: Text(
          'Room ${room.widthM}×${room.depthM} m • walls −12 dB • fridge −10 dB • wardrobe −6 dB • ${room.samples.length} walk samples',
          style: const TextStyle(color: _muted, fontSize: 12)),
      ),
    ]);
  }

  // ---- AP list ----
  Widget _apList() {
    if (aps.isEmpty) {
      return Center(child: Padding(padding: const EdgeInsets.all(24),
        child: Text(perm
            ? 'No APs yet — scanning… Android scan throttle kore (2 min e 4 bar), ektu wait koro.'
            : 'Permission lagbe AP scan er jonno.',
            textAlign: TextAlign.center, style: const TextStyle(color: _muted))));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: aps.length,
      itemBuilder: (_, i) {
        final a = aps[i];
        final sel = selected?.bssid == a.bssid;
        return Card(
          color: _panel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: sel ? _neon : _line)),
          child: ListTile(
            leading: Icon(Icons.router, color: rssiColor(a.rssi.toDouble())),
            title: Text(a.ssid, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(
              '${a.band} • ch ${a.channel} • ${a.rssi} dBm • ~${a.estMeters.toStringAsFixed(1)} m'
              '${a.rttMeters != null ? ' • RTT ${a.rttMeters!.toStringAsFixed(1)} m' : a.rtt ? ' • RTT ready' : ''}\n${a.bssid}',
              style: const TextStyle(color: _muted, fontSize: 12)),
            isThreeLine: true,
            trailing: sel ? const Icon(Icons.check_circle, color: _neon) : null,
            onTap: () => setState(() { selected = a; tab = 0; }),
          ),
        );
      },
    );
  }

  Widget _bottomBar() => Container(
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: _line))),
        child: Row(mainAxisAlignment: MainAxisAlignment.spaceAround, children: [
          _nav(0, Icons.view_in_ar, '3D Field'),
          _nav(1, Icons.map, 'Floor + Walk'),
          _nav(2, Icons.wifi_find, 'APs (${aps.length})'),
        ]),
      );

  Widget _nav(int i, IconData icon, String label) => InkWell(
        onTap: () => setState(() => tab = i),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: tab == i ? _neon : _muted),
            Text(label, style: TextStyle(fontSize: 11, color: tab == i ? _neon : _muted)),
          ]),
        ),
      );

  void _info() => showModalBottomSheet(
        context: context, backgroundColor: _panel,
        shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
        builder: (_) => const Padding(
          padding: EdgeInsets.all(20),
          child: SingleChildScrollView(child: Text(
            'How it works — honest version\n\n'
            '• Live AP scan: SSID, BSSID, RSSI, band, channel — real data from Android WifiManager.\n'
            '• Distance estimate: free-space path loss formula. RTT (802.11mc) distance shown when router + phone support it.\n'
            '• 3D field: log-distance propagation model + wall/furniture attenuation (ray crossing), corrected by your walk-scan samples (IDW interpolation). Red = dead zone.\n'
            '• CSI limitation: phone Wi-Fi chip does not expose raw Channel State Information to apps, so true CSI imaging (seeing through walls / people) is NOT possible on a normal phone. This app builds the 3D field from RSSI + RTT + your samples — that is real, measurable data.\n'
            '• Android throttles Wi-Fi scans (about 4 per 2 minutes), so AP list updates in steps; connected RSSI updates faster.',
            style: TextStyle(fontSize: 13.5, height: 1.45))),
        ),
      );
}

// ---------- 3D painter ----------
class _P3 {
  final double x, y, z;
  const _P3(this.x, this.y, this.z);
}

class ScenePainter extends CustomPainter {
  final RoomModel room;
  final double yaw, pitch, zoom, time;
  final bool volume;
  final int tx;
  final String routerLabel;
  ScenePainter(this.room, this.yaw, this.pitch, this.zoom, this.volume, this.tx,
      this.routerLabel, this.time);

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2, cy = size.height * 0.54;
    final scale = math.min(size.width, size.height) * 0.115 * zoom;
    Offset proj(_P3 p) {
      // centre room at origin, metres
      final x = (p.x - .5) * room.widthM, y = (p.y - .5) * room.depthM, z = p.z;
      final cyaw = math.cos(yaw), syaw = math.sin(yaw);
      final rx = x * cyaw - y * syaw;
      final ry = x * syaw + y * cyaw;
      final cp = math.cos(pitch), sp = math.sin(pitch);
      final sy = ry * cp - z * sp;
      final depth = ry * sp + z * cp;
      final persp = 14 / (14 + depth);
      return Offset(cx + rx * scale * persp, cy + sy * scale * persp);
    }
    double depthOf(_P3 p) {
      final x = (p.x - .5) * room.widthM, y = (p.y - .5) * room.depthM;
      return x * math.sin(yaw) + y * math.cos(yaw);
    }

    final paint = Paint()..style = PaintingStyle.fill;
    final linePaint = Paint()..style = PaintingStyle.stroke..strokeWidth = 1;

    // Heatmap floor tiles (painter's algorithm far->near)
    const nx = 26, ny = 20;
    final tiles = <(double, Offset, Offset, Offset, Offset, Color)>[];
    for (var i = 0; i < nx; i++) {
      for (var j = 0; j < ny; j++) {
        final x0 = i / nx, x1 = (i + 1) / nx, y0 = j / ny, y1 = (j + 1) / ny;
        final rssi = room.field((x0 + x1) / 2, (y0 + y1) / 2, 1.2, tx);
        tiles.add((depthOf(_P3((x0 + x1) / 2, (y0 + y1) / 2, 0)),
            proj(_P3(x0, y0, 0)), proj(_P3(x1, y0, 0)),
            proj(_P3(x1, y1, 0)), proj(_P3(x0, y1, 0)),
            rssiColor(rssi).withOpacity(0.82)));
      }
    }
    tiles.sort((a, b) => a.$1.compareTo(b.$1));
    for (final t in tiles) {
      final path = Path()..moveTo(t.$2.dx, t.$2.dy)..lineTo(t.$3.dx, t.$3.dy)
        ..lineTo(t.$4.dx, t.$4.dy)..lineTo(t.$5.dx, t.$5.dy)..close();
      canvas.drawPath(path, paint..color = t.$6);
    }

    // Volume layers: translucent points at heights
    if (volume) {
      final pts = <(double, Offset, Color, double)>[];
      for (final z in [0.7, 1.5, 2.3]) {
        for (var i = 0; i < 16; i++) {
          for (var j = 0; j < 12; j++) {
            final x = (i + .5) / 16, y = (j + .5) / 12;
            final rssi = room.field(x, y, z, tx);
            if (rssi < -82) continue;
            pts.add((depthOf(_P3(x, y, z)), proj(_P3(x, y, z)),
                rssiColor(rssi), 2.2 + (rssi + 85) / 22));
          }
        }
      }
      pts.sort((a, b) => a.$1.compareTo(b.$1));
      for (final p in pts) {
        canvas.drawCircle(p.$2, p.$4, paint..color = p.$3.withOpacity(0.34));
      }
    }

    // Walls (translucent slabs)
    for (final w in room.walls) {
      final a = proj(_P3(w.x1, w.y1, 0)), b = proj(_P3(w.x2, w.y2, 0));
      final a2 = proj(_P3(w.x1, w.y1, room.heightM)), b2 = proj(_P3(w.x2, w.y2, room.heightM));
      final path = Path()..moveTo(a.dx, a.dy)..lineTo(b.dx, b.dy)
        ..lineTo(b2.dx, b2.dy)..lineTo(a2.dx, a2.dy)..close();
      canvas.drawPath(path, paint..color = Colors.white.withOpacity(0.13));
      canvas.drawPath(path, linePaint..color = Colors.white.withOpacity(0.35));
    }

    // Furniture blocks sorted far->near
    final blocks = [...room.blocks]
      ..sort((a, b) => depthOf(_P3(a.x + a.w / 2, a.y + a.h / 2, 0))
          .compareTo(depthOf(_P3(b.x + b.w / 2, b.y + b.h / 2, 0))));
    for (final b in blocks) {
      final corners = [
        _P3(b.x, b.y, 0), _P3(b.x + b.w, b.y, 0),
        _P3(b.x + b.w, b.y + b.h, 0), _P3(b.x, b.y + b.h, 0)];
      final top = corners.map((c) => proj(_P3(c.x, c.y, b.height))).toList();
      final bot = corners.map(proj).toList();
      for (var i = 0; i < 4; i++) {
        final j = (i + 1) % 4;
        final path = Path()..moveTo(bot[i].dx, bot[i].dy)..lineTo(bot[j].dx, bot[j].dy)
          ..lineTo(top[j].dx, top[j].dy)..lineTo(top[i].dx, top[i].dy)..close();
        canvas.drawPath(path, paint..color = b.color.withOpacity(0.55));
      }
      final tp = Path()..moveTo(top[0].dx, top[0].dy);
      for (var i = 1; i < 4; i++) { tp.lineTo(top[i].dx, top[i].dy); }
      tp.close();
      canvas.drawPath(tp, paint..color = b.color.withOpacity(0.85));
      canvas.drawPath(tp, linePaint..color = Colors.white.withOpacity(0.25));
      _label(canvas, b.name, Offset((top[0].dx + top[2].dx) / 2, (top[0].dy + top[2].dy) / 2), 9, Colors.white70);
    }

    // Room frame
    final frame = [
      _P3(0, 0, 0), _P3(1, 0, 0), _P3(1, 1, 0), _P3(0, 1, 0)];
    for (var i = 0; i < 4; i++) {
      final j = (i + 1) % 4;
      canvas.drawLine(proj(frame[i]), proj(frame[j]),
          linePaint..color = _cyan.withOpacity(0.5)..strokeWidth = 1.4);
      canvas.drawLine(proj(_P3(frame[i].x, frame[i].y, 0)),
          proj(_P3(frame[i].x, frame[i].y, room.heightM)),
          linePaint..color = _cyan.withOpacity(0.28)..strokeWidth = 1);
    }

    // Signal rings from router (animated)
    final rp = proj(_P3(room.router.dx, room.router.dy, 1.4));
    for (var k = 0; k < 3; k++) {
      final phase = ((time * 0.45) + k / 3) % 1.0;
      canvas.drawCircle(rp, 14 + phase * 90,
          Paint()..style = PaintingStyle.stroke..strokeWidth = 2
            ..color = _neon.withOpacity(0.5 * (1 - phase)));
    }
    canvas.drawCircle(rp, 7, paint..color = _neon);
    canvas.drawCircle(rp, 12, Paint()..style = PaintingStyle.stroke
      ..strokeWidth = 2..color = _neon);
    _label(canvas, routerLabel, rp + const Offset(0, -20), 11, _neon, bold: true);

    // Sample markers
    for (final s in room.samples) {
      final p = proj(_P3(s.x, s.y, 1.2));
      canvas.drawCircle(p, 5, paint..color = Colors.white);
      canvas.drawCircle(p, 5, Paint()..style = PaintingStyle.stroke
        ..strokeWidth = 2..color = rssiColor(s.rssi.toDouble()));
      _label(canvas, '${s.rssi}', p + const Offset(0, -13), 9, Colors.white);
    }
  }

  void _label(Canvas c, String t, Offset at, double size, Color color, {bool bold = false}) {
    final tp = TextPainter(
      text: TextSpan(text: t, style: TextStyle(
          color: color, fontSize: size,
          fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
          shadows: const [Shadow(color: Colors.black, blurRadius: 4)])),
      textDirection: TextDirection.ltr)..layout();
    tp.paint(c, at - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(ScenePainter old) => true;
}

// ---------- Floor plan painter ----------
class FloorPainter extends CustomPainter {
  final RoomModel room;
  final int tx;
  FloorPainter(this.room, this.tx);

  @override
  void paint(Canvas canvas, Size size) {
    Offset pt(double x, double y) => Offset(x * size.width, y * size.height);
    final paint = Paint()..style = PaintingStyle.fill;
    const nx = 30, ny = 22;
    for (var i = 0; i < nx; i++) {
      for (var j = 0; j < ny; j++) {
        final x = (i + .5) / nx, y = (j + .5) / ny;
        final rssi = room.field(x, y, 1.2, tx);
        canvas.drawRect(
          Rect.fromLTWH(i * size.width / nx, j * size.height / ny,
              size.width / nx + 1, size.height / ny + 1),
          paint..color = rssiColor(rssi).withOpacity(0.75));
      }
    }
    for (final b in room.blocks) {
      final r = Rect.fromLTWH(b.x * size.width, b.y * size.height,
          b.w * size.width, b.h * size.height);
      canvas.drawRect(r, paint..color = b.color.withOpacity(0.9));
      canvas.drawRect(r, Paint()..style = PaintingStyle.stroke
        ..color = Colors.white54..strokeWidth = 1);
      final tp = TextPainter(
        text: TextSpan(text: b.name, style: const TextStyle(color: Colors.white, fontSize: 10)),
        textDirection: TextDirection.ltr)..layout();
      tp.paint(canvas, r.center - Offset(tp.width / 2, tp.height / 2));
    }
    for (final w in room.walls) {
      canvas.drawLine(pt(w.x1, w.y1), pt(w.x2, w.y2),
          Paint()..color = Colors.white..strokeWidth = 5..strokeCap = StrokeCap.round);
    }
    // door gaps hint: outer border
    canvas.drawRect(Offset.zero & size, Paint()..style = PaintingStyle.stroke
      ..color = Colors.white..strokeWidth = 3);
    final rp = pt(room.router.dx, room.router.dy);
    canvas.drawCircle(rp, 13, paint..color = _bg);
    canvas.drawCircle(rp, 13, Paint()..style = PaintingStyle.stroke
      ..color = _neon..strokeWidth = 2.5);
    final tp = TextPainter(
      text: const TextSpan(text: 'R', style: TextStyle(
          color: _neon, fontSize: 13, fontWeight: FontWeight.w900)),
      textDirection: TextDirection.ltr)..layout();
    tp.paint(canvas, rp - Offset(tp.width / 2, tp.height / 2));
    for (final s in room.samples) {
      final p = pt(s.x, s.y);
      canvas.drawCircle(p, 6, paint..color = Colors.white);
      canvas.drawCircle(p, 6, Paint()..style = PaintingStyle.stroke
        ..color = Colors.black..strokeWidth = 1.5);
    }
  }

  @override
  bool shouldRepaint(FloorPainter old) => true;
}
