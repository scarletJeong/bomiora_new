import 'dart:convert';

import 'package:http/http.dart' as http;
import '../models/delivery/delivery_model.dart';
import '../../core/network/api_client.dart';
import 'coupon_service.dart';
import 'point_service.dart';

/// 주문/배송 서비스
class OrderService {
  static const Duration _listCacheTtl = Duration(minutes: 2);
  static final Map<String, Map<String, dynamic>> _listCache = {};
  static final Map<String, DateTime> _listCacheAt = {};
  static final Map<String, Future<Map<String, dynamic>>> _listInFlight = {};
  static int _listEpoch = 0;

  /// 마이페이지 주문 숫자. 목록 없이 상태별 건수만 받는다.
  static Future<Map<String, dynamic>> getOrderStatusCounts(String mbId) {
    return getOrderList(
      mbId: mbId,
      period: 0,
      status: 'all',
      page: 0,
      size: 1,
      countsOnly: true,
    );
  }

  static int countOpenOrderHistory(Map<String, dynamic> result) {
    if (result['success'] != true) return 0;
    final counts = result['statusCounts'];
    if (counts is! Map) return 0;
    final open = _statusCountNum(counts['open']);
    if (counts.containsKey('open')) return open;
    return _statusCountNum(counts['payment_waiting']) +
        _statusCountNum(counts['paid']) +
        _statusCountNum(counts['consultation_done']) +
        _statusCountNum(counts['preparing']) +
        _statusCountNum(counts['delivering']) +
        _statusCountNum(counts['completed']);
  }

  static int _statusCountNum(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse('$value'.trim()) ?? 0;
  }

  /// 입금 전 주문이 들어 있으면 2분 캐시를 쓰지 않는다.
  /// 입금 통보 뒤에는 다음 목록 조회가 바뀐 상태를 받는다.
  static bool _listStillAwaitingDeposit(Map<String, dynamic> cached) {
    final orders = cached['orders'];
    if (orders is! List) return false;
    for (final order in orders) {
      if (order is! OrderListModel) continue;
      if (order.awaitingDeposit == true ||
          order.displayStatus == '결제대기중' ||
          order.odStatus == '주문') {
        return true;
      }
    }
    return false;
  }

  static void invalidateOrderList([String? mbId]) {
    _listEpoch++;
    if (mbId == null || mbId.trim().isEmpty) {
      _listCache.clear();
      _listCacheAt.clear();
      _listInFlight.clear();
      return;
    }
    final prefix = '${mbId.trim()}:';
    final keys = {
      ..._listCache.keys,
      ..._listInFlight.keys,
    }.where((k) => k.startsWith(prefix)).toList();
    for (final key in keys) {
      _listCache.remove(key);
      _listCacheAt.remove(key);
      _listInFlight.remove(key);
    }
  }

  /// 입금이 확인되면 목록 캐시를 지우고 주문내역과 같은 크기로 다시 받는다.
  static Future<void> refreshOrderListAfterDeposit(String mbId) {
    final id = mbId.trim();
    if (id.isEmpty) return Future.value();
    invalidateOrderList(id);
    return getOrderList(
      mbId: id,
      period: 0,
      status: 'all',
      page: 0,
      size: 80,
      forceRefresh: true,
    );
  }

  static dynamic _decodeBody(http.Response response) {
    return json.decode(response.body);
  }

  static Future<http.Response> _getOrderListResponse(String queryString) async {
    var response = await ApiClient.get('/api/orders?$queryString');
    if (response.statusCode == 404) {
      response = await ApiClient.get('/api/user/orders?$queryString');
    }
    return response;
  }

