$ErrorActionPreference = "Stop"

# Jalankan dari root project Flutter: C:\new_radarmadura\new_radarmadura
$projectRoot = Get-Location
$homePath = Join-Path $projectRoot "lib\buyer_home_screen.dart"
$pagesPath = Join-Path $projectRoot "lib\buyer_pages.dart"

if (!(Test-Path $homePath) -or !(Test-Path $pagesPath)) {
    Write-Host "ERROR: File lib\buyer_home_screen.dart atau lib\buyer_pages.dart tidak ditemukan." -ForegroundColor Red
    Write-Host "Buka terminal di root project Flutter yang berisi pubspec.yaml, lalu jalankan ulang script." -ForegroundColor Yellow
    exit 1
}

$stamp = Get-Date -Format "yyyyMMdd_HHmmss"
Copy-Item $homePath "$homePath.backup_$stamp" -Force
Copy-Item $pagesPath "$pagesPath.backup_$stamp" -Force
Write-Host "Backup dibuat dengan akhiran: $stamp" -ForegroundColor Green

# Ganti buyer_pages.dart dengan halaman lokal yang benar-benar berfungsi.
$pagesCode = @'
import 'package:flutter/material.dart';

const Color buyerNavy = Color(0xFF00336F);
const Color buyerRed = Color(0xFFB90B21);
const Color buyerBackground = Color(0xFFF9F9FF);

/// Penyimpanan sementara di memori aplikasi. Belum memakai backend/database.
class BuyerLocalStore {
  static List<Map<String, dynamic>> catalog = [];
  static final Map<String, Map<String, dynamic>> cart = {};
  static final List<Map<String, dynamic>> orders = [];

  static String name = 'Sobat Madura';
  static String phone = '';
  static String address = '';

  static void setCatalog(List<Map<String, dynamic>> products) {
    catalog = products;
  }

  static int get totalQuantity => cart.values.fold<int>(
        0,
        (sum, item) => sum + (item['qty'] as int),
      );

  static int get subtotal => cart.values.fold<int>(
        0,
        (sum, item) =>
            sum + ((item['product']['price'] as int) * (item['qty'] as int)),
      );

  static void addProduct(Map<String, dynamic> product) {
    final key = product['name'] as String;
    if (cart.containsKey(key)) {
      cart[key]!['qty'] = (cart[key]!['qty'] as int) + 1;
    } else {
      cart[key] = {'product': product, 'qty': 1};
    }
  }

  static void changeQuantity(String key, int delta) {
    if (!cart.containsKey(key)) return;
    final next = (cart[key]!['qty'] as int) + delta;
    if (next <= 0) {
      cart.remove(key);
    } else {
      cart[key]!['qty'] = next;
    }
  }

  static void removeProduct(String key) => cart.remove(key);

  static void checkout() {
    if (cart.isEmpty) return;
    orders.insert(0, {
      'id': 'RM${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}',
      'date': DateTime.now(),
      'items': cart.values.map((item) => {
        'name': item['product']['name'],
        'price': item['product']['price'],
        'qty': item['qty'],
      }).toList(),
      'total': subtotal,
      'status': 'Menunggu konfirmasi',
      'address': address.isEmpty ? 'Alamat belum diatur' : address,
    });
    cart.clear();
  }
}

String buyerRupiah(int amount) {
  final digits = amount.toString();
  final result = StringBuffer();
  for (int i = 0; i < digits.length; i++) {
    result.write(digits[i]);
    final remaining = digits.length - i - 1;
    if (remaining > 0 && remaining % 3 == 0) result.write('.');
  }
  return 'Rp $result';
}

class BuyerSectionScreen extends StatefulWidget {
  const BuyerSectionScreen({super.key, required this.index});
  final int index;

  static const List<String> titles = [
    'Beranda', 'Cari Produk', 'Pesanan Saya', 'Keranjang Belanja', 'Profil Saya'
  ];

  static const List<IconData> icons = [
    Icons.store_rounded,
    Icons.search_rounded,
    Icons.receipt_long_rounded,
    Icons.shopping_bag_outlined,
    Icons.account_circle_outlined,
  ];

  @override
  State<BuyerSectionScreen> createState() => _BuyerSectionScreenState();
}

class _BuyerSectionScreenState extends State<BuyerSectionScreen> {
  final TextEditingController searchController = TextEditingController();
  final TextEditingController nameController = TextEditingController();
  final TextEditingController phoneController = TextEditingController();
  final TextEditingController addressController = TextEditingController();
  String searchQuery = '';

  @override
  void initState() {
    super.initState();
    nameController.text = BuyerLocalStore.name;
    phoneController.text = BuyerLocalStore.phone;
    addressController.text = BuyerLocalStore.address;
  }

