import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/logging/failure_log.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_endpoints.dart';
import '../../core/utils/node_value_parser.dart';
import '../models/recent/recent_view_item.dart';
import '../repositories/product/product_repository.dart';
import '../services/auth_service.dart';

class RecentViewService {
  static const String _localKey = 'recent_view_products_v1';
  static const int _maxLocalItems = 20;

  /// [recordView] 호출 시 증가 — 드로어 등에서 목록 갱신용
  static final ValueNotifier<int> revision = ValueNotifier(0);

  static List<RecentViewItem>? _memList;
  static bool _memHasListPriceKey = false;
  static DateTime? _memAt;
  static int _memLimit = 0;
  static int _requestSerial = 0;
  static const Duration _memTtl = Duration(seconds: 45);

  static void _notifyRevision() {
    _memList = null;
    _memHasListPriceKey = false;
    _memAt = null;
    revision.value++;
  }

  /// 드로어에서 최근 본 상품 목록 조회.
  /// 로그인한 회원은 서버 목록만 쓴다. 조회가 실패하면 로컬로 넘기지 않는다.
  static Future<({List<RecentViewItem> items, bool failed})> getRecentList({
    int limit = 4,
    bool forceRefresh = false,
  }) async {
    final safeLimit = limit.clamp(1, 20);

    final now = DateTime.now();
    if (!forceRefresh &&
        _memList != null &&
        _memHasListPriceKey &&
        _memAt != null &&
        _memLimit >= safeLimit &&
        now.difference(_memAt!) < _memTtl) {
      return (items: _memList!.take(safeLimit).toList(), failed: false);
    }

    final serial = ++_requestSerial;
    var mbId = '';
    try {
      final user = await AuthService.getUser();
      mbId = user?.id.trim() ?? '';
      if (mbId.isNotEmpty) {
        final server = await _fetchFromServer(mbId, _maxLocalItems);
        if (serial != _requestSerial) {
          return (items: _current(safeLimit), failed: false);
        }
        return (items: _remember(server, safeLimit, now), failed: false);
      }
    } catch (e) {
      if (serial != _requestSerial) {
        return (items: _current(safeLimit), failed: false);
      }
      _memList = null;
      _memHasListPriceKey = false;
      _memAt = null;
      _memLimit = 0;
      await FailureLog.record(
        code: 'recent.list',
        mbId: mbId,
        reason: e.toString(),
      );
      return (items: const <RecentViewItem>[], failed: true);
    }

    final local = await _getLocalList();
    if (serial != _requestSerial) {
      return (items: _current(safeLimit), failed: false);
    }
    return (items: _remember(local, safeLimit, now), failed: false);
  }

  static List<RecentViewItem> _current(int safeLimit) {
    final cached = _memList;
    if (cached == null) return const [];
    return cached.take(safeLimit).toList();
  }

  static List<RecentViewItem> _remember(
    List<Map<String, dynamic>> source,
    int safeLimit,
    DateTime now,
  ) {
    final enriched = _enrichWithProductPreview(source);
    final items = enriched
        .map(RecentViewItem.fromMap)
        .where((item) => item.isDisplayable)
        .take(safeLimit)
        .toList();
    _memHasListPriceKey = items.isEmpty ||
        enriched.any(
          (item) =>
              item.containsKey('originalPrice') ||
              item.containsKey('it_cust_price'),
        );
    _memList = items;
    _memAt = now;
    _memLimit = safeLimit;
    return items;
  }

  static bool _hasPositivePrice(Map<String, dynamic> item, List<String> keys) {
    for (final key in keys) {
      final n = NodeValueParser.asInt(item[key]);
      if (n != null && n > 0) return true;
    }
    return false;
  }

  /// 목록/상세에서 이미 본 상품이면 정가·브랜드를 채워 할인율을 맞춘다.
  static List<Map<String, dynamic>> _enrichWithProductPreview(
    List<Map<String, dynamic>> items,
  ) {
    return items.map((item) {
      final id = NodeValueParser.asString(item['it_id'])?.trim() ?? '';
      if (id.isEmpty) return item;
      final preview = ProductRepository.getProductPreview(id);
      if (preview == null) return item;

      final merged = Map<String, dynamic>.from(item);
      if (!_hasPositivePrice(merged, ['it_price', 'product_price', 'price']) &&
          preview.price > 0) {
        merged['it_price'] = preview.price;
        merged['product_price'] = preview.price;
        merged['price'] = preview.price;
      }
      final listPrice = preview.originalPrice;
      if (!_hasPositivePrice(
            merged,
            ['it_cust_price', 'originalPrice', 'original_price'],
          ) &&
          listPrice != null &&
          listPrice > 0) {
        merged['it_cust_price'] = listPrice;
        merged['originalPrice'] = listPrice;
      }
      final subject = preview.itSubject?.trim() ?? '';
      if ((NodeValueParser.asString(merged['it_subject']) ?? '')
              .trim()
              .isEmpty &&
          subject.isNotEmpty) {
        merged['it_subject'] = subject;
      }
      return merged;
    }).toList();
  }

