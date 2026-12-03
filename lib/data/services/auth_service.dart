import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';
import '../models/user/user_model.dart';
import '../../core/logging/failure_log.dart';
import '../../core/logging/failure_log_member.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_endpoints.dart';
import '../../core/utils/node_value_parser.dart';
import 'fcm_service_stub.dart' if (dart.library.io) 'fcm_service.dart';
import 'apple_auth_service.dart';
import 'cart_service.dart';
import 'kakao_auth_service.dart';
import 'last_login_via_service.dart';
import 'naver_auth_service.dart';
import 'point_service.dart';
import 'prescription_purchase_history_service.dart';
import 'recent_search_service.dart';
import 'recent_view_service.dart';
import 'wish_service.dart';
import 'address_service.dart';
import 'notification_service.dart';

class AuthService {
  static const String _userKey = 'user_data';
  static const String _tokenKey = 'auth_token';
  static const String _isLoggedInKey = 'is_logged_in';
  static const String _autoLoginKey = 'auto_login';
  static UserModel? _memoryUser;
  static int _sessionEpoch = 0;
  static final ValueNotifier<int> sessionTick = ValueNotifier<int>(0);
  static Future<void>? _memberPrefetchInFlight;

  static UserModel? get currentUser => _memoryUser;

  static void _rememberUser(UserModel? user) {
    _memoryUser = user;
    FailureLogMember.sync(user?.id, user?.phone);
  }

  static void _bumpSessionTick() {
    sessionTick.value++;
  }

  /// 쇼핑에서 자주 쓰는 찜·배송지만 로그인/스플래시에서 미리 받는다.
  /// 알림설정·문진·건강 대시보드는 해당 화면 진입 시 짧은 캐시로 받는다.
  static void prefetchMemberLists([String? mbId]) {
    unawaited(_prefetchMemberLists(mbId));
  }

  static Future<void> _prefetchMemberLists(String? mbId) async {
    final pending = _memberPrefetchInFlight;
    if (pending != null) {
      await pending;
      return;
    }
    final run = () async {
      try {
        final id = (mbId ?? _memoryUser?.id ?? '').trim();
        if (id.isEmpty) return;
        await Future.wait<void>([
          WishService.getWishList(),
          AddressService.getAddressList(id),
        ]);
      } catch (_) {}
    }();
    _memberPrefetchInFlight = run;
    try {
      await run;
    } finally {
      if (identical(_memberPrefetchInFlight, run)) {
        _memberPrefetchInFlight = null;
      }
    }
  }

  static bool _hasActiveSessionFlag(SharedPreferences prefs) =>
      prefs.getBool(_isLoggedInKey) == true;

  // 로그인 상태 저장
  static Future<void> saveLoginData({
    required UserModel user,
    String? token, // String?으로 변경
    bool autoLogin = true,
  }) async {
    final prefs = await SharedPreferences.getInstance();

    _rememberUser(user);
    final userJsonStr = json.encode(user.toJson());

    await prefs.setString(_userKey, userJsonStr);
    if (token != null) {
      // token이 null이 아닐 때만 저장
      await prefs.setString(_tokenKey, token);
    } else {
      await prefs.remove(_tokenKey); // 기존 토큰이 있다면 삭제
    }
    await prefs.setBool(_isLoggedInKey, true);
    await prefs.setBool(_autoLoginKey, autoLogin);
    PointService.invalidate(user.id);
    _bumpSessionTick();

    // 부가 동기화는 로그인 화면 전환을 막지 않는다.
    unawaited(RecentViewService.syncLocalToAccount(user.id));
    unawaited(FCMService().registerTokenWithServer());
    prefetchMemberLists(user.id);
  }

