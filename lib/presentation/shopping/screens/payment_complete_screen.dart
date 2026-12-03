import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../../../core/constants/app_assets.dart';
import '../../../core/logging/failure_log.dart';
import '../../../data/models/delivery/delivery_model.dart';
import '../../../data/services/address_service.dart';
import '../../../data/services/auth_service.dart';
import '../../../data/services/shop_default_service.dart';
import '../../../data/services/delivery_service.dart' as delivery;
import '../../common/widgets/app_toast_overlay.dart';
import '../../common/widgets/centered_empty_state.dart';
import '../../common/widgets/mobile_layout_wrapper.dart';
import '../../health/health_common/health_responsive_scale.dart';
import '../../health/health_common/widgets/health_app_bar.dart';
import '../../user/delivery/widgets/delivery_address_change_popup_ver2.dart';
import '../../user/delivery/widgets/detail/delivery_detail_address_section.dart';
import '../../user/delivery/widgets/detail/delivery_detail_deposit_card.dart';
import '../../user/delivery/widgets/detail/delivery_detail_general_products_section.dart';
import '../../user/delivery/widgets/detail/delivery_detail_payment_section.dart';
import '../../user/delivery/widgets/detail/delivery_detail_products_section.dart';
import '../../user/delivery/widgets/detail/delivery_detail_reservation_products_card.dart';
import '../../user/delivery/widgets/delivery_status_filter_bar.dart';
import '../../user/delivery/widgets/order_flow_dialogs.dart';
import '../../user/delivery/widgets/reservation_time_change_popup.dart';
import '../utils/cart_navigation.dart';
import '../widgets/prescription_booking_progress_bar.dart';

class PaymentCompleteScreen extends StatefulWidget {
  const PaymentCompleteScreen({
    super.key,
    required this.orderId,
  });

  final String orderId;

  @override
  State<PaymentCompleteScreen> createState() => _PaymentCompleteScreenState();
}

class _PaymentCompleteScreenState extends State<PaymentCompleteScreen> {
  static const Color _pink = Color(0xFFFF5A8D);
  static const Color _muted = Color(0xFF898686);
  static const String _font = 'Gmarket Sans TTF';

  bool _loading = true;
  bool _needsLogin = false;
  bool _loadFailed = false;
  OrderDetailModel? _order;
  String _deliveryMemo = '';
  bool _handlingBlockedBack = false;
  Timer? _depositWatch;
  Future<void>? _orderLoad;
  static const Duration _depositPollInterval = Duration(seconds: 15);

  @override
  void initState() {
    super.initState();
    _loadOrder();
    // 예약시간 변경 팝업이 바로 뜨도록 설정·배송지 목록을 미리 받아 둔다.
    unawaited(ShopDefaultService.getReservationSettings());
    unawaited(_warmAddressList());
  }

  Future<void> _warmAddressList() async {
    final user = await AuthService.getUser();
    if (user == null || user.id.trim().isEmpty) return;
    await AddressService.loadAddresses(user.id);
  }

  @override
  void dispose() {
    _depositWatch?.cancel();
    super.dispose();
  }

  void _syncDepositWatch(OrderDetailModel? order) {
    final waiting = order != null && _isAwaitingDeposit(order);
    if (!waiting) {
      _depositWatch?.cancel();
      _depositWatch = null;
      return;
    }
    _depositWatch ??= Timer.periodic(_depositPollInterval, (_) {
      if (!mounted) return;
      unawaited(_loadOrder(silent: true));
    });
  }

  Future<void> _loadOrder({bool silent = false}) {
    final pending = _orderLoad;
    if (pending != null) return pending;
    final run = _loadOrderBody(silent: silent);
    _orderLoad = run;
    return run.whenComplete(() {
      if (identical(_orderLoad, run)) _orderLoad = null;
    });
  }

