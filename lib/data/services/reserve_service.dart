import 'dart:convert';

import '../../core/network/api_client.dart';
import '../../core/network/api_endpoints.dart';
import '../../core/utils/node_value_parser.dart';
import '../models/reserve/reserve_models.dart';
import 'auth_service.dart';
import 'reserve_mock_data.dart';

class ReserveApiException implements Exception {
  ReserveApiException(this.message);
  final String message;

  @override
  String toString() => message;
}

class ReserveService {
  static String? get _mbId {
    final id = AuthService.currentUser?.id.trim() ?? '';
    return id.isEmpty ? null : id;
  }

  static Map<String, dynamic> _decode(String body) {
    final decoded = json.decode(body);
    if (decoded is Map<String, dynamic>) {
      return NodeValueParser.normalizeMap(decoded);
    }
    if (decoded is Map) {
      return NodeValueParser.normalizeMap(Map<String, dynamic>.from(decoded));
    }
    throw ReserveApiException('응답을 읽지 못했습니다.');
  }

  static void _ensureOk(Map<String, dynamic> json, String fallback) {
    if (json['success'] == true) return;
    throw ReserveApiException(
      NodeValueParser.asString(json['message']) ?? fallback,
    );
  }

  static String _withQuery(String path, Map<String, String> query) {
    final filtered = <String, String>{};
    query.forEach((key, value) {
      if (value.trim().isNotEmpty) filtered[key] = value.trim();
    });
    if (filtered.isEmpty) return path;
    return Uri(path: path, queryParameters: filtered).toString();
  }

  static Future<({Map<String, List<String>> regions, List<String> specialties})>
      loadFilters() async {
    try {
      final response = await ApiClient.get(ApiEndpoints.reserveFilters);
      final json = _decode(response.body);
      _ensureOk(json, '검색 조건을 불러오지 못했습니다.');
      final regions = <String, List<String>>{};
      final rawRegions = json['regions'];
      if (rawRegions is Map) {
        rawRegions.forEach((key, value) {
          final sido = key.toString();
          if (sido.isEmpty) return;
          regions[sido] = _asStringList(value);
        });
      }
      final specialties = _asStringList(json['specialties']);
      if (regions.isNotEmpty || specialties.isNotEmpty) {
        return (regions: regions, specialties: specialties);
      }
    } catch (_) {}
    return ReserveMockData.filters();
  }

  static Future<List<ReserveClinic>> search({
    String q = '',
    String sido = '',
    String specialty = '',
    bool nameOnly = false,
    double? lat,
    double? lng,
    double? south,
    double? west,
    double? north,
    double? east,
  }) async {
    final query = <String, String>{
      if (q.trim().isNotEmpty) 'q': q.trim(),
      if (sido.trim().isNotEmpty) 'sido': sido.trim(),
      if (specialty.trim().isNotEmpty) 'specialty': specialty.trim(),
      if (nameOnly) 'q_name_only': '1',
      if (_mbId != null) 'mb_id': _mbId!,
      if (lat != null) 'lat': '$lat',
      if (lng != null) 'lng': '$lng',
      if (south != null) 'south': '$south',
      if (west != null) 'west': '$west',
      if (north != null) 'north': '$north',
      if (east != null) 'east': '$east',
    };
    try {
      final response =
          await ApiClient.get(_withQuery(ApiEndpoints.reserveSearch, query));
      final json = _decode(response.body);
      _ensureOk(json, '병원 검색에 실패했습니다.');
      final items = _mapList(json['items'], ReserveClinic.fromJson);
      if (items.isNotEmpty) return items;
    } catch (_) {}
    return ReserveMockData.clinics(q: q, sido: sido, specialty: specialty);
  }

  static Future<ReserveDetail> detail(int id) async {
    if (ReserveMockData.isMockClinic(id)) {
      final mock = ReserveMockData.detail(id);
      if (mock != null) return mock;
    }
    final query = <String, String>{
      if (_mbId != null) 'mb_id': _mbId!,
    };
    try {
      final response = await ApiClient.get(
        _withQuery(ApiEndpoints.reserveDetail(id), query),
      );
      final json = _decode(response.body);
      _ensureOk(json, '병원 정보를 불러오지 못했습니다.');
      final hospital = json['hospital'];
      if (hospital is! Map) {
        throw ReserveApiException('병원을 찾을 수 없습니다.');
      }
      return ReserveDetail(
        clinic: ReserveClinic.fromJson(Map<String, dynamic>.from(hospital)),
        practitioners:
            _mapList(json['practitioners'], ReservePractitioner.fromJson),
        prices: _mapList(json['prices'], ReservePrice.fromJson),
        faqs: _mapList(json['faqs'], ReserveFaq.fromJson),
      );
    } catch (_) {
      final mock = ReserveMockData.detail(id);
      if (mock != null) return mock;
      rethrow;
    }
  }

