import 'package:flutter/material.dart';

import 'rmm_product_photo.dart';

/// Menyimpan draf secara terpisah agar pembaruan katalog tidak menghapus isian.
class SellerProductDialog extends StatefulWidget {
  const SellerProductDialog({
    super.key,
    required this.categories,
    required this.onSave,
    this.product,
    this.pickPhoto = RmmProductPhoto.pick,
  });

  final List<String> categories;
  final Map<String, dynamic>? product;
  final Future<RmmProductPhoto?> Function() pickPhoto;
  final Future<void> Function(Map<String, dynamic>, RmmProductPhoto?) onSave;

  @override
  State<SellerProductDialog> createState() => _SellerProductDialogState();
}

class _SellerProductDialogState extends State<SellerProductDialog> {
  static const navy = Color(0xFF00336F);
  final _formKey = GlobalKey<FormState>();
  final _scroll = ScrollController();
  late final _fields = {
    for (final key in ['name', 'imageUrl', 'price', 'capital', 'stock', 'unit'])
      key: TextEditingController(
        text:
            widget.product?[key]?.toString() ??
            switch (key) {
              'stock' => '0',
              'unit' => 'pcs',
              _ => '',
            },
      ),
  };
  late final _categories = widget.categories
      .where((s) => s != 'Semua')
      .toList();
  late String _category = _categories.contains(widget.product?['category'])
      ? widget.product!['category'] as String
      : _categories.first;
  String get _originalUrl =>
      widget.product?['imageUrl']?.toString().trim() ?? '';
  String _value(String key) => _fields[key]!.text.trim();
  bool get _editing => widget.product != null;
  bool _picking = false;
  bool _saving = false;
  bool _showUrl = false;
  bool get _busy => _picking || _saving;
  String? _message;
  RmmProductPhoto? _photo;

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _picking = true;
      _message = null;
    });
    try {
      final picked = await widget.pickPhoto();
      if (picked != null && mounted) {
        _photo = picked;
        _showUrl = false;
      }
    } on PhotoProblem catch (error) {
      _message = error.message;
    } catch (_) {
      _message =
          'Galeri tidak dapat dibuka. Cek izin foto atau pilih berkas lain.';
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  bool _validLink(String text) {
    final uri = Uri.tryParse(text);
    return uri != null &&
        (uri.scheme == 'https' || uri.scheme == 'http') &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty;
  }

  Future<void> _save() async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) {
      setState(() => _message = 'Periksa isian yang ditandai merah.');
      return;
    }
    final url = _value('imageUrl');
    if (_photo == null &&
        url.isNotEmpty &&
        url != _originalUrl &&
        !_validLink(url)) {
      setState(() {
        _message = 'Gunakan URL gambar yang lengkap atau pilih dari galeri.';
        _showUrl = true;
      });
      return;
    }
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await widget.onSave({
        'name': _value('name'),
        'imageUrl': url,
        'category': _category,
        'price': int.parse(_value('price')),
        'capital': int.tryParse(_value('capital')) ?? 0,
        'stock': int.parse(_value('stock')),
        'unit': _value('unit'),
        'active': widget.product?['active'] ?? true,
      }, _photo);
      if (mounted) Navigator.of(context).pop(true);
      return;
    } on PhotoProblem catch (error) {
      _message = error.message;
    } on StateError catch (error) {
      _message = error.message;
    } catch (_) {
      _message =
          'Penyimpanan belum terkonfirmasi. Periksa daftar produk '
          'sebelum mencoba lagi agar tidak ada produk ganda.';
    }
    if (mounted) setState(() => _saving = false);
  }

  Widget _photoField() {
    final selected = _photo;
    final url = _value('imageUrl');
    const placeholder = Icon(Icons.image_outlined, color: navy, size: 30);
    final hasPhoto = selected != null || url.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Foto produk',
          style: TextStyle(fontWeight: FontWeight.bold, color: navy),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: ColoredBox(
                color: const Color(0xFFE7EEFF),
                child: SizedBox.square(
                  dimension: 64,
                  child: selected != null
                      ? Image.memory(
                          selected.bytes,
                          fit: BoxFit.cover,
                          semanticLabel: 'Pratinjau foto baru',
                        )
                      : url == _originalUrl && _validLink(url)
                      ? Image.network(
                          url,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => placeholder,
                        )
                      : placeholder,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _busy ? null : _pick,
                style: OutlinedButton.styleFrom(
                  foregroundColor: navy,
                  padding: const EdgeInsets.all(10),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: const Icon(Icons.photo_library_outlined, size: 19),
                label: Text(
                  _picking
                      ? 'Memuat…'
                      : hasPhoto
                      ? 'Ganti foto'
                      : 'Pilih dari galeri',
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          selected == null
              ? 'Opsional. Pilih foto produk yang boleh dilihat publik.'
              : 'Pratinjau • ${(selected.bytes.length / 1024).ceil()} KB. '
                    'Foto akan dipublikasikan saat disimpan.',
          style: const TextStyle(fontSize: 12, color: Color(0xFF434751)),
        ),
        if (selected != null || url != _originalUrl)
          TextButton.icon(
            onPressed: _busy
                ? null
                : () => setState(() {
                    _photo = null;
                    _fields['imageUrl']!.text = _originalUrl;
                    _message = null;
                  }),
            icon: const Icon(Icons.undo, size: 18),
            label: const Text('Batalkan perubahan foto'),
          )
        else if (url.isNotEmpty)
          TextButton(
            onPressed: _busy
                ? null
                : () => setState(() {
                    _fields['imageUrl']!.clear();
                    _message = null;
                  }),
            child: const Text('Lepas dari produk'),
          ),
        if (selected == null) ...[
          TextButton(
            onPressed: _busy
                ? null
                : () => setState(() => _showUrl = !_showUrl),
            child: Text(_showUrl ? 'Sembunyikan URL' : 'Gunakan URL gambar'),
          ),
          if (_showUrl)
            TextFormField(
              controller: _fields['imageUrl'],
              keyboardType: TextInputType.url,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'URL gambar produk',
                hintText: 'https://...',
                border: OutlineInputBorder(),
              ),
            ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        title: Text(_editing ? 'Edit Produk' : 'Tambah Produk'),
        content: SizedBox(
          width: 420,
          child: AbsorbPointer(
            absorbing: _busy,
            child: SingleChildScrollView(
              controller: _scroll,
              child: Form(
                key: _formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _formField(_fields['name']!, 'Nama produk', required: true),
                    const SizedBox(height: 12),
                    _photoField(),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      initialValue: _category,
                      decoration: const InputDecoration(
                        labelText: 'Kategori',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        for (final category in _categories)
                          DropdownMenuItem(
                            value: category,
                            child: Text(
                              category,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) setState(() => _category = value);
                      },
                    ),
                    const SizedBox(height: 10),
                    _formField(
                      _fields['price']!,
                      'Harga jual (Rp)',
                      numeric: true,
                      required: true,
                    ),
                    const SizedBox(height: 10),
                    _formField(
                      _fields['capital']!,
                      'Harga modal (Rp)',
                      numeric: true,
                    ),
                    const SizedBox(height: 10),
                    _formField(
                      _fields['stock']!,
                      'Jumlah stok',
                      numeric: true,
                      required: true,
                    ),
                    const SizedBox(height: 10),
                    _formField(
                      _fields['unit']!,
                      'Satuan (pcs, botol, kg)',
                      required: true,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        actions: [
          if (_message != null)
            SizedBox(
              width: double.infinity,
              child: Text(
                _message!,
                style: const TextStyle(color: Color(0xFFB90B21), fontSize: 12),
              ),
            ),
          TextButton(
            onPressed: _busy ? null : () => Navigator.of(context).pop(false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: _busy ? null : _save,
            style: FilledButton.styleFrom(backgroundColor: navy),
            child: Text(
              _saving
                  ? 'Menyimpan…'
                  : _editing
                  ? 'Simpan Perubahan'
                  : 'Tambah Produk',
            ),
          ),
        ],
      ),
    );
  }

  Widget _formField(
    TextEditingController controller,
    String label, {
    bool numeric = false,
    bool required = false,
  }) {
    return TextFormField(
      controller: controller,
      keyboardType: numeric ? TextInputType.number : TextInputType.text,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      validator: (value) {
        final text = value?.trim() ?? '';
        if (required && text.isEmpty) return 'Bagian ini wajib diisi';
        if (numeric && text.isNotEmpty && int.tryParse(text) == null) {
          return 'Masukkan angka yang valid';
        }
        if (numeric &&
            text.isNotEmpty &&
            int.parse(text) > (label == 'Jumlah stok' ? 999999 : 9999999999)) {
          return 'Angka terlalu besar';
        }
        if (numeric && text.isNotEmpty && int.parse(text) < 0) {
          return 'Angka tidak boleh negatif';
        }
        return null;
      },
    );
  }
}