  @override
  void dispose() {
    searchController.dispose();
    nameController.dispose();
    phoneController.dispose();
    addressController.dispose();
    super.dispose();
  }

  void message(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: buyerBackground,
      appBar: AppBar(
        backgroundColor: buyerNavy,
        foregroundColor: Colors.white,
        title: Text(BuyerSectionScreen.titles[widget.index],
            style: const TextStyle(fontWeight: FontWeight.bold)),
        elevation: 0,
        actions: [
          if (widget.index == 3)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Center(child: Text('${BuyerLocalStore.totalQuantity} barang')),
            ),
        ],
      ),
      body: SafeArea(
        child: _buildBody(),
      ),
    );
  }

  Widget _buildBody() {
    switch (widget.index) {
      case 1: return _buildSearch();
      case 2: return _buildOrders();
      case 3: return _buildCart();
      case 4: return _buildProfile();
      default: return Center(
        child: FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Kembali ke beranda'),
        ),
      );
    }
  }

  Widget _buildSearch() {
    final q = searchQuery.trim().toLowerCase();
    final results = BuyerLocalStore.catalog.where((product) {
      if (q.isEmpty) return true;
      return (product['name'] as String).toLowerCase().contains(q) ||
          (product['store'] as String).toLowerCase().contains(q) ||
          (product['badge'] as String).toLowerCase().contains(q);
    }).toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            controller: searchController,
            onChanged: (value) => setState(() => searchQuery = value),
            decoration: InputDecoration(
              hintText: 'Cari nama produk atau warung...',
              prefixIcon: const Icon(Icons.search, color: buyerNavy),
              suffixIcon: IconButton(
                onPressed: () {
                  searchController.clear();
                  setState(() => searchQuery = '');
                },
                icon: const Icon(Icons.close),
              ),
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        Expanded(
          child: results.isEmpty
              ? const Center(child: Text('Produk tidak ditemukan. Coba kata kunci lain.'))
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                  itemCount: results.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final product = results[index];
                    return Card(
                      color: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                        side: const BorderSide(color: Color(0xFFE5E7EB)),
                      ),
                      child: ListTile(
                        leading: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: Image.asset(
                            product['image'] as String,
                            width: 54,
                            height: 54,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => const SizedBox(
                              width: 54, height: 54,
                              child: Icon(Icons.shopping_basket, color: buyerNavy),
                            ),
                          ),
                        ),
                        title: Text(product['name'] as String,
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text('${product['store']} • ${buyerRupiah(product['price'] as int)}'),
                        trailing: IconButton(
                          tooltip: 'Tambah ke keranjang',
                          icon: const Icon(Icons.add_shopping_cart, color: buyerNavy),
                          onPressed: () {
                            setState(() => BuyerLocalStore.addProduct(product));
                            message('${product['name']} ditambahkan ke keranjang.');
                          },
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildCart() {
    final entries = BuyerLocalStore.cart.entries.toList();
    if (entries.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.shopping_bag_outlined, size: 72, color: buyerNavy),
              const SizedBox(height: 14),
              const Text('Keranjang masih kosong',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              const Text('Pilih produk dari beranda atau menu Cari Produk.'),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Lihat produk'),
              ),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        ...entries.map((entry) {
          final key = entry.key;
          final item = entry.value;
          final product = item['product'] as Map<String, dynamic>;
          final qty = item['qty'] as int;
          return Card(
            color: Colors.white,
            elevation: 0,
            margin: const EdgeInsets.only(bottom: 10),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: const BorderSide(color: Color(0xFFE5E7EB)),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Image.asset(
                      product['image'] as String,
                      width: 72,
                      height: 72,
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const SizedBox(
                        width: 72, height: 72,
                        child: Icon(Icons.shopping_basket, color: buyerNavy),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(product['name'] as String,
                            style: const TextStyle(fontWeight: FontWeight.bold)),
                        const SizedBox(height: 4),
                        Text(buyerRupiah(product['price'] as int),
                            style: const TextStyle(color: buyerNavy, fontWeight: FontWeight.bold)),
                        Row(
                          children: [
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              onPressed: () => setState(() => BuyerLocalStore.changeQuantity(key, -1)),
                              icon: const Icon(Icons.remove_circle_outline),
                            ),
                            Text('$qty', style: const TextStyle(fontWeight: FontWeight.bold)),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              onPressed: () => setState(() => BuyerLocalStore.changeQuantity(key, 1)),
                              icon: const Icon(Icons.add_circle_outline, color: buyerNavy),
                            ),
                            const Spacer(),
                            IconButton(
                              tooltip: 'Hapus barang',
                              onPressed: () => setState(() => BuyerLocalStore.removeProduct(key)),
                              icon: const Icon(Icons.delete_outline, color: buyerRed),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        }),
        const SizedBox(height: 8),
        Card(
          color: Colors.white,
          elevation: 0,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _summaryRow('Jumlah barang', '${BuyerLocalStore.totalQuantity}'),
                const SizedBox(height: 8),
                _summaryRow('Subtotal', buyerRupiah(BuyerLocalStore.subtotal)),
                const Divider(height: 24),
                _summaryRow('Total pembayaran', buyerRupiah(BuyerLocalStore.subtotal), bold: true),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: buyerNavy,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: _checkout,
                    icon: const Icon(Icons.receipt_long),
                    label: const Text('Checkout sekarang'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _summaryRow(String label, String value, {bool bold = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
        Text(value, style: TextStyle(
          color: bold ? buyerNavy : const Color(0xFF434751),
          fontWeight: bold ? FontWeight.bold : FontWeight.w600,
        )),
      ],
    );
  }

  void _checkout() {
    if (BuyerLocalStore.cart.isEmpty) return;
    final total = BuyerLocalStore.subtotal;
    BuyerLocalStore.checkout();
    setState(() {});
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Pesanan berhasil dibuat'),
        content: Text('Checkout demo berhasil. Total belanja ${buyerRupiah(total)}. Pesanan tersimpan di menu Pesanan Saya.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup')),
          FilledButton(
            onPressed: () {
              Navigator.pop(context);
              Navigator.pushReplacement(context, MaterialPageRoute(
                builder: (_) => const BuyerSectionScreen(index: 2),
              ));
            },
            child: const Text('Lihat pesanan'),
          ),
        ],
      ),
    );
  }

  Widget _buildOrders() {
    if (BuyerLocalStore.orders.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.receipt_long_outlined, size: 72, color: buyerNavy),
              SizedBox(height: 14),
              Text('Belum ada pesanan', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              SizedBox(height: 8),
              Text('Pesanan akan muncul di sini setelah lo checkout.'),
            ],
          ),
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: BuyerLocalStore.orders.length,
      itemBuilder: (context, index) {
        final order = BuyerLocalStore.orders[index];
        final items = (order['items'] as List).cast<Map<String, dynamic>>();
        final date = order['date'] as DateTime;
        return Card(
          color: Colors.white,
          elevation: 0,
          margin: const EdgeInsets.only(bottom: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: Color(0xFFE5E7EB)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.receipt_long, color: buyerNavy),
                    const SizedBox(width: 8),
                    Expanded(child: Text('Pesanan ${order['id']}', style: const TextStyle(fontWeight: FontWeight.bold))),
                  ],
                ),
                const SizedBox(height: 6),
                Text('${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}'),
                const SizedBox(height: 8),
                ...items.map((item) => Padding(
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: Text('${item['name']} × ${item['qty']}'),
                )),
                const Divider(height: 22),
                Text('Alamat: ${order['address']}'),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: Text(order['status'] as String, style: const TextStyle(color: buyerRed, fontWeight: FontWeight.w600))),
                    Text(buyerRupiah(order['total'] as int), style: const TextStyle(color: buyerNavy, fontWeight: FontWeight.bold)),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildProfile() {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Center(
          child: CircleAvatar(
            radius: 42,
            backgroundColor: const Color(0xFFD7E2FF),
            child: const Icon(Icons.person_rounded, size: 48, color: buyerNavy),
          ),
        ),
        const SizedBox(height: 12),
        const Center(child: Text('Profil Pembeli', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: buyerNavy))),
        const SizedBox(height: 22),
        _profileField('Nama', nameController, Icons.person_outline),
        const SizedBox(height: 14),
        _profileField('Nomor telepon', phoneController, Icons.phone_outlined, keyboardType: TextInputType.phone),
        const SizedBox(height: 14),
        _profileField('Alamat pengiriman', addressController, Icons.location_on_outlined, maxLines: 3),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: buyerNavy, padding: const EdgeInsets.symmetric(vertical: 14)),
            onPressed: () {
              BuyerLocalStore.name = nameController.text.trim().isEmpty ? 'Sobat Madura' : nameController.text.trim();
              BuyerLocalStore.phone = phoneController.text.trim();
              BuyerLocalStore.address = addressController.text.trim();
              message('Profil berhasil disimpan di sesi aplikasi ini.');
            },
            icon: const Icon(Icons.save_outlined),
            label: const Text('Simpan profil'),
          ),
        ),
        const SizedBox(height: 12),
        const Text('Catatan: data profil ini masih lokal dan belum tersimpan permanen ke database.',
            style: TextStyle(color: Color(0xFF737782), fontSize: 12)),
      ],
    );
  }

  Widget _profileField(String label, TextEditingController controller, IconData icon,
      {TextInputType? keyboardType, int maxLines = 1}) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      maxLines: maxLines,
      decoration: InputDecoration(
        labelText: label,
        prefixIcon: Icon(icon, color: buyerNavy),
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }
}
'@

