import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'rmm_admin.dart';
import 'rmm_admin_live.dart';
import 'rmm_warung.dart' show wib, asStamp;

const _navy = Color(0xff00336f),
    _red = Color(0xffb90b21),
    _blue = Color(0xff174a91),
    _green = Color(0xff087053),
    _pale = Color(0xffedf3ff),
    _ink = Color(0xff131c2a),
    _muted = Color(0xff52647c),
    _line = Color(0xffdce4f0),
    _sand = Color(0xffffdf95);
const _strong = TextStyle(
  fontSize: 16,
  fontWeight: FontWeight.w800,
  color: _ink,
);
const _note = TextStyle(color: _muted, fontSize: 13, height: 1.4);
const _labels = {
  'pending': 'Pengajuan',
  'store': 'Warung',
  'rejected': 'Ditolak',
  'log': 'Aktivitas',
};
const _past = {
  'approve': 'Pengajuan disetujui',
  'reject': 'Pengajuan ditolak',
  'reopen': 'Kembali ke pengajuan',
  'open': 'Warung dibuka',
  'close': 'Warung ditutup',
};
String _text(Object? v, [String fallback = '—']) =>
    (v ?? '').toString().trim().isEmpty ? fallback : v.toString();
String _stamp(dynamic value) {
  final time = DateTime.tryParse('$value');
  return time == null ? '—' : asStamp(wib(time));
}

InputDecoration _input(String label, IconData icon, {Widget? end}) =>
    InputDecoration(
      labelText: label,
      prefixIcon: Icon(icon, color: _muted),
      suffixIcon: end,
      filled: true,
      fillColor: Colors.white,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: _line),
      ),
    );

