import 'dart:convert';
import 'dart:math';
import '../../core/logging/failure_log.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_endpoints.dart';
import '../../core/utils/inf_code_tracker.dart';
import '../../data/services/auth_service.dart';
import '../../data/models/cart/cart_item_model.dart';
import '../../data/models/product/product_model.dart';
import '../../data/models/product/product_option_model.dart';

/// 옵션 시트에서 고른 연결상품 라인 (장바구니 담기용)
class SupplyCartLine {
  final String productId;
  final String productName;
  final int basePrice;
  final ProductOption? option;
  final int quantity;

  /// 이 추가상품이 묶인 본상품 선택 라인 id
  final String? attachedMainLineId;

  const SupplyCartLine({
    required this.productId,
    required this.productName,
    required this.basePrice,
    this.option,
    this.quantity = 1,
    this.attachedMainLineId,
  });
}

class CartService {
  static void _attachInfCode(Map<String, dynamic> requestData) {
    final code = InfCodeTracker.current;
    if (code != null && code.isNotEmpty) {
      requestData['inf_code'] = code;
    }
  }

  static int? ctIdFromCartResponseData(dynamic data) {
    if (data is! Map) return null;
    final raw = data['ct_id'] ?? data['ctId'];
    if (raw is int) return raw;
    return int.tryParse('$raw');
  }

  static List<int> cartIdsFromAddOptionsResult(Map<String, dynamic> result) {
    final raw = result['cart_ids'];
    if (raw is! List) return [];
    return [
      for (final id in raw)
        if (id is int)
          id
        else if (int.tryParse('$id') != null)
          int.parse('$id'),
    ];
  }

  /// 새로 담은 상품(ct_id)을 선택 상태로 유지·반영 (기존 선택은 유지)
  static Future<void> ensureCartItemsSelected(List<int> ctIds) async {
    if (ctIds.isEmpty) return;

    try {
      final cart = await getCart(forceRefresh: true);
      if (cart['success'] != true) return;

      final raw = cart['data'];
      if (raw is! List) {
        await syncCartSelection(
          selectedCtIds: ctIds,
          ctKind: 'prescription',
        );
        return;
      }

      final selected = <int>{...ctIds};
      for (final row in raw) {
        if (row is! Map) continue;
        final map = Map<String, dynamic>.from(row);
        final ctId = ctIdFromCartResponseData(map);
        if (ctId == null) continue;
        final select = map['ct_select'] ?? map['ctSelect'];
        final isSelected =
            select == 1 || select == true || select == '1' || select == 1.0;
        if (isSelected) selected.add(ctId);
      }

      await syncCartSelection(
        selectedCtIds: selected.toList(),
        ctKind: 'prescription',
      );
    } catch (_) {}
  }

  static List<CartItem> parseShoppingCartItems(Map<String, dynamic> cart) {
    final rawItems = (cart['items'] as List?) ?? const [];
    return rawItems
        .whereType<Map>()
        .map((e) => CartItem.fromJson(Map<String, dynamic>.from(e)))
        .where((e) => !e.isPrescription)
        .toList();
  }

  /// 일반상품 병합용 매칭: (parent, it_id, option).
  ///
  /// - 본품: parent 빈값 / 추가상품: parent=부모 it_id → 역할이 다르면 별도 라인.
  /// - 다이어트(본)+디톡스(추가)와 디톡스(본)+다이어트(추가)는 공존.
  static CartItem? findMatchingShoppingItem({
    required List<CartItem> items,
    required String productId,
    String? optionId,
    String? optionText,
    String? parentItId,
  }) {
    final targetOption = (optionText ?? '').trim();
    final targetParent = (parentItId ?? '').trim();
    for (final item in items) {
      if (item.itId != productId) continue;
      final itemParent = (item.parentItId ?? '').trim();
      if (itemParent != targetParent) continue;

      if (optionId != null && optionId.isNotEmpty) {
        if (item.ioId == optionId) return item;
        if ((item.ioId ?? '').isEmpty &&
            item.ctOption.trim() == targetOption &&
            targetOption.isNotEmpty) {
          return item;
        }
        continue;
      }

      if (item.ctOption.trim().isEmpty && targetOption.isEmpty) {
        return item;
      }
      if (item.ctOption.trim() == targetOption && targetOption.isNotEmpty) {
        return item;
      }
    }
    return null;
  }