  /// 상품 상세 진입 시 최근 본 상품 기록 (비로그인: 로컬, 로그인: 로컬+서버)
  static Future<void> recordView(
    String itId, {
    required String productKind,
    String? productName,
    String? imageUrl,
    int? price,
    int? originalPrice,
    String? itSubject,
  }) async {
    final trimmedId = itId.trim();
    final kind = productKind.trim();
    if (trimmedId.isEmpty || kind.isEmpty) return;

    final entry = <String, dynamic>{
      'it_id': trimmedId,
      'it_kind': kind,
      if (productName != null && productName.trim().isNotEmpty)
        'product_name': productName.trim(),
      if (imageUrl != null && imageUrl.trim().isNotEmpty)
        'image_url': imageUrl.trim(),
      if (price != null) ...{
        'product_price': price,
        'it_price': price,
        'price': price,
      },
      if (originalPrice != null && originalPrice > 0) ...{
        'it_cust_price': originalPrice,
        'originalPrice': originalPrice,
      },
      if (itSubject != null && itSubject.trim().isNotEmpty)
        'it_subject': itSubject.trim(),
      'viewed_at': DateTime.now().toIso8601String(),
    };

    await _saveLocalEntry(entry);
    _notifyRevision();

    try {
      final user = await AuthService.getUser();
      if (user == null || user.id.trim().isEmpty) return;

      await ApiClient.post(
        ApiEndpoints.recentViewRecord,
        {
          'mb_id': user.id,
          'it_id': trimmedId,
          'it_kind': kind,
        },
      );
    } catch (_) {
      // 최근 본 상품 기록 실패는 상세 화면 UX에 영향 없음
    }
  }

  /// 로그인·회원가입 직후 비로그인 시 로컬에 쌓인 기록을 서버에 반영
  static Future<void> syncLocalToAccount(String mbId) async {
    final id = mbId.trim();
    if (id.isEmpty) return;

    final local = await _getLocalList();
    if (local.isEmpty) return;

    final items = <Map<String, String>>[];
    for (final item in local.reversed) {
      final itId = NodeValueParser.asString(item['it_id'])?.trim() ?? '';
      final kind = (NodeValueParser.asString(item['it_kind']) ??
              NodeValueParser.asString(item['product_kind']) ??
              '')
          .trim();
      if (itId.isEmpty || kind.isEmpty) continue;
      items.add({'it_id': itId, 'it_kind': kind});
    }
    if (items.isEmpty) return;

    try {
      await ApiClient.post(
        ApiEndpoints.recentViewSync,
        {'mb_id': id, 'items': items},
      );
    } catch (_) {
      // 최근 본 상품 동기화 실패는 로그인 완료에 영향 없음
    }
  }

  static Future<List<Map<String, dynamic>>> _fetchFromServer(
    String mbId,
    int limit,
  ) async {
    final response = await ApiClient.get(
      '${ApiEndpoints.recentViewList}?mb_id=${Uri.encodeQueryComponent(mbId)}&limit=$limit',
    );

    if (response.statusCode != 200 || response.body.trim().isEmpty) {
      throw Exception(
        '최근 본 상품 조회 실패 (${response.statusCode})',
      );
    }

    final data = json.decode(response.body);
    if (data is! Map || data['success'] != true) {
      throw Exception('최근 본 상품 조회 실패');
    }
    final rows = data['data'];
    if (rows is! List) {
      throw Exception('최근 본 상품 목록 형식 오류');
    }

    return rows
        .map((raw) {
          if (raw is! Map) return null;
          return NodeValueParser.normalizeMap(
            Map<String, dynamic>.from(raw),
          );
        })
        .whereType<Map<String, dynamic>>()
        .toList();
  }

  static Future<List<Map<String, dynamic>>> _getLocalList() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_localKey);
      if (raw == null || raw.trim().isEmpty) return [];

      final decoded = json.decode(raw);
      if (decoded is! List) return [];

      return decoded
          .map((item) {
            if (item is! Map) return null;
            return NodeValueParser.normalizeMap(
              Map<String, dynamic>.from(item),
            );
          })
          .whereType<Map<String, dynamic>>()
          .toList();
    } catch (_) {
      return [];
    }
  }

  static Future<void> _saveLocalEntry(Map<String, dynamic> entry) async {
    final itId = NodeValueParser.asString(entry['it_id'])?.trim() ?? '';
    final kind = NodeValueParser.asString(entry['it_kind'])?.trim() ?? '';
    if (itId.isEmpty || kind.isEmpty) return;

    final list = await _getLocalList();
    list.removeWhere((item) {
      final id = NodeValueParser.asString(item['it_id'])?.trim() ?? '';
      final k = (NodeValueParser.asString(item['it_kind']) ??
              NodeValueParser.asString(item['product_kind']) ??
              '')
          .trim();
      return id == itId && k == kind;
    });
    list.insert(0, entry);
    while (list.length > _maxLocalItems) {
      list.removeLast();
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_localKey, json.encode(list));
  }
}
