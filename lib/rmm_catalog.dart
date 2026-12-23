import 'rmm_auth.dart';
import 'rmm_product_photo.dart';

class RmmCatalog {
  static const publicColumns =
      'id,store_id,category_id,name,price,stock,unit,image_url,is_available,updated_at';
  static int number(dynamic value) =>
      value is num ? value.toInt() : int.parse(value.toString());

  static Future<Map<String, String>> categories() async {
    final rows = await RmmAuth.db
        .from('categories')
        .select('id,name')
        .order('name');
    return {
      for (final row in rows) row['id'].toString(): row['name'].toString(),
    };
  }

  static Map<String, dynamic> _product(
    Map<String, dynamic> row,
    Map<String, String> cats,
  ) => {
    'id': row['id'].toString(),
    'storeId': row['store_id'].toString(),
    'category': cats[row['category_id']?.toString()] ?? 'Lainnya',
    'name': row['name'].toString(),
    'price': number(row['price']),
    'stock': number(row['stock']),
    'unit': (row['unit'] ?? 'pcs').toString(),
    'imageUrl': (row['image_url'] ?? '').toString(),
    'image': (row['image_url'] ?? '').toString(),
    'active': row['is_available'] == true,
    'version': row['updated_at'].toString(),
    if (row.containsKey('capital_price'))
      'capital': number(row['capital_price'] ?? 0),
  };

  static Future<String> ownStore() async {
    final profile = await RmmAuth.profile();
    if (profile == null || profile['role'] != 'seller') {
      throw StateError('Akun penjual tidak aktif.');
    }
    final row = await RmmAuth.db
        .from('stores')
        .select('id')
        .eq('owner_id', profile['id'].toString())
        .maybeSingle();
    if (row == null) throw StateError('Profil warung belum tersedia.');
    return row['id'].toString();
  }

  static Future<List<Map<String, dynamic>>> sellerProducts({
    Map<String, String>? categoryNames,
  }) async {
    final cats = categoryNames ?? await categories();
    final rows = await RmmAuth.db.rpc('rmm_seller_products') as List;
    return rows
        .map((r) => _product(Map<String, dynamic>.from(r as Map), cats))
        .toList();
  }

  static Future<List<Map<String, dynamic>>> buyerProducts({
    Map<String, String>? categoryNames,
  }) async {
    final cats = categoryNames ?? await categories();
    final stores = await RmmAuth.db
        .from('stores')
        .select('id,store_name,owner_id')
        .eq('is_open', true);
    final names = {
      for (final s in stores) s['id'].toString(): s['store_name'].toString(),
    };
    final owners = {
      for (final s in stores) s['id'].toString(): s['owner_id'].toString(),
    };
    final rows = await RmmAuth.db
        .from('products')
        .select(publicColumns)
        .eq('is_available', true)
        .order('created_at', ascending: false);
    return [
      for (final r in rows)
        if (names.containsKey(r['store_id'].toString()))
          {
            ..._product(r, cats),
            'store': names[r['store_id'].toString()]!,
            'badge': 'Harga warung',
            'sellerAccountId': owners[r['store_id'].toString()]!,
          },
    ];
  }

  static Future<void> saveProduct(
    Map<String, dynamic> product, {
    Map<String, dynamic>? original,
    required String sellerId,
    RmmProductPhoto? photo,
  }) async {
    void checkSession() {
      if (RmmAuth.db.auth.currentUser?.id != sellerId) {
        throw StateError('Akun berubah. Masuk kembali dan buka ulang produk.');
      }
    }

    checkSession();
    final store = await ownStore();
    if (original != null && original['storeId'] != store) {
      throw StateError('Produk ini tidak terdaftar di warung Anda.');
    }
    final cats = await categories();
    final ids = cats.entries.where((e) => e.value == product['category']);
    if (ids.isEmpty) throw StateError('Kategori belum tersedia di database.');
    checkSession();
    final imageUrl = photo == null
        ? product['imageUrl']
        : await photo.upload(RmmAuth.db, store);
    checkSession();
    final data = <String, dynamic>{
      'category_id': ids.first.key,
      'name': product['name'],
      'price': product['price'],
      'capital_price': product['capital'],
      'stock': product['stock'],
      'unit': product['unit'],
      'image_url': imageUrl,
      'is_available': product['active'],
    };
    if (original == null) {
      await RmmAuth.db.from('products').insert({...data, 'store_id': store});
    } else {
      await updateProduct(original, data);
    }
  }

  static Future<void> updateProduct(
    Map<String, dynamic> original,
    Map<String, dynamic> changes,
  ) async {
    final rows = await RmmAuth.db
        .from('products')
        .update(changes)
        .eq('id', original['id'].toString())
        .eq('store_id', original['storeId'].toString())
        .eq('updated_at', original['version'].toString())
        .select('id');
    if (rows.isEmpty) {
      throw StateError(
        'Produk berubah atau tidak dapat diakses. Muat ulang dan coba lagi.',
      );
    }
  }

  static Future<Map<String, dynamic>> posSale(
    String requestId,
    List<Map<String, dynamic>> items,
    String payment,
  ) async {
    final result = await RmmAuth.db.rpc(
      'rmm_pos_sale',
      params: {
        'p_request_id': requestId,
        'p_items': items,
        'p_payment': payment,
      },
    );
    return Map<String, dynamic>.from(result as Map);
  }

  static Future<List<Map<String, dynamic>>> posSales() async {
    final rows = await RmmAuth.db
        .from('pos_sales')
        .select('receipt')
        .order('created_at', ascending: false);
    return rows
        .map((r) => Map<String, dynamic>.from(r['receipt'] as Map))
        .toList();
  }
}