Set-Content -Path $pagesPath -Value $pagesCode -Encoding UTF8

# Patch home screen in a controlled way.
$homeContent = Get-Content -Path $homePath -Raw

# Remove the fake initial cart count and derive it from the shared local store.
$homeContent = $homeContent.Replace("  int cartCount = 3;", "  int get cartCount => BuyerLocalStore.totalQuantity;")
if ($homeContent -notmatch "int get cartCount => BuyerLocalStore.totalQuantity;") {
    throw "Gagal memperbarui cartCount di buyer_home_screen.dart."
}

# Register the product catalog for the search page.
if ($homeContent -notmatch "BuyerLocalStore\.setCatalog\(products\)") {
    $homeContent = [regex]::new("(?s)(  @override\s+Widget build\(BuildContext context\)\s*\{\s*)").Replace(
        $homeContent,
        '$1    BuyerLocalStore.setCatalog(products);' + "`r`n",
        1
    )
}

# Add actual products to the shared cart.
$oldAdd = "setState(() => cartCount++);"
$newAdd = "setState(() => BuyerLocalStore.addProduct(product));"
$homeContent = $homeContent.Replace($oldAdd, $newAdd)

# Connect the header cart and floating cart to the actual cart screen.
$homeContent = $homeContent.Replace(
    "onPressed: () => showMessage(`n                  'Keranjang demo: `$cartCount barang.',`n                ),",
    "onPressed: () => _openBuyerPage(3),"
)
$homeContent = $homeContent.Replace(
    "onTap: () => showMessage(`n                    'Keranjang demo: `$cartCount barang. Halaman keranjang akan kita sambungkan berikutnya.',`n                  ),",
    "onTap: () => _openBuyerPage(3),"
)

