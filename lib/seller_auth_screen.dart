import 'package:flutter/material.dart';

import 'seller_local_store.dart';
import 'rmm_auth.dart';

class SellerAuthScreen extends StatefulWidget {
  const SellerAuthScreen({super.key, required this.onSuccess, this.onApply});
  // RMM pengajuan akun v1.
  final VoidCallback? onApply;
  final VoidCallback onSuccess;
  @override
  State<SellerAuthScreen> createState() => _SellerAuthScreenState();
}

class _SellerAuthScreenState extends State<SellerAuthScreen> {
  static const navy = Color(0xFF174A91);
  final form = GlobalKey<FormState>();
  final phone = TextEditingController();
  final email = TextEditingController();
  final pin = TextEditingController();
  final name = TextEditingController();
  final address = TextEditingController();
  final hours = TextEditingController(text: '24 Jam');
  bool register = false;
  bool busy = false;
  bool hidePin = true;
  String? error;

  @override
  void dispose() {
    for (final c in [phone, email, pin, name, address, hours]) {
      c.dispose();
    }
    super.dispose();
  }

  String? requiredField(String? value) =>
      (value ?? '').trim().isEmpty ? 'Wajib diisi' : null;
  String? checkPhone(String? value) {
    final v = (value ?? '').trim();
    if (!RegExp(r'^08[0-9]{8,11}$').hasMatch(v))
      return 'Masukkan nomor HP 08xxxxxxxx (10-13 digit)';
    return null;
  }

  String? checkPin(String? value) {
    if (register
        ? !RmmAuth.validPassword(value ?? '')
        : (value ?? '').isEmpty) {
      return 'Password minimal 8 karakter, huruf dan angka';
    }
    return null;
  }

  Future<void> submit() async {
    if (!(form.currentState?.validate() ?? false) || busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (register) {
        final ready = await SellerLocalStore.register({
          'name': name.text.trim(),
          'phone': phone.text.trim(),
          'email': email.text.trim(),
          'password': pin.text,
          'address': address.text.trim(),
          'hours': hours.text.trim(),
        });
        if (mounted) {
          setState(() {
            register = false;
            pin.clear();
            error = ready
                ? 'Pendaftaran diterima. Tunggu persetujuan admin, lalu masuk.'
                : 'Cek email konfirmasi dan tunggu persetujuan admin sebelum masuk.';
          });
        }
        return;
      }
      await SellerLocalStore.signIn(email.text.trim(), pin.text);
      if (mounted) widget.onSuccess();
    } catch (e) {
      if (mounted)
        setState(() => error = e.toString().replaceFirst('Bad state: ', ''));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFFF4F6F9),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 470),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: Card(
              color: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(22),
              ),
              child: Padding(
                padding: const EdgeInsets.all(22),
                child: Form(
                  key: form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Icon(
                        Icons.storefront_rounded,
                        size: 62,
                        color: navy,
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'RADAR MADURA MART',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w900,
                          color: navy,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        register
                            ? 'Daftarkan akun warung'
                            : 'Masuk ke akun penjual',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.black54),
                      ),
                      const SizedBox(height: 22),
                      if (register) ...[
                        TextFormField(
                          controller: name,
                          validator: requiredField,
                          decoration: const InputDecoration(
                            labelText: 'Nama warung',
                            prefixIcon: Icon(Icons.store),
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      TextFormField(
                        controller: email,
                        keyboardType: TextInputType.emailAddress,
                        validator: (v) => RmmAuth.validEmail(v ?? '')
                            ? null
                            : 'Email tidak valid',
                        decoration: const InputDecoration(
                          labelText: 'Email',
                          prefixIcon: Icon(Icons.email_outlined),
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (register) ...[
                        TextFormField(
                          controller: phone,
                          validator: checkPhone,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'Nomor telepon',
                            hintText: '08xxxxxxxxxx',
                            prefixIcon: Icon(Icons.phone_android),
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (register) ...[
                        TextFormField(
                          controller: address,
                          validator: requiredField,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'Alamat warung',
                            prefixIcon: Icon(Icons.location_on_outlined),
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: hours,
                          validator: requiredField,
                          decoration: const InputDecoration(
                            labelText: 'Jam buka',
                            hintText: 'Contoh: 06.00 - 23.00',
                            prefixIcon: Icon(Icons.schedule),
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      TextFormField(
                        controller: pin,
                        validator: checkPin,
                        obscureText: hidePin,
                        keyboardType: TextInputType.visiblePassword,
                        decoration: InputDecoration(
                          labelText: register
                              ? 'Buat password'
                              : 'Password akun warung',
                          prefixIcon: const Icon(Icons.lock_outline),
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            onPressed: () => setState(() => hidePin = !hidePin),
                            icon: Icon(
                              hidePin ? Icons.visibility : Icons.visibility_off,
                            ),
                          ),
                        ),
                      ),
                      if (error != null) ...[
                        const SizedBox(height: 12),
                        Text(error!, style: const TextStyle(color: Colors.red)),
                      ],
                      const SizedBox(height: 18),
                      FilledButton(
                        onPressed: busy ? null : submit,
                        style: FilledButton.styleFrom(
                          backgroundColor: navy,
                          padding: const EdgeInsets.all(16),
                        ),
                        child: Text(
                          busy
                              ? 'Memproses...'
                              : (register ? 'Daftar Warung' : 'Masuk'),
                        ),
                      ),
                      TextButton(
                        onPressed: busy
                            ? null
                            : () {
                                setState(() {
                                  register = !register;
                                  error = null;
                                });
                                form.currentState?.reset();
                              },
                        child: Text(
                          register
                              ? 'Sudah punya akun? Masuk'
                              : 'Belum punya akun? Daftar warung',
                        ),
                      ),
                      const SizedBox(height: 8),
                      if (widget.onApply != null)
                        OutlinedButton(
                          onPressed: busy
                              ? null
                              : () {
                                  FocusScope.of(context).unfocus();
                                  pin.clear();
                                  widget.onApply!();
                                },
                          child: const Text(
                            'Ajukan dengan akun yang sudah ada',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      const SizedBox(height: 8),
                      const Text(
                        'Pengajuan warung memerlukan persetujuan admin.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 11, color: Colors.black54),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
