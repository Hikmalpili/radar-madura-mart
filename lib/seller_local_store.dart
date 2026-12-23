import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'rmm_auth.dart';
import 'rmm_pin.dart';
import 'rmm_catalog.dart';

class SellerLocalStore {
  static const legacyProductKey = 'radar_madura_seller_products_v1';
  static const legacySalesKey = 'radar_madura_seller_sales_v1';
  static const legacyShopKey = 'radar_madura_seller_shop_v1';
  static String? _id;
  static String? _phone;
  static String? get activeAccountId =>
      _id != null && RmmAuth.db.auth.currentUser?.id == _id ? _id : null;
  static String? get activePhone => activeAccountId == null ? null : _phone;
  static String get productKey =>
      'radar_madura_seller_products_${activeAccountId ?? 'guest'}_v1';
  static String get salesKey =>
      'radar_madura_seller_sales_${activeAccountId ?? 'guest'}_v1';
  static String get shopKey =>
      'radar_madura_seller_shop_${activeAccountId ?? 'guest'}_v1';
  static const accountsKey = 'radar_madura_seller_online_directory_v1';
  static const sessionKey = 'radar_madura_seller_session_v1';

  // Local directory for the existing demo order bridge, never a login source.
  static Future<Map<String, Map<String, String>>> accounts() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(
        accountsKey,
      );
      if (raw == null) return {};
      return (jsonDecode(raw) as Map).map(
        (k, v) => MapEntry(k.toString(), Map<String, String>.from(v as Map)),
      );
    } catch (_) {
      return {};
    }
  }

  static Future<void> _cacheShop(String id, Map<String, String> data) async {
    final p = await SharedPreferences.getInstance();
    await p.setString('radar_madura_seller_shop_${id}_v1', jsonEncode(data));
    final directory = await accounts();
    directory[id] = {'name': data['name'] ?? ''};
    await p.setString(accountsKey, jsonEncode(directory));
  }

  static Future<bool> _load() async {
    _id = null;
    _phone = null;
    final profile = await RmmAuth.profile();
    if (profile == null || profile['role'] != 'seller') return false;
    final id = profile['id'].toString();
    final row = await RmmAuth.db
        .from('stores')
        .select('store_name,phone,address,opening_hours')
        .eq('owner_id', id)
        .maybeSingle();
    if (row == null) throw StateError('Profil warung belum dibuat oleh admin.');
    if (RmmAuth.db.auth.currentUser?.id != id) return false;
    final shop = <String, String>{
      'name': (row['store_name'] ?? '').toString(),
      'phone': (row['phone'] ?? profile['phone'] ?? '').toString(),
      'address': (row['address'] ?? '').toString(),
      'hours': (row['opening_hours'] ?? '24 Jam').toString(),
    };
    await _cacheShop(id, shop);
    _id = id;
    _phone = shop['phone'];
    return true;
  }

  static Future<bool> restoreSession() async {
    try {
      return await _load();
    } catch (_) {
      _id = null;
      _phone = null;
      return false;
    }
  }

  static Future<void> signIn(String email, String password) async {
    _id = null;
    _phone = null;
    await RmmAuth.login(email, password);
    try {
      if (!await _load()) {
        // RMM admin v1. Hanya alasan milik pemohon pada sesi ini.
        String reason = '';
        try {
          final note = await RmmAuth.db
              .rpc('rmm_my_review_v1')
              .timeout(const Duration(seconds: 8));
          if (note is String) reason = note.trim();
        } catch (_) {
          // Login lama tetap berfungsi sebelum SQL admin dipasang.
        }
        if (reason.isNotEmpty) {
          throw StateError(
            'Pengajuan warung ditolak. Alasan dari admin: $reason',
          );
        }
        throw StateError(
          'Akun bukan penjual aktif. Jika baru mendaftar, hubungi admin untuk persetujuan.',
        );
      }
    } catch (_) {
      await RmmAuth.signOut();
      rethrow;
    }
  }

  static Future<void> signOut() async {
    await RmmAuth.signOut();
    _id = null;
    _phone = null;
    await (await SharedPreferences.getInstance()).remove(sessionKey);
  }

  static Future<bool> register(Map<String, String> account) async {
    _id = null;
    _phone = null;
    final ready = await RmmAuth.register(
      account['email']!,
      account['password']!,
      {
        'full_name': account['name'],
        'phone': account['phone'],
        'requested_role': 'seller',
        'store_name': account['name'],
        'store_address': account['address'],
        'opening_hours': account['hours'],
      },
    );
    if (ready) await RmmAuth.signOut();
    return ready;
  }

  static Future<List<Map<String, dynamic>>> _list(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final value = prefs.getString(key);
      if (value == null) return [];
      return (jsonDecode(value) as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<List<Map<String, dynamic>>> products() async {
    if (activeAccountId == null) return [];
    return RmmCatalog.sellerProducts();
  }

  static Future<List<Map<String, dynamic>>> sales() async {
    if (activeAccountId == null) return [];
    final online = await RmmCatalog.posSales();
    final local = await _list(salesKey);
    final ids = online.map((s) => s['id']).toSet();
    return [...online, ...local.where((s) => !ids.contains(s['id']))]..sort(
      (a, b) => (DateTime.tryParse('${b['timestamp']}') ?? DateTime(1970))
          .compareTo(DateTime.tryParse('${a['timestamp']}') ?? DateTime(1970)),
    );
  }

  static Future<void> addSale(Map<String, dynamic> sale) async {
    final list = await _list(salesKey);
    list.insert(0, sale);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(salesKey, jsonEncode(list));
  }

  static Future<Map<String, String>> shop() async {
    try {
      final p = await SharedPreferences.getInstance();
      final v = p.getString(shopKey);
      if (v == null) return {};
      return Map<String, String>.from(jsonDecode(v) as Map);
    } catch (_) {
      return {};
    }
  }

  static Future<void> saveShop(Map<String, String> shop, RmmPoint point) async {
    final id = activeAccountId;
    if (id == null) throw StateError('Silakan login kembali.');
    if ((shop['name'] ?? '').trim().isEmpty ||
        (shop['address'] ?? '').trim().isEmpty) {
      throw StateError('Nama dan alamat warung wajib diisi.');
    }
    final key = await RmmAuth.db.rpc(
      'rmm_save_shop_pin_v1',
      params: {
        'p_name': shop['name'],
        'p_address': shop['address'],
        'p_hours': shop['hours'],
        ...point.params,
      },
    );
    if (key == null || activeAccountId != id) {
      throw StateError('Periksa sesi dan muat ulang profil.');
    }
    await _cacheShop(id, {...shop, 'phone': _phone ?? ''});
  }

  static bool isToday(String iso) {
    final d = DateTime.tryParse(iso)?.toLocal();
    final n = DateTime.now();
    return d != null &&
        d.year == n.year &&
        d.month == n.month &&
        d.day == n.day;
  }

  static String money(int value) {
    final s = value.toString();
    final b = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      b.write(s[i]);
      final r = s.length - i - 1;
      if (r > 0 && r % 3 == 0) b.write('.');
    }
    return 'Rp${b.toString()}';
  }
}