  // 로그인 상태 확인
  static Future<bool> isLoggedIn() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_isLoggedInKey) ?? false;
  }

  /// 자동로그인 체크 여부. 키가 없으면 기존 로그인 세션은 유지한다.
  static Future<bool> isAutoLoginEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getBool(_autoLoginKey);
    if (saved != null) return saved;
    return prefs.getBool(_isLoggedInKey) ?? false;
  }

  // 사용자 정보 가져오기
  static Future<UserModel?> getUser() async {
    final prefs = await SharedPreferences.getInstance();
    if (!_hasActiveSessionFlag(prefs)) {
      _rememberUser(null);
      return null;
    }
    if (_memoryUser != null) return _memoryUser;
    final userJson = prefs.getString(_userKey);

    if (userJson != null) {
      try {
        final userData = json.decode(userJson);
        final raw = userData is Map
            ? Map<String, dynamic>.from(userData)
            : <String, dynamic>{};
        final user = UserModel.fromJson(raw);
        _rememberUser(user);
        if (raw.containsKey('password')) {
          await prefs.setString(_userKey, json.encode(user.toJson()));
        }
        return user;
      } catch (e) {
        return null;
      }
    }

    return null;
  }

  // 토큰 가져오기
  static Future<String?> getToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_tokenKey);
  }

  // 로그아웃 (모든 데이터 삭제)
  static Future<void> logout() async {
    final userId = (_memoryUser?.id ?? '').trim();
    _sessionEpoch++;
    final epoch = _sessionEpoch;
    _rememberUser(null);

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_isLoggedInKey, false);
      await prefs.setBool(_autoLoginKey, false);
      await prefs.remove(_userKey);
      await prefs.remove(_tokenKey);
    } catch (_) {}

    if (_sessionEpoch == epoch) {
      _rememberUser(null);
    }
    _bumpSessionTick();

    try {
      if (userId.isNotEmpty) {
        await PrescriptionPurchaseHistoryService.clearCacheForUser(userId);
        await AddressService.clearCheckoutAddressDraft(userId);
        PointService.invalidate(userId);
      }
    } catch (_) {}

    try {
      WishService.clearMemoryCache();
    } catch (_) {}

    try {
      AddressService.invalidateAll();
      NotificationService.invalidate();
    } catch (_) {}

    try {
      CartService.invalidateCartCache();
    } catch (_) {}

    try {
      await RecentSearchService.clear();
    } catch (_) {}

    try {
      await KakaoAuthService.logout();
    } catch (_) {}

    try {
      await NaverAuthService.logout();
    } catch (_) {}

    try {
      final via = await LastLoginViaService.load();
      final appleLogin =
          userId.startsWith('apple_') || via == LastLoginViaService.apple;
      if (appleLogin) {
        await AppleAuthService.logout();
      }
    } catch (_) {}
  }

  /// 탈퇴·차단 등으로 세션이 유효한지 확인.
  /// HTTP 200이고 `active == false`일 때만 false. 호출 측에서 로그아웃한다.
  /// 상태 코드가 200이 아니거나 통신이 실패하면 true를 반환해 로그인 상태를 유지한다.
  static Future<bool> isSessionActive() async {
    try {
      final user = await getUser();
      if (user == null || user.id.trim().isEmpty) return true;

      final response = await ApiClient.get(
        '${ApiEndpoints.authSession}?mb_id=${Uri.encodeQueryComponent(user.id)}',
      );

      if (response.statusCode != 200) return true;

      final decoded = json.decode(response.body);
      if (decoded is! Map) return true;
      return decoded['active'] != false;
    } catch (_) {
      return true;
    }
  }

  // 사용자 정보 업데이트
  static Future<void> updateUser(UserModel user) async {
    final prefs = await SharedPreferences.getInstance();
    if (!_hasActiveSessionFlag(prefs)) {
      _rememberUser(null);
      return;
    }
    _rememberUser(user);
    await prefs.setString(_userKey, json.encode(user.toJson()));
  }

  /// 서버 세션 조회로 회원 정보(레벨 등) 갱신
  static Future<UserModel?> refreshUserFromServer() async {
    final epoch = _sessionEpoch;
    final local = await getUser();
    if (local == null || local.id.trim().isEmpty) return local;

    try {
      final response = await ApiClient.get(
        '${ApiEndpoints.authSession}?mb_id=${Uri.encodeQueryComponent(local.id)}',
      );

      if (_sessionEpoch != epoch) return null;
      if (response.statusCode != 200) return local;

      final decoded = json.decode(response.body);
      if (decoded is! Map) return local;
      if (decoded['active'] != true) return local;

      final userRaw = decoded['user'];
      if (userRaw is! Map) return local;

      final merged = Map<String, dynamic>.from(local.toJson())
        ..addAll(
            NodeValueParser.normalizeMap(Map<String, dynamic>.from(userRaw)));
      final nickDays = NodeValueParser.asInt(decoded['nickModifyDays']);
      if (nickDays != null) {
        merged['nickModifyDays'] = nickDays;
      }
      final refreshed = UserModel.fromJson(merged);
      if (_sessionEpoch != epoch) return null;
      await updateUser(refreshed);
      return _sessionEpoch == epoch ? refreshed : null;
    } catch (_) {
      return _sessionEpoch == epoch ? local : null;
    }
  }

  // 토큰 업데이트
  static Future<void> updateToken(String token) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_tokenKey, token);
  }

  /// 프로필 수정
  ///
  /// 이름 변경은 KCP 본인인증 후에만 가능 — [fromKcp] + [mbDupinfo] 필요.
  static Future<Map<String, dynamic>> updateProfile({
    required String mbId,
    String? name,
    String? nickname,
    String? phone,
    String? mbDupinfo,
    bool fromKcp = false,
  }) async {
    try {
      final requestData = {
        'mbId': mbId,
        if (name != null) 'name': name,
        if (nickname != null) 'nickname': nickname,
        if (phone != null) 'phone': phone,
        if (fromKcp) 'fromKcp': true,
        if (mbDupinfo != null && mbDupinfo.trim().isNotEmpty)
          'mbDupinfo': mbDupinfo.trim(),
      };

      final response = await http.put(
        Uri.parse('${ApiClient.baseUrl}/api/user/profile'),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: json.encode(requestData),
      );

      final data = json.decode(response.body) as Map<String, dynamic>;

      if (response.statusCode == 200 && data['success'] == true) {
        await _storeProfileAfterSave(
          responseUser: data['user'],
          nickname: nickname,
          phone: phone,
        );

        return {
          'success': true,
          'message': data['message'] ?? '프로필이 수정되었습니다.',
        };
      }

      final message = data['message']?.toString() ?? '프로필 수정에 실패했습니다.';
      await FailureLog.record(
        code: 'profile.save',
        mbId: mbId,
        reason: message,
        detail: {
          'status': response.statusCode,
          if (data['code'] != null) 'code': data['code'].toString(),
        },
      );
      return {
        'success': false,
        'message': message,
        'code': data['code']?.toString(),
        'nextChangeDate': data['nextChangeDate']?.toString(),
      };
    } catch (e) {
      await FailureLog.record(
        code: 'profile.save',
        mbId: mbId,
        reason: e.toString(),
      );
      return {
        'success': false,
        'message': '네트워크 오류가 발생했습니다.',
      };
    }
  }

  /// 성공 응답의 `user`로 기기 회원 정보를 바꾸고, 없으면 방금 저장한 닉네임·연락처만 합친다.
  static Future<void> _storeProfileAfterSave({
    required dynamic responseUser,
    String? nickname,
    String? phone,
  }) async {
    final parsed = _userFromProfileResponse(responseUser);
    if (parsed != null) {
      await updateUser(parsed);
      return;
    }

    final local = await getUser();
    if (local == null) return;
    await updateUser(
      local.copyWith(
        nickname: nickname ?? local.nickname,
        phone: phone ?? local.phone,
      ),
    );
  }

  static UserModel? _userFromProfileResponse(dynamic raw) {
    if (raw is! Map) return null;
    try {
      final user = UserModel.fromJson(Map<String, dynamic>.from(raw));
      if (user.id.trim().isEmpty) return null;
      return user;
    } catch (_) {
      return null;
    }
  }

  /// 프로필 사진 업로드 (Node → Cafe24 미러)
  static Future<Map<String, dynamic>> uploadProfileImage({
    required String mbId,
    required dynamic imageFile,
  }) async {
    try {
      final response = await ApiClient.uploadFile(
        ApiEndpoints.profileUploadImage,
        imageFile,
        fields: {'mbId': mbId},
      );

      if (response.statusCode != 200) {
        return {
          'success': false,
          'message': response.statusCode == 413
              ? '사진 용량이 너무 큽니다. (서버 업로드 한도 확인)'
              : '프로필 사진 업로드에 실패했습니다.',
        };
      }

      final data = json.decode(response.body) as Map<String, dynamic>;
      if (data['success'] != true) {
        return {
          'success': false,
          'message': data['message']?.toString() ?? '프로필 사진 업로드에 실패했습니다.',
        };
      }

      UserModel? updatedUser;
      if (data['user'] != null) {
        updatedUser = UserModel.fromJson(
          NodeValueParser.normalizeMap(
            Map<String, dynamic>.from(data['user'] as Map),
          ),
        );
        await updateUser(updatedUser);
      }

      return {
        'success': true,
        'message': data['message']?.toString() ?? '프로필 사진이 업로드되었습니다.',
        'user': updatedUser,
      };
    } catch (e) {
      return {
        'success': false,
        'message': '네트워크 오류가 발생했습니다.',
      };
    }
  }

  /// 비밀번호 확인(재인증) - 개인정보 수정 진입용
  ///
  /// 백엔드에 비밀번호 검증 엔드포인트가 있어야 동작합니다.
  /// 성공 시 true, 불일치/실패 시 false를 반환합니다.
  static Future<bool> verifyPassword({
    required String mbId,
    required String password,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('${ApiClient.baseUrl}/api/user/verify-password'),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: json.encode({
          'mbId': mbId,
          // 로그인과 동일하게 "평문 비밀번호"를 그대로 전송
          // (백엔드에서 PBKDF2 / MySQL PASSWORD() 규칙에 따라 검증)
          'password': password,
        }),
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        return data['success'] == true;
      }

      return false;
    } catch (e) {
      return false;
    }
  }

  /// 비밀번호 변경 (로그인 상태에서 마이페이지에서 사용)
  ///
  /// - 서버 구현에 따라 엔드포인트가 다를 수 있어, 먼저 `/api/user/change-password`를 시도합니다.
  /// - 성공 시 `{ success: true }` 형태를 기대합니다.
  static Future<Map<String, dynamic>> changePassword({
    required String mbId,
    required String newPassword,
  }) async {
    try {
      final response = await http.post(
        Uri.parse('${ApiClient.baseUrl}/api/user/change-password'),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: json.encode({
          'mbId': mbId,
          'newPassword': newPassword,
        }),
      );

      Map<String, dynamic> data = <String, dynamic>{};
      try {
        final decoded = json.decode(response.body);
        if (decoded is Map<String, dynamic>) data = decoded;
      } catch (_) {}

      final ok = response.statusCode == 200 && (data['success'] == true);
      final message = data['message']?.toString() ??
          (ok ? '비밀번호가 변경되었습니다.' : '비밀번호 변경에 실패했습니다.');
      if (!ok) {
        await FailureLog.record(
          code: 'profile.save',
          mbId: mbId,
          reason: message,
          detail: {'status': response.statusCode},
        );
      }
      return {
        'success': ok,
        'message': message,
        'statusCode': response.statusCode,
        'data': data,
      };
    } catch (e) {
      await FailureLog.record(
        code: 'profile.save',
        mbId: mbId,
        reason: e.toString(),
      );
      return {
        'success': false,
        'message': '네트워크 오류가 발생했습니다.',
      };
    }
  }

  /// Cafe24 인플루언서(/inf_adm/) 일회용 로그인 URL 발급
  static Future<Map<String, dynamic>> issueInfluencerLoginToken() async {
    try {
      final user = await getUser();
      if (user == null) {
        return {'success': false, 'message': '로그인이 필요합니다.'};
      }
      if (!user.isInfluencer) {
        return {'success': false, 'message': '인플루언서 권한이 없습니다.'};
      }

      final response = await ApiClient.post(
        ApiEndpoints.influencerLoginToken,
        {'mbId': user.id, 'mb_id': user.id},
      );
      final data = json.decode(response.body);
      final loginUrl = data['loginUrl']?.toString() ?? '';
      final ok = response.statusCode == 200 &&
          data['success'] == true &&
          loginUrl.isNotEmpty;
      return {
        'success': ok,
        'loginUrl': loginUrl,
        'message': data['message']?.toString() ??
            (ok ? '' : '인플루언서 로그인 토큰 발급에 실패했습니다.'),
      };
    } catch (_) {
      return {
        'success': false,
        'message': '인플루언서 페이지 연결에 실패했습니다.',
      };
    }
  }

  /// Cafe24 관리자(/adm/) 일회용 로그인 URL 발급
  static Future<Map<String, dynamic>> issueAdminLoginToken() async {
    try {
      final user = await getUser();
      if (user == null) {
        return {'success': false, 'message': '로그인이 필요합니다.'};
      }
      if (!user.isAdmin) {
        return {'success': false, 'message': '관리자 권한이 없습니다.'};
      }

      final response = await ApiClient.post(
        ApiEndpoints.adminLoginToken,
        {'mbId': user.id, 'mb_id': user.id},
      );
      final data = json.decode(response.body);
      final loginUrl = data['loginUrl']?.toString() ?? '';
      final ok = response.statusCode == 200 &&
          data['success'] == true &&
          loginUrl.isNotEmpty;
      return {
        'success': ok,
        'loginUrl': loginUrl,
        'message':
            data['message']?.toString() ?? (ok ? '' : '관리자 로그인 토큰 발급에 실패했습니다.'),
      };
    } catch (_) {
      return {
        'success': false,
        'message': '관리자 페이지 연결에 실패했습니다.',
      };
    }
  }

  /// 탈퇴 전 진행 중 주문·상담·예약 건수
  static Future<Map<String, dynamic>> getWithdrawPending(String mbId) async {
    try {
      final id = Uri.encodeQueryComponent(mbId.trim());
      final response = await ApiClient.get(
        '${ApiEndpoints.withdrawPending}?mbId=$id',
      );
      final data = json.decode(response.body);
      if (response.statusCode == 200 &&
          data is Map &&
          data['success'] == true) {
        int n(dynamic value) => int.tryParse('$value') ?? 0;
        return {
          'success': true,
          'paymentWaiting': n(data['paymentWaiting']),
          'paid': n(data['paid']),
          'preparing': n(data['preparing']),
          'consultationDone': n(data['consultationDone']),
          'ongoingReservation': n(data['ongoingReservation']),
        };
      }
      return {
        'success': false,
        'message': data is Map
            ? (data['message']?.toString() ?? '진행 중인 내역을 불러오지 못했습니다.')
            : '진행 중인 내역을 불러오지 못했습니다.',
      };
    } catch (_) {
      return {
        'success': false,
        'message': '진행 중인 내역을 불러오지 못했습니다.',
      };
    }
  }

  /// 회원 탈퇴(Soft Delete)
  static Future<Map<String, dynamic>> withdrawMember({
    required String mbId,
    String? reason,
  }) async {
    try {
      final response = await ApiClient.post(
        ApiEndpoints.withdraw,
        {
          'mbId': mbId,
          'reason': (reason ?? '').trim(),
        },
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        return {
          'success': data['success'] == true,
          'message': data['message']?.toString() ?? '',
        };
      }

      return {
        'success': false,
        'message': '회원 탈퇴 처리에 실패했습니다.',
      };
    } catch (e) {
      return {
        'success': false,
        'message': '회원 탈퇴 중 오류가 발생했습니다.',
      };
    }
  }
}
