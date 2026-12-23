import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'rmm_auth.dart';

/// Formulir untuk akun email baru yang sudah dibuat di Authentication.
/// Metadata hanya mengisi antrean. Akses penjual tetap diputuskan oleh admin.
class AjuanWarung {
  const AjuanWarung({
    required this.email,
    required this.name,
    required this.phone,
    required this.address,
    required this.hours,
  });

  final String email, name, phone, address, hours;

  Map<String, String> get fields => {
    'requested_role': 'seller',
    'store_name': name,
    'phone': phone,
    'store_address': address,
    'opening_hours': hours,
  };

  String? validate() {
    if (!RmmAuth.validEmail(email)) return 'Periksa alamat email.';
    if (name.trim().isEmpty || name.runes.length > 120) {
      return 'Isi nama warung, maksimal 120 karakter.';
    }
    if (!RegExp(r'^08[0-9]{8,11}$').hasMatch(phone)) {
      return 'Gunakan nomor HP dengan awalan 08, 10–13 digit.';
    }
    if (address.trim().isEmpty || address.runes.length > 500) {
      return 'Isi alamat, maksimal 500 karakter.';
    }
    if (hours.trim().isEmpty || hours.runes.length > 100) {
      return 'Isi jam buka, maksimal 100 karakter.';
    }
    return null;
  }
}

class CatatanAjuan implements Exception {
  const CatatanAjuan(this.message);
  final String message;
}

typedef KirimAjuan = Future<void> Function(AjuanWarung data, String password);

class LayananAjuan {
  const LayananAjuan(this.create);
  final SupabaseClient Function() create;
  static const _wait = Duration(seconds: 20);

  Future<void> kirim(AjuanWarung data, String password) async {
    final warning = data.validate();
    if (warning != null) throw CatatanAjuan(warning);
    if (password.isEmpty) throw const CatatanAjuan('Isi password akun.');
    // Klien terpisah, tidak menggunakan sesi pembeli, penjual atau admin.
    final db = create();
    try {
      final login = await db.auth
          .signInWithPassword(email: data.email, password: password)
          .timeout(_wait);
      final user = login.user;
      if (user == null ||
          user.id != db.auth.currentUser?.id ||
          user.isAnonymous ||
          user.email?.toLowerCase() != data.email.toLowerCase() ||
          user.emailConfirmedAt == null ||
          (user.newEmail ?? '').isNotEmpty) {
        throw const CatatanAjuan(
          'Pastikan email sudah dikonfirmasi dan tidak sedang diganti.',
        );
      }
      final profile = await db
          .from('profiles')
          .select('id,role')
          .eq('id', user.id)
          .maybeSingle()
          .timeout(_wait);
      if (profile == null || profile['id'] != user.id) {
        throw const CatatanAjuan(
          'Profil belum tersedia. Minta pengelola memeriksa profil akun baru di Supabase.',
        );
      }
      if (profile['role'] == 'seller') {
        throw const CatatanAjuan(
          'Akun ini sudah menjadi penjual. Kembali dan pilih Masuk.',
        );
      }
      if (profile['role'] != 'buyer') {
        throw const CatatanAjuan('Pilih akun baru khusus warung.');
      }
      final meta = user.userMetadata ?? const <String, dynamic>{};
      final request = meta['requested_role'];
      if (request == 'seller') {
        final reason = await db.rpc('rmm_my_review_v1').timeout(_wait);
        if (reason is String && reason.trim().isNotEmpty) {
          throw CatatanAjuan(
            'Pengajuan ditolak. Alasan dari admin: ${reason.trim()}',
          );
        }
        throw const CatatanAjuan(
          'Pengajuan sudah ada. Minta admin memeriksa menu Pengajuan.',
        );
      }
      if ((request != null && request != '') ||
          (meta['store_name'] ?? '') != '') {
        throw const CatatanAjuan(
          'Gunakan akun baru khusus warung. Akun yang sudah terdaftar tidak diubah.',
        );
      }
      // Admin aplikasi juga dapat memiliki profil buyer. Cek prosedur yang
      // sudah terpasang dan berhenti bila server tidak dapat memastikan status.
      try {
        await db.rpc('rmm_admin_list_v1').timeout(_wait);
        throw const CatatanAjuan('Akun admin tidak dapat mengajukan warung.');
      } on PostgrestException catch (e) {
        if (e.code != '42501' || e.message != 'Akses admin tidak tersedia.') {
          rethrow;
        }
      }
      final stores = await db
          .from('stores')
          .select('id')
          .eq('owner_id', user.id)
          .limit(1)
          .timeout(_wait);
      if (stores.isNotEmpty) {
        throw const CatatanAjuan('Akun ini sudah memiliki warung.');
      }
      if (db.auth.currentUser?.id != user.id) {
        throw const CatatanAjuan('Sesi berubah. Silakan masuk lagi.');
      }
      final update = <String, String>{
        ...data.fields,
        if ((meta['full_name'] ?? '') == '') 'full_name': data.name,
      };
      final saved =
          (await db.auth
                  .updateUser(UserAttributes(data: update))
                  .timeout(_wait))
              .user;
      if (saved == null ||
          saved.id != user.id ||
          !data.fields.entries.every(
            (entry) => saved.userMetadata?[entry.key] == entry.value,
          )) {
        throw const CatatanAjuan(
          'Pengiriman belum bisa dipastikan. Cek Pengajuan di dashboard admin sebelum mencoba lagi.',
        );
      }
    } finally {
      try {
        if (db.auth.currentSession != null) {
          await db.auth
              .signOut(scope: SignOutScope.local)
              .timeout(const Duration(seconds: 5));
        }
      } catch (_) {
        // Lepaskan klien sementara meskipun sambungan terputus.
      } finally {
        await db.dispose();
      }
    }
  }
}

