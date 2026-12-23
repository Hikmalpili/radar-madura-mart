import 'package:flutter/material.dart';

import 'rmm_auth.dart';

String rmmDistance(int m) {
  if (m < 1000) return '$m m';
  final digits = (m % 1000)
      .toString()
      .padLeft(3, '0')
      .replaceFirst(RegExp(r'0+$'), '');
  return digits.isEmpty ? '${m ~/ 1000} km' : '${m ~/ 1000},$digits km';
}

class RmmShop {
  const RmmShop(
    this.id,
    this.name,
    this.open, {
    this.distance,
    this.fee,
    this.quote,
    this.buyerReady = false,
    this.shopReady = false,
  });
  final int? distance, fee;
  final String? quote;
  final bool buyerReady, shopReady;
  bool get quoted =>
      buyerReady &&
      shopReady &&
      distance != null &&
      fee != null &&
      quote != null;
  String get delivery {
    if (!buyerReady) return 'Atur pin alamat kirim';
    if (!shopReady) return 'Penjual belum mengatur pin warung';
    if (!quoted) return 'Ongkir belum tersedia';
    return '${rmmDistance(distance!)} · Ongkir Rp${fee.toString().replaceAllMapped(RegExp(r"(\d)(?=(\d{3})+$)"), (m) => "${m[1]}.")}';
  }

  factory RmmShop.parse(Map s) => RmmShop(
    s['id'].toString(),
    s['name'].toString(),
    s['open'] == true,
    distance: (s['distance_m'] as num?)?.toInt(),
    fee: (s['fee'] as num?)?.toInt(),
    quote: s['quote'] as String?,
    buyerReady: s['buyer_ready'] == true,
    shopReady: s['shop_ready'] == true,
  );

  final String id, name;
  final bool open;
  String get status => open ? 'Buka' : 'Tutup';
  static Future<Map<String, RmmShop>> list() async {
    final raw = await RmmAuth.db.rpc('rmm_store_directory') as List;
    return {for (final s in raw) s['id'].toString(): RmmShop.parse(s)};
  }
}

String orderLabel(String status) => switch (status) {
  'incoming' => 'Ada pesanan masuk',
  'pending' => 'Pesanan dikirim ke warung',
  'confirmed' => 'Pesanan diterima warung',
  'processing' => 'Pesanan sedang diproses',
  'shipped' => 'Pesanan siap diantar',
  'completed' => 'Pesanan selesai',
  'cancelled' => 'Pesanan dibatalkan',
  _ => 'Status pesanan berubah',
};
String shortRef(String ref) =>
    ref.length > 8 ? ref.substring(0, 8).toUpperCase() : ref;
String two(int n) => n.toString().padLeft(2, '0');
DateTime wib(DateTime at) => at.toUtc().add(const Duration(hours: 7));
String asStamp(DateTime wall) =>
    '${two(wall.day)}/${two(wall.month)}/${wall.year} · ${two(wall.hour)}:${two(wall.minute)} WIB';

class RmmNotice {
  RmmNotice(Map data)
    : id = data['id'] as String,
      order = data['order'] as String,
      event = data['event'] as String,
      store = (data['store'] ?? 'Warung').toString(),
      at = wib(DateTime.parse(data['at'])),
      seen = data['seen'] == true;
  final String id, order, event, store;
  final DateTime at;
  final bool seen;
  String get title => orderLabel(event);
  String get summary => '$title • ${shortRef(order)}';
}

// Kotak masuk dibatasi satu sesi. Muat ulang tidak memunculkan ulang pesan lama.
class RmmInbox extends ChangeNotifier {
  RmmInbox(this.account, {this.onNew, this.reader, this.stillActive});
  final String account;
  final void Function(RmmNotice)? onNew;
  final Future<List> Function(List<String>)? reader;
  final bool Function()? stillActive;
  List<RmmNotice> items = const [];
  bool initialized = false, failed = false, _closed = false;
  int _generation = 0;
  int get unread => items.where((r) => !r.seen).length;
  bool get active =>
      !_closed &&
      (stillActive?.call() ?? RmmAuth.db.auth.currentUser?.id == account);

  Future<List> _load(List<String> ids) async =>
      await RmmAuth.db.rpc('rmm_inbox_v1', params: {'p_read': ids}) as List;
  Future<void> markAll() => refresh(
    read: [
      for (final r in items)
        if (!r.seen) r.id,
    ],
  );
  Future<void> refresh({List<String> read = const []}) async {
    if (!active) return;
    final version = ++_generation;
    RmmNotice? next;
    try {
      final raw = await (reader ?? _load)(read);
      if (!active) return;
      if (version != _generation) {
        if (read.isNotEmpty) await refresh();
        return;
      }
      final known = items.map((e) => e.id).toSet();
      final rows = raw.map((r) => RmmNotice(r as Map)).toList();
      if (initialized) {
        next = rows
            .where(
              (r) => !r.seen && !known.contains(r.id) && r.event != 'pending',
            )
            .firstOrNull;
      }
      items = rows;
      initialized = true;
      failed = false;
    } catch (_) {
      if (!active || version != _generation) return;
      failed = true;
    }
    notifyListeners();
    if (next != null && active) onNew?.call(next);
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}

class RmmInboxPanel extends StatelessWidget {
  const RmmInboxPanel({super.key, required this.inbox, required this.onOrder});
  final RmmInbox inbox;
  final ValueChanged<String> onOrder;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: inbox,
    builder: (context, _) {
      const navy = Color(0xff174a91);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Pesanan (${inbox.unread} baru)',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: navy,
                ),
              ),
              if (inbox.unread > 0)
                TextButton(
                  onPressed: inbox.markAll,
                  child: const Text('Tandai semua dibaca'),
                ),
            ],
          ),
          if (inbox.failed)
            ListTile(
              title: const Text('Gagal memperbarui notifikasi.'),
              trailing: IconButton(
                onPressed: inbox.refresh,
                icon: const Icon(Icons.refresh),
              ),
            )
          else if (!inbox.initialized)
            const LinearProgressIndicator()
          else if (inbox.items.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Text('Belum ada notifikasi baru.'),
            ),
          for (final n in inbox.items)
            Card(
              elevation: 0,
              color: n.seen ? Colors.white : const Color(0xffe7eeff),
              margin: const EdgeInsets.symmetric(vertical: 4),
              child: ListTile(
                leading: Icon(
                  n.seen
                      ? Icons.notifications_none_rounded
                      : Icons.notifications_active_rounded,
                  color: navy,
                ),
                title: Text(
                  n.title,
                  style: TextStyle(
                    fontWeight: n.seen ? FontWeight.w500 : FontWeight.bold,
                    fontSize: 14,
                  ),
                ),
                subtitle: Text(
                  '${n.store} • #${shortRef(n.order)}\n${asStamp(n.at)}',
                  style: const TextStyle(fontSize: 12),
                ),
                trailing: const Icon(Icons.chevron_right, size: 18),
                onTap: () {
                  if (!n.seen) inbox.refresh(read: [n.id]);
                  onOrder(n.order);
                },
              ),
            ),
        ],
      );
    },
  );
}