  /// 장바구니에 상품 추가 (동일 상품·옵션은 서버 `/api/cart/add` 에서 병합)
  static Future<Map<String, dynamic>> addOrMergeToCart({
    required String productId,
    required int quantity,
    required int price,
    String? optionId,
    String? optionText,
    int? optionPrice,
    int? ioType,
    String? odId,
    String? ctKind,
    String? parentItId,
    String? ctStatus,
    bool mergeIfExists = true,
    String? mbId,
  }) async {
    return addToCart(
      productId: productId,
      quantity: quantity,
      price: price,
      optionId: optionId,
      optionText: optionText,
      optionPrice: optionPrice,
      ioType: ioType,
      odId: odId,
      ctKind: ctKind,
      parentItId: parentItId,
      ctStatus: ctStatus,
      mbId: mbId,
    );
  }

  static String _generateOrderIdLocal() {
    final now = DateTime.now();
    String pad2(int n) => n.toString().padLeft(2, '0');
    final timestamp =
        '${now.year}${pad2(now.month)}${pad2(now.day)}${pad2(now.hour)}${pad2(now.minute)}${pad2(now.second)}';
    final random = Random().nextInt(10000).toString().padLeft(4, '0');
    return '$timestamp$random';
  }

  static Future<Map<String, dynamic>> _addSingleOptionLine({
    required String mbId,
    required Product product,
    required ProductOption option,
    required int quantity,
    String? odId,
    String? ctStatus,
    bool mergeIfExists = false,
  }) async {
    final ioType = option.ioType;
    // PHP: ct_price = 본품 단가, io_price = 옵션 단가 (라인 총액은 서버가 계산)
    final unitPrice = product.price;

    String ctOptionText = option.displayText.trim();
    if (ctOptionText.isEmpty) {
      ctOptionText = option.step.isNotEmpty ? option.step : option.id.trim();
    }

    return addOrMergeToCart(
      productId: product.id,
      quantity: quantity,
      price: unitPrice,
      optionId: option.id,
      optionText: ctOptionText,
      optionPrice: option.price,
      ioType: ioType,
      odId: odId,
      ctKind: normalizeCartKind(ctKind: product.ctKind, product: product),
      ctStatus: ctStatus,
      mergeIfExists: mergeIfExists,
      mbId: mbId,
    );
  }

  static CartItem? cartItemFromAddResponseData(dynamic data) {
    if (data is! Map) return null;
    try {
      return CartItem.fromJson(Map<String, dynamic>.from(data));
    } catch (_) {
      return null;
    }
  }

  static List<CartItem> parseCartItems(dynamic raw) {
    if (raw is! List) return [];
    final items = <CartItem>[];
    for (final row in raw) {
      if (row is! Map) continue;
      try {
        items.add(CartItem.fromJson(Map<String, dynamic>.from(row)));
      } catch (_) {}
    }
    return items;
  }

  static String normalizeCartKind({String? ctKind, Product? product}) {
    final fromProduct = (product?.productKind ?? '').trim().toLowerCase();
    if (fromProduct == 'prescription' || fromProduct == 'general') {
      return fromProduct;
    }
    final raw = (ctKind ?? product?.ctKind ?? '').trim().toLowerCase();
    if (raw == 'prescription') return 'prescription';
    return 'general';
  }

