import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'rmm_auth.dart';
import 'rmm_tile_web.dart' if (dart.library.io) 'rmm_tile_io.dart';

const _navy = Color(0xff00336f);
const _limit = 85.051128;

class RmmPoint {
  const RmmPoint(this.lat, this.lng);
  final double lat, lng;
  String get label => '${lat.toStringAsFixed(6)}, ${lng.toStringAsFixed(6)}';
  Map<String, dynamic> get params => {'p_lat': lat, 'p_lng': lng};
  static RmmPoint? parse(String input) {
    final parts = input.trim().split(RegExp(r'\s*[,;]\s*|\s+'));
    if (parts.length != 2) return null;
    final a = double.tryParse(parts[0]), b = double.tryParse(parts[1]);
    if (a == null ||
        b == null ||
        !a.isFinite ||
        !b.isFinite ||
        a.abs() > _limit ||
        b.abs() > 180) {
      return null;
    }
    return RmmPoint(a, b);
  }

  Offset get world {
    final s = math.sin(lat * math.pi / 180);
    return Offset(
      (lng + 180) / 360,
      0.5 - math.log((1 + s) / (1 - s)) / (4 * math.pi),
    );
  }

  static RmmPoint fromWorld(Offset p) {
    final y = math.pi * (1 - 2 * p.dy.clamp(0.0, 1.0));
    final lat = math.atan((math.exp(y) - math.exp(-y)) / 2) * 180 / math.pi;
    return RmmPoint(lat.clamp(-_limit, _limit), (p.dx % 1) * 360 - 180);
  }
}

/// Pin hanya berlaku untuk alamat yang sudah dikonfirmasi pengguna.
class RmmPinField extends StatefulWidget {
  const RmmPinField({
    super.key,
    required this.address,
    required this.seller,
    required this.onChanged,
    this.enabled = true,
  });
  final TextEditingController address;
  final bool seller, enabled;
  final ValueChanged<RmmPoint?> onChanged;
  @override
  State<RmmPinField> createState() => _RmmPinFieldState();
}

class _RmmPinFieldState extends State<RmmPinField> {
  RmmPoint? point, previous;
  bool loading = true, failed = false;
  String bound = '';
  @override
  void initState() {
    super.initState();
    widget.address.addListener(check);
    load();
  }

  @override
  void dispose() {
    widget.address.removeListener(check);
    super.dispose();
  }

  void check() {
    if (point != null && bound != widget.address.text.trim()) {
      setState(() => point = null);
      widget.onChanged(null);
    }
  }

  Future<void> load() async {
    try {
      final id = RmmAuth.db.auth.currentUser?.id;
      final raw = await RmmAuth.db
          .rpc('rmm_my_pin_v1')
          .timeout(const Duration(seconds: 8));
      if (!mounted || id != RmmAuth.db.auth.currentUser?.id) return;
      if (raw is Map) {
        previous = RmmPoint(
          (raw['lat'] as num).toDouble(),
          (raw['lng'] as num).toDouble(),
        );
        bound = raw['address'].toString();
        if (bound == widget.address.text.trim()) point = previous;
      }
    } catch (_) {
      failed = true;
    }
    if (mounted) {
      setState(() => loading = false);
      widget.onChanged(point);
    }
  }

  Future<void> pick() async {
    final addr = widget.address.text.trim();
    if (addr.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Isi alamat dulu, lalu tentukan pin.')),
      );
      return;
    }
    final result = await Navigator.push<RmmPoint>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            RmmPinPage(initial: previous, seller: widget.seller, address: addr),
      ),
    );
    if (!mounted || result == null || addr != widget.address.text.trim()) {
      return;
    }
    setState(() {
      bound = addr;
      previous = point = result;
      failed = false;
    });
    widget.onChanged(result);
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.seller ? 'warung' : 'alamat kirim';
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Material(
        color: const Color(0xffedf3ff),
        borderRadius: BorderRadius.circular(14),
        child: ListTile(
          enabled: !loading && widget.enabled,
          onTap: pick,
          leading: const Icon(Icons.location_on_outlined, color: _navy),
          title: Text(
            loading
                ? 'Memuat pin…'
                : point == null
                ? 'Atur pin $label'
                : 'Ubah pin $label',
            style: const TextStyle(color: _navy, fontWeight: FontWeight.w700),
          ),
          subtitle: Text(
            loading
                ? 'Menyiapkan lokasi'
                : point?.label ??
                      (failed
                          ? 'Pin belum termuat. Pilih ulang atau buka kembali halaman.'
                          : previous == null
                          ? 'Diperlukan untuk menghitung ongkir'
                          : 'Alamat berubah. Konfirmasi ulang pin.'),
          ),
          trailing: const Icon(Icons.chevron_right, color: _navy),
        ),
      ),
    );
  }
}

