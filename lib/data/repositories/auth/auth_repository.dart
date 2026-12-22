import 'dart:convert';
import 'package:crypto/crypto.dart';
import '../../../core/logging/failure_log.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_endpoints.dart';

class AuthRepository {
  static String _asErrorMessage(dynamic value,
      {String fallback = '요청 처리 중 오류가 발생했습니다'}) {
    if (value == null) return fallback;
    if (value is String && value.isNotEmpty) return value;
    return value.toString();
  }

  /// KCP 등 본인인증 고유값(`mb_dupinfo`)으로 이미 가입된 계정이 있는지 확인
  static Future<Map<String, dynamic>> checkDupInfo({
    required String mbDupinfo,
  }) async {
    final trimmed = mbDupinfo.trim();
    if (trimmed.isEmpty) {
      return {'success': true, 'exists': false};
    }
    try {
      final response = await ApiClient.post(ApiEndpoints.checkDupInfo, {
        'mb_dupinfo': trimmed,
      });

      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        final data =
            decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
        final exists = data['exists'] == true ||
            data['duplicate'] == true ||
            data['registered'] == true;
        return {
          'success': true,
          'exists': exists,
          'error': exists
              ? _asErrorMessage(
                  data['message'],
                  fallback: '이미 가입된 본인인증 정보입니다.',
                )
              : null,
        };
      }

      // 엔드포인트 미배포(404 등) — 클라이언트만으로는 막지 않고 서버 register에서 검증
      return {'success': true, 'exists': false};
    } catch (e) {
      return {'success': false, 'exists': false, 'error': e.toString()};
    }
  }

  static Future<Map<String, dynamic>> checkEmail({
    required String email,
  }) async {
    try {
      final response = await ApiClient.post(ApiEndpoints.checkEmail, {
        'email': email,
      });

      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        final data =
            decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
        final exists = data['exists'] == true;
        return {
          'success': true,
          'exists': exists,
          'data': data,
          'error': exists
              ? _asErrorMessage(data['message'], fallback: '이미 존재하는 이메일입니다.')
              : null,
        };
      }

      String errorMessage = '서버 오류: ${response.statusCode}';
      try {
        final errorData = json.decode(response.body);
        if (errorData is Map<String, dynamic>) {
          errorMessage = _asErrorMessage(
            errorData['message'] ?? errorData['error'],
            fallback: errorMessage,
          );
        }
      } catch (_) {}

      if (!errorMessage.contains('이미 존재') && !errorMessage.contains('이미 있는')) {
        await FailureLog.record(
          code: 'auth.checkEmail',
          mbId: '',
          reason: errorMessage,
          detail: {'email': email, 'status': response.statusCode},
        );
      }
      return {
        'success': false,
        'exists': false,
        'error': errorMessage,
      };
    } catch (e, stack) {
      await FailureLog.record(
        code: 'auth.checkEmail',
        mbId: '',
        reason: e.toString(),
        detail: {'email': email, 'stack': stack.toString()},
      );
      return {
        'success': false,
        'exists': false,
        'error': '아이디 확인 중 오류가 발생했습니다.',
      };
    }
  }

  /// 비밀번호를 SHA1로 해시 처리 (PHP 서버와 호환)
  static String hashPassword(String password) {
    final bytes = utf8.encode(password);
    final digest = sha1.convert(bytes);
    return digest.toString();
  }

  // 로그인 API 호출 (Spring Boot 서버)
  static Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) async {
    try {
      // 평문 비밀번호를 전송 (Spring Boot에서 PBKDF2로 검증)
      final response = await ApiClient.post(ApiEndpoints.login, {
        'email': email.trim(),
        'password': password,
      });

      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        final data =
            decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};

        // success 필드가 없으면 기본값으로 true 설정
        final success = data['success'] ?? true;

        return {
          'success': success,
          'data': data,
          'error': success
              ? null
              : _asErrorMessage(data['message'], fallback: '로그인에 실패했습니다'),
        };
      } else if (response.statusCode == 405) {
        // Method Not Allowed - 서버가 POST를 허용하지 않음
        return {
          'success': false,
          'error': '서버 설정 오류: POST 메서드가 허용되지 않습니다. 서버 관리자에게 문의하세요.',
        };
      } else {
        String errorMessage = '서버 오류: ${response.statusCode}';
        try {
          final errorData = json.decode(response.body);
          if (errorData is Map<String, dynamic>) {
            errorMessage = _asErrorMessage(
              errorData['message'] ?? errorData['error'],
              fallback: errorMessage,
            );
          }
        } catch (e) {
          // JSON 파싱 실패 시 기본 메시지 사용
        }

        return {
          'success': false,
          'error': errorMessage,
        };
      }
    } catch (_) {
      // 연결 실패는 화면 catch에서 통신 실패 문구를 보여 준다.
      rethrow;
    }
  }

  // 카카오 로그인 — social/login 과 동일 응답 (needRegister 지원)
  static Future<Map<String, dynamic>> loginWithKakao({
    required String kakaoId,
    required String? email,
    required String? nickname,
    String? profileImageUrl,
    String? accessToken,
  }) {
    return loginWithSocial(
      provider: 'kakao',
      identifier: kakaoId,
      email: email,
      nickname: nickname,
      profileImageUrl: profileImageUrl,
      accessToken: accessToken,
    );
  }

  /// 네이버 로그인 (네이버 SDK 연동 후 identifier 전달)
  static Future<Map<String, dynamic>> loginWithNaver({
    required String naverId,
    String? email,
    String? nickname,
    String? name,
    String? profileImageUrl,
    String? gender,
    String? birthday,
    String? accessToken,
    String? mobile,
    String oauthKey = 'new',
  }) {
    return loginWithSocial(
      provider: 'naver',
      identifier: naverId,
      email: email,
      nickname: nickname,
      name: name,
      profileImageUrl: profileImageUrl,
      gender: gender,
      birthday: birthday,
      accessToken: accessToken,
      mobile: mobile,
      oauthKey: oauthKey,
    );
  }

  static Future<Map<String, dynamic>> loginWithApple({
    required String appleId,
    String? email,
    String? name,
    String? identityToken,
    String? authorizationCode,
  }) {
    return loginWithSocial(
      provider: 'apple',
      identifier: appleId,
      email: email,
      name: name,
      accessToken: identityToken,
      authorizationCode: authorizationCode,
      identityToken: identityToken,
    );
  }

  static Future<Map<String, dynamic>> loginWithSocial({
    required String provider,
    required String identifier,
    String? email,
    String? nickname,
    String? name,
    String? profileImageUrl,
    String? accessToken,
    String? gender,
    String? birthday,
    String? identityToken,
    String? authorizationCode,
    String? mobile,
    String? oauthKey,
  }) async {
    try {
      final endpoint = provider == 'naver'
          ? ApiEndpoints.naverLogin
          : provider == 'kakao'
              ? ApiEndpoints.kakaoLogin
              : provider == 'apple'
                  ? ApiEndpoints.appleLogin
                  : ApiEndpoints.socialLogin;

      final response = await ApiClient.post(endpoint, {
        'provider': provider,
        'identifier': identifier,
        if (provider == 'kakao') 'kakaoId': identifier,
        if (provider == 'naver') 'naverId': identifier,
        if (provider == 'apple') 'appleId': identifier,
        if (email != null && email.isNotEmpty) 'email': email,
        if (nickname != null && nickname.isNotEmpty) 'nickname': nickname,
        if (name != null && name.isNotEmpty) 'name': name,
        if (profileImageUrl != null && profileImageUrl.isNotEmpty)
          'profileImageUrl': profileImageUrl,
        if (accessToken != null && accessToken.isNotEmpty)
          'accessToken': accessToken,
        if (identityToken != null && identityToken.isNotEmpty)
          'identityToken': identityToken,
        if (authorizationCode != null && authorizationCode.isNotEmpty)
          'authorizationCode': authorizationCode,
        if (gender != null && gender.isNotEmpty) 'gender': gender,
        if (birthday != null && birthday.isNotEmpty) 'birthday': birthday,
        if (mobile != null && mobile.isNotEmpty) 'mobile': mobile,
        if (oauthKey != null && oauthKey.isNotEmpty) 'oauthKey': oauthKey,
      });

      return _parseSocialAuthResponse(response);
    } catch (e) {
      return {
        'success': false,
        'transportFailure': true,
        'error': e.toString(),
      };
    }
  }

  static Future<Map<String, dynamic>> registerWithSocial({
    required String provider,
    required String identifier,
    required String phone,
    required String email,
    required String name,
    String? nickname,
    String? gender,
    String? birthday,
    String? profileImageUrl,
    String? identityToken,
    String? authorizationCode,
    String? oauthKey,
    Map<String, bool>? agreements,
  }) async {
    try {
      final response = await ApiClient.post(ApiEndpoints.socialRegister, {
        'provider': provider,
        'identifier': identifier,
        if (provider == 'kakao') 'kakaoId': identifier,
        if (provider == 'naver') 'naverId': identifier,
        if (provider == 'apple') 'appleId': identifier,
        'phone': phone,
        'email': email,
        'name': name,
        if (nickname != null && nickname.isNotEmpty) 'nickname': nickname,
        if (gender != null && gender.isNotEmpty) 'gender': gender,
        if (birthday != null && birthday.isNotEmpty) 'birthday': birthday,
        if (profileImageUrl != null && profileImageUrl.isNotEmpty)
          'profileImageUrl': profileImageUrl,
        if (identityToken != null && identityToken.isNotEmpty)
          'identityToken': identityToken,
        if (authorizationCode != null && authorizationCode.isNotEmpty)
          'authorizationCode': authorizationCode,
        if (oauthKey != null && oauthKey.isNotEmpty) 'oauthKey': oauthKey,
        'agreements': agreements ??
            const {
              'terms': true,
              'privacy': true,
            },
      });

      return _parseSocialAuthResponse(response);
    } catch (e, stack) {
      await FailureLog.record(
        code: 'auth.socialRegister',
        mbId: '',
        reason: e.toString(),
        detail: {'provider': provider, 'stack': stack.toString()},
      );
      return {
        'success': false,
        'error': '회원가입에 실패했습니다.',
      };
    }
  }

  static Map<String, dynamic> _parseSocialAuthResponse(dynamic response) {
    if (response.statusCode != 200) {
      String errorMessage = '서버 오류: ${response.statusCode}';
      try {
        final errorData = json.decode(response.body);
        if (errorData is Map<String, dynamic>) {
          errorMessage = _asErrorMessage(
            errorData['message'] ?? errorData['error'],
            fallback: errorMessage,
          );
        }
      } catch (_) {}
      return {
        'success': false,
        'error': errorMessage,
      };
    }

    final decoded = json.decode(response.body);
    final data =
        decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
    final success = data['success'] == true;
    final needRegister = data['needRegister'] == true;
    final needLink = data['needLink'] == true;

    return {
      'success': success,
      'needRegister': needRegister,
      'needLink': needLink,
      'identifier': data['identifier'],
      'candidates': data['candidates'],
      'data': data,
      'prefill': data['prefill'],
      'error': success
          ? null
          : needRegister || needLink
              ? null
              : _asErrorMessage(
                  data['message'],
                  fallback: '소셜 인증에 실패했습니다.',
                ),
    };
  }

  static Future<Map<String, dynamic>> linkNaverAccount({
    required String identifier,
    required String phone,
    required String otpToken,
    String? email,
    String? nickname,
    String? name,
    String? profileImageUrl,
  }) async {
    try {
      final response = await ApiClient.post(ApiEndpoints.socialLinkNaver, {
        'identifier': identifier,
        'naverId': identifier,
        'phone': phone,
        'otpToken': otpToken,
        'oauthKey': 'new',
        if (email != null && email.isNotEmpty) 'email': email,
        if (nickname != null && nickname.isNotEmpty) 'nickname': nickname,
        if (name != null && name.isNotEmpty) 'name': name,
        if (profileImageUrl != null && profileImageUrl.isNotEmpty)
          'profileImageUrl': profileImageUrl,
      });
      return _parseSocialAuthResponse(response);
    } catch (e) {
      return {
        'success': false,
        'error': e.toString(),
      };
    }
  }

  // (구) 카카오 전용 구현 제거 — loginWithSocial 사용

  // 아이디/비밀번호호 찾기 API 호출
  ///
  /// - 본인인증(KCP): `fromKcp` + `mbDupinfo` (이름·휴대폰은 인증서와 교차검증용)
  /// - 소유인증(OTP): `otpToken`(id_find) + 이름 + 휴대폰
  static Future<Map<String, dynamic>> findId({
    required String name,
    required String phone,
    String? otpToken,
    bool fromKcp = false,
    String? mbDupinfo,
  }) async {
    try {
      final body = <String, dynamic>{
        'name': name,
        'phone': phone,
        if (otpToken != null && otpToken.trim().isNotEmpty)
          'otpToken': otpToken.trim(),
        if (fromKcp) 'from_kcp': true,
        if (mbDupinfo != null && mbDupinfo.trim().isNotEmpty)
          'mb_dupinfo': mbDupinfo.trim(),
      };
      final response = await ApiClient.post(ApiEndpoints.findId, body);

      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        final data =
            decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
        final success = data['success'] ?? true;
        return {
          'success': success,
          'data': data,
          'accounts': data['accounts'],
          'error': success
              ? null
              : _asErrorMessage(data['message'], fallback: '아이디 찾기에 실패했습니다'),
        };
      }

      String errorMessage = '서버 오류: ${response.statusCode}';
      try {
        final errorData = json.decode(response.body);
        if (errorData is Map<String, dynamic>) {
          errorMessage = _asErrorMessage(
            errorData['message'] ?? errorData['error'],
            fallback: errorMessage,
          );
        }
      } catch (_) {}

      return {
        'success': false,
        'error': errorMessage,
      };
    } catch (e) {
      return {
        'success': false,
        'transportFailure': true,
        'error': e.toString(),
      };
    }
  }

  /// 서버가 회원이 없다고 답한 경우만 true. 통신 실패는 false.
  static bool isMissingMemberResult(Map<String, dynamic> result) {
    if (result['transportFailure'] == true) return false;
    return result['error']?.toString().trim() == '일치하는 회원 정보를 찾을 수 없습니다.';
  }

  /// 비밀번호 찾기 사전 확인
  ///
  /// - 문자(OTP): `otpToken` + `identifier`(가입 이메일, mb_email) + 이름 + 휴대폰 (본인인증 등록 시 차단)
  /// - KCP: `fromKcp` + `mbDupinfo` + `identifier`(가입 이메일)
  /// - 레거시: `email`(로그인 이메일) + 이름 + 휴대폰만
  static Future<Map<String, dynamic>> forgotPassword({
    required String name,
    required String phone,
    String? email,
    String? identifier,
    String? otpToken,
    bool fromKcp = false,
    String? mbDupinfo,
  }) async {
    try {
      final body = <String, dynamic>{
        'name': name,
        'phone': phone,
        if (email != null && email.trim().isNotEmpty) 'email': email.trim(),
        if (identifier != null && identifier.trim().isNotEmpty)
          'identifier': identifier.trim(),
        if (otpToken != null && otpToken.trim().isNotEmpty)
          'otpToken': otpToken.trim(),
        if (fromKcp) 'from_kcp': true,
        if (mbDupinfo != null && mbDupinfo.trim().isNotEmpty)
          'mb_dupinfo': mbDupinfo.trim(),
      };

      final response = await ApiClient.post(ApiEndpoints.forgotPassword, body);

      Map<String, dynamic> data = <String, dynamic>{};
      try {
        final decoded = json.decode(response.body);
        if (decoded is Map<String, dynamic>) data = decoded;
      } catch (_) {}

      final success = data['success'] == true;
      return {
        'success': success,
        'data': data,
        'code': data['code']?.toString(),
        'error': success
            ? null
            : _asErrorMessage(data['message'], fallback: '비밀번호 찾기에 실패했습니다'),
      };
    } catch (e) {
      return {
        'success': false,
        'transportFailure': true,
        'error': e.toString(),
      };
    }
  }

  static Future<Map<String, dynamic>> otpSend({
    required String purpose,
    required String name,
    required String phone,
  }) async {
    try {
      final response = await ApiClient.post(ApiEndpoints.otpSend, {
        'purpose': purpose,
        'name': name,
        'phone': phone,
      });

      Map<String, dynamic> data = <String, dynamic>{};
      try {
        final decoded = json.decode(response.body);
        if (decoded is Map<String, dynamic>) data = decoded;
      } catch (_) {}

      if (response.statusCode == 200) {
        return {
          'success': data['success'] == true,
          'data': data,
          'otpToken': data['otpToken'],
          'expiresAt': data['expiresAt'],
          'ttlSeconds': data['ttlSeconds'],
          'resendCooldownSeconds': data['resendCooldownSeconds'],
          'retryAfterSec': data['retryAfterSec'],
          'code': data['code'],
          'error': null,
        };
      }

      final raw = _asErrorMessage(
        data['message'] ?? data['error'],
        fallback: '인증번호 발송에 실패했습니다. (${response.statusCode})',
      );
      return {
        'success': false,
        'data': data,
        'code': data['code']?.toString(),
        'retryAfterSec': data['retryAfterSec'],
        'error': await _safeOtpSendError(raw),
      };
    } catch (e) {
      return {
        'success': false,
        'error': await _safeOtpSendError('인증번호 발송 중 오류가 발생했습니다: $e'),
      };
    }
  }

  /// 알림톡 업체 코드나 예외 문자열은 로그로만 남기고, 화면에는 짧은 한글만 준다.
  static Future<String> _safeOtpSendError(String raw) async {
    final text = raw.trim();
    final shown = _otpSendUserMessage(text);
    if (shown != text) {
      await FailureLog.record(
        code: 'auth.otpSend',
        mbId: '',
        reason: text.isEmpty ? 'empty' : text,
      );
    }
    return shown;
  }

  static String _otpSendUserMessage(String text) {
    final lower = text.toLowerCase();
    if (lower.contains('invalidphonenumber') || lower.contains('k102')) {
      return '휴대폰 번호를 올바르게 입력해 주세요.';
    }
    final technical = text.isEmpty ||
        RegExp(r'\bK\d{3}\b').hasMatch(text) ||
        text.contains('Exception') ||
        text.contains('Error:') ||
        !RegExp(r'[가-힣]').hasMatch(text) ||
        RegExp(r'\(\d{3}\)\s*$').hasMatch(text);
    if (technical) return '인증번호 발송에 실패했습니다.';
    return text;
  }

  static Future<Map<String, dynamic>> otpVerify({
    required String otpToken,
    required String code,
    required String purpose,
  }) async {
    try {
      final response = await ApiClient.post(ApiEndpoints.otpVerify, {
        'otpToken': otpToken,
        'code': code,
        'purpose': purpose,
      });

      Map<String, dynamic> data = <String, dynamic>{};
      try {
        final decoded = json.decode(response.body);
        if (decoded is Map<String, dynamic>) data = decoded;
      } catch (_) {}

      if (response.statusCode == 200) {
        final ok = data['success'] == true;
        if (!ok) {
          await FailureLog.record(
            code: 'auth.otpVerify',
            mbId: '',
            reason: _asErrorMessage(
              data['message'] ?? data['error'],
              fallback: '인증에 실패했습니다.',
            ),
            detail: {
              'purpose': purpose,
              if (data['code'] != null) 'code': data['code'].toString(),
            },
          );
        }
        return {
          'success': ok,
          'data': data,
          'code': data['code'],
          'error': null,
        };
      }

      final errorMessage = _asErrorMessage(
        data['message'] ?? data['error'],
        fallback: '인증번호 확인에 실패했습니다. (${response.statusCode})',
      );
      await FailureLog.record(
        code: 'auth.otpVerify',
        mbId: '',
        reason: errorMessage,
        detail: {
          'purpose': purpose,
          'status': response.statusCode,
        },
      );
      return {
        'success': false,
        'data': data,
        'code': data['code']?.toString(),
        'expiresAt': data['expiresAt'],
        'tryCount': data['tryCount'],
        'remainingAttempts': data['remainingAttempts'],
        'error': errorMessage,
      };
    } catch (e, stack) {
      await FailureLog.record(
        code: 'auth.otpVerify',
        mbId: '',
        reason: e.toString(),
        detail: {'purpose': purpose, 'stack': stack.toString()},
      );
      return {
        'success': false,
        'transportFailure': true,
        'error': '인증에 실패했습니다.',
      };
    }
  }

  /// 비밀번호 재설정
  ///
  /// - OTP: `otpToken` + `identifier`(가입 이메일) + 이름 + 휴대폰
  /// - KCP: `fromKcp` + `mbDupinfo` + `identifier`(가입 이메일)
  /// - 레거시: `email` + 이름 + 휴대폰
  static Future<Map<String, dynamic>> resetPassword({
    required String name,
    required String phone,
    required String password,
    String? email,
    String? identifier,
    String? otpToken,
    bool fromKcp = false,
    String? mbDupinfo,
  }) async {
    try {
      final body = <String, dynamic>{
        'name': name,
        'phone': phone,
        'password': password,
        if (email != null && email.trim().isNotEmpty) 'email': email.trim(),
        if (identifier != null && identifier.trim().isNotEmpty)
          'identifier': identifier.trim(),
        if (otpToken != null && otpToken.trim().isNotEmpty)
          'otpToken': otpToken.trim(),
        if (fromKcp) 'from_kcp': true,
        if (mbDupinfo != null && mbDupinfo.trim().isNotEmpty)
          'mb_dupinfo': mbDupinfo.trim(),
      };

      final response = await ApiClient.post(ApiEndpoints.resetPassword, body);

      Map<String, dynamic> data = <String, dynamic>{};
      try {
        final decoded = json.decode(response.body);
        if (decoded is Map<String, dynamic>) data = decoded;
      } catch (_) {}

      final success = data['success'] == true;
      return {
        'success': success,
        'data': data,
        'error': success
            ? null
            : _asErrorMessage(
                data['message'],
                fallback: '비밀번호 재설정에 실패했습니다',
              ),
      };
    } catch (e) {
      return {
        'success': false,
        'transportFailure': true,
        'error': e.toString(),
      };
    }
  }

  // 회원가입 API 호출 (Spring Boot 서버)
  static Future<Map<String, dynamic>> register({
    required String email,
    required String password,
    required String name,
    String? phone,
    String? birthday,
    String? gender,
    Map<String, dynamic>? certInfo,
    Map<String, bool>? agreements,
  }) async {
    try {
      // 평문 비밀번호를 전송 (Spring Boot에서 PBKDF2로 해싱)
      final mbDup = (certInfo?['mb_dupinfo'] ?? certInfo?['mbDupinfo'])
          ?.toString()
          .trim();
      final response = await ApiClient.post(ApiEndpoints.register, {
        'email': email,
        'password': password, // 평문 비밀번호 전송 (HTTPS로 보호)
        'name': name,
        'phone': phone,
        'birthday': birthday,
        'gender': gender,
        if (mbDup != null && mbDup.isNotEmpty) 'mb_dupinfo': mbDup,
        'certInfo': certInfo,
        'agreements': agreements,
      });

      if (response.statusCode == 200) {
        final decoded = json.decode(response.body);
        final data =
            decoded is Map<String, dynamic> ? decoded : <String, dynamic>{};
        final message = data['message']?.toString().trim() ?? '';
        return {
          'success': data['success'],
          'data': data,
          'error': message.isEmpty ? null : message,
        };
      }

      String? errorMessage;
      try {
        final errorData = json.decode(response.body);
        if (errorData is Map<String, dynamic>) {
          final raw = errorData['message'] ?? errorData['error'];
          final message = raw?.toString().trim() ?? '';
          if (message.isNotEmpty) errorMessage = message;
        }
      } catch (_) {}

      return {
        'success': false,
        'error': errorMessage,
      };
    } catch (_) {
      // 연결 실패는 화면 catch에서 통신 실패 문구를 보여 준다.
      rethrow;
    }
  }
}