# Also handle normal CRLF source formatting with regex.

# Sambungkan tombol keranjang ke halaman keranjang.
$homeContent = [regex]::Replace(
    $homeContent,
    'onPressed:\s*\(\)\s*=>\s*showMessage\(\s*''Keranjang demo: \$cartCount barang\.'',\s*\),',
    'onPressed: () => _openBuyerPage(3),',
    1
)

$homeContent = [regex]::Replace(
    $homeContent,
    'onTap:\s*\(\)\s*=>\s*showMessage\(\s*''Keranjang demo: \$cartCount barang\. Halaman keranjang akan kita sambungkan berikutnya\.'',\s*\),',
    'onTap: () => _openBuyerPage(3),',
    1
)

# Sambungkan pencarian ke halaman pencarian.
$homeContent = [regex]::Replace(
    $homeContent,
    'onSubmitted:\s*\(value\)\s*\{\s*if\s*\(value\.trim\(\)\.isNotEmpty\)\s*\{\s*setState\(\(\)\s*=>\s*selectedTab\s*=\s*1\);\s*showMessage\(''Pencarian.*?''\);\s*\}\s*\}',
    'onSubmitted: (value) { _openBuyerPage(1); }',
    1,
    [System.Text.RegularExpressions.RegexOptions]::Singleline
)

Set-Content -Path $homePath -Value $homeContent -Encoding UTF8

Write-Host ""
Write-Host "Patch selesai. Menjalankan flutter format..." -ForegroundColor Green
dart format lib\buyer_home_screen.dart lib\buyer_pages.dart
if ($LASTEXITCODE -ne 0) {
    Write-Host "dart format menemukan masalah. File backup tersedia dengan akhiran $stamp." -ForegroundColor Red
    exit 1
}

Write-Host ""
Write-Host "Menjalankan flutter analyze..." -ForegroundColor Cyan
flutter analyze
if ($LASTEXITCODE -ne 0) {
    Write-Host ""
    Write-Host "ANALYZE masih menemukan error. Jangan panik; backup tersedia dengan akhiran $stamp." -ForegroundColor Yellow
    Write-Host "Salin output error ke chat ini supaya bisa gua perbaiki." -ForegroundColor Yellow
    exit 1
}

Write-Host ""
Write-Host "BERHASIL: fitur lokal pembeli sudah dipasang dan flutter analyze bersih." -ForegroundColor Green
Write-Host "Jalankan aplikasi: flutter run -d 9TLV9TLFNBEU5DW4" -ForegroundColor Cyan
