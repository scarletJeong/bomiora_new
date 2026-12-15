import 'package:flutter/material.dart';

import '../../core/logging/failure_log.dart';
import '../../data/services/auth_service.dart';
import '../../data/services/qa_service.dart';
import '../common/widgets/app_toast_overlay.dart';
import 'models/qa_inquiry_draft.dart';

/// 주문내역 1:1 문의: 기존 문의가 있으면 상세, 없으면 작성.
Future<void> openOrderInquiry({
  required BuildContext context,
  required QaInquiryDraft draft,
}) async {
  final odId = (draft.odId ?? '').trim();
  if (odId.isNotEmpty) {
    try {
      final existing = await QaService.findByOrderId(odId);
      if (!context.mounted) return;
      if (existing != null && existing.wrId > 0) {
        await Navigator.pushNamed(context, '/qa/${existing.wrId}');
        return;
      }
    } catch (e) {
      await FailureLog.record(
        code: 'qa.by_order',
        mbId: AuthService.currentUser?.id ?? '',
        reason: e.toString(),
        detail: {'odId': odId},
      );
      if (!context.mounted) return;
      // 조회 실패 시에도 작성으로 진행할 수 있게 두되, 안내만 한다.
      AppToastOverlay.show(context, '기존 문의 확인에 실패해 새 문의를 엽니다.');
    }
  }
  if (!context.mounted) return;
  await Navigator.pushNamed(context, '/qa/write', arguments: draft);
}