class RmmPinPage extends StatefulWidget {
  const RmmPinPage({
    super.key,
    this.initial,
    this.tileBuilder = mapTile,
    required this.seller,
    required this.address,
  });
  final RmmPoint? initial;
  final Widget Function(String, Widget) tileBuilder;
  final bool seller;
  final String address;
  @override
  State<RmmPinPage> createState() => _RmmPinPageState();
}

class _RmmPinPageState extends State<RmmPinPage> {
  // Jakarta hanya pusat tampilan awal, tidak pernah disimpan otomatis.
  late RmmPoint center =
      widget.initial ?? const RmmPoint(-6.175392, 106.827153);
  late bool selected = widget.initial != null;
  late int zoom = selected ? 17 : 11;
  int startZoom = 11;
  int attempt = 0;
  bool missing = false;
  Widget _failed(int version) => Builder(
    builder: (_) {
      if (!missing) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !missing && attempt == version) {
            setState(() => missing = true);
          }
        });
      }
      return const ColoredBox(color: Color(0xffe3eaf2));
    },
  );
  Offset anchor = Offset.zero;
  double get scale => 256.0 * (1 << zoom);
  void move(Offset world, {int? level}) {
    setState(() {
      selected = true;
      center = RmmPoint.fromWorld(world);
      if (level != null) zoom = level;
    });
  }

  Future<void> manual() async {
    final result = await showDialog<RmmPoint>(
      context: context,
      builder: (_) => _CoordinateDialog(initial: selected ? center : null),
    );
    if (!mounted || result == null) return;
    setState(() {
      selected = true;
      center = result;
      zoom = 17;
    });
  }

  Widget _map(BuildContext context, BoxConstraints box) {
    final middle = Offset(box.maxWidth / 2, box.maxHeight / 2);
    final corner = center.world * scale - middle;
    final side = 1 << zoom;
    final tiles = <Widget>[];
    for (
      int x = (corner.dx / 256).floor();
      x < ((corner.dx + box.maxWidth) / 256).ceil();
      x++
    ) {
      for (
        int y = (corner.dy / 256).floor();
        y < ((corner.dy + box.maxHeight) / 256).ceil();
        y++
      ) {
        if (y < 0 || y >= side) continue;
        final path = '$zoom/${x % side}/$y';
        tiles.add(
          Positioned(
            key: ValueKey('$attempt/$zoom/$x/$y'),
            left: x * 256 - corner.dx,
            top: y * 256 - corner.dy,
            width: 256,
            height: 256,
            child: widget.tileBuilder(
              'https://tile.openstreetmap.org/$path.png',
              _failed(attempt),
            ),
          ),
        );
      }
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        IgnorePointer(
          ignoring: missing,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (e) =>
                move(center.world + (e.localPosition - middle) / scale),
            onScaleStart: (e) {
              startZoom = zoom;
              anchor = center.world + (e.localFocalPoint - middle) / scale;
            },
            onScaleUpdate: (e) {
              final z =
                  (startZoom + math.log(e.scale.clamp(0.01, 100)) / math.ln2)
                      .round()
                      .clamp(3, 19);
              move(
                anchor - (e.localFocalPoint - middle) / (256.0 * (1 << z)),
                level: z,
              );
            },
            child: ColoredBox(
              color: const Color(0xffeaf0f6),
              child: Stack(children: tiles),
            ),
          ),
        ),
        if (missing)
          Positioned(
            top: 12,
            left: 12,
            right: 72,
            child: Align(
              alignment: Alignment.topLeft,
              child: Material(
                borderRadius: BorderRadius.circular(10),
                color: Colors.white,
                elevation: 1,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Padding(
                    padding: const EdgeInsets.only(left: 10),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Peta belum lengkap. Masukkan koordinat atau coba lagi.',
                            style: TextStyle(fontSize: 12, color: _navy),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Coba lagi',
                          onPressed: () => setState(() {
                            missing = false;
                            attempt++;
                          }),
                          icon: const Icon(Icons.refresh, color: _navy),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (selected)
          IgnorePointer(
            child: Center(
              child: Transform.translate(
                offset: const Offset(0, -21),
                child: const Icon(
                  Icons.location_on,
                  size: 48,
                  color: Color(0xffbe1832),
                  shadows: [Shadow(color: Colors.white, blurRadius: 5)],
                ),
              ),
            ),
          ),
        Positioned(
          top: 12,
          right: 12,
          child: Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            elevation: 2,
            child: Column(
              children: [
                IconButton(
                  tooltip: 'Perbesar',
                  onPressed: zoom < 19 ? () => setState(() => zoom++) : null,
                  icon: const Icon(Icons.add),
                ),
                IconButton(
                  tooltip: 'Perkecil',
                  onPressed: zoom > 3 ? () => setState(() => zoom--) : null,
                  icon: const Icon(Icons.remove),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          bottom: 0,
          right: 0,
          child: Material(
            color: Colors.white,
            child: InkWell(
              onTap: () => showDialog<void>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('OpenStreetMap'),
                  content: const SelectableText(
                    '© OpenStreetMap contributors\nData peta tersedia berdasarkan Open Database License (ODbL).\n\nhttps://www.openstreetmap.org/copyright',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Tutup'),
                    ),
                  ],
                ),
              ),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 7, vertical: 5),
                child: Text(
                  '© OpenStreetMap contributors',
                  style: TextStyle(
                    fontSize: 12,
                    color: _navy,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.seller ? 'Pin warung' : 'Pin alamat kirim'),
      backgroundColor: _navy,
      foregroundColor: Colors.white,
    ),
    body: SafeArea(
      child: Column(
        children: [
          Expanded(child: LayoutBuilder(builder: _map)),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(context).height * 0.48,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      widget.address,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: _navy,
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      selected
                          ? center.label
                          : 'Ketuk lokasi atau geser peta untuk memasang pin.',
                      style: const TextStyle(fontSize: 14),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      missing
                          ? 'Untuk mengatur pin tanpa peta, gunakan koordinat.'
                          : selected
                          ? 'Geser peta hingga ujung pin tepat di lokasi.'
                          : 'Tampilan awal Jakarta. Pilih sendiri titik yang sesuai.',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Colors.black54,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: manual,
                      icon: const Icon(Icons.pin_drop_outlined),
                      label: const Text('Masukkan koordinat'),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: _navy,
                        minimumSize: const Size.fromHeight(46),
                      ),
                      onPressed: selected
                          ? () => Navigator.pop(context, center)
                          : null,
                      child: const Text('Gunakan titik ini'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _CoordinateDialog extends StatefulWidget {
  const _CoordinateDialog({this.initial});
  final RmmPoint? initial;
  @override
  State<_CoordinateDialog> createState() => _CoordinateDialogState();
}

class _CoordinateDialogState extends State<_CoordinateDialog> {
  late final input = TextEditingController(text: widget.initial?.label);
  bool error = false;
  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  void confirm() {
    final point = RmmPoint.parse(input.text);
    if (point == null) {
      setState(() => error = true);
      return;
    }
    Navigator.pop(context, point);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text('Koordinat titik'),
    content: TextField(
      controller: input,
      autofocus: true,
      onSubmitted: (_) => confirm(),
      decoration: InputDecoration(
        labelText: 'Lintang, bujur',
        hintText: '-6.200000, 106.800000',
        helperText: 'Gunakan titik untuk desimal.',
        errorText: error ? 'Periksa lintang dan bujur.' : null,
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Batal'),
      ),
      FilledButton(onPressed: confirm, child: const Text('Tampilkan')),
    ],
  );
}
