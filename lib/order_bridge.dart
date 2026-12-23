import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'rmm_auth.dart';

/// Online marketplace orders. Local demo orders are deliberately not migrated.
class OrderBridge {
  static const _labels = <String, String>{
    'pending': 'Pesanan Baru',
    'confirmed': 'Diterima',
    'processing': 'Diproses',
    'shipped': 'Siap Diantar',
    'completed': 'Selesai',
    'cancelled': 'Dibatalkan',
  };

  static List<String> allowedStatuses(String current) => switch (current) {
    'Pesanan Baru' => [current, 'Diterima', 'Dibatalkan'],
    'Diterima' => [current, 'Diproses', 'Dibatalkan'],
    'Diproses' => [current, 'Siap Diantar', 'Dibatalkan'],
    'Siap Diantar' => [current, 'Selesai'],
    _ => [current],
  };

  static Future<List<Map<String, dynamic>>> _list(bool seller) async {
    final uid = RmmAuth.db.auth.currentUser?.id;
    if (uid == null) return [];
    final raw = await RmmAuth.db.rpc(
      'rmm_list_orders',
      params: {'p_as_seller': seller},
    );
    if (RmmAuth.db.auth.currentUser?.id != uid) return [];
    return (raw as List).map((value) {
      final order = Map<String, dynamic>.from(value as Map);
      order['status'] = _labels[order['status']] ?? order['status'].toString();
      order['total'] = (order['total'] as num).toInt();
      order['items'] = (order['items'] as List).map((v) {
        final item = Map<String, dynamic>.from(v as Map);
        item['price'] = (item['price'] as num).toInt();
        item['qty'] = (item['qty'] as num).toInt();
        item['subtotal'] = (item['subtotal'] as num).toInt();
        return item;
      }).toList();
      return order;
    }).toList();
  }

  static Future<List<Map<String, dynamic>>> forBuyer() => _list(false);
  static Future<List<Map<String, dynamic>>> forSeller() => _list(true);

  static Future<void> updateStatus(String id, String status) async {
    final matches = _labels.entries.where((e) => e.value == status);
    if (matches.isEmpty) throw StateError('Status tidak valid.');
    await RmmAuth.db.rpc(
      'rmm_update_order_status',
      params: {'p_order_id': id, 'p_status': matches.single.key},
    );
  }

  static Future<List<String>> checkout(
    List<Map<String, dynamic>> items,
    String address,
  ) async {
    final uid = RmmAuth.db.auth.currentUser?.id;
    if (uid == null) throw StateError('Silakan login kembali.');
    final ordered = [...items]
      ..sort((a, b) => a['id'].toString().compareTo(b['id'].toString()));
    final signature = jsonEncode({'items': ordered, 'address': address.trim()});
    final prefs = await SharedPreferences.getInstance();
    final key = 'rmm_pending_checkout_${uid}_v2';
    String? requestId;
    String? previousId;
    final saved = prefs.getString(key);
    if (saved != null) {
      try {
        final previous = jsonDecode(saved) as Map;
        previousId = previous['id'] as String?;
        if (previous['signature'] == signature) requestId = previousId;
      } catch (_) {
        /* Ignore invalid legacy cache. */
      }
      if (requestId == null) {
        if (previousId != null) {
          final result = await RmmAuth.db.rpc(
            'rmm_checkout_result',
            params: {'p_request_id': previousId},
          );
          if (result is List && result.isNotEmpty) {
            await prefs.remove(key);
            throw StateError(
              'Checkout sebelumnya sudah tercatat. Periksa Pesanan Saya sebelum membuat pesanan baru.',
            );
          }
        }
        throw StateError(
          'Checkout sebelumnya belum terkonfirmasi. Periksa Pesanan Saya, atau ulangi dengan keranjang dan alamat sebelumnya.',
        );
      }
    }
    final random = Random.secure();
    final request =
        requestId ??
        '${DateTime.now().microsecondsSinceEpoch}-${List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
    final stored = await prefs.setString(
      key,
      jsonEncode({'id': request, 'signature': signature}),
    );
    if (!stored) throw StateError('Gagal menyimpan ID checkout. Coba kembali.');
    if (RmmAuth.db.auth.currentUser?.id != uid)
      throw StateError('Sesi berubah. Silakan login kembali.');
    dynamic raw;
    try {
      raw = await RmmAuth.db.rpc(
        'rmm_checkout',
        params: {
          'p_request_id': request,
          'p_items': ordered,
          'p_address': address.trim(),
        },
      );
    } on PostgrestException catch (e) {
      // SQL errors below are definitive rollback, unlike a lost network response.
      final code = e.code ?? '';
      if (code == 'P0001' ||
          code.startsWith('22') ||
          code.startsWith('23') ||
          code.startsWith('40')) {
        await prefs.remove(key);
      }
      rethrow;
    }
    final ids = (raw as List).map((v) => v.toString()).toList();
    if (ids.isEmpty)
      throw StateError(
        'Server belum mengembalikan nomor pesanan. Ulangi checkout yang sama.',
      );
    await prefs.remove(key);
    return ids;
  }
}