  static Future<List<String>> slots(int id, String date) async {
    if (ReserveMockData.isMockClinic(id)) return ReserveMockData.slots();
    final response = await ApiClient.get(
      _withQuery(ApiEndpoints.reserveSlots(id), {'date': date}),
    );
    final json = _decode(response.body);
    _ensureOk(json, '예약 가능 시간을 불러오지 못했습니다.');
    return _asStringList(json['slots']);
  }

  static Future<List<ReserveConsultOption>> consultOptions(int id) async {
    if (ReserveMockData.isMockClinic(id)) {
      return ReserveMockData.consultOptions(id);
    }
    final response =
        await ApiClient.get(ApiEndpoints.reserveConsultOptions(id));
    final json = _decode(response.body);
    _ensureOk(json, '진료 항목을 불러오지 못했습니다.');
    return _mapList(json['items'], ReserveConsultOption.fromJson);
  }

  static Future<({String version, String body})> consent() async {
    final response = await ApiClient.get(ApiEndpoints.reserveConsent);
    final json = _decode(response.body);
    _ensureOk(json, '동의 안내 문구가 준비되지 않았습니다.');
    return (
      version: NodeValueParser.asString(json['version']) ?? '',
      body: NodeValueParser.asString(json['body']) ?? '',
    );
  }

  static Future<List<ReserveSpecialOption>> qualifyOptions() async {
    final response = await ApiClient.get(ApiEndpoints.reserveQualifyOptions);
    final json = _decode(response.body);
    _ensureOk(json, '자격확인 항목을 불러오지 못했습니다.');
    return _mapList(json['specials'], ReserveSpecialOption.fromJson);
  }

  static Future<({String area, String special})> qualify() async {
    final mbId = _requireLogin();
    final response = await ApiClient.get(
      _withQuery(ApiEndpoints.reserveQualify, {'mb_id': mbId}),
    );
    final json = _decode(response.body);
    _ensureOk(json, '자격확인 정보를 불러오지 못했습니다.');
    return (
      area: NodeValueParser.asString(json['area']) ?? '',
      special: NodeValueParser.asString(json['special']) ?? '',
    );
  }

  static Future<void> saveQualify({
    required String area,
    required String special,
  }) async {
    final mbId = _requireLogin();
    final response = await ApiClient.post(ApiEndpoints.reserveQualify, {
      'mb_id': mbId,
      'area': area,
      'special': special,
    });
    final json = _decode(response.body);
    _ensureOk(json, '자격확인 저장에 실패했습니다.');
  }

  static Future<bool> profileReady() async {
    final mbId = _requireLogin();
    final response = await ApiClient.get(
      _withQuery(ApiEndpoints.reserveProfileReady, {'mb_id': mbId}),
    );
    final json = _decode(response.body);
    _ensureOk(json, '건강 프로필을 불러오지 못했습니다.');
    return json['ready'] == true;
  }

  static Future<ReserveBooking> createBooking({
    required int hsId,
    required String date,
    required String time,
    required String memo,
    required String consentVersion,
    required String idempotencyKey,
  }) async {
    final mbId = _requireLogin();
    if (ReserveMockData.isMockClinic(hsId)) {
      final user = AuthService.currentUser;
      return ReserveMockData.createBooking(
        hsId: hsId,
        date: date,
        time: time,
        consultTitle: _memoValue(memo, '관심진료'),
        applicant: _memoValue(memo, '성함').isEmpty
            ? (user?.name ?? '테스트회원')
            : _memoValue(memo, '성함'),
        phone: _memoValue(memo, '연락처').isEmpty
            ? (user?.phone ?? '')
            : _memoValue(memo, '연락처'),
      );
    }
    final response = await ApiClient.post(ApiEndpoints.reserveBookings, {
      'mb_id': mbId,
      'hs_id': hsId,
      'date': date,
      'time': time,
      'preferred_lang': '한국어',
      'memo': memo,
      'consent_version': consentVersion,
      'idempotency_key': idempotencyKey,
      'agree': 1,
    });
    final json = _decode(response.body);
    _ensureOk(json, '예약 신청에 실패했습니다.');
    final booking = json['booking'];
    if (booking is Map) {
      final id = NodeValueParser.asInt(booking['id']) ?? 0;
      if (id > 0) return bookingDetail(id);
    }
    throw ReserveApiException('예약 신청 결과를 확인하지 못했습니다.');
  }