  Future<void> _loadOrderBody({required bool silent}) async {
    final wasWaiting = _order != null && _isAwaitingDeposit(_order!);
    if (!silent) {
      setState(() {
        _loading = true;
        _needsLogin = false;
        _loadFailed = false;
      });
    }

    String mbId = '';
    try {
      final user = await AuthService.getUser();
      if (user == null || user.id.trim().isEmpty) {
        if (!mounted || silent) return;
        setState(() {
          _order = null;
          _needsLogin = true;
          _loadFailed = false;
          _loading = false;
        });
        _syncDepositWatch(null);
        return;
      }
      mbId = user.id;

      final orderId = widget.orderId.trim();
      if (orderId.isEmpty) {
        if (!silent) {
          await FailureLog.record(
            code: 'payment.complete.load',
            mbId: mbId,
            reason: '주문번호가 없습니다.',
          );
        }
        if (!mounted || silent) return;
        setState(() {
          _order = null;
          _loadFailed = true;
          _loading = false;
        });
        return;
      }

      final result = await delivery.OrderService.getOrderDetail(
        odId: orderId,
        mbId: mbId,
      );

      if (result['success'] != true || result['order'] is! OrderDetailModel) {
        if (!silent) {
          await FailureLog.record(
            code: 'payment.complete.load',
            mbId: mbId,
            reason: (result['message'] ?? '주문 정보를 불러오지 못했습니다.').toString(),
            detail: {'orderId': orderId},
          );
        }
        if (!mounted || silent) return;
        setState(() {
          _order = null;
          _loadFailed = true;
          _loading = false;
        });
        return;
      }

      final order = result['order'] as OrderDetailModel;
      if (!mounted) return;
      setState(() {
        _order = order;
        if (!silent) {
          _deliveryMemo = (order.deliveryMessage ?? '').trim();
        }
        _loadFailed = false;
        _loading = false;
      });
      if (wasWaiting && !_isAwaitingDeposit(order)) {
        unawaited(delivery.OrderService.refreshOrderListAfterDeposit(mbId));
      }
      _syncDepositWatch(order);
    } catch (e) {
      if (!silent) {
        await FailureLog.record(
          code: 'payment.complete.error',
          mbId: mbId,
          reason: e.toString(),
          detail: {'orderId': widget.orderId},
        );
      }
      if (!mounted || silent) return;
      setState(() {
        _order = null;
        _loadFailed = true;
        _loading = false;
      });
    }
  }

  Future<void> _onDeliveryMemoChanged(String value) async {
    final next = value.trim();
    final prev = _deliveryMemo;
    if (next == prev || _order == null) return;

    setState(() => _deliveryMemo = next);

    final user = await AuthService.getUser();
    if (user == null || user.id.trim().isEmpty) {
      if (mounted) setState(() => _deliveryMemo = prev);
      return;
    }

    final result = await delivery.OrderService.updateDeliveryMemo(
      odId: _order!.odId,
      mbId: user.id,
      memo: next,
    );

    if (!mounted) return;
    if (result['success'] == true) {
      AppToastOverlay.show(context, '배송요청사항이 변경되었습니다.');
    } else {
      setState(() => _deliveryMemo = prev);
      final reason = result['message']?.toString().trim() ?? '';
      await FailureLog.record(
        code: 'payment.complete.memo',
        mbId: user.id,
        reason: reason.isEmpty ? '배송요청사항을 바꾸지 못했습니다.' : reason,
        detail: {'orderId': _order?.odId},
      );
      if (!mounted) return;
      AppToastOverlay.show(context, '배송요청사항을 바꾸지 못했습니다.');
    }
  }

  bool _isVirtualAccountOrder(OrderDetailModel order) {
    return order.paymentMethod.contains('가상');
  }

  /// 신용카드 결제완료만 새 디자인 (추가상품 기본 펼침·총결제 기본 닫힘)
  bool _isCreditCardOrder(OrderDetailModel order) {
    return order.paymentMethod.contains('신용카드');
  }

  /// 계좌이체는 총 결제비용만 신용카드와 같은 신규 디자인 (입금정보 표시)
  bool _isBankTransferOrder(OrderDetailModel order) {
    return order.paymentMethod.contains('계좌이체');
  }

  /// 총 결제비용 신규 디자인 대상 (신용카드·계좌이체)
  bool _useNewPaymentDesign(OrderDetailModel order) {
    return _isCreditCardOrder(order) || _isBankTransferOrder(order);
  }

  /// 가상계좌/무통장 입금 후(05 결제완료)도 신규 디자인, 단 기본 펼침 유지
  bool _useVirtualAfterDesign(OrderDetailModel order) {
    return _isVirtualAccountOrder(order) && !_isAwaitingDeposit(order);
  }

  bool _useNewDesign(OrderDetailModel order) {
    return _useNewPaymentDesign(order) ||
        _isAwaitingDeposit(order) ||
        _isVirtualAccountOrder(order);
  }