  /// 주문 목록 조회
  ///
  /// [mbId] 회원 ID
  /// [period] 기간 (개월 수: 1, 3, 6, 0=전체)
  /// [status] 상태 (all, cancel, preparing, delivering, finish)
  /// [page] 페이지 번호 (0부터 시작)
  /// [size] 페이지 크기
  static Future<Map<String, dynamic>> getOrderList({
    required String mbId,
    int period = 0,
    String status = 'all',
    int page = 0,
    int size = 10,
    bool lite = false,
    bool countsOnly = false,
    bool forceRefresh = false,
  }) async {
    final cacheKey =
        '${mbId.trim()}:$period:$status:$page:$size:${lite ? 'lite' : 'full'}:${countsOnly ? 'counts' : 'list'}';
    if (!forceRefresh) {
      final cachedAt = _listCacheAt[cacheKey];
      final cached = _listCache[cacheKey];
      if (cachedAt != null &&
          cached != null &&
          DateTime.now().difference(cachedAt) < _listCacheTtl &&
          !_listStillAwaitingDeposit(cached)) {
        return Map<String, dynamic>.from(cached);
      }
      final pending = _listInFlight[cacheKey];
      if (pending != null) return pending;
    }

    final epoch = _listEpoch;
    final request = _fetchOrderList(
      mbId: mbId,
      period: period,
      status: status,
      page: page,
      size: size,
      lite: lite,
      countsOnly: countsOnly,
    );
    if (!forceRefresh) {
      _listInFlight[cacheKey] = request;
    }
    try {
      final result = await request;
      if (result['success'] == true && epoch == _listEpoch) {
        _listCache[cacheKey] = Map<String, dynamic>.from(result);
        _listCacheAt[cacheKey] = DateTime.now();
      }
      return result;
    } finally {
      if (identical(_listInFlight[cacheKey], request)) {
        _listInFlight.remove(cacheKey);
      }
    }
  }