  /// 장바구니에 상품 추가
  static Future<Map<String, dynamic>> addToCart({
    required String productId,
    required int quantity,
    required int price,
    String? optionId,
    String? optionText,
    int? optionPrice,
    int? ioType,
    String? odId, // 처방 예약 플로우의 경우 od_id 전달
    String? ctKind, // 상품 종류 (prescription | general)
    String? parentItId,
    String? ctStatus, // 장바구니 상태 (쇼핑, 임시 등)
    String? mbId,
  }) async {
    try {
      final resolvedMbId = (mbId ?? '').trim().isNotEmpty
          ? mbId!.trim()
          : (await AuthService.getUser())?.id;
      if (resolvedMbId == null || resolvedMbId.isEmpty) {
        return {
          'success': false,
          'message': '로그인이 필요합니다.',
        };
      }

      final requestData = <String, dynamic>{
        'mb_id': resolvedMbId,
        'it_id': productId,
        'quantity': quantity,
        'price': price,
      };

      // 옵션이 있으면 추가
      if (optionId != null && optionId.isNotEmpty) {
        requestData['option_id'] = optionId;
        requestData['option_text'] = optionText ?? '';
        requestData['option_price'] = optionPrice ?? 0;
      }

      if (ioType != null) {
        requestData['io_type'] = ioType;
      }

      // od_id가 있으면 추가 (처방 예약 플로우)
      if (odId != null && odId.isNotEmpty) {
        requestData['od_id'] = odId;
      }

      // parent: 추가상품의 부모 it_id (본품이면 생략)
      if (parentItId != null && parentItId.isNotEmpty) {
        requestData['parent'] = parentItId;
        requestData['parent_it_id'] = parentItId;
      }

      // ct_kind: 상품 종류만 (supply_add| 인코딩 금지 — 관계는 parent 컬럼)
      if (ctKind != null &&
          ctKind.isNotEmpty &&
          !ctKind.toLowerCase().startsWith('supply_add|')) {
        requestData['ct_kind'] = normalizeCartKind(ctKind: ctKind);
      }

      if (ctStatus != null && ctStatus.isNotEmpty) {
        requestData['ct_status'] = ctStatus;
      }

      _attachInfCode(requestData);

      final response = await ApiClient.post(
        ApiEndpoints.addToCart,
        requestData,
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        final data = json.decode(response.body);
        if (data is! Map || data['success'] == false) {
          return {
            'success': false,
            'message': '장바구니에 담지 못했습니다.',
          };
        }
        invalidateCartCache();
        return {
          'success': true,
          'message': data['message'] ?? '장바구니에 추가되었습니다.',
          'data': data['data'],
        };
      } else {
        if (response.statusCode == 403) {
          try {
            final data = json.decode(response.body);
            if (data is Map && data['error_code'] == 'PURCHASE_FORBIDDEN') {
              return {
                'success': false,
                'error_code': 'PURCHASE_FORBIDDEN',
                'message':
                    (data['message'] ?? '상품을 구입할 수 있는 권한이 없습니다.').toString(),
              };
            }
          } catch (_) {}
        }
        return {
          'success': false,
          'message': '장바구니에 담지 못했습니다.',
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': '장바구니에 담지 못했습니다.',
      };
    }
  }

  /// 여러 옵션을 장바구니에 추가
  static Future<Map<String, dynamic>> addOptionsToCart({
    required Product product,
    required Map<ProductOption, int> selectedOptions,
    String? odId, // 처방 예약 플로우의 경우 od_id 전달
    String? ctStatus,
    bool mergeIfExists = false,
    List<SupplyCartLine>? supplyLines,
  }) async {
    try {
      final user = await AuthService.getUser();
      if (user == null) {
        return {
          'success': false,
          'message': '로그인이 필요합니다.',
        };
      }
      final mbId = user.id;

      int successCount = 0;
      int failCount = 0;
      final failedLabels = <String>[];
      final addedCtIds = <int>[];
      final addedItems = <CartItem>[];
      String? sharedOdId = odId;
      final supplyCount = supplyLines?.length ?? 0;
      if (sharedOdId == null &&
          (selectedOptions.length > 1 || supplyCount > 0)) {
        sharedOdId = _generateOrderIdLocal();
      }

      void absorbResult(Map<String, dynamic> result, String errorLabel) {
        if (result['success'] == true) {
          successCount++;
          final ctId = ctIdFromCartResponseData(result['data']);
          if (ctId != null) addedCtIds.add(ctId);
          final item = cartItemFromAddResponseData(result['data']);
          if (item != null) addedItems.add(item);
          final data = result['data'];
          if (data is Map && sharedOdId == null) {
            final od = data['od_id'] ?? data['odId'];
            if (od != null) sharedOdId = od.toString();
          }
        } else {
          failCount++;
          final label = errorLabel.trim();
          if (label.isNotEmpty) failedLabels.add(label);
        }
      }

      final optionResults = await Future.wait(
        selectedOptions.entries.map((entry) {
          return _addSingleOptionLine(
            mbId: mbId,
            product: product,
            option: entry.key,
            quantity: entry.value,
            odId: sharedOdId,
            ctStatus: ctStatus,
            mergeIfExists: mergeIfExists,
          );
        }),
      );

      for (var i = 0; i < optionResults.length; i++) {
        final option = selectedOptions.keys.elementAt(i);
        absorbResult(optionResults[i], option.displayText);
      }

      // 연결상품 라인 (본상품 담기 성공 후)
      if (supplyLines != null && supplyLines.isNotEmpty && successCount > 0) {
        final supplyResults = await Future.wait(
          supplyLines.map((line) async {
            final qty = line.quantity;
            final ioType = line.option?.ioType ?? 0;
            // 서버/PHP: price·option_price는 단가 (라인 총액 아님)
            final optionText = line.option?.displayText ?? '';
            return addToCart(
              productId: line.productId,
              quantity: qty,
              price: line.basePrice,
              optionId: line.option?.id,
              optionText: optionText,
              optionPrice: line.option?.price ?? 0,
              ioType: ioType,
              odId: sharedOdId,
              parentItId: product.id,
              ctStatus: ctStatus,
              mbId: mbId,
            );
          }),
        );

        for (var i = 0; i < supplyResults.length; i++) {
          final line = supplyLines[i];
          absorbResult(supplyResults[i], line.productName);
        }
      }

      if (failCount == 0) {
        return {
          'success': true,
          'message': '모든 상품이 장바구니에 추가되었습니다.',
          'cart_ids': addedCtIds,
          'added_items': addedItems,
          'od_id': sharedOdId,
        };
      }
      final failedNames = failedLabels.toSet().join(', ');
      final partial = successCount > 0;
      return {
        'success': false,
        'partial': partial,
        'message': partial
            ? (failedNames.isEmpty
                ? '일부 옵션을 담지 못했습니다.'
                : '일부 옵션을 담지 못했습니다. $failedNames')
            : '장바구니에 담지 못했습니다.',
        'errors': failedLabels,
        'cart_ids': addedCtIds,
        'added_items': addedItems,
        'od_id': sharedOdId,
      };
    } catch (e) {
      return {
        'success': false,
        'message': '장바구니에 담지 못했습니다.',
      };
    }
  }

  static List<CartItem> addedItemsFromAddOptionsResult(
    Map<String, dynamic> result,
  ) {
    final raw = result['added_items'];
    if (raw is List && raw.isNotEmpty) {
      return raw.whereType<CartItem>().toList();
    }
    final item = cartItemFromAddResponseData(result['data']);
    return item != null ? [item] : const [];
  }

  /// 상품 상세 하단 추천 (인플루언서 SKU + MD픽). [itId] 기준으로 추천 목록 조회.
  static final Map<String, ({List<Product> value, DateTime at})>
      _productRecommendCache = {};
  static const Duration _productRecommendCacheTtl = Duration(minutes: 10);

  static Future<({List<Product> items, bool failed})>
      getProductRecommendProducts(String itId) async {
    final id = itId.trim();
    if (id.isEmpty) return (items: const <Product>[], failed: false);

    final cached = _productRecommendCache[id];
    if (cached != null &&
        DateTime.now().difference(cached.at) < _productRecommendCacheTtl) {
      return (items: cached.value, failed: false);
    }

    try {
      final user = await AuthService.getUser();
      var url =
          '${ApiEndpoints.getCartRecommend}?it_id=${Uri.encodeQueryComponent(id)}';
      if (user != null) {
        url += '&mb_id=${Uri.encodeQueryComponent(user.id)}';
      }

      final response = await ApiClient.get(url);
      // 304는 캐시 히트인데 body가 비어 추천이 안 뜨는 경우가 있어 200만 성공 처리
      // (ApiClient GET에 no-cache 헤더로 304 자체를 줄임)
      if (response.statusCode != 200) {
        await _logRecommendFailure(id, 'status=${response.statusCode}');
        return (items: const <Product>[], failed: true);
      }

      final data = json.decode(response.body);
      if (data is! Map || data['success'] != true) {
        await _logRecommendFailure(
          id,
          data is Map
              ? (data['message']?.toString() ?? 'success != true')
              : '응답 형식이 아닙니다.',
        );
        return (items: const <Product>[], failed: true);
      }

      final raw = data['data'];
      if (raw is! List) {
        await _logRecommendFailure(id, '추천 목록 응답이 올바르지 않습니다.');
        return (items: const <Product>[], failed: true);
      }

      final list = raw
          .whereType<Map>()
          .map((e) => Product.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      _productRecommendCache[id] = (value: list, at: DateTime.now());
      return (items: list, failed: false);
    } catch (e) {
      await _logRecommendFailure(id, e.toString());
      return (items: const <Product>[], failed: true);
    }
  }

  static Future<void> _logRecommendFailure(
      String productId, String reason) async {
    await FailureLog.record(
      code: 'product.recommend',
      mbId: AuthService.currentUser?.id ?? '',
      reason: reason,
      detail: {'productId': productId},
    );
  }

  /// 장바구니 하단 인플루언서·MD 추천 상품 (PHP `get_influencer_recommend_products`)
  static Future<List<Product>> getCartRecommendProducts({
    String ctStatus = '쇼핑',
  }) async {
    try {
      final user = await AuthService.getUser();
      if (user == null) return [];

      final response = await ApiClient.get(
        '${ApiEndpoints.getCartRecommend}?mb_id=${user.id}&ct_status=${Uri.encodeComponent(ctStatus)}',
      );
      if (response.statusCode != 200) return [];

      final data = json.decode(response.body);
      if (data is! Map || data['success'] != true) return [];

      final raw = data['data'];
      if (raw is! List) return [];

      return raw
          .whereType<Map>()
          .map((e) => Product.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// 장바구니 조회 (ct_status가 '쇼핑'인 것만)
  static Map<String, dynamic>? _cartCache;
  static String? _cartCacheKey;
  static DateTime? _cartCacheAt;
  static Future<Map<String, dynamic>>? _cartInFlight;
  static String? _cartInFlightKey;
  static int _cartFetchSerial = 0;
  static const Duration _cartCacheTtl = Duration(seconds: 90);

  static void invalidateCartCache() {
    _cartCache = null;
    _cartCacheKey = null;
    _cartCacheAt = null;
    _cartFetchSerial++;
    _cartInFlight = null;
    _cartInFlightKey = null;
  }

  static void _storeCartCache(
    int serial,
    String cacheKey,
    Map<String, dynamic> result,
  ) {
    if (serial != _cartFetchSerial) return;
    _cartCache = result;
    _cartCacheKey = cacheKey;
    _cartCacheAt = DateTime.now();
  }

  static void _dropCartCache(int serial) {
    if (serial != _cartFetchSerial) return;
    _cartCache = null;
    _cartCacheKey = null;
    _cartCacheAt = null;
  }

  static Future<Map<String, dynamic>> getCart({
    String ctStatus = '쇼핑',
    bool forceRefresh = false,
  }) async {
    try {
      final user = await AuthService.getUser();
      if (user == null) {
        return {
          'success': false,
          'needsLogin': true,
          'message': '로그인이 필요합니다.',
          'items': [],
        };
      }

      final cacheKey = '${user.id}|$ctStatus';
      if (!forceRefresh &&
          _cartCache != null &&
          _cartCacheKey == cacheKey &&
          _cartCacheAt != null &&
          DateTime.now().difference(_cartCacheAt!) < _cartCacheTtl) {
        return Map<String, dynamic>.from(_cartCache!);
      }

      if (!forceRefresh &&
          _cartInFlight != null &&
          _cartInFlightKey == cacheKey) {
        final inflight = await _cartInFlight!;
        return Map<String, dynamic>.from(inflight);
      }

      final serial = ++_cartFetchSerial;
      final request = _fetchCart(
        user.id,
        ctStatus,
        forceRefresh: forceRefresh,
        serial: serial,
      );
      _cartInFlight = request;
      _cartInFlightKey = cacheKey;
      try {
        return await request;
      } catch (e) {
        _dropCartCache(serial);
        rethrow;
      } finally {
        if (identical(_cartInFlight, request)) {
          _cartInFlight = null;
          _cartInFlightKey = null;
        }
      }
    } catch (e) {
      return {
        'success': false,
        'message': e.toString(),
        'items': [],
      };
    }
  }

  static Future<Map<String, dynamic>> _fetchCart(
    String mbId,
    String ctStatus, {
    bool forceRefresh = false,
    required int serial,
  }) async {
    final cacheKey = '$mbId|$ctStatus';
    final response = await ApiClient.get(
      '${ApiEndpoints.getCart}?mb_id=$mbId&ct_status=${Uri.encodeComponent(ctStatus)}${forceRefresh ? '&refresh=1' : ''}',
    );

    if (response.statusCode == 200) {
      final data = json.decode(response.body);
      if (data is Map && data['success'] == false) {
        _dropCartCache(serial);
        return {
          'success': false,
          'message': (data['message'] ?? data['error'] ?? '장바구니 조회에 실패했습니다.')
              .toString(),
          'items': [],
        };
      }
      final result = {
        'success': true,
        'data': data['data'] ?? [],
        'items': data['data'] ?? [],
        'shipping_cost': data['shipping_cost'] ?? 0,
        'total_price': data['total_price'] ?? 0,
      };
      _storeCartCache(serial, cacheKey, result);
      return result;
    }

    _dropCartCache(serial);
    return {
      'success': false,
      'message': '장바구니 조회에 실패했습니다.',
      'items': [],
    };
  }

  static Future<int> getShippingCost({
    required List<int> ctIds,
    String ctStatus = '쇼핑',
  }) async {
    final quote = await getShippingQuote(ctIds: ctIds, ctStatus: ctStatus);
    return quote?.baseShipping ?? 0;
  }

  /// 사용자선택 상품의 배송비 결제 방식. 0 주문시 결제, 1 수령후 지불.
  static Future<bool> updateSendCost({
    required List<int> ctIds,
    required int sendCost,
  }) async {
    final ids = ctIds.where((id) => id > 0).toList();
    if (ids.isEmpty) return false;
    try {
      final user = await AuthService.getUser();
      if (user == null) return false;
      final response = await ApiClient.post(
        ApiEndpoints.updateCartSendCost,
        {
          'mb_id': user.id,
          'ct_ids': ids,
          'ct_send_cost': sendCost == 1 ? 1 : 0,
        },
      );
      if (response.statusCode != 200) return false;
      final body = json.decode(response.body);
      return body is Map && body['success'] == true;
    } catch (_) {
      return false;
    }
  }

  /// 기본 배송비와 우편번호 추가 배송비를 따로 받는다.
  static Future<CartShippingQuote?> getShippingQuote({
    required List<int> ctIds,
    String ctStatus = '쇼핑',
    String zip = '',
  }) async {
    if (ctIds.isEmpty) {
      return const CartShippingQuote(
        baseShipping: 0,
        extraShipping: 0,
        pointRate: 1,
      );
    }
    var mbId = '';
    try {
      final user = await AuthService.getUser();
      if (user == null) return null;
      mbId = user.id;

      final ids = ctIds.where((id) => id > 0).join(',');
      if (ids.isEmpty) return null;
      final zipDigits = zip.replaceAll(RegExp(r'[^0-9]'), '');

      final response = await ApiClient.get(
        '${ApiEndpoints.getCartShippingCost}?mb_id=${Uri.encodeComponent(user.id)}'
        '&ct_ids=${Uri.encodeComponent(ids)}'
        '&ct_status=${Uri.encodeComponent(ctStatus)}'
        '&zip=${Uri.encodeComponent(zipDigits)}',
      );
      if (response.statusCode != 200) {
        await FailureLog.record(
          code: 'payment.shipping',
          mbId: mbId,
          reason: '배송비 견적 응답 ${response.statusCode}',
        );
        return null;
      }

      final data = json.decode(response.body);
      if (data is! Map || data['success'] == false) {
        final reason = data is Map
            ? (data['message'] ?? '배송비 견적을 받지 못했습니다.').toString()
            : '배송비 견적을 받지 못했습니다.';
        await FailureLog.record(
          code: 'payment.shipping',
          mbId: mbId,
          reason: reason,
        );
        return null;
      }
      int asInt(dynamic raw) {
        if (raw is int) return raw;
        if (raw is num) return raw.toInt();
        final text = '$raw'.trim().replaceAll(',', '');
        return int.tryParse(text) ?? double.tryParse(text)?.toInt() ?? 0;
      }

      final quotedBase = data['base_shipping_cost'];
      final quotedTotal = data['shipping_cost'];
      var base = asInt(quotedBase ?? quotedTotal);
      final extra = asInt(data['extra_shipping_cost']);
      if (base == 0 && extra == 0) {
        final total = asInt(quotedTotal);
        if (total > 0) base = total;
      }
      final rate = double.tryParse('${data['point_rate'] ?? ''}') ?? 1;
      return CartShippingQuote(
        baseShipping: base < 0 ? 0 : base,
        extraShipping: extra < 0 ? 0 : extra,
        pointRate: rate > 0 ? rate : 1,
        collectItems: ShippingPayItem.listFrom(data['collect_shipping']),
        choiceItems: ShippingPayItem.listFrom(data['choice_shipping']),
      );
    } catch (e) {
      await FailureLog.record(
        code: 'payment.shipping',
        mbId: mbId,
        reason: e.toString(),
      );
      return null;
    }
  }

  static Future<Map<String, dynamic>> validateCheckout({
    required List<int> ctIds,
    required int expectedGoodsAmount,
  }) async {
    try {
      final user = await AuthService.getUser();
      if (user == null) {
        return {'success': false, 'message': '로그인이 필요합니다.'};
      }
      if (ctIds.isEmpty) {
        return {'success': false, 'message': '결제할 상품이 없습니다.'};
      }

      final response = await ApiClient.post(
        ApiEndpoints.cartCheckoutValidate,
        {
          'mb_id': user.id,
          'ct_ids': ctIds,
          'expected_goods_amount': expectedGoodsAmount,
        },
      );

      Map<String, dynamic> body = {};
      try {
        final decoded = json.decode(response.body);
        if (decoded is Map<String, dynamic>) body = decoded;
      } catch (_) {}

      if (response.statusCode == 200 && body['success'] == true) {
        return {
          'success': true,
          'message': body['message']?.toString() ?? 'ok',
          'goods_amount': body['goods_amount'],
        };
      }

      return {
        'success': false,
        'message':
            body['message']?.toString() ?? '결제할 수 없는 상품이 있습니다. 장바구니를 확인해 주세요.',
      };
    } catch (e) {
      return {
        'success': false,
        'message': '결제 전 상품 확인 중 오류가 발생했습니다.',
      };
    }
  }

  /// 주문 ID(od_id) 생성
  static Future<Map<String, dynamic>> generateOrderId({
    required String productId,
  }) async {
    try {
      final user = await AuthService.getUser();
      if (user == null) {
        return {
          'success': false,
          'message': '로그인이 필요합니다.',
        };
      }

      final requestData = {
        'mb_id': user.id,
        'it_id': productId,
      };

      final response = await ApiClient.post(
        ApiEndpoints.generateOrderId,
        requestData,
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        final data = json.decode(response.body);
        final odId = data['od_id'];
        return {
          'success': data['success'] ?? true,
          'od_id': odId,
          'message': data['message'] ?? '주문 ID가 생성되었습니다.',
        };
      } else {
        return {
          'success': false,
          'message': '주문 ID 생성에 실패했습니다.',
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': '주문 ID 생성 중 오류가 발생했습니다: $e',
      };
    }
  }

  /// 장바구니 항목 수량 업데이트
  static Future<Map<String, dynamic>> updateCartQuantity({
    required int ctId,
    required int quantity,
  }) async {
    try {
      final user = await AuthService.getUser();
      if (user == null) {
        return {
          'success': false,
          'message': '로그인이 필요합니다.',
        };
      }

      final requestData = {
        'quantity': quantity,
      };

      final response = await ApiClient.put(
        '${ApiEndpoints.updateCartItem}/$ctId',
        requestData,
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data is! Map || data['success'] == false) {
          return {
            'success': false,
            'message': '수량 변경에 실패했습니다.',
          };
        }
        invalidateCartCache();
        return {
          'success': true,
          'message': data['message'] ?? '수량이 변경되었습니다.',
          'data': data['data'],
        };
      }
      return {
        'success': false,
        'message': '수량 변경에 실패했습니다.',
      };
    } catch (e) {
      return {
        'success': false,
        'message': '수량 변경에 실패했습니다.',
      };
    }
  }

  /// 장바구니 선택 상태 저장 (`bomiora_shop_cart.ct_select`)
  static Future<Map<String, dynamic>> syncCartSelection({
    required List<int> selectedCtIds,
    String ctStatus = '쇼핑',
    String? ctKind,
  }) async {
    try {
      final user = await AuthService.getUser();
      if (user == null) {
        return {
          'success': false,
          'message': '로그인이 필요합니다.',
        };
      }

      final response = await ApiClient.put(
        ApiEndpoints.syncCartSelection,
        {
          'mb_id': user.id,
          'ct_status': ctStatus,
          if (ctKind != null && ctKind.isNotEmpty) 'ct_kind': ctKind,
          'ct_ids': selectedCtIds,
        },
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data is! Map || data['success'] == false) {
          return {
            'success': false,
            'message': '선택을 저장하지 못했습니다.',
          };
        }
        invalidateCartCache();
        return {
          'success': true,
          'message': data['message'] ?? '선택이 저장되었습니다.',
          'data': data['data'],
        };
      }

      return {
        'success': false,
        'message': '선택을 저장하지 못했습니다.',
      };
    } catch (e) {
      return {
        'success': false,
        'message': '선택을 저장하지 못했습니다.',
      };
    }
  }

  /// 장바구니 여러 줄 삭제. 본품이면 서버가 추가상품도 함께 지운다.
  static Future<Map<String, dynamic>> removeCartItems(List<int> ctIds) async {
    final ids = ctIds.where((id) => id > 0).toSet().toList();
    if (ids.isEmpty) {
      return {
        'success': true,
        'message': '삭제할 상품이 없습니다.',
      };
    }
    try {
      final user = await AuthService.getUser();
      if (user == null) {
        return {
          'success': false,
          'message': '로그인이 필요합니다.',
        };
      }

      invalidateCartCache();
      final response = await ApiClient.post(
        ApiEndpoints.removeCartItems,
        {
          'mb_id': user.id,
          'ct_ids': ids,
        },
      );

      if (response.statusCode == 200) {
        Map<String, dynamic>? data;
        try {
          final decoded = json.decode(response.body);
          if (decoded is Map<String, dynamic>) data = decoded;
        } catch (_) {}
        return {
          'success':
              data?['success'] == false ? false : (data?['success'] ?? true),
          'message': data?['success'] == false
              ? '삭제하지 못했습니다.'
              : (data?['message'] ?? '장바구니에서 삭제되었습니다.'),
        };
      }
      return {
        'success': false,
        'message': '삭제하지 못했습니다.',
      };
    } catch (e) {
      return {
        'success': false,
        'message': '삭제하지 못했습니다.',
      };
    }
  }

  /// 삭제한 장바구니 줄을 같은 상품·옵션·수량으로 다시 담는다.
  static Future<Map<String, dynamic>> restoreCartItems(
    List<CartItem> items,
  ) async {
    final ordered = <CartItem>[
      ...items.where((item) => (item.parentItId ?? '').trim().isEmpty),
      ...items.where((item) => (item.parentItId ?? '').trim().isNotEmpty),
    ];
    for (final item in ordered) {
      if (item.itId.trim().isEmpty || item.ctQty <= 0) continue;
      final odId = item.odId.trim();
      final result = await addToCart(
        productId: item.itId,
        quantity: item.ctQty,
        price: item.ctPrice,
        optionId: item.ioId,
        optionText: item.ctOption,
        optionPrice: item.ioPrice,
        ioType: item.ioType,
        odId: odId.isEmpty || odId == '0' ? null : odId,
        ctKind: item.isSupplyAdd ? null : item.ctKind,
        parentItId: item.parentItId,
        ctStatus: item.ctStatus.trim().isEmpty ? '쇼핑' : item.ctStatus,
        mbId: item.mbId,
      );
      if (result['success'] != true) return result;
    }
    invalidateCartCache();
    return {
      'success': true,
      'message': '장바구니에 다시 담았습니다.',
    };
  }

  /// 장바구니 항목 삭제
  static Future<Map<String, dynamic>> removeCartItem(int ctId) async {
    try {
      final user = await AuthService.getUser();
      if (user == null) {
        return {
          'success': false,
          'message': '로그인이 필요합니다.',
        };
      }

      final response = await ApiClient.delete(
        '${ApiEndpoints.removeCartItem}/$ctId'
        '?mb_id=${Uri.encodeComponent(user.id)}',
      );
      invalidateCartCache();

      if (response.statusCode == 200 ||
          response.statusCode == 204 ||
          response.statusCode == 404) {
        Map<String, dynamic>? data;
        try {
          final decoded = json.decode(response.body);
          if (decoded is Map<String, dynamic>) data = decoded;
        } catch (_) {}
        return {
          'success':
              data?['success'] == false ? false : (data?['success'] ?? true),
          'message': data?['success'] == false
              ? '삭제하지 못했습니다.'
              : (data?['message'] ?? '장바구니에서 삭제되었습니다.'),
        };
      } else {
        return {
          'success': false,
          'message': '삭제하지 못했습니다.',
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': '삭제하지 못했습니다.',
      };
    }
  }
}

class CartShippingQuote {
  final int baseShipping;
  final int extraShipping;
  final double pointRate;
  final List<ShippingPayItem> collectItems;
  final List<ShippingPayItem> choiceItems;

  const CartShippingQuote({
    required this.baseShipping,
    required this.extraShipping,
    required this.pointRate,
    this.collectItems = const [],
    this.choiceItems = const [],
  });
}

class ShippingPayItem {
  final String name;
  final int fee;
  final List<int> ctIds;
  final int sendCost;

  const ShippingPayItem({
    required this.name,
    required this.fee,
    required this.ctIds,
    this.sendCost = 0,
  });

  static List<ShippingPayItem> listFrom(dynamic raw) {
    if (raw is! List) return const [];
    return raw
        .map(ShippingPayItem.fromJson)
        .whereType<ShippingPayItem>()
        .toList();
  }

  static ShippingPayItem? fromJson(dynamic raw) {
    if (raw is! Map) return null;
    final map = Map<String, dynamic>.from(raw);
    int asInt(dynamic value) {
      if (value is int) return value;
      if (value is num) return value.toInt();
      return int.tryParse('$value'.replaceAll(',', '').trim()) ?? 0;
    }

    final ids = <int>[];
    final rawIds = map['ct_ids'];
    if (rawIds is List) {
      for (final id in rawIds) {
        final parsed = asInt(id);
        if (parsed > 0) ids.add(parsed);
      }
    }
    return ShippingPayItem(
      name: '${map['name'] ?? ''}'.trim(),
      fee: asInt(map['fee']),
      ctIds: ids,
      sendCost: asInt(map['ct_send_cost']) == 1 ? 1 : 0,
    );
  }
}
