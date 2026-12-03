import 'package:flutter/material.dart';

import '../../../../../data/models/delivery/delivery_model.dart';
import '../../../../health/health_common/health_responsive_scale.dart';
import 'delivery_detail_products_section.dart';
import 'delivery_detail_reservation_section.dart';
import 'delivery_detail_section_style.dart';

/// 진료 예약 일정 + 주문상품이 합쳐진 카드 (결제완료 등)
class DeliveryDetailReservationProductsCard extends StatelessWidget {
  const DeliveryDetailReservationProductsCard({
    super.key,
    required this.order,
    this.showChangeButton = false,
    this.onChangeTap,
    this.asConsultDone = false,
    this.actions = const [],
    this.reportImageFailure = false,
    this.imageFailureCode,
    this.imageFailureReason,
    this.creditCardDesign = false,
    this.supplyInitiallyExpanded = true,
  });

  /// 추가상품 묶음 기본 펼침 여부 (결제완료: 펼침, 주문상세: 닫힘)
  final bool supplyInitiallyExpanded;

  final OrderDetailModel order;
  final bool showChangeButton;
  final VoidCallback? onChangeTap;

  /// 상담완료 시 제목을 「진료 완료」로 표시
  final bool asConsultDone;
  final List<
      ({
        String label,
        Future<void> Function()? onTap,
        DeliveryDetailProductActionStyle style,
      })> actions;

  /// 결제완료 상품 사진 실패를 로그에 남긴다.
  final bool reportImageFailure;
  final String? imageFailureCode;
  final String? imageFailureReason;

  /// 신용카드 결제완료 디자인 (추가상품 기본 펼침)
  final bool creditCardDesign;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: DeliveryDetailSectionStyle.cardPadding(context),
      decoration: DeliveryDetailSectionStyle.cardDecoration(
        context,
        creditCardDesign: creditCardDesign,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DeliveryDetailReservationSection(
            order: order,
            showChangeButton: showChangeButton,
            onChangeTap: onChangeTap,
            asCard: false,
            iconColor: DeliveryDetailSectionStyle.muted,
            titleText: asConsultDone ? '진료 완료' : null,
            creditCardDesign: creditCardDesign,
            // 신규 디자인도 제목 아래·버튼 아래 회색 구분선 표시
            showDividers: true,
          ),
          SizedBox(height: healthDp(context, 20)),
          Container(
            width: double.infinity,
            height: healthDp(context, 1),
            // 카드 테두리 색상과 동일 (신규 디자인은 0x7FD2D2D2)
            color: creditCardDesign
                ? const Color(0x7FD2D2D2)
                : DeliveryDetailSectionStyle.border,
          ),
          SizedBox(height: healthDp(context, asConsultDone ? 30 : 20)),
          DeliveryDetailProductsSection(
            order: order,
            actions: actions,
            asCard: false,
            reportImageFailure: reportImageFailure,
            imageFailureCode: imageFailureCode,
            imageFailureReason: imageFailureReason,
            creditCardDesign: creditCardDesign,
            smallTitle: asConsultDone,
            supplyInitiallyExpanded: supplyInitiallyExpanded,
          ),
        ],
      ),
    );
  }
}