  static Future<Map<String, dynamic>> _fetchOrderList({
    required String mbId,
    required int period,
    required String status,
    required int page,
    required int size,
    bool lite = false,
    bool countsOnly = false,
  }) async {
    try {
      // 쿼리 파라미터를 URL에 직접 추가
      final queryString =
          'mbId=$mbId&mb_id=$mbId&period=$period&status=$status&page=$page&size=$size${lite ? '&lite=1' : ''}${countsOnly ? '&countsOnly=1' : ''}';

      final response = await _getOrderListResponse(queryString);

      if (response.statusCode == 200) {
        final data = _decodeBody(response);
        if (data is Map && data['success'] == false) {
          return {
            'success': false,
            'message':
                (data['message'] ?? data['error'] ?? '주문 목록을 불러올 수 없습니다.')
                    .toString(),
          };
        }

        // 주문 목록 파싱
        List<OrderListModel> orders = [];
        if (data is Map && data['orders'] != null) {
          orders = (data['orders'] as List)
              .whereType<Map>()
              .map((order) =>
                  OrderListModel.fromJson(Map<String, dynamic>.from(order)))
              .toList();
        }

        return {
          'success': true,
          'orders': orders,
          'reviewedByOrder': data is Map ? (data['reviewedByOrder'] ?? {}) : {},
          'currentPage': data is Map ? (data['currentPage'] ?? 0) : 0,
          'totalPages': data is Map ? (data['totalPages'] ?? 0) : 0,
          'totalItems': data is Map
              ? (data['totalItems'] ?? data['totalElements'] ?? 0)
              : 0,
          'hasNext': data is Map ? (data['hasNext'] ?? false) : false,
          'statusCounts': data is Map && data['statusCounts'] is Map
              ? Map<String, dynamic>.from(data['statusCounts'] as Map)
              : <String, dynamic>{},
        };
      } else {
        final errorData = _decodeBody(response);
        return {
          'success': false,
          'message': errorData['error'] ?? '주문 목록을 불러올 수 없습니다.',
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': '네트워크 오류가 발생했습니다.',
      };
    }
  }

  /// 주문 상세 조회
  ///
  /// [odId] 주문 ID
  /// [mbId] 회원 ID
  static Future<Map<String, dynamic>> getOrderDetail({
    required String odId,
    required String mbId,
  }) async {
    try {
      var response = await ApiClient.get(
        '/api/orders/$odId?mbId=$mbId&mb_id=$mbId',
      );
      if (response.statusCode == 404) {
        response = await ApiClient.get(
          '/api/user/orders/$odId?mbId=$mbId&mb_id=$mbId',
        );
      }

      if (response.statusCode == 200) {
        final data = _decodeBody(response);
        if (data is! Map) {
          return {
            'success': false,
            'message': '주문 상세 응답 형식이 올바르지 않습니다.',
          };
        }

        final raw = Map<String, dynamic>.from(data);
        final order = OrderDetailModel.fromJson(raw);
        return {
          'success': true,
          'order': order,
        };
      } else {
        final errorData = _decodeBody(response);
        return {
          'success': false,
          'message': errorData['error'] ?? '주문 정보를 불러올 수 없습니다.',
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': '네트워크 오류가 발생했습니다.',
      };
    }
  }

  /// 주문 취소
  ///
  /// [odId] 주문 ID (String - 큰 숫자 정밀도 손실 방지)
  /// [mbId] 회원 ID
  static Future<Map<String, dynamic>> cancelOrder({
    required String odId,
    required String mbId,
    String? refundBank,
    String? refundAccount,
    String? refundHolder,
  }) async {
    try {
      final body = <String, dynamic>{'mbId': mbId};
      if (refundBank != null && refundBank.trim().isNotEmpty) {
        body['refundBank'] = refundBank.trim();
        body['refundAccount'] = refundAccount?.trim();
        body['refundHolder'] = refundHolder?.trim();
      }
      final response = await ApiClient.post(
        '/api/orders/$odId/cancel',
        body,
      );
      dynamic data = <String, dynamic>{};
      try {
        data = _decodeBody(response);
      } catch (_) {
        data = <String, dynamic>{};
      }
      final ok =
          response.statusCode == 200 && data is Map && data['success'] == true;
      if (ok) {
        invalidateOrderList(mbId);
        CouponService.clearMemberCache(mbId);
        PointService.invalidate(mbId);
        return {
          'success': true,
          'cancelRequested': data['cancelRequested'] == true,
          'message': data['message'] ?? '주문이 취소되었습니다.',
        };
      }
      return {
        'success': false,
        'message': _cancelFailureMessage(data),
      };
    } catch (e) {
      return {
        'success': false,
        'message': '네트워크 오류가 발생했습니다.',
      };
    }
  }

  static String _cancelFailureMessage(dynamic data) {
    if (data is Map) {
      final message = data['message']?.toString().trim();
      if (message != null && message.isNotEmpty) return message;
      final error = data['error']?.toString().trim();
      if (error != null && error.isNotEmpty) return error;
    }
    return '주문 취소에 실패했습니다.';
  }

  /// 구매 확정
  ///
  /// [odId] 주문 ID (String - 큰 숫자 정밀도 손실 방지)
  /// [mbId] 회원 ID
  static Future<Map<String, dynamic>> confirmPurchase({
    required String odId,
    required String mbId,
  }) async {
    try {
      final response = await ApiClient.post(
        '/api/orders/${Uri.encodeComponent(odId)}/confirm',
        {'mbId': mbId, 'mb_id': mbId},
      );

      if (response.statusCode == 200) {
        final data = _decodeBody(response);
        PointService.invalidate(mbId);
        return {
          'success': true,
          'message': data['message'] ?? '수령 확인되었습니다.',
        };
      } else {
        final errorData = _decodeBody(response);
        return {
          'success': false,
          'message':
              errorData['message'] ?? errorData['error'] ?? '수령확인에 실패했습니다.',
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': '네트워크 오류가 발생했습니다.',
      };
    }
  }

  /// 예약 시간 변경
  ///
  /// [odId] 주문 ID (String - 큰 숫자 정밀도 손실 방지)
  /// [mbId] 회원 ID
  /// [reservationDate] 예약 날짜 (yyyy-MM-dd 형식)
  /// [reservationTime] 예약 시간 (HH:mm 형식)
  static Future<Map<String, dynamic>> changeReservationTime({
    required String odId,
    required String mbId,
    required String reservationDate,
    required String reservationTime,
    String? reservationEndTime,
  }) async {
    try {
      final response = await ApiClient.put(
        '/api/orders/$odId/reservation',
        {
          'mbId': mbId,
          'reservationDate': reservationDate,
          'reservationTime': reservationTime,
          if (reservationEndTime != null && reservationEndTime.isNotEmpty)
            'reservationEndTime': reservationEndTime,
        },
      );

      if (response.statusCode == 200) {
        final data = _decodeBody(response);
        return {
          'success': true,
          'message': data['message'] ?? '예약 시간이 변경되었습니다.',
        };
      } else {
        final errorData = _decodeBody(response);
        return {
          'success': false,
          'message':
              errorData['error'] ?? errorData['message'] ?? '예약 시간 변경에 실패했습니다.',
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': '네트워크 오류가 발생했습니다.',
      };
    }
  }

  /// 배송지 변경
  ///
  /// [odId] 주문 ID
  /// [mbId] 회원 ID
  /// [addressId] 선택한 배송지 ID
  static Future<Map<String, dynamic>> changeDeliveryAddress({
    required String odId,
    required String mbId,
    required int addressId,
  }) async {
    try {
      final payload = {
        'mbId': mbId,
        'addressId': addressId,
        'adId': addressId, // 서버 키 호환
      };

      http.Response response =
          await ApiClient.put('/api/orders/$odId/address', payload);
      if (response.statusCode == 404) {
        response =
            await ApiClient.put('/api/orders/$odId/delivery-address', payload);
      }
      if (response.statusCode == 404) {
        response =
            await ApiClient.put('/api/user/orders/$odId/address', payload);
      }
      if (response.statusCode == 404) {
        response = await ApiClient.put(
            '/api/user/orders/$odId/delivery-address', payload);
      }

      if (response.statusCode == 200) {
        final data = _decodeBody(response);
        return {
          'success': true,
          'message': data['message'] ?? '배송지가 변경되었습니다.',
        };
      }

      final errorData = _decodeBody(response);
      return {
        'success': false,
        'message':
            errorData['error'] ?? errorData['message'] ?? '배송지 변경에 실패했습니다.',
      };
    } catch (e) {
      return {
        'success': false,
        'message': '네트워크 오류가 발생했습니다.',
      };
    }
  }

  /// 배송요청사항(od_memo) 변경
  static Future<Map<String, dynamic>> updateDeliveryMemo({
    required String odId,
    required String mbId,
    required String memo,
  }) async {
    try {
      final payload = {
        'mbId': mbId,
        'od_memo': memo,
        'memo': memo,
      };

      http.Response response =
          await ApiClient.put('/api/orders/$odId/memo', payload);
      if (response.statusCode == 404) {
        response =
            await ApiClient.put('/api/orders/$odId/delivery-memo', payload);
      }
      if (response.statusCode == 404) {
        response = await ApiClient.put('/api/user/orders/$odId/memo', payload);
      }
      if (response.statusCode == 404) {
        response = await ApiClient.put(
          '/api/user/orders/$odId/delivery-memo',
          payload,
        );
      }

      if (response.statusCode == 200) {
        final data = _decodeBody(response);
        return {
          'success': true,
          'message': data['message'] ?? '배송요청사항이 변경되었습니다.',
          'od_memo': data['od_memo'] ?? memo,
        };
      }

      final errorData = _decodeBody(response);
      return {
        'success': false,
        'message':
            errorData['error'] ?? errorData['message'] ?? '배송요청사항 변경에 실패했습니다.',
      };
    } catch (e) {
      return {
        'success': false,
        'message': '네트워크 오류가 발생했습니다.',
      };
    }
  }
}
