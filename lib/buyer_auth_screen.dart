import 'package:flutter/material.dart';

import 'buyer_account_store.dart';
import 'rmm_auth.dart';

import 'package:flutter/services.dart';

import 'buyer_pages.dart';

class BuyerAuthScreen extends StatefulWidget {
  const BuyerAuthScreen({super.key, required this.onSuccess});
  final VoidCallback onSuccess;
  @override
  State<BuyerAuthScreen> createState() => _BuyerAuthScreenState();
}

class _BuyerAuthScreenState extends State<BuyerAuthScreen> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController();
  final phone = TextEditingController();
  final pin = TextEditingController();
  final email = TextEditingController();
  bool register = false;
  bool busy = false;
  bool hidePin = true;
  String? error;
  @override
  void dispose() {
    name.dispose();
    phone.dispose();
    pin.dispose();
    email.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (!(form.currentState?.validate() ?? false) || busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (register) {
        final ready = await BuyerAccountStore.register(
          name.text.trim(),
          phone.text.trim(),
          email.text.trim(),
          pin.text,
        );
        if (!ready) {
          if (mounted) {
            setState(() {
              register = false;
              error = 'Cek email konfirmasi, lalu masuk kembali.';
              pin.clear();
            });
          }
          return;
        }
      } else {
        await BuyerAccountStore.signIn(email.text.trim(), pin.text);
      }
      final account = await BuyerAccountStore.current();
      BuyerLocalStore.name = account?['name'] ?? 'Sobat Madura';
      BuyerLocalStore.phone = account?['phone'] ?? '';
      BuyerLocalStore.address = await BuyerAccountStore.getAddress();
      await BuyerLocalStore.loadAccountData();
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
    appBar: AppBar(title: const Text('Akun Pembeli')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 470),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: Form(
            key: form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(
                  Icons.shopping_basket_rounded,
                  size: 68,
                  color: buyerNavy,
                ),
                const SizedBox(height: 12),
                Text(
                  register ? 'Daftar Akun Pembeli' : 'Masuk Akun Pembeli',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 24),
                if (register) ...[
                  TextFormField(
                    controller: name,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Nama lengkap',
                      prefixIcon: Icon(Icons.person),
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) =>
                        (v ?? '').trim().isEmpty ? 'Nama wajib diisi' : null,
                  ),
                  const SizedBox(height: 12),
                ],
                if (register) ...[
                  TextFormField(
                    controller: phone,
                    keyboardType: TextInputType.phone,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'Nomor telepon',
                      prefixIcon: Icon(Icons.phone),
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) =>
                        RegExp(r'^08[0-9]{8,11}$').hasMatch((v ?? '').trim())
                        ? null
                        : 'Nomor HP harus 10–13 digit, diawali 08',
                  ),
                  const SizedBox(height: 12),
                ],
                TextFormField(
                  controller: email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    prefixIcon: Icon(Icons.email_outlined),
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) =>
                      RmmAuth.validEmail(v ?? '') ? null : 'Email tidak valid',
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: pin,
                  keyboardType: TextInputType.visiblePassword,
                  obscureText: hidePin,
                  decoration: InputDecoration(
                    labelText: 'Password',
                    prefixIcon: const Icon(Icons.lock),
                    suffixIcon: IconButton(
                      onPressed: () => setState(() => hidePin = !hidePin),
                      icon: Icon(
                        hidePin ? Icons.visibility : Icons.visibility_off,
                      ),
                    ),
                    border: const OutlineInputBorder(),
                  ),
                  validator: (v) =>
                      (register
                          ? RmmAuth.validPassword(v ?? '')
                          : (v ?? '').isNotEmpty)
                      ? null
                      : 'Password minimal 8 karakter, huruf dan angka.',
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      error!,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: busy ? null : submit,
                  style: FilledButton.styleFrom(
                    backgroundColor: buyerNavy,
                    padding: const EdgeInsets.all(15),
                  ),
                  child: Text(
                    busy
                        ? 'Memproses...'
                        : (register ? 'Daftar Akun' : 'Masuk'),
                  ),
                ),
                TextButton(
                  onPressed: busy
                      ? null
                      : () => setState(() {
                          register = !register;
                          error = null;
                        }),
                  child: Text(
                    register
                        ? 'Sudah punya akun? Masuk'
                        : 'Belum punya akun? Daftar sekarang',
                  ),
                ),
                const Text(
                  'Akun menggunakan Supabase. Gunakan email aktif. Alamat dan pesanan masih simulasi lokal.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
