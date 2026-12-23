import 'package:supabase_flutter/supabase_flutter.dart';

/// Server-side profiles.role is the source of authorization.
class RmmAuth {
  static SupabaseClient get db => Supabase.instance.client;

  static Future<Map<String, dynamic>?> profile() async {
    final user = db.auth.currentUser;
    if (user == null || db.auth.currentSession == null) return null;
    final row = await db
        .from('profiles')
        .select('id,full_name,phone,role')
        .eq('id', user.id)
        .maybeSingle();
    if (db.auth.currentUser?.id != user.id) return null;
    return row;
  }

  static Future<void> signOut() async {
    if (db.auth.currentSession != null) {
      await db.auth.signOut(scope: SignOutScope.local);
    }
  }

  static Future<void> login(String email, String password) async {
    await signOut();
    await db.auth.signInWithPassword(email: email.trim(), password: password);
  }

  static Future<bool> register(
    String email,
    String password,
    Map<String, dynamic> data,
  ) async {
    await signOut();
    final result = await db.auth.signUp(
      email: email.trim(),
      password: password,
      data: data,
    );
    return result.session != null;
  }

  static bool validEmail(String value) =>
      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value.trim());

  static bool validPassword(String value) =>
      value.length >= 8 &&
      RegExp(r'[A-Za-z]').hasMatch(value) &&
      RegExp(r'[0-9]').hasMatch(value);
}
