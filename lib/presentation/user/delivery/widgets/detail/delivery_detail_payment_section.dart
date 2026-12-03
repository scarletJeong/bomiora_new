import 'package:flutter/material.dart';

import '../../../../../core/utils/date_formatter.dart';
import '../../../../../core/utils/price_formatter.dart';
import '../../../../../data/models/delivery/delivery_model.dart';
import '../../../../../data/services/app_config_service.dart';
import '../../../../health/health_common/health_responsive_scale.dart';
import 'delivery_detail_deposit_card.dart';
import 'delivery_detail_section_style.dart';

/// 총 결제비용 / 결제 정보 섹션
class DeliveryDetailPaymentSection extends StatefulWidget {
  const DeliveryDetailPaymentSection({
    super.key,
    required this.order,
    this.initiallyExpanded = false,
    this.compact = false,
    this.cancelled = false,
    this.creditCardDesign = false,
    this.hideDateWhenAwaiting = false,
  });

  final OrderDetailModel order;
  final bool initiallyExpanded;
  final bool compact;

  /// 주문취소 전용 레이아웃
  final bool cancelled;

  /// 결제완료 신규 디자인 (신용카드·계좌이체): 금액 20·내역 구분선 없음·구매금액
  final bool creditCardDesign;

  /// 주문상세 입금전(결제대기중)에는 결제일시 행 숨김
  final bool hideDateWhenAwaiting;

  @override
  State<DeliveryDetailPaymentSection> createState() =>
      _DeliveryDetailPaymentSectionState();
}

