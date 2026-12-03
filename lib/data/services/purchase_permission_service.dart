import 'dart:convert';

import '../../core/network/api_client.dart';
import '../../core/network/api_endpoints.dart';
import 'auth_service.dart';

/// 상품구입 권한 확인 (웹 `mb_level < de_level_sell` 규칙).
///
/// 서버가 최종 판단하며, 앱은 버튼을 누른 시점에 먼저 확인해 안내만 보여 준다.
/// 네트워크 오류 때는 막지 않는다(실제 담기·결제 때 서버가 다시 막는다).
class PurchasePermissionService {
  static const String deniedMessage = '상품을 구입할 수 있는 권한이 없습니다.';

  static String? _allowedMbId;
  static DateTime? _allowedAt;
  static const Duration _allowedTtl = Duration(seconds: 30);

  /// 구매 가능하면 null, 불가하면 안내 문구를 돌려준다.
  static Future<String?> deniedMessageOrNull() async {
    try {
      final user = await AuthService.getUser();
      final mbId = user?.id.trim() ?? '';
      if (mbId.isEmpty) return null; // 비회원은 로그인 안내가 따로 처리한다.

      if (_allowedMbId == mbId &&
          _allowedAt != null &&
          DateTime.now().difference(_allowedAt!) < _allowedTtl) {
        return null;
      }

      final response = await ApiClient.get(
        '${ApiEndpoints.cartPurchasePermission}?mb_id=${Uri.encodeQueryComponent(mbId)}',
      );
      if (response.statusCode != 200) return null;
      final body = json.decode(response.body);
      if (body is! Map || body['success'] != true) return null;

      if (body['allowed'] == false) {
        _allowedMbId = null;
        _allowedAt = null;
        final message = (body['message'] ?? '').toString().trim();
        return message.isNotEmpty ? message : deniedMessage;
      }
      _allowedMbId = mbId;
      _allowedAt = DateTime.now();
      return null;
    } catch (_) {
      return null;
    }
  }
}