  static Future<List<ReserveBooking>> bookings() async {
    final mbId = _requireLogin();
    try {
      final response = await ApiClient.get(
        _withQuery(ApiEndpoints.reserveBookings, {'mb_id': mbId}),
      );
      final json = _decode(response.body);
      _ensureOk(json, '예약 목록을 불러오지 못했습니다.');
      final items = _mapList(json['items'], ReserveBooking.fromJson);
      if (items.isNotEmpty) return items;
    } catch (_) {}
    return ReserveMockData.bookings();
  }

  static Future<int> bookingCount() async {
    final mbId = _mbId;
    if (mbId == null) return 0;
    try {
      final response = await ApiClient.get(
        _withQuery(ApiEndpoints.reserveBookingCount, {'mb_id': mbId}),
      );
      final json = _decode(response.body);
      if (json['success'] == true) {
        final count = NodeValueParser.asInt(json['count']) ?? 0;
        if (count > 0) return count;
      }
    } catch (_) {}
    return ReserveMockData.openBookingCount();
  }

  static Future<ReserveBooking> bookingDetail(int id) async {
    _requireLogin();
    if (ReserveMockData.isMockBooking(id)) {
      final mock = ReserveMockData.booking(id);
      if (mock != null) return mock;
    }
    try {
      final mbId = _requireLogin();
      final response = await ApiClient.get(
        _withQuery(ApiEndpoints.reserveBookingDetail(id), {'mb_id': mbId}),
      );
      final json = _decode(response.body);
      _ensureOk(json, '예약 상세를 불러오지 못했습니다.');
      final booking = json['booking'];
      if (booking is! Map) {
        throw ReserveApiException('예약을 찾을 수 없습니다.');
      }
      return ReserveBooking.fromJson(Map<String, dynamic>.from(booking));
    } catch (_) {
      final mock = ReserveMockData.booking(id);
      if (mock != null) return mock;
      rethrow;
    }
  }

  static Future<void> cancelBooking(int id, String reason) async {
    _requireLogin();
    if (ReserveMockData.isMockBooking(id)) {
      ReserveMockData.cancelBooking(id, reason);
      return;
    }
    final mbId = _requireLogin();
    final response = await ApiClient.post(
      ApiEndpoints.reserveBookingCancel(id),
      {'mb_id': mbId, 'cancel_reason': reason},
    );
    final json = _decode(response.body);
    _ensureOk(json, '예약 취소에 실패했습니다.');
  }

  static Future<List<ReserveClinic>> favorites() async {
    final mbId = _requireLogin();
    try {
      final response = await ApiClient.get(
        _withQuery(ApiEndpoints.reserveFavorites, {'mb_id': mbId}),
      );
      final json = _decode(response.body);
      _ensureOk(json, '찜한 병원을 불러오지 못했습니다.');
      final items = _mapList(json['items'], ReserveClinic.fromJson);
      if (items.isNotEmpty) return items;
    } catch (_) {}
    return ReserveMockData.favorites();
  }

  static Future<bool> toggleFavorite(int id) async {
    final mbId = _requireLogin();
    if (ReserveMockData.isMockClinic(id)) {
      return ReserveMockData.toggleFavorite(id);
    }
    final response = await ApiClient.post(
      ApiEndpoints.reserveFavorite(id),
      {'mb_id': mbId},
    );
    final json = _decode(response.body);
    _ensureOk(json, '찜 처리에 실패했습니다.');
    return json['favorited'] == true;
  }

  static String _requireLogin() {
    final mbId = _mbId;
    if (mbId == null) throw ReserveApiException('로그인이 필요합니다.');
    return mbId;
  }

  static String _memoValue(String memo, String key) {
    final match = RegExp('$key:([^/]+)').firstMatch(memo);
    return match?.group(1)?.trim() ?? '';
  }

  static List<T> _mapList<T>(
    dynamic raw,
    T Function(Map<String, dynamic>) parse,
  ) {
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((item) => parse(Map<String, dynamic>.from(item)))
        .toList();
  }

  static List<String> _asStringList(dynamic raw) {
    if (raw is! List) return const [];
    return raw
        .map((item) => NodeValueParser.asString(item)?.trim() ?? '')
        .where((item) => item.isNotEmpty)
        .toList();
  }
}
