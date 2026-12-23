import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'rmm_admin_live.dart';

typedef AdminData = Map<String, dynamic>;

class AdminSnapshot {
  final List<AdminData> rows;
  final List<AdminData> events;
  const AdminSnapshot(this.rows, this.events);

  factory AdminSnapshot.parse(dynamic result, String? uid) {
    if (uid == null || result is! Map || result['actor'] != uid) {
      throw const AdminAccessDenied();
    }
    List<AdminData> read(String key) => [
      for (final item in result[key] as List) AdminData.from(item as Map),
    ];
    return AdminSnapshot(read('rows'), read('events'));
  }
}

class AdminAccessDenied implements Exception {
  const AdminAccessDenied();
}

abstract interface class AdminApi {
  Future<AdminSnapshot> login(String email, String password);
  Future<AdminSnapshot> load();
  Future<void> change(AdminData row, String action, String reason);
  Future<void> close();
}

/// Sesi admin hanya di memori. Sesi pembeli dan penjual tidak digunakan.
class AdminServer implements AdminApi, AdminLiveSource {
  AdminServer(this.url, this.key);
  final String url, key;
  SupabaseClient? _db;

  @override
  Future<AdminSnapshot> login(String email, String password) async {
    await close();
    final db = SupabaseClient(url, key);
    _db = db;
    try {
      await db.auth
          .signInWithPassword(email: email.trim(), password: password)
          .timeout(const Duration(seconds: 25));
      if (!identical(db, _db)) throw const AdminAccessDenied();
      return await load();
    } catch (_) {
      if (identical(_db, db)) await close();
      rethrow;
    }
  }

  SupabaseClient get _session {
    final db = _db;
    if (db == null || db.auth.currentSession == null) {
      throw const AdminAccessDenied();
    }
    return db;
  }

  @override
  Stream<AdminPulse> watchAdmin() => adminPulses(_session);

  @override
  Future<AdminSnapshot> load() async {
    final db = _session;
    final result = await db
        .rpc('rmm_admin_list_v1')
        .timeout(const Duration(seconds: 20));
    return AdminSnapshot.parse(result, db.auth.currentUser?.id);
  }

  @override
  Future<void> change(AdminData row, String action, String reason) async {
    final result = await _session
        .rpc(
          'rmm_admin_decide_v1',
          params: {
            'p_uid': row['uid'],
            'p_action': action,
            'p_version': row['version'],
            'p_reason': reason.trim(),
          },
        )
        .timeout(const Duration(seconds: 25));
    if (result is! Map ||
        result['uid'] != row['uid'] ||
        result['action'] != action) {
      throw const FormatException();
    }
  }

  @override
  Future<void> close() async {
    final db = _db;
    _db = null;
    if (db == null) return;
    try {
      if (db.auth.currentSession != null) {
        await db.auth
            .signOut(scope: SignOutScope.local)
            .timeout(const Duration(seconds: 5));
      }
    } catch (_) {
      // Saat jaringan putus, jangan pertahankan sesi admin di perangkat.
    } finally {
      await db.dispose();
    }
  }
}
