import 'dart:convert';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';
import '../../../core/utils/node_value_parser.dart';
import '../../../presentation/shopping/utils/get_product.dart';
import '../../models/product/product_model.dart';
import '../../services/auth_service.dart';

class ProductRepository {
  static const Duration _listCacheTtl = Duration(minutes: 3);
  static final Map<String, _ProductListCacheEntry> _listCache = {};
  static final Map<String, Future<List<Product>>> _listInFlight = {};
  static final Map<String, int> _listFetchSerial = {};
  static const Duration _detailCacheTtl = Duration(minutes: 2);
  static final Map<String, Product> _detailCache = {};
  static final Map<String, Product> _previewCache = {};

  /// 목록에서 이미 그린 썸네일 URL — 상세 첫 프레임에 그대로 재사용
  static final Map<String, String> _imagePreviewById = {};
  static final Map<String, DateTime> _detailCacheAt = {};
  static final Map<String, Future<Product?>> _detailInFlight = {};

  static List<Product> _parseProductList(dynamic data) {
    if (data is Map && data['success'] == true && data['data'] != null) {
      final raw = data['data'];
      if (raw is List) {
        return _rememberProductList(raw
            .whereType<Map>()
            .map((json) => Product.fromJson(Map<String, dynamic>.from(json)))
            .toList());
      }
    } else if (data is List) {
      return _rememberProductList(data
          .whereType<Map>()
          .map((json) => Product.fromJson(Map<String, dynamic>.from(json)))
          .toList());
    } else if (data is Map && data['products'] != null) {
      final raw = data['products'];
      if (raw is List) {
        return _rememberProductList(raw
            .whereType<Map>()
            .map((json) => Product.fromJson(Map<String, dynamic>.from(json)))
            .toList());
      }
    }
    return const [];
  }

  static List<Product> _rememberProductList(List<Product> products) {
    for (final product in products) {
      _previewCache[product.id] = product;
      rememberImagePreview(product.id, product.displayImageUrl);
    }
    return products;
  }

  static Product? getProductPreview(String productId) =>
      _detailCache[productId.trim()] ?? _previewCache[productId.trim()];

  static void rememberProductPreviewJson(Map<String, dynamic> json) {
    final product = Product.fromJson(json);
    if (product.id.isNotEmpty) {
      _previewCache[product.id] = product;
      rememberImagePreview(product.id, product.displayImageUrl);
    }
  }

  /// 목록/홈에서 보여 준 썸네일을 상세 진입 전에 저장한다.
  static void rememberImagePreview(String productId, String? imageUrl) {
    final id = productId.trim();
    final url = (imageUrl ?? '').trim();
    if (id.isEmpty || url.isEmpty) return;
    _imagePreviewById[id] = url;
  }

  static String? getImagePreview(String productId) {
    final id = productId.trim();
    if (id.isEmpty) return null;
    final remembered = _imagePreviewById[id]?.trim();
    if (remembered != null && remembered.isNotEmpty) return remembered;
    final product = getProductPreview(id);
    final fallback = product?.displayImageUrl.trim() ?? '';
    return fallback.isEmpty ? null : fallback;
  }

  // 카테고리별 상품 목록 가져오기
  static Future<List<Product>> getProductsByCategory({
    required String categoryId,
    String? productKind,
    int page = 1,
    int pageSize = 20,
    bool forceRefresh = false,
  }) async {
    final cacheKey = '$categoryId|${productKind ?? ''}|$page|$pageSize';
    if (forceRefresh) {
      _listCache.remove(cacheKey);
    }
    final hit = _listCache[cacheKey];
    if (!forceRefresh &&
        hit != null &&
        DateTime.now().isBefore(hit.expiresAt)) {
      return hit.products;
    }
    if (!forceRefresh) {
      final pending = _listInFlight[cacheKey];
      if (pending != null) return pending;
    }

    final serial = (_listFetchSerial[cacheKey] ?? 0) + 1;
    _listFetchSerial[cacheKey] = serial;
    final request = _fetchProductsByCategory(
      categoryId: categoryId,
      productKind: productKind,
      page: page,
      pageSize: pageSize,
      cacheKey: cacheKey,
      serial: serial,
    );
    _listInFlight[cacheKey] = request;
    try {
      return await request;
    } finally {
      if (identical(_listInFlight[cacheKey], request)) {
        _listInFlight.remove(cacheKey);
      }
    }
  }