class _DeliveryDetailPaymentSectionState
    extends State<DeliveryDetailPaymentSection> {
  late bool _expanded;
  PointSettings _pointSettings = PointSettings.defaults;

  @override
  void initState() {
    super.initState();
    _expanded = widget.initiallyExpanded;
    _loadPointSettings();
  }

  Future<void> _loadPointSettings() async {
    final settings = await AppConfigService.pointSettings();
    if (!mounted) return;
    setState(() => _pointSettings = settings);
  }

  bool get _isVirtual => widget.order.paymentMethod.contains('가상');
  bool get _isCash => _isVirtual || widget.order.paymentMethod.contains('계좌이체');

  bool get _isAwaitingPayment =>
      widget.order.displayStatus == '결제대기중' || widget.order.odStatus == '주문';

  int get _coupon {
    if (widget.order.couponDiscount > 0) return widget.order.couponDiscount;
    final leftover = widget.order.discountAmount - widget.order.pointDiscount;
    return leftover > 0 ? leftover : 0;
  }

  int get _point {
    if (widget.order.pointDiscount > 0) return widget.order.pointDiscount;
    return widget.order.discountAmount;
  }

  int get _expectedPoint {
    if (!_pointSettings.showExpectedEarn) return 0;
    final itemPoints = widget.order.products.fold<int>(
      0,
      (sum, item) => sum + (item.ctPoint > 0 ? item.ctPoint : 0),
    );
    if (itemPoints > 0) return itemPoints;
    final shippingNet = widget.order.deliveryFee - widget.order.sendCoupon;
    final base = widget.order.totalPrice - shippingNet;
    if (base <= 0) return 0;
    final rate = _pointSettings.pointRate;
    if (rate <= 0) return 0;
    return (base * rate / 100).floor();
  }

  /// `2026.01.01 10:16:00` (초 포함, 콜론 뒤 공백 없음)
  String get _paymentDateLabel {
    return DateDisplayFormatter.formatOrderDateTime(widget.order.orderDate);
  }

  static const String _kVirtualAccountHolder = '(주)보미오라';

  String _depositHolder(String? bankHolder) {
    final method = (widget.order.paymentMethod ?? '').trim();
    // 가상계좌 예금주는 항상 (주)보미오라 (비대면/일반 공통)
    if (method.contains('가상') || method.contains('무통장')) {
      return _kVirtualAccountHolder;
    }
    final depositName = (widget.order.odDepositName ?? '').trim();
    if (depositName.isNotEmpty) return depositName;
    return (bankHolder ?? '').trim();
  }

  String get _cancelReasonLabel {
    final label = (widget.order.cancelReasonLabel ?? '').trim();
    if (label.isNotEmpty) return label;
    final type = (widget.order.cancelType ?? '').trim();
    if (type == '고객직접') return '고객 요청';
    if (type == '시스템자동') return '입금 기한 만료';
    if (type == '관리자') return '고객 요청(관리자)';
    if (type == '기타') return '기타';
    final reason = (widget.order.cancelReason ?? '').trim();
    if (reason.contains('입금기한') || reason.contains('입금 기한')) {
      return '입금 기한 만료';
    }
    if (reason.contains('본인 직접') || reason.contains('고객직접')) {
      return '고객 요청';
    }
    if (reason.contains('관리자')) return '고객 요청(관리자)';
    return '기타';
  }

  String get _cancelDateLabel {
    return DateDisplayFormatter.formatOrderDateTime(widget.order.cancelDate);
  }

  int get _cancelledAmount => widget.order.cancelPrice;

  @override
  Widget build(BuildContext context) {
    if (widget.cancelled) {
      return _buildCancelled(context);
    }
    return _buildNormal(context);
  }

  Widget _buildCancelled(BuildContext context) {
    final order = widget.order;

    return Container(
      width: double.infinity,
      padding: DeliveryDetailSectionStyle.cardPadding(context),
      decoration: DeliveryDetailSectionStyle.cardDecoration(
        context,
        creditCardDesign: widget.creditCardDesign,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Row(
                  children: [
                    Text(
                      '취소비용',
                      style: TextStyle(
                        color: widget.creditCardDesign
                            ? const Color(0xFF1A1A1E)
                            : DeliveryDetailSectionStyle.ink,
                        fontSize: healthSp(context, 16),
                        fontFamily: DeliveryDetailSectionStyle.font,
                        fontWeight: FontWeight.w500,
                        letterSpacing: -1.44,
                      ),
                    ),
                    SizedBox(width: healthDp(context, 4)),
                    AnimatedRotation(
                      turns: _expanded ? 0.5 : 0,
                      duration: const Duration(milliseconds: 180),
                      child: Icon(
                        Icons.keyboard_arrow_down,
                        size: healthDp(context, 16),
                        color: DeliveryDetailSectionStyle.ink,
                      ),
                    ),
                  ],
                ),
                const Spacer(),
                Text(
                  '${PriceFormatter.format(_cancelledAmount)}원',
                  style: TextStyle(
                    color: DeliveryDetailSectionStyle.pink,
                    fontSize:
                        healthSp(context, widget.creditCardDesign ? 20 : 16),
                    fontFamily: DeliveryDetailSectionStyle.font,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: healthDp(context, 10)),
          _infoRow(
            context,
            label: '취소일시',
            value: _cancelDateLabel,
            valueStyle: TextStyle(
              color: widget.creditCardDesign
                  ? const Color(0xFF374151)
                  : DeliveryDetailSectionStyle.ink,
              fontSize: healthSp(context, 14),
              fontFamily: DeliveryDetailSectionStyle.font,
              fontWeight: FontWeight.w500,
              height: 1.43,
            ),
          ),
          SizedBox(height: healthDp(context, 10)),
          _infoRow(
            context,
            label: '취소사유',
            value: _cancelReasonLabel,
            valueStyle: TextStyle(
              color: widget.creditCardDesign
                  ? const Color(0xFF374151)
                  : DeliveryDetailSectionStyle.ink,
              fontSize: healthSp(context, 14),
              fontFamily: DeliveryDetailSectionStyle.font,
              fontWeight: FontWeight.w500,
              height: 1.43,
            ),
          ),
          if (_expanded) ...[
            SizedBox(height: healthDp(context, 10)),
            if (!widget.creditCardDesign) ...[
              Container(
                width: double.infinity,
                height: healthDp(context, 1),
                color: DeliveryDetailSectionStyle.border,
              ),
              SizedBox(height: healthDp(context, 10)),
            ],
            Container(
              width: double.infinity,
              padding: widget.creditCardDesign
                  ? EdgeInsets.symmetric(horizontal: healthDp(context, 10))
                  : EdgeInsets.zero,
              child: Column(
                children: [
                  _breakdownRow(
                    context,
                    label: widget.creditCardDesign ? '구매금액' : '상품금액',
                    value: '${PriceFormatter.format(order.productPrice)} 원',
                    pink: false,
                  ),
                  if (_coupon > 0) ...[
                    SizedBox(height: healthDp(context, 10)),
                    _breakdownRow(
                      context,
                      label: '쿠폰할인',
                      value: '-${PriceFormatter.format(_coupon)} 원',
                      pink: true,
                    ),
                  ],
                  if (_point > 0) ...[
                    SizedBox(height: healthDp(context, 10)),
                    _breakdownRow(
                      context,
                      label: '포인트할인',
                      value: '-${PriceFormatter.format(_point)} 원',
                      pink: true,
                    ),
                  ],
                  if (order.deliveryFee > 0) ...[
                    SizedBox(height: healthDp(context, 10)),
                    _breakdownRow(
                      context,
                      label: '배송비',
                      value: '${PriceFormatter.format(order.deliveryFee)} 원',
                      pink: false,
                    ),
                  ],
                  SizedBox(height: healthDp(context, 10)),
                  _infoRow(
                    context,
                    label: '결제방식',
                    value:
                        order.paymentMethod.isEmpty ? '-' : order.paymentMethod,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildNormal(BuildContext context) {
    final order = widget.order;
    final bank = DeliveryDetailDepositCard.parseVirtualBankAccount(order);
    final holder = _depositHolder(bank.holder);
    final showDeposit = _isCash && bank.bankLine.trim().isNotEmpty;
    // 입금전(결제대기중): 결제일시는 아직 없으므로 행 숨김 (주문상세 스니펫)
    // 결제완료화면 일반 가상 입금 전은 기존대로 표시
    final showPaymentDate = widget.hideDateWhenAwaiting
        ? !_isAwaitingPayment
        : (!order.isPrescriptionOrder || !_isAwaitingPayment || !_isVirtual);
    final showBreakdown = _expanded;

    return Container(
      width: double.infinity,
      padding: DeliveryDetailSectionStyle.cardPadding(context),
      decoration: DeliveryDetailSectionStyle.cardDecoration(
        context,
        creditCardDesign: widget.creditCardDesign,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Row(
                      children: [
                        Text(
                          '총 결제비용',
                          style: TextStyle(
                            color: widget.creditCardDesign
                                ? const Color(0xFF1A1A1E)
                                : DeliveryDetailSectionStyle.ink,
                            fontSize: healthSp(context, 16),
                            fontFamily: DeliveryDetailSectionStyle.font,
                            fontWeight: FontWeight.w500,
                            letterSpacing: -1.44,
                          ),
                        ),
                        SizedBox(width: healthDp(context, 4)),
                        AnimatedRotation(
                          turns: _expanded ? 0.5 : 0,
                          duration: const Duration(milliseconds: 180),
                          child: Icon(
                            Icons.keyboard_arrow_down,
                            size: healthDp(context, 16),
                            color: DeliveryDetailSectionStyle.ink,
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    Text(
                      '${PriceFormatter.format(order.totalPrice)}원',
                      style: TextStyle(
                        color: DeliveryDetailSectionStyle.pink,
                        fontSize: healthSp(
                            context, widget.creditCardDesign ? 20 : 16),
                        fontFamily: DeliveryDetailSectionStyle.font,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                if (_pointSettings.showExpectedEarn && _expectedPoint > 0) ...[
                  SizedBox(height: healthDp(context, 2)),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      '예상 적립 포인트 ${PriceFormatter.format(_expectedPoint)} 점',
                      style: TextStyle(
                        color: DeliveryDetailSectionStyle.muted,
                        fontSize:
                            healthSp(context, widget.creditCardDesign ? 10 : 8),
                        fontFamily: DeliveryDetailSectionStyle.font,
                        fontWeight: FontWeight.w300,
                        letterSpacing: widget.creditCardDesign ? 0 : -0.32,
                        height: 1,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          SizedBox(height: healthDp(context, 10)),
          _infoRow(
            context,
            label: '결제방식',
            value: order.paymentMethod.isEmpty ? '-' : order.paymentMethod,
          ),
          if (showPaymentDate) ...[
            SizedBox(height: healthDp(context, 10)),
            _infoRow(
              context,
              label: '결제일시',
              value: _paymentDateLabel,
              valueStyle: TextStyle(
                color: widget.creditCardDesign
                    ? const Color(0xFF374151)
                    : const Color(0xFF1A1A1A),
                fontSize: healthSp(context, 14),
                fontFamily: DeliveryDetailSectionStyle.font,
                fontWeight: FontWeight.w500,
                height: 1.43,
              ),
            ),
          ],
          if (showDeposit && !widget.compact) ...[
            SizedBox(height: healthDp(context, 10)),
            widget.creditCardDesign
                ? _depositRowCreditDesign(
                    context,
                    // 계좌이체는 은행명만, 가상계좌는 은행+번호 (스니펫)
                    _isVirtual ? bank.bankLine : bank.bankName,
                    holder,
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '입금정보',
                        style: TextStyle(
                          color: DeliveryDetailSectionStyle.muted,
                          fontSize: healthSp(context, 12),
                          fontFamily: DeliveryDetailSectionStyle.font,
                          fontWeight: FontWeight.w500,
                          letterSpacing: -1.08,
                        ),
                      ),
                      SizedBox(width: healthDp(context, 8)),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerRight,
                              child: Text(
                                bank.bankLine,
                                textAlign: TextAlign.right,
                                maxLines: 1,
                                softWrap: false,
                                style: TextStyle(
                                  color: DeliveryDetailSectionStyle.ink,
                                  fontSize: healthSp(context, 14),
                                  fontFamily: DeliveryDetailSectionStyle.font,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            Text(
                              holder.isEmpty ? '(예금주 : -)' : '(예금주 : $holder)',
                              textAlign: TextAlign.right,
                              style: TextStyle(
                                color: DeliveryDetailSectionStyle.ink,
                                fontSize: healthSp(context, 14),
                                fontFamily: DeliveryDetailSectionStyle.font,
                                fontWeight: FontWeight.w300,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
          ],
          if (showBreakdown) ...[
            SizedBox(height: healthDp(context, 10)),
            // 결제일시(입금정보) 아래 회색 구분선 — 신규 디자인 포함
            // 카드 테두리 색상과 동일 (신규 디자인은 0x7FD2D2D2)
            Container(
              width: double.infinity,
              height: healthDp(context, 1),
              color: widget.creditCardDesign
                  ? const Color(0x7FD2D2D2)
                  : DeliveryDetailSectionStyle.border,
            ),
            SizedBox(height: healthDp(context, 10)),
            Container(
              width: double.infinity,
              padding: widget.creditCardDesign
                  ? EdgeInsets.symmetric(horizontal: healthDp(context, 10))
                  : EdgeInsets.zero,
              child: Column(
                children: [
                  _breakdownRow(
                    context,
                    label: widget.creditCardDesign ? '구매금액' : '상품금액',
                    value: '${PriceFormatter.format(order.productPrice)} 원',
                    pink: false,
                  ),
                  if (_coupon > 0) ...[
                    SizedBox(height: healthDp(context, 10)),
                    _breakdownRow(
                      context,
                      label: '쿠폰할인',
                      value: '-${PriceFormatter.format(_coupon)} 원',
                      pink: true,
                    ),
                  ],
                  if (_point > 0) ...[
                    SizedBox(height: healthDp(context, 10)),
                    _breakdownRow(
                      context,
                      label: '포인트할인',
                      value: '-${PriceFormatter.format(_point)} 원',
                      pink: true,
                    ),
                  ],
                  if (order.deliveryFee > 0) ...[
                    SizedBox(height: healthDp(context, 10)),
                    _breakdownRow(
                      context,
                      label: '배송비',
                      value: '${PriceFormatter.format(order.deliveryFee)} 원',
                      pink: false,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// 계좌이체 입금정보 (신규 디자인: 은행 12·예금주 12 muted, 패딩 10)
  Widget _depositRowCreditDesign(
    BuildContext context,
    String bankLine,
    String holder,
  ) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(horizontal: healthDp(context, 10)),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '입금정보',
            style: TextStyle(
              color: DeliveryDetailSectionStyle.muted,
              fontSize: healthSp(context, 12),
              fontFamily: DeliveryDetailSectionStyle.font,
              fontWeight: FontWeight.w500,
              letterSpacing: -1.08,
            ),
          ),
          SizedBox(width: healthDp(context, 5)),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  bankLine,
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    color: DeliveryDetailSectionStyle.ink,
                    fontSize: healthSp(context, 12),
                    fontFamily: DeliveryDetailSectionStyle.font,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                SizedBox(height: healthDp(context, 4)),
                Text(
                  holder.isEmpty ? '(예금주 : -)' : '(예금주 : $holder)',
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    color: DeliveryDetailSectionStyle.muted,
                    fontSize: healthSp(context, 12),
                    fontFamily: DeliveryDetailSectionStyle.font,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(
    BuildContext context, {
    required String label,
    required String value,
    TextStyle? valueStyle,
  }) {
    final row = Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          label,
          style: TextStyle(
            color: DeliveryDetailSectionStyle.muted,
            fontSize: healthSp(context, 12),
            fontFamily: DeliveryDetailSectionStyle.font,
            fontWeight: FontWeight.w500,
            letterSpacing: -1.08,
          ),
        ),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: valueStyle ??
                TextStyle(
                  color: DeliveryDetailSectionStyle.ink,
                  fontSize: healthSp(context, 14),
                  fontFamily: DeliveryDetailSectionStyle.font,
                  fontWeight: FontWeight.w500,
                ),
          ),
        ),
      ],
    );
    if (!widget.creditCardDesign) return row;
    return Container(
      width: double.infinity,
      height: healthDp(context, 23),
      padding: EdgeInsets.symmetric(horizontal: healthDp(context, 10)),
      alignment: Alignment.center,
      child: row,
    );
  }

  Widget _breakdownRow(
    BuildContext context, {
    required String label,
    required String value,
    required bool pink,
    bool mutedValue = false,
  }) {
    final color = pink
        ? DeliveryDetailSectionStyle.pink
        : (mutedValue
            ? DeliveryDetailSectionStyle.muted
            : DeliveryDetailSectionStyle.ink);
    final labelColor = pink
        ? DeliveryDetailSectionStyle.pink
        : DeliveryDetailSectionStyle.muted;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: TextStyle(
            color: labelColor,
            fontSize: healthSp(context, 12),
            fontFamily: DeliveryDetailSectionStyle.font,
            fontWeight: FontWeight.w500,
          ),
        ),
        Text(
          value,
          style: TextStyle(
            color: color,
            fontSize: healthSp(context, mutedValue ? 12 : 14),
            fontFamily: DeliveryDetailSectionStyle.font,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}
