import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'rmm_auth.dart';

class BuyerAccountStore {
  static const accountsKey = 'radar_madura_buyer_accounts_v1';
  static const sessionKey = 'radar_madura_buyer_session_v1';
  static Map<String, String>? _profile;
  static String? get activeAccountId {
    final id = _profile?['id'];
    return id != null && RmmAuth.db.auth.currentUser?.id == id ? id : null;
  }

  static String? get activePhone =>
      activeAccountId == null ? null : _profile?['phone'];
  static String get addressKey =>
      'radar_madura_buyer_address_${activeAccountId ?? 'guest'}_v1';

  static Future<Map<String, String>?> current() async =>
      activeAccountId == null ? null : Map<String, String>.from(_profile!);

  static Future<Map<String, Map<String, String>>> accounts() async {
    final account = await current();
    return account == null ? {} : {account['id']!: account};
  }

  static Future<bool> _load() async {
    _profile = null;
    final row = await RmmAuth.profile();
    if (row == null || row['role'] != 'buyer') return false;
    _profile = {
      'id': row['id'].toString(),
      'name': (row['full_name'] ?? '').toString(),
      'phone': (row['phone'] ?? '').toString(),
      'email': RmmAuth.db.auth.currentUser?.email ?? '',
    };
    return true;
  }

  static Future<bool> restoreSession() async {
    try {
      return await _load();
    } catch (_) {
      _profile = null;
      return false;
    }
  }

  static Future<void> signIn(String email, String password) async {
    _profile = null;
    await RmmAuth.login(email, password);
    try {
      if (!await _load()) {
        throw StateError(
          'Akun ini bukan akun pembeli. Pilih peran yang sesuai.',
        );
      }
    } catch (_) {
      await RmmAuth.signOut();
      rethrow;
    }
  }

  /// Returns false when email confirmation is required.
  static Future<bool> register(
    String name,
    String phone,
    String email,
    String password,
  ) async {
    _profile = null;
    final ready = await RmmAuth.register(email, password, {
      'full_name': name,
      'phone': phone,
      'requested_role': 'buyer',
    });
    if (!ready) return false;
    try {
      if (!await _load()) throw StateError('Profil pembeli belum tersedia.');
      return true;
    } catch (_) {
      await RmmAuth.signOut();
      rethrow;
    }
  }

  static Future<void> update({
    required String name,
    required String phone,
    String? pin,
  }) async {
    final id = activeAccountId;
    if (id == null) throw StateError('Silakan login kembali.');
    if (pin != null && pin.isNotEmpty) {
      if (!RmmAuth.validPassword(pin))
        throw StateError('Password minimal 8 karakter, huruf dan angka.');
      await RmmAuth.db.auth.updateUser(UserAttributes(password: pin));
      return;
    }
    final row = await RmmAuth.db
        .from('profiles')
        .update({
          'full_name': name,
          'phone': phone,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        })
        .eq('id', id)
        .select('id')
        .maybeSingle();
    if (row == null || !await _load())
      throw StateError('Profil gagal diperbarui.');
  }

  // Online default address. Cache only an address successfully read from server.
  static Future<String> getAddress() async {
    final id = activeAccountId;
    if (id == null) return '';
    final prefs = await SharedPreferences.getInstance();
    final key = 'rmm_online_address_${id}_v2';
    try {
      final value = (await RmmAuth.db.rpc('rmm_get_address') ?? '').toString();
      if (activeAccountId != id) return '';
      await prefs.setString(key, value);
      return value;
    } catch (_) {
      // Avoid trapping the existing session restore screen on a network error.
      return activeAccountId == id ? (prefs.getString(key) ?? '') : '';
    }
  }

  static Future<void> saveAddress(String address) async {
    final id = activeAccountId;
    if (id == null) throw StateError('Silakan login kembali.');
    final result = await RmmAuth.db.rpc(
      'rmm_save_address',
      params: {'p_address': address.trim()},
    );
    if (activeAccountId != id) throw StateError('Sesi berubah.');
    await (await SharedPreferences.getInstance()).setString(
      'rmm_online_address_${id}_v2',
      (result ?? '').toString(),
    );
  }

  static Future<void> signOut() async {
    await RmmAuth.signOut();
    _profile = null;
    await (await SharedPreferences.getInstance()).remove(sessionKey);
  }
}