  static Future<List<Product>> _fetchProductsByCategory({
    required String categoryId,
    String? productKind,
    required int page,
    required int pageSize,
    required String cacheKey,
    required int serial,
  }) async {
    String endpoint = ApiEndpoints.productListByCategory(categoryId,
        productKind: productKind);
    endpoint += '&page=$page&pageSize=$pageSize';

    final token = await AuthService.getToken();
    Map<String, String>? headers;
    if (token != null && token.isNotEmpty) {
      headers = {'Authorization': 'Bearer $token'};
    }

    final response = await ApiClient.get(endpoint, additionalHeaders: headers);
    if (response.statusCode != 200) {
      throw Exception('상품 목록 조회 실패 (${response.statusCode})');
    }
    final data = json.decode(response.body);
    final products = _parseProductList(data);
    if (serial == _listFetchSerial[cacheKey]) {
      _listCache[cacheKey] = _ProductListCacheEntry(
        products: products,
        expiresAt: DateTime.now().add(_listCacheTtl),
      );
    }
    return products;
  }

  // 상품 상세 정보 가져오기
  static Future<Product?> getProductDetail(String productId) async {
    final id = productId.trim();
    final cachedAt = _detailCacheAt[id];
    if (cachedAt != null &&
        DateTime.now().difference(cachedAt) < _detailCacheTtl) {
      return _detailCache[id];
    }
    final pending = _detailInFlight[id];
    if (pending != null) return pending;

    final request = _fetchProductDetail(id);
    _detailInFlight[id] = request;
    try {
      final result = await request;
      if (result != null) {
        _detailCache[id] = result;
        _previewCache[id] = result;
        _detailCacheAt[id] = DateTime.now();
      }
      return result;
    } finally {
      _detailInFlight.remove(id);
    }
  }

  static Future<Product?> _fetchProductDetail(String productId) async {
    final response =
        await ApiClient.get('${ApiEndpoints.productDetail}?id=$productId');
    if (response.statusCode != 200) {
      throw Exception('상품 상세 조회 실패 (${response.statusCode})');
    }
    final data = json.decode(response.body);

    if (data is Map && data['success'] == true && data['data'] != null) {
      final product = data['data'];
      if (product is Map) {
        return Product.fromJson(Map<String, dynamic>.from(product));
      }
    } else if (data is Map && data['product'] != null) {
      final product = data['product'];
      if (product is Map) {
        return Product.fromJson(Map<String, dynamic>.from(product));
      }
    }
    return null;
  }

  // 인기 상품 목록 가져오기
  static Future<List<Product>> getPopularProducts({int limit = 10}) async {
    try {
      final response =
          await ApiClient.get('${ApiEndpoints.popularProducts}?limit=$limit');

      if (response.statusCode == 200) {
        final data = json.decode(response.body);

        if (data is Map && data['success'] == true && data['data'] != null) {
          final List<dynamic> products = data['data'];
          return _rememberProductList(products
              .whereType<Map>()
              .map((json) => Product.fromJson(Map<String, dynamic>.from(json)))
              .toList());
        } else if (data is List) {
          return _rememberProductList(data
              .whereType<Map>()
              .map((json) => Product.fromJson(Map<String, dynamic>.from(json)))
              .toList());
        }
      }

      return [];
    } catch (e) {
      return [];
    }
  }

  /// 신상품 — API가 display section=new 순서를 그대로 준다. [limit]개
  static Future<List<Product>> getNewProducts({
    int limit = 4,
    bool forceRefresh = false,
  }) async {
    final cacheKey = 'new|$limit';
    if (forceRefresh) {
      _listCache.remove(cacheKey);
    }
    final hit = _listCache[cacheKey];
    if (!forceRefresh &&
        hit != null &&
        DateTime.now().isBefore(hit.expiresAt)) {
      return hit.products;
    }
    if (!forceRefresh) {
      final pending = _listInFlight[cacheKey];
      if (pending != null) return pending;
    }

    late final Future<List<Product>> future;
    future = () async {
      try {
        final response = await ApiClient.get(
          '${ApiEndpoints.newProducts}?limit=$limit',
        );

        if (response.statusCode == 200) {
          final data = json.decode(response.body);
          if (data is Map && data['success'] == false) {
            throw StateError('신상품을 불러오지 못했습니다.');
          }
          if (data is! Map && data is! List) {
            throw StateError('신상품을 불러오지 못했습니다.');
          }
          var list = _parseProductList(data);

          if (limit > 0 && list.length > limit) {
            list = list.take(limit).toList();
          }
          _listCache[cacheKey] = _ProductListCacheEntry(
            products: list,
            expiresAt: DateTime.now().add(_listCacheTtl),
          );
          return list;
        }

        throw StateError('신상품을 불러오지 못했습니다. (${response.statusCode})');
      } finally {
        if (identical(_listInFlight[cacheKey], future)) {
          _listInFlight.remove(cacheKey);
        }
      }
    }();
    _listInFlight[cacheKey] = future;
    return future;
  }