class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key, required this.api});
  final AdminApi api;
  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> {
  final email = TextEditingController(),
      password = TextEditingController(),
      search = TextEditingController();
  bool busy = false, hidden = true;
  String? error;
  AdminSnapshot? data;
  String tab = 'pending', storeFilter = 'Semua';
  late final AdminApi api = widget.api;

  AdminSync? _sync;
  bool _connected = false, _stale = false;
  int _revision = 0;
  DialogRoute<String>? _dialog;

  void _stopSync() {
    ++_revision;
    _sync?.close();
    _sync = null;
    _connected = _stale = false;
  }

  void _beginSync() {
    _stopSync();
    final source = api;
    if (source is! AdminLiveSource) return;
    _sync = AdminSync(
      source as AdminLiveSource,
      read: _background,
      status: (connected) {
        if (mounted && _connected != connected) {
          setState(() => _connected = connected);
        }
      },
      endSession: () {
        if (mounted && data != null) {
          unawaited(_logout('Sesi admin berakhir. Silakan masuk lagi.'));
        }
      },
    );
    _sync!.start();
  }

  // Pembacaan latar tidak menutup keyboard atau mengganti tab dan filter.
  // Hasil lama tidak boleh mengalahkan persetujuan, logout, atau login baru.
  Future<void> _background() async {
    if (!mounted || busy || data == null) return;
    final revision = _revision;
    try {
      final next = await api.load();
      if (!mounted || revision != _revision) return;
      setState(() {
        data = next;
        _stale = false;
      });
    } catch (e) {
      if (!mounted || revision != _revision) return;
      final code = e is PostgrestException ? e.code : null;
      if (e is AdminAccessDenied ||
          e is AuthException ||
          code == '42501' ||
          code == 'PGRST301' ||
          code == 'PGRST303') {
        await _logout(
          'Akses admin tidak tersedia. Periksa akun atau masuk kembali.',
        );
      } else {
        setState(() => _stale = true);
      }
    }
  }

  Future<String?> _ask(Widget page) async {
    final nav = Navigator.of(context, rootNavigator: true);
    final route = DialogRoute<String>(context: context, builder: (_) => page);
    _dialog = route;
    try {
      return await nav.push(route);
    } finally {
      if (identical(_dialog, route)) _dialog = null;
    }
  }

  bool _current(AdminData row) {
    if (!mounted || data == null || busy || error != null) return false;
    if (data!.rows.any(
      (r) =>
          r['uid'] == row['uid'] &&
          r['kind'] == row['kind'] &&
          r['version'] == row['version'],
    )) {
      return true;
    }
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        const SnackBar(
          content: Text(
            'Data sudah berubah. Periksa lagi sebelum melanjutkan.',
          ),
        ),
      );
    return false;
  }

  @override
  void dispose() {
    _stopSync();
    email.dispose();
    password.dispose();
    search.dispose();
    unawaited(api.close());
    super.dispose();
  }

  Future<void> _logout([String? reason]) async {
    if (!mounted) return;
    _stopSync();
    final dialog = _dialog;
    if (dialog != null && dialog.isActive) {
      dialog.navigator?.removeRoute(dialog);
    }
    search.clear();
    password.clear();
    email.clear();
    setState(() {
      data = null;
      busy = true;
      hidden = true;
      error = reason;
      tab = 'pending';
      storeFilter = 'Semua';
    });
    await api.close();
    if (mounted) setState(() => busy = false);
  }

  Future<void> _run({
    bool login = false,
    AdminData? row,
    String? action,
    String reason = '',
  }) async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    if (login && (!email.text.trim().contains('@') || password.text.isEmpty)) {
      setState(() => error = 'Masukkan email dan password admin.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    _sync?.busy = true;
    final revision = ++_revision;
    var saved = false;
    try {
      if (row != null && action != null) {
        await api.change(row, action, reason);
        saved = true;
      }
      if (!mounted || revision != _revision) return;
      final next = login
          ? await api.login(email.text.trim(), password.text)
          : await api.load();
      if (!mounted || revision != _revision) return;
      password.clear();
      setState(() {
        data = next;
        _stale = false;
        if (saved) {
          tab = switch (action) {
            'approve' || 'open' || 'close' => 'store',
            'reject' => 'rejected',
            _ => 'pending',
          };
          storeFilter = 'Semua';
          search.clear();
        }
      });
      if (saved) {
        ScaffoldMessenger.of(context)
          ..clearSnackBars()
          ..showSnackBar(
            SnackBar(
              content: Text(_past[action]!),
              duration: const Duration(seconds: 2),
            ),
          );
      }
    } catch (e) {
      if (!mounted || revision != _revision) return;
      final code = e is PostgrestException ? e.code : null;
      final denied =
          e is AdminAccessDenied ||
          code == '42501' ||
          code == 'PGRST301' ||
          code == 'PGRST303';
      if (denied || (e is AuthException && !login)) {
        await _logout(
          'Akses admin tidak tersedia. Periksa akun atau masuk kembali.',
        );
        return;
      }
      if (login) password.clear();
      setState(() {
        error = code == 'PGRST202'
            ? 'Fungsi admin belum tersedia. Periksa pemasangan SQL admin.'
            : login
            ? (e is AuthException
                  ? 'Email atau password belum sesuai. Pastikan email sudah dikonfirmasi.'
                  : 'Belum bisa masuk. Periksa koneksi dan coba lagi.')
            : saved
            ? 'Tersimpan, tetapi daftar belum diperbarui. Muat ulang.'
            : code == 'P0001'
            ? 'Data berubah atau syarat belum terpenuhi. Muat ulang untuk memeriksa.'
            : action == null
            ? 'Daftar belum diperbarui. Periksa koneksi.'
            : 'Perubahan belum terkonfirmasi. Muat ulang sebelum mencoba lagi.';
      });
    } finally {
      if (mounted && revision == _revision) {
        setState(() => busy = false);
        if (login && data != null) _beginSync();
        _sync?.busy = false;
      }
    }
  }

  Future<void> _details(AdminData row) async {
    if (busy || error != null) return;
    final picked = await _ask(_Detail(row));
    if (picked == null || !_current(row)) return;
    final decision = await _ask(_Confirm(row, picked));
    if (decision == null || !_current(row)) return;
    await _run(row: row, action: picked, reason: decision);
  }

  @override
  Widget build(BuildContext context) {
    final signedIn = data != null;
    return PopScope(
      canPop: !busy,
      child: Scaffold(
        backgroundColor: const Color(0xfff5f7fc),
        appBar: AppBar(
          foregroundColor: _navy,
          backgroundColor: Colors.white,
          centerTitle: false,
          titleSpacing: signedIn ? 16 : null,
          automaticallyImplyLeading: !signedIn,
          title: Text(
            signedIn ? 'Admin warung' : 'Akses admin',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19),
          ),
          bottom: busy
              ? const PreferredSize(
                  preferredSize: Size.fromHeight(3),
                  child: LinearProgressIndicator(minHeight: 3),
                )
              : null,
          actions: signedIn
              ? [
                  IconButton(
                    onPressed: busy ? null : () => _run(),
                    icon: const Icon(Icons.refresh_rounded),
                    tooltip: 'Muat ulang',
                  ),
                  IconButton(
                    onPressed: busy ? null : () => _logout(),
                    icon: const Icon(Icons.logout_rounded),
                    tooltip: 'Keluar admin',
                  ),
                  const SizedBox(width: 8),
                ]
              : null,
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: signedIn ? 820 : 490),
              child: signedIn ? _dashboard(data!) : _login(),
            ),
          ),
        ),
      ),
    );
  }

  Widget _login() => SingleChildScrollView(
    padding: const EdgeInsets.all(18),
    child: Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: _line),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              color: _navy,
            ),
            padding: const EdgeInsets.all(14),
            child: const Icon(
              Icons.admin_panel_settings_rounded,
              color: _sand,
              size: 32,
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'RADAR MADURA MART',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              letterSpacing: 1,
              color: _red,
              fontSize: 11,
            ),
          ),
          const SizedBox(height: 5),
          const Text(
            'Masuk sebagai admin',
            style: TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.w900,
              color: _navy,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Gunakan akun yang diberi akses untuk meninjau pengajuan dan mengelola warung.',
            style: _note,
          ),
          const SizedBox(height: 22),
          TextField(
            controller: email,
            enabled: !busy,
            keyboardType: TextInputType.emailAddress,
            textInputAction: TextInputAction.next,
            autocorrect: false,
            decoration: _input('Email admin', Icons.alternate_email_rounded),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: password,
            enabled: !busy,
            obscureText: hidden,
            autocorrect: false,
            enableSuggestions: false,
            onSubmitted: (_) => _run(login: true),
            decoration: _input(
              'Password',
              Icons.lock_outline,
              end: IconButton(
                tooltip: hidden ? 'Tampilkan password' : 'Sembunyikan password',
                onPressed: () => setState(() => hidden = !hidden),
                icon: Icon(
                  hidden
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
            ),
          ),
          if (error != null) ...[
            const SizedBox(height: 12),
            Text(error!, style: const TextStyle(color: _red)),
          ],
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: _navy,
                minimumSize: const Size(0, 50),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: busy ? null : () => _run(login: true),
              child: Text(busy ? 'Memeriksa akun…' : 'Masuk ke dashboard'),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _dashboard(AdminSnapshot snapshot) {
    final all = tab == 'log' ? snapshot.events : snapshot.rows;
    final q = search.text.trim().toLowerCase();
    final rows = all.where((r) {
      if (tab != 'log' && r['kind'] != tab) return false;
      if (tab == 'store' &&
          storeFilter != 'Semua' &&
          (r['open'] == true) != (storeFilter == 'Buka')) {
        return false;
      }
      return [
        r['name'],
        r['email'],
        r['phone'],
        r['address'],
        r['shop'],
        _past[r['action']],
      ].whereType<String>().join(' ').toLowerCase().contains(q);
    }).toList();
    final count = snapshot.rows.where((r) => r['kind'] == 'pending').length;
    final stores = snapshot.rows.where((r) => r['kind'] == 'store').toList();
    final opened = stores.where((r) => r['open'] == true).length;
    return RefreshIndicator(
      onRefresh: () => _run(),
      child: ListView.builder(
        key: const PageStorageKey('rmm-admin-list'),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 34),
        itemCount: 1 + rows.length,
        itemBuilder: (context, i) {
          if (i > 0) return _tile(rows[i - 1]);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(colors: [_navy, _blue]),
                  borderRadius: BorderRadius.circular(19),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(
                          Icons.storefront_rounded,
                          color: _sand,
                          size: 21,
                        ),
                        const SizedBox(width: 9),
                        const Expanded(
                          child: Text(
                            'RADAR MADURA MART',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              letterSpacing: 1,
                              color: Colors.white,
                              fontSize: 12,
                            ),
                          ),
                        ),
                        if (_sync != null) ...[
                          const SizedBox(width: 5),
                          Tooltip(
                            message: _stale
                                ? 'Data belum diperbarui. Mencoba lagi otomatis.'
                                : _connected
                                ? 'Realtime terhubung'
                                : 'Memeriksa otomatis setiap 10 detik',
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.circle,
                                  size: 8,
                                  color: _connected && !_stale
                                      ? const Color(0xff86edc1)
                                      : _sand,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  _stale
                                      ? 'Tertunda'
                                      : _connected
                                      ? 'Live'
                                      : 'Berkala',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 15),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _stat('Menunggu', count),
                        _stat('Buka', opened),
                        _stat('Tutup', stores.length - opened),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 7,
                runSpacing: 2,
                children: [
                  for (final e in _labels.entries)
                    ChoiceChip(
                      label: Text(e.value),
                      showCheckmark: false,
                      selected: tab == e.key,
                      selectedColor: _navy,
                      backgroundColor: Colors.white,
                      side: const BorderSide(color: _line),
                      labelStyle: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: tab == e.key ? Colors.white : _navy,
                      ),
                      onSelected: busy
                          ? null
                          : (_) => setState(() {
                              tab = e.key;
                              search.clear();
                              storeFilter = 'Semua';
                            }),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: search,
                onChanged: (_) => setState(() {}),
                decoration: _input(
                  tab == 'log'
                      ? 'Cari aktivitas'
                      : 'Cari warung, email, atau telepon',
                  Icons.search,
                  end: search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Hapus pencarian',
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(search.clear),
                        ),
                ),
              ),
              if (tab == 'store')
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Wrap(
                    spacing: 8,
                    children: [
                      for (final f in ['Semua', 'Buka', 'Tutup'])
                        ChoiceChip(
                          label: Text(f),
                          selected: storeFilter == f,
                          onSelected: (_) => setState(() => storeFilter = f),
                        ),
                    ],
                  ),
                ),
              if (error != null)
                Container(
                  margin: const EdgeInsets.only(top: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xffffe7ea),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    children: [
                      Text(error!, style: const TextStyle(color: _red)),
                      TextButton(
                        onPressed: busy ? null : () => _run(),
                        child: const Text('Muat ulang'),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 18),
              Text('${_labels[tab]} (${rows.length})', style: _strong),
              const SizedBox(height: 4),
              Text(switch (tab) {
                'pending' => 'Ketuk pengajuan untuk memeriksa data pemilik.',
                'store' =>
                  'Ketuk warung untuk mengatur penerimaan pesanan online.',
                'rejected' => 'Pengajuan yang ditolak bisa ditinjau kembali.',
                _ => 'Maksimal 80 tindakan admin terbaru.',
              }, style: _note),
              const SizedBox(height: 12),
              if (rows.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 34),
                  child: Column(
                    children: [
                      const Icon(Icons.inbox_outlined, color: _muted, size: 44),
                      const SizedBox(height: 10),
                      Text(
                        q.isNotEmpty
                            ? 'Pencarian tidak menemukan hasil.'
                            : switch (tab) {
                                'pending' => 'Belum ada pengajuan baru.',
                                'store' => 'Belum ada warung untuk filter ini.',
                                'rejected' =>
                                  'Belum ada pengajuan yang ditolak.',
                                _ => 'Belum ada aktivitas.',
                              },
                        textAlign: TextAlign.center,
                        style: _note,
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _stat(String title, int count) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$count',
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w900,
            fontSize: 26,
          ),
        ),
        Text(
          title,
          style: const TextStyle(fontSize: 12, color: Color(0xffe0ecff)),
        ),
      ],
    ),
  );

  Widget _tile(AdminData row) {
    final log = tab == 'log', store = tab == 'store';
    final blocked = _text(row['block'], '');
    final label = switch (tab) {
      'store' => row['open'] == true ? 'Buka' : 'Tutup',
      'pending' => blocked.isEmpty ? 'Siap ditinjau' : blocked,
      'rejected' => 'Ditolak',
      _ => _past[row['action']] ?? 'Tindakan admin',
    };
    final color = switch (label) {
      'Buka' || 'Siap ditinjau' => _green,
      'Ditolak' || 'Tutup' => _red,
      _ => _blue,
    };
    return Card(
      color: Colors.white,
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: _line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: log || busy || error != null ? null : () => _details(row),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              CircleAvatar(
                backgroundColor: _pale,
                foregroundColor: _navy,
                child: Icon(
                  log
                      ? Icons.history
                      : store
                      ? Icons.storefront_rounded
                      : Icons.description_outlined,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _text(row[log ? 'shop' : 'name'], 'Nama belum diisi'),
                      style: _strong,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      log
                          ? _stamp(row['at_time'])
                          : _text(row[store ? 'address' : 'email']),
                      style: _note,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      label,
                      style: TextStyle(
                        color: color,
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              if (!log) const Icon(Icons.chevron_right_rounded, color: _muted),
            ],
          ),
        ),
      ),
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail(this.row);
  final AdminData row;
  @override
  Widget build(BuildContext context) {
    final kind = row['kind'], open = row['open'] == true;
    final block = _text(row['block'], '');
    final fields = <String, String>{
      'Email': _text(row['email']),
      'Konfirmasi email': row['confirmed'] == true ? 'Sudah' : 'Belum',
      'Nomor telepon': _text(row['phone']),
      'Alamat': _text(row['address']),
      'Jam buka': _text(row['hours']),
      'Akun terdaftar': _stamp(row['registered']),
      if (kind == 'store') 'Pesanan online': open ? 'Buka' : 'Tutup',
      if (kind == 'rejected') 'Alasan penolakan': _text(row['reason']),
    };
    return AlertDialog(
      scrollable: true,
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.all(16),
      title: Text(
        _text(row['name'], 'Nama belum diisi'),
        style: const TextStyle(
          color: _navy,
          fontWeight: FontWeight.w800,
          fontSize: 20,
        ),
      ),
      content: SizedBox(
        width: 400,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final e in fields.entries) ...[
              Text(e.key, style: _note),
              Text(
                e.value,
                style: const TextStyle(
                  color: _ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 10),
            ],
            if (block.isNotEmpty)
              Text(block, style: const TextStyle(color: _red)),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Kembali'),
        ),
        if (kind == 'pending') ...[
          TextButton(
            onPressed: () => Navigator.pop(context, 'reject'),
            style: TextButton.styleFrom(foregroundColor: _red),
            child: const Text('Tolak'),
          ),
          FilledButton(
            onPressed: block.isEmpty
                ? () => Navigator.pop(context, 'approve')
                : null,
            child: const Text('Setujui'),
          ),
        ],
        if (kind == 'store')
          FilledButton(
            onPressed: () => Navigator.pop(context, open ? 'close' : 'open'),
            style: FilledButton.styleFrom(
              backgroundColor: open ? _red : _green,
            ),
            child: Text(open ? 'Tutup warung' : 'Buka warung'),
          ),
        if (kind == 'rejected')
          FilledButton(
            onPressed: () => Navigator.pop(context, 'reopen'),
            child: const Text('Tinjau lagi'),
          ),
      ],
    );
  }
}

class _Confirm extends StatefulWidget {
  const _Confirm(this.row, this.action);
  final AdminData row;
  final String action;
  @override
  State<_Confirm> createState() => _ConfirmState();
}

class _ConfirmState extends State<_Confirm> {
  String reason = '';
  @override
  Widget build(BuildContext context) {
    final reject = widget.action == 'reject';
    final (title, description, label) = switch (widget.action) {
      'approve' => (
        'Setujui penjual?',
        'Akun ini akan menjadi penjual. Warung baru mulai dalam keadaan tutup. Pemilik bisa membukanya setelah siap.',
        'Ya, setujui',
      ),
      'reject' => (
        'Tolak pengajuan?',
        'Pemohon akan melihat alasan saat mencoba masuk sebagai penjual.',
        'Ya, tolak',
      ),
      'reopen' => (
        'Tinjau lagi?',
        'Pengajuan akan kembali ke daftar menunggu. Pemohon tetap perlu persetujuan.',
        'Kembalikan',
      ),
      'open' => (
        'Buka warung?',
        'Pembeli bisa memesan produk yang tersedia. Pemilik tetap bisa mengubah status warung.',
        'Ya, buka',
      ),
      _ => (
        'Tutup warung?',
        'Pesanan online baru berhenti. Pesanan lama dan kasir tetap berjalan. Pemilik bisa membuka kembali.',
        'Ya, tutup',
      ),
    };
    return AlertDialog(
      scrollable: true,
      backgroundColor: Colors.white,
      insetPadding: const EdgeInsets.all(16),
      title: Text(title),
      content: SizedBox(
        width: 380,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_text(widget.row['name'], 'Nama belum diisi'), style: _strong),
            Text(_text(widget.row['email']), style: _note),
            const SizedBox(height: 12),
            Text(description),
            if (reject) ...[
              const SizedBox(height: 16),
              TextField(
                maxLength: 240,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Alasan penolakan',
                  hintText: 'Minimal 3 karakter',
                  border: OutlineInputBorder(),
                ),
                onChanged: (v) => setState(() => reason = v.trim()),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: reject || widget.action == 'close' ? _red : _navy,
          ),
          onPressed: reject && reason.runes.length < 3
              ? null
              : () => Navigator.pop(context, reason),
          child: Text(label),
        ),
      ],
    );
  }
}
