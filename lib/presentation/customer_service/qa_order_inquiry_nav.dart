import 'package:flutter/material.dart';

import '../../core/logging/failure_log.dart';
import '../../data/services/auth_service.dart';
import '../../data/services/qa_service.dart';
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
      // API 미배포·일시 오류 시 작성으로 폴백 (토스트 없이)
      await FailureLog.record(
        code: 'qa.by_order',
        mbId: AuthService.currentUser?.id ?? '',
        reason: e.toString(),
        detail: {'odId': odId},
      );
    }
  }
  if (!context.mounted) return;
  await Navigator.pushNamed(context, '/qa/write', arguments: draft);
}