  bool _isAwaitingDeposit(OrderDetailModel order) {
    if (!_isVirtualAccountOrder(order)) return false;
    final status = '${order.displayStatus} ${order.odStatus}'.toLowerCase();
    return status.contains('입금대기') ||
        status.contains('결제대기') ||
        status.contains('pending') ||
        order.odStatus == '주문' ||
        order.displayStatus.contains('입금대기');
  }

  void _openOrderDetail(OrderDetailModel order) {
    final odId = order.odId.trim();
    Navigator.pushNamed(
      context,
      '/order-detail/$odId',
      arguments: {
        'orderNumber': odId,
        'odId': odId,
        'returnToOrderList': true,
      },
    ).then((result) {
      if (!mounted) return;
      if (result is Map && result['cancelled'] == true) {
        OrderFlowDialogs.openCancelledOrderPage(
          context,
          odId: (result['odId'] ?? order.odId).toString(),
          isPrescription: order.isPrescriptionOrder,
        );
      }
    });
  }

  /// 비대면 주문 여부 (플래그 + 라인상품 kind)
  bool _isPrescriptionPurchase(OrderDetailModel order) {
    if (order.isPrescriptionOrder) return true;
    return order.products.any(
      (p) => orderItemProductKind(p) == 'prescription',
    );
  }

  void _continueShopping(OrderDetailModel order) {
    // 비대면 → /product/, 일반 → /product-general/
    final route =
        _isPrescriptionPurchase(order) ? '/product/' : '/product-general/';
    Navigator.pushNamedAndRemoveUntil(
      context,
      route,
      (r) => r.isFirst,
    );
  }

  Future<void> _handleBlockedBack() async {
    if (_handlingBlockedBack || !mounted) return;
    _handlingBlockedBack = true;

    // 비대면 배송완료 이력 있으면 통합 장바구니, 없으면 이번 주문 유형별 장바구니
    final isRx = _order?.isPrescriptionOrder == true;
    await CartNavigation.openCart(
      context,
      prescriptionTab: isRx,
      clearStack: true,
    );

    if (mounted) {
      _handlingBlockedBack = false;
    }
  }

  Future<void> _openDeliveryAddressChange() async {
    final current = _order;
    final result = await showDialog<dynamic>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => DeliveryAddressChangePopup(
        orderId: widget.orderId,
        // 현재 주문 배송지를 넘겨 목록에서 바로 선택 표시 (주문 재조회 생략)
        initiallySelectedAddress: current == null
            ? null
            : {
                'adName': current.recipientName,
                'adHp': current.recipientPhone,
                'adAddr1': current.recipientAddress,
                'adAddr2': current.recipientAddressDetail,
              },
      ),
    );
    if (!mounted || result == null || result == false) return;

    // 저장 응답을 기다리지 않고 선택한 배송지로 화면을 먼저 갱신
    if (result is! Map || current == null) return;
    String field(String key) => (result[key] ?? '').toString().trim();
    final phone = field('adHp').isNotEmpty ? field('adHp') : field('adTel');
    setState(() {
      _order = current.copyWith(
        recipientName: field('adName'),
        recipientPhone: phone,
        recipientAddress: field('adAddr1'),
        recipientAddressDetail:
            '${field('adAddr2')} ${field('adAddr3')}'.trim(),
      );
    });
    AppToastOverlay.show(context, '배송지가 변경되었습니다.');