  /// MD pick — API(`/md-pick`)가 display section=md_pick 순서를 그대로 준다.
  static Future<List<Product>> getMdPickProducts({
    int limit = 4,
  }) async {
    final response = await ApiClient.get(
      '${ApiEndpoints.mdPickProducts}?limit=$limit',
    );

    if (response.statusCode != 200) {
      throw StateError('상품을 불러오지 못했습니다. (${response.statusCode})');
    }

    final data = json.decode(response.body);
    if (data is Map && data['success'] == false) {
      throw StateError('상품을 불러오지 못했습니다.');
    }
    if (data is! Map && data is! List) {
      throw StateError('상품을 불러오지 못했습니다.');
    }

    var list = _parseProductList(data);
    if (limit > 0 && list.length > limit) {
      list = list.take(limit).toList();
    }
    return list;
  }

  /// 웹 get_categories_with_products — 판매 중 상품이 있는 1단계 카테고리
  static Future<List<ProductCategoryItem>> getCategoriesWithProducts({
    required String productKind,
  }) async {
    try {
      final response = await ApiClient.get(
        ApiEndpoints.categoriesWithProducts(productKind),
      );

      if (response.statusCode != 200) {
        throw Exception(
          '카테고리 목록 조회 실패 ($productKind): HTTP ${response.statusCode}',
        );
      }

      final data = json.decode(response.body);
      if (data is! Map) {
        throw Exception(
          '카테고리 목록 응답 형식이 올바르지 않습니다. ($productKind)',
        );
      }
      if (data['success'] != true) {
        final message = data['message']?.toString().trim() ?? '';
        throw Exception(
          message.isEmpty
              ? '카테고리 목록 조회 실패 ($productKind)'
              : '카테고리 목록 조회 실패 ($productKind): $message',
        );
      }
      final raw = data['data'];
      if (raw == null) return [];
      if (raw is! List) {
        throw Exception(
          '카테고리 목록 응답 형식이 올바르지 않습니다. ($productKind)',
        );
      }

      final out = <ProductCategoryItem>[];
      for (final item in raw) {
        if (item is! Map) continue;
        final map = Map<String, dynamic>.from(item);
        final id = (map['categoryId'] ?? map['ca_id'])?.toString().trim() ?? '';
        final name =
            (map['categoryName'] ?? map['ca_name'])?.toString().trim() ?? '';
        final kind =
            (map['productKind'] ?? map['it_kind'] ?? productKind).toString();
        final sortOrder = int.tryParse(
              '${map['sortOrder'] ?? map['ca_order'] ?? ''}',
            ) ??
            0;
        if (id.isEmpty || name.isEmpty) continue;
        out.add(
          ProductCategoryItem(
            label: name,
            categoryId: id,
            productKind: kind,
            sortOrder: sortOrder,
          ),
        );
      }
      out.sort((a, b) {
        final byOrder = a.sortOrder.compareTo(b.sortOrder);
        if (byOrder != 0) return byOrder;
        return a.categoryId.compareTo(b.categoryId);
      });
      return out;
    } catch (e) {
      final text = e.toString();
      if (text.contains('카테고리 목록')) rethrow;
      throw Exception('카테고리 목록 조회 실패 ($productKind): $e');
    }
  }

  /// 로그인 회원 휴대폰으로 재입고 SMS 신청
  /// 성공 시 message, 실패 시 Exception(message)
  static Future<String> requestStockSms({
    required String productId,
    required String mbId,
  }) async {
    final itId = productId.trim();
    final memberId = mbId.trim();
    if (itId.isEmpty) {
      throw Exception('상품정보가 존재하지 않습니다.');
    }
    if (memberId.isEmpty) {
      throw Exception('로그인 후\n이용할 수 있습니다.');
    }

    final response = await ApiClient.post(ApiEndpoints.productStockSms, {
      'it_id': itId,
      'mb_id': memberId,
    });
    final body = response.body.isNotEmpty ? json.decode(response.body) : null;
    final message = body is Map
        ? (NodeValueParser.asString(body['message'])?.trim() ?? '')
        : '';

    if (response.statusCode >= 200 &&
        response.statusCode < 300 &&
        body is Map &&
        body['success'] == true) {
      return message.isNotEmpty
          ? message
          : '재입고SMS 알림 요청 등록이 완료됐습니다.';
    }

    throw Exception(
      message.isNotEmpty
          ? message
          : '재입고SMS 신청에 실패했습니다. (${response.statusCode})',
    );
  }
}

class _ProductListCacheEntry {
  final List<Product> products;
  final DateTime expiresAt;

  const _ProductListCacheEntry({
    required this.products,
    required this.expiresAt,
  });
}