String pesanAjuan(Object problem) {
  if (problem is CatatanAjuan) return problem.message;
  if (problem is AuthException) {
    if (problem.code == 'email_not_confirmed') {
      return 'Email belum dikonfirmasi. Buka email verifikasi terlebih dahulu.';
    }
    if (problem.code == 'invalid_credentials') {
      return 'Email atau password belum cocok. Gunakan password saat akun dibuat.';
    }
    if (problem.statusCode == '429') {
      return 'Terlalu banyak percobaan. Tunggu sebelum mencoba lagi.';
    }
  }
  if (problem is PostgrestException) {
    return 'Status akun belum dapat diperiksa. Pastikan paket admin sudah aktif.';
  }
  return 'Pengajuan belum dapat dipastikan. Periksa koneksi dan menu Pengajuan sebelum mencoba lagi.';
}

class AjukanWarungScreen extends StatefulWidget {
  const AjukanWarungScreen({super.key, required this.kirim});
  final KirimAjuan kirim;

  @override
  State<AjukanWarungScreen> createState() => _AjukanWarungScreenState();
}

class _AjukanWarungScreenState extends State<AjukanWarungScreen> {
  static const navy = Color(0xFF00336F);
  final email = TextEditingController();
  final password = TextEditingController();
  final name = TextEditingController();
  final phone = TextEditingController();
  final address = TextEditingController();
  final hours = TextEditingController(text: '24 Jam');
  bool busy = false, sent = false;
  String? problem;

  @override
  void dispose() {
    for (final controller in [email, password, name, phone, address, hours]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> submit() async {
    if (busy || sent) return;
    FocusScope.of(context).unfocus();
    final data = AjuanWarung(
      email: email.text.trim(),
      name: name.text.trim(),
      phone: phone.text.trim(),
      address: address.text.trim(),
      hours: hours.text.trim(),
    );
    final warning =
        data.validate() ??
        (password.text.isEmpty ? 'Isi password akun.' : null);
    if (warning != null) {
      setState(() => problem = warning);
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Kirim pengajuan?'),
        scrollable: true,
        content: Text(
          '${data.name}\n${data.email}\n${data.phone}\n${data.address}\n${data.hours}\n\nAdmin akan memeriksa data warung ini.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Ya, kirim'),
          ),
        ],
      ),
    );
    if (!mounted || ok != true || busy) return;
    setState(() {
      busy = true;
      problem = null;
    });
    try {
      await widget.kirim(data, password.text);
      if (mounted) {
        setState(() {
          sent = true;
        });
      }
    } catch (e) {
      if (mounted) setState(() => problem = pesanAjuan(e));
    } finally {
      if (mounted) {
        password.clear();
        setState(() => busy = false);
      }
    }
  }

  Widget field(
    String label,
    TextEditingController controller,
    IconData icon, {
    TextInputType? type,
    bool secret = false,
    int lines = 1,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: TextField(
        controller: controller,
        enabled: !busy,
        obscureText: secret,
        autocorrect: false,
        enableSuggestions: !secret,
        keyboardType: type,
        maxLines: lines,
        decoration: InputDecoration(
          labelText: label,
          prefixIcon: Icon(icon, color: navy),
          filled: true,
          fillColor: Colors.white,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        backgroundColor: const Color(0xfff9f9ff),
        appBar: AppBar(
          title: const Text('Pengajuan warung'),
          foregroundColor: navy,
          backgroundColor: Colors.white,
        ),
        body: SafeArea(
          child: Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 500),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 22, 20, 30),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (sent) ...[
                      const SizedBox(height: 30),
                      const Icon(
                        Icons.check_circle_rounded,
                        color: Color(0xff14704c),
                        size: 58,
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Pengajuan terkirim',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 22,
                          color: navy,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '${name.text.trim()} menunggu persetujuan admin. Setelah disetujui, masuk dengan email dan password yang sama.',
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 24),
                      FilledButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Kembali ke login'),
                      ),
                    ] else ...[
                      const Text(
                        'Gunakan akun yang sudah ada',
                        style: TextStyle(
                          fontSize: 21,
                          fontWeight: FontWeight.w800,
                          color: navy,
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Untuk akun baru yang emailnya sudah dikonfirmasi dan belum pernah mengajukan warung.',
                        style: TextStyle(
                          height: 1.45,
                          color: Color(0xff505c6b),
                        ),
                      ),
                      const SizedBox(height: 20),
                      field(
                        'Email',
                        email,
                        Icons.email_outlined,
                        type: TextInputType.emailAddress,
                      ),
                      field(
                        'Password akun',
                        password,
                        Icons.lock_outline,
                        type: TextInputType.visiblePassword,
                        secret: true,
                      ),
                      const SizedBox(height: 6),
                      const Text(
                        'Data warung',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                          color: navy,
                        ),
                      ),
                      const SizedBox(height: 12),
                      field('Nama warung', name, Icons.storefront),
                      field(
                        'Nomor telepon',
                        phone,
                        Icons.phone_outlined,
                        type: TextInputType.phone,
                      ),
                      field(
                        'Alamat warung',
                        address,
                        Icons.location_on_outlined,
                        type: TextInputType.multiline,
                        lines: 2,
                      ),
                      field('Jam buka', hours, Icons.schedule),
                      if (problem != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            problem!,
                            style: const TextStyle(color: Color(0xFFB90B21)),
                          ),
                        ),
                      FilledButton(
                        onPressed: busy ? null : submit,
                        style: FilledButton.styleFrom(
                          backgroundColor: navy,
                          padding: const EdgeInsets.all(16),
                        ),
                        child: Text(busy ? 'Mengirim...' : 'Kirim pengajuan'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