    final savedFuture = result['saved'];
    final failure = savedFuture is Future<String?> ? await savedFuture : null;
    if (failure == null || !mounted) return;
    // 저장 실패 — 원래 배송지로 되돌리고 사유 안내
    setState(() => _order = current);
    AppToastOverlay.showAlert(context, failure);
  }

  Future<void> _cancelOrder(OrderDetailModel order) async {
    final user = await AuthService.getUser();
    if (!mounted) return;
    if (user == null) {
      AppToastOverlay.show(context, '로그인이 필요합니다.');
      return;
    }
    final ok = await OrderFlowDialogs.runOrderCancelFlow(
      context,
      odId: order.odId,
      mbId: user.id,
      orderDetail: order,
      reportCancelFailure: true,
    );
    if (ok && mounted) {
      await OrderFlowDialogs.openCancelledOrderPage(
        context,
        odId: order.odId,
        isPrescription: order.isPrescriptionOrder,
      );
    }
  }

  Future<void> _changeReservationTime(OrderDetailModel order) async {
    final date = order.reservationDate?.trim();
    final time = order.reservationTime?.trim();
    if (date == null || date.isEmpty || time == null || time.isEmpty) {
      AppToastOverlay.show(context, '예약 시간을 바꿀 수 없습니다.');
      return;
    }

    final changeResult = await showGeneralDialog<ReservationPickResult?>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '예약시간 변경',
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (context, _, __) {
        return Stack(
          children: [
            Positioned.fill(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 4, sigmaY: 4),
                child: Container(color: Colors.black.withValues(alpha: 0.35)),
              ),
            ),
            ReservationTimeChangePopup(
              orderId: order.odId,
              currentDate: date,
              currentTime: time,
              reportSaveFailure: true,
            ),
          ],
        );
      },
    );

    if (changeResult == null || !mounted) return;

    // 저장 응답을 기다리지 않고 화면의 예약 일정을 먼저 바꾼다.
    setState(() {
      _order = order.copyWith(
        reservationDate: changeResult.dateYmd,
        reservationTime: changeResult.time,
        reservationEndTime: changeResult.endTime,
      );
    });
    AppToastOverlay.show(context, '예약시간이 변경되었습니다.');

    final saved = await (changeResult.saved ?? Future<bool>.value(true));
    if (saved || !mounted) return;
    // 저장 실패 — 원래 일정으로 되돌리고 안내
    setState(() => _order = order);
    AppToastOverlay.showAlert(context, '예약 시간을 바꾸지 못했습니다.');
  }

  @override
  Widget build(BuildContext context) {
    final isRx = _order?.isPrescriptionOrder == true;
    final awaiting = _order != null && _isAwaitingDeposit(_order!);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          unawaited(_handleBlockedBack());
        }
      },
      child: MobileAppLayoutWrapper(
        child: Scaffold(
          backgroundColor: Colors.white,
          appBar: HealthAppBar(
            title: isRx
                ? (awaiting
                    ? '진료 예약 중_ 04 결제대기중'
                    : (_order != null && _isVirtualAccountOrder(_order!)
                        ? '진료 예약 완료_ 05 결제완료'
                        : '진료 예약 완료_ 04 예약완료'))
                : (awaiting ? '결제대기중' : '주문완료'),
            onBack: _handleBlockedBack,
            bottom: isRx
                ? PrescriptionBookingProgressBar.asAppBarBottom(
                    currentStep: PrescriptionBookingSteps.complete,
                    stepProgress: awaiting ? 0.25 : 1,
                  )
                : null,
          ),
          body: _loading
              ? const Center(child: CircularProgressIndicator(color: _pink))
              : _needsLogin
                  ? _buildLoginState()
                  : _loadFailed || _order == null
                      ? _buildError()
                      : _buildContent(context, _order!),
        ),
      ),
    );
  }

  Widget _buildLoginState() {
    return CenteredEmptyState(
      iconWidget: CenteredEmptyState.assetIcon(
        context,
        AppAssets.emptyDeliveryIcon,
      ),
      message: '로그인 후 이용 가능합니다.',
      trailing: CenteredEmptyState.loginButtonTrailing(
        context,
        onPressed: () async {
          await Navigator.pushNamed(context, '/login');
          if (!mounted) return;
          await _loadOrder();
        },
      ),
    );
  }

  Widget _buildError() {
    return CenteredEmptyState(
      iconWidget: CenteredEmptyState.assetIcon(
        context,
        AppAssets.emptyDeliveryIcon,
      ),
      message: '주문 정보를 불러오지 못했습니다',
      trailing: CenteredEmptyState.loginButtonTrailing(
        context,
        label: '다시 시도',
        onPressed: _loadOrder,
      ),
    );
  }

  Widget _buildContent(BuildContext context, OrderDetailModel order) {
    final awaiting = _isAwaitingDeposit(order);
    final hPad = healthDp(context, 27);

    final scroll = SingleChildScrollView(
      physics: awaiting
          ? const AlwaysScrollableScrollPhysics()
          : const ClampingScrollPhysics(),
      padding: EdgeInsets.only(bottom: healthDp(context, 20)),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: healthDp(context, 672)),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: hPad,
              vertical: healthDp(context, 20),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (awaiting) ...[
                  DeliveryDetailDepositCard(order: order),
                  SizedBox(height: healthDp(context, 20)),
                  _buildOrderProductsCard(context, order),
                  SizedBox(height: healthDp(context, 20)),
                  _buildDeliveryAddressSection(order),
                  // 일반 가상 입금 전은 처방과 달리 총 결제비용도 표시
                  if (!order.isPrescriptionOrder) ...[
                    SizedBox(height: healthDp(context, 20)),
                    DeliveryDetailPaymentSection(
                      order: order,
                      initiallyExpanded: true,
                      creditCardDesign: _useNewDesign(order),
                    ),
                  ],
                ] else ...[
                  _buildOrderProductsCard(context, order),
                  SizedBox(height: healthDp(context, 20)),
                  _buildDeliveryAddressSection(order),
                  SizedBox(height: healthDp(context, 20)),
                  DeliveryDetailPaymentSection(
                    order: order,
                    // 일반상품 주문완료: 총 결제비용 기본 펼침
                    // 비대면 신용카드·계좌이체: 기본 닫힘
                    initiallyExpanded: !order.isPrescriptionOrder ||
                        !_useNewPaymentDesign(order),
                    creditCardDesign: _useNewDesign(order),
                  ),
                ],
                SizedBox(height: healthDp(context, 20)),
                _buildBottomActions(context, order),
              ],
            ),
          ),
        ),
      ),
    );
    if (!awaiting) return scroll;
    return RefreshIndicator(
      color: _pink,
      onRefresh: () => _loadOrder(silent: true),
      child: scroll,
    );
  }

  Widget _buildDeliveryAddressSection(OrderDetailModel order) {
    final awaiting = _isAwaitingDeposit(order);
    // 처방 입금 대기중만 배송지 변경 미노출 (스니펫과 동일)
    final showAddressChange = !awaiting || !order.isPrescriptionOrder;

    return DeliveryDetailAddressSection(
      order: order,
      deliveryMemo: _deliveryMemo,
      onMemoChanged: _onDeliveryMemoChanged,
      memoEditable: true,
      showChangeButton: showAddressChange,
      // 결제완료 스니펫 전체 회색(일반 입금 전/후 포함)
      changeButtonPink: false,
      onChangeTap: _openDeliveryAddressChange,
      // 당일발송 안내는 비대면 전용 (일반상품 스니펫엔 없음)
      showSameDayShipNote: order.isPrescriptionOrder,
      creditCardDesign: _useNewDesign(order),
    );
  }

  Widget _buildOrderProductsCard(
    BuildContext context,
    OrderDetailModel order,
  ) {
    // 신용카드·가상계좌(입금 전/후) 신규 디자인
    // 입금 전 순서: 입금카드 → 상품(예약)카드 → 배송지 (총결제 없음)
    final creditCardDesign = _useNewDesign(order);
    if (!order.isPrescriptionOrder) {
      return DeliveryDetailGeneralProductsSection(
        order: order,
        onCancelTap: () => _cancelOrder(order),
        reportImageFailure: true,
        creditCardDesign: creditCardDesign,
      );
    }

    return DeliveryDetailReservationProductsCard(
      order: order,
      showChangeButton: !_isAwaitingDeposit(order),
      onChangeTap: () => _changeReservationTime(order),
      reportImageFailure: true,
      creditCardDesign: creditCardDesign,
      actions: [
        (
          label: '주문취소',
          onTap: () => _cancelOrder(order),
          style: DeliveryDetailProductActionStyle.outlineGray,
        ),
      ],
    );
  }

  Widget _buildBottomActions(BuildContext context, OrderDetailModel order) {
    return Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: () => _openOrderDetail(order),
            borderRadius: BorderRadius.circular(healthDp(context, 10)),
            child: Container(
              height: healthDp(context, 40),
              alignment: Alignment.center,
              decoration: ShapeDecoration(
                color: Colors.white,
                shape: RoundedRectangleBorder(
                  side: BorderSide(
                    width: healthDp(context, 0.5),
                    color: const Color(0xFFD2D2D2),
                  ),
                  borderRadius: BorderRadius.circular(healthDp(context, 10)),
                ),
              ),
              child: Text(
                '주문 상세',
                style: TextStyle(
                  color: _muted,
                  fontSize: healthSp(context, 16),
                  fontFamily: _font,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
        SizedBox(width: healthDp(context, 20)),
        Expanded(
          child: InkWell(
            onTap: () => _continueShopping(order),
            borderRadius: BorderRadius.circular(healthDp(context, 10)),
            child: Container(
              height: healthDp(context, 40),
              alignment: Alignment.center,
              decoration: ShapeDecoration(
                color: _pink,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(healthDp(context, 10)),
                ),
              ),
              child: Text(
                '계속 쇼핑하기',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: healthSp(context, 16),
                  fontFamily: _font,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
