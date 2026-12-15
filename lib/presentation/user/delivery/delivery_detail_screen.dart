import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';

import '../../../core/logging/failure_log.dart';
import '../../../data/models/cart/cart_item_model.dart';
import '../../../data/models/delivery/delivery_model.dart';
import '../../../data/services/auth_service.dart';
import '../../../data/services/cart_service.dart';
import '../../../data/services/delivery_service.dart';
import '../../../data/services/order_cart_add.dart';
import '../../../data/services/review_service.dart';
import '../../../utils/delivery_tracker.dart';
import '../../../core/constants/app_assets.dart';
import '../../common/widgets/app_toast_overlay.dart';
import '../../common/widgets/centered_empty_state.dart';
import '../../common/widgets/mobile_layout_wrapper.dart';
import '../../customer_service/models/qa_inquiry_draft.dart';
import '../../customer_service/qa_order_inquiry_nav.dart';
import '../../health/health_common/health_responsive_scale.dart';
import '../../health/health_common/widgets/health_app_bar.dart';
import '../../shopping/screens/prescription_booking/prescription_profile_screen.dart';
import '../../shopping/utils/cart_navigation.dart';
import 'delivery_list_review.dart';
import 'widgets/delivery_address_change_popup.dart';
import 'widgets/delivery_select_list.dart';
import 'widgets/detail/delivery_detail_address_section.dart';
import 'widgets/detail/delivery_detail_deposit_card.dart';
import 'widgets/detail/delivery_detail_general_products_section.dart';
import 'widgets/detail/delivery_detail_payment_section.dart';
import 'widgets/detail/delivery_detail_products_section.dart';
import 'widgets/detail/delivery_detail_reservation_products_card.dart';
import 'widgets/detail/delivery_detail_reservation_section.dart';
import 'widgets/detail/delivery_detail_section_style.dart';
import 'widgets/detail/delivery_detail_status_card.dart';
import 'widgets/delivery_status_filter_bar.dart';
import 'widgets/order_flow_dialogs.dart';
import 'widgets/reservation_time_change_popup.dart';

/// 주문 상세 화면
class DeliveryDetailScreen extends StatefulWidget {
  final String orderNumber;

  /// 목록에서 넘기면 상세 API 전에 즉시 화면을 그릴 수 있음
  final OrderDetailModel? initialOrder;

  /// 결제완료에서 들어온 경우, 뒤로가기는 결제완료가 아니라 주문내역으로
  final bool returnToOrderList;

  const DeliveryDetailScreen({
    super.key,
    required this.orderNumber,
    this.initialOrder,
    this.returnToOrderList = false,
  });

  @override
  State<DeliveryDetailScreen> createState() => _DeliveryDetailScreenState();
}

class _DeliveryDetailScreenState extends State<DeliveryDetailScreen> {
  OrderDetailModel? _orderDetail;
  bool _isLoading = true;
  bool _requiresLogin = false;
  String _deliveryMemo = '';
  List<String> _reviewedItIds = const [];
  bool _reviewStatusKnown = false;
  Timer? _depositWatch;
  Future<void>? _detailLoad;
  static const Duration _depositPollInterval = Duration(seconds: 15);

  static const Color _kInk = Color(0xFF1A1A1A);

  @override
  void initState() {
    super.initState();
    final odId = widget.orderNumber.trim();
    if (odId.isEmpty) {
      _isLoading = false;
      FailureLog.record(
        code: 'order.detail',
        mbId: AuthService.currentUser?.id ?? '',
        reason: '주문번호가 없습니다.',
      );
      return;
    }
    final preview = widget.initialOrder;
    if (preview != null) {
      _orderDetail = preview;
      _deliveryMemo = (preview.deliveryMessage ?? '').trim();
      _isLoading = false;
      if (_isPaymentWaitingStage(preview)) {
        _syncDepositWatch();
      }
    }
    _loadOrderDetail();
  }

  @override
  void dispose() {
    _depositWatch?.cancel();
    super.dispose();
  }

  void _syncDepositWatch() {
    final order = _orderDetail;
    final waiting = order != null && _isPaymentWaitingStage(order);
    if (!waiting) {
      _depositWatch?.cancel();
      _depositWatch = null;
      return;
    }
    _depositWatch ??= Timer.periodic(_depositPollInterval, (_) {
      if (!mounted) return;
      unawaited(_loadOrderDetail(silent: true));
    });
  }

  Future<void> _loadOrderDetail({bool silent = false}) {
    final pending = _detailLoad;
    if (pending != null) return pending;
    final run = _loadOrderDetailBody(silent: silent);
    _detailLoad = run;
    return run.whenComplete(() {
      if (identical(_detailLoad, run)) _detailLoad = null;
    });
  }

  Future<void> _loadOrderDetailBody({required bool silent}) async {
    final odId = widget.orderNumber.trim();
    if (odId.isEmpty) return;

    final wasWaiting =
        _orderDetail != null && _isPaymentWaitingStage(_orderDetail!);
    final hasPreview = _orderDetail != null;
    if (!hasPreview && !silent) {
      setState(() {
        _isLoading = true;
        _requiresLogin = false;
      });
    }

    try {
      final user = await AuthService.getUser();
      if (user == null) {
        if (!mounted || silent) return;
        setState(() {
          _requiresLogin = true;
          _isLoading = false;
        });
        _syncDepositWatch();
        return;
      }

      final result = await OrderService.getOrderDetail(
        odId: odId,
        mbId: user.id,
      );

      if (result['success'] == true && result['order'] is OrderDetailModel) {
        final order = result['order'] as OrderDetailModel;
        if (!mounted) return;
        setState(() {
          _requiresLogin = false;
          _orderDetail = order;
          if (!silent) {
            _deliveryMemo = (order.deliveryMessage ?? '').trim();
          }
          _isLoading = false;
        });
        if (wasWaiting && !_isPaymentWaitingStage(order)) {
          unawaited(OrderService.refreshOrderListAfterDeposit(user.id));
        }
        _syncDepositWatch();
        if (_isCompletedStage(order)) {
          _loadReviewedItIds(user.id, order.odId);
        }
        if (_isCancelledStage(order) && order.cancelPriceMissing) {
          FailureLog.record(
            code: 'order.cancel_price',
            mbId: user.id,
            reason: '취소 금액이 없습니다.',
            detail: {'odId': order.odId},
          );
        }
        return;
      }
      if (silent) return;
      await _handleDetailLoadFailure(
        mbId: user.id,
        reason: result['message']?.toString() ?? '주문 상세 조회에 실패했습니다.',
      );
    } catch (e) {
      if (silent) return;
      await _handleDetailLoadFailure(
        mbId: AuthService.currentUser?.id ?? '',
        reason: e.toString(),
      );
    }
  }

  /// 목록 카드가 있으면 그 화면을 유지하고 알린다.
  /// 카드가 없으면 상세 화면에 다시 시도와 목록으로 돌아가기를 둔다.
  Future<void> _handleDetailLoadFailure({
    required String mbId,
    required String reason,
  }) async {
    await FailureLog.record(
      code: 'order.detail',
      mbId: mbId,
      reason: reason,
    );
    if (!mounted) return;
    final hasPreview = _orderDetail != null;
    setState(() {
      _requiresLogin = false;
      _isLoading = false;
    });
    _syncDepositWatch();
    if (hasPreview) {
      AppToastOverlay.showAlert(context, '주문 내역을 불러오지 못했습니다.');
    }
  }

  Future<void> _loadReviewedItIds(String mbId, String odId) async {
    try {
      final check = await ReviewService.checkReviewExists(
        mbId: mbId,
        odId: odId,
      );
      if (!mounted) return;
      if (check['success'] != true) {
        await _reportReviewInfoFailure(
          mbId,
          odId,
          check['message']?.toString() ?? '리뷰 정보를 불러오지 못했습니다.',
        );
        return;
      }
      setState(() {
        _reviewStatusKnown = true;
        _reviewedItIds =
            (check['reviewedItIds'] as List<String>?) ?? const <String>[];
      });
    } catch (e) {
      if (!mounted) return;
      await _reportReviewInfoFailure(mbId, odId, e.toString());
    }
  }

  bool _showReviewWrite(OrderDetailModel order) {
    if (!_reviewStatusKnown) return false;
    return pendingReviewProducts(order, _reviewedItIds).isNotEmpty;
  }

  Future<void> _reportReviewInfoFailure(
    String mbId,
    String odId,
    String cause,
  ) async {
    const message = '리뷰 정보를 불러오지 못했습니다.';
    if (mounted) {
      setState(() => _reviewStatusKnown = false);
    }
    await FailureLog.record(
      code: 'order.review',
      mbId: mbId,
      reason: message,
      detail: {
        'odId': odId,
        if (cause.isNotEmpty && cause != message) 'cause': cause,
      },
    );
    if (!mounted) return;
    AppToastOverlay.show(context, message);
  }

  void _goBack() {
    if (widget.returnToOrderList) {
      final isRx = _orderDetail?.isPrescriptionOrder == true;
      Navigator.pushNamedAndRemoveUntil(
        context,
        '/order',
        (route) => route.isFirst,
        arguments: {
          'productType': isRx
              ? DeliveryProductType.prescription
              : DeliveryProductType.general,
        },
      );
      return;
    }
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTextStyle.merge(
      style: const TextStyle(fontFamily: 'Gmarket Sans TTF', color: _kInk),
      child: PopScope(
        canPop: !widget.returnToOrderList,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _goBack();
        },
        child: MobileAppLayoutWrapper(
          backgroundColor: Colors.white,
          appBar: HealthAppBar(
            title: '주문상세',
            onBack: _goBack,
          ),
          child: Material(
            color: Colors.white,
            child: _isLoading
                ? const Center(
                    child: CircularProgressIndicator(
                        color: const Color(0xFFFF5A8D)))
                : _requiresLogin
                    ? _buildLoginState()
                    : _orderDetail == null
                        ? _buildErrorState()
                        : _buildOrderDetail(),
          ),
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
          await _loadOrderDetail();
        },
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          healthDp(context, 10),
          healthDp(context, 28),
          healthDp(context, 10),
          healthDp(context, 28),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '주문 내역을 불러오지 못했습니다',
              textAlign: TextAlign.center,
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                color: const Color(0xFF898686),
                fontSize: healthSp(context, 14),
                fontFamily: 'Gmarket Sans TTF',
                fontWeight: FontWeight.w500,
                height: 1.5,
              ),
            ),
            SizedBox(height: healthDp(context, 16)),
            SizedBox(
              width: double.infinity,
              height: healthDp(context, 44),
              child: ElevatedButton(
                onPressed: _loadOrderDetail,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFFF5A8D),
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(healthDp(context, 10)),
                  ),
                ),
                child: Text(
                  '다시 시도',
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontSize: healthSp(context, 14),
                    fontFamily: 'Gmarket Sans TTF',
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            SizedBox(height: healthDp(context, 8)),
            SizedBox(
              width: double.infinity,
              height: healthDp(context, 44),
              child: OutlinedButton(
                onPressed: () {
                  Navigator.pushReplacementNamed(context, '/order');
                },
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFF898686),
                  side: const BorderSide(color: Color(0xFFD2D2D2)),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(healthDp(context, 10)),
                  ),
                ),
                child: Text(
                  '주문 목록으로 돌아가기',
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    fontSize: healthSp(context, 14),
                    fontFamily: 'Gmarket Sans TTF',
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOrderDetail() {
    final order = _orderDetail!;
    final isRx = order.isPrescriptionOrder;
    final awaiting = _isPaymentWaitingStage(order);
    final paid = _isPaidStage(order);
    final preparing = _isPreparingStage(order);
    final consultDone = _isConsultationDoneStage(order);
    final delivering = _isDeliveringStage(order);
    final completed = _isCompletedStage(order);
    final cancelled = _isCancelledStage(order);
    final canChangeAddress =
        !cancelled && !completed && !consultDone && !delivering && !preparing;
    final showDepositCard = awaiting &&
        (order.paymentMethod.contains('가상') ||
            (order.odBankAccount ?? '').trim().isNotEmpty);

    final gap = SizedBox(height: healthDp(context, 20));

    final scroll = SingleChildScrollView(
      physics: awaiting
          ? const AlwaysScrollableScrollPhysics()
          : const ClampingScrollPhysics(),
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.only(
          left: healthDp(context, 20),
          right: healthDp(context, 20),
          top: healthDp(context, 20),
          bottom: healthDp(context, 48),
        ),
        color: Colors.white,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DeliveryDetailStatusCard(
              order: order,
              step: _progressStep(order),
              labels: _progressLabels(order),
              isCancelled: cancelled,
            ),
            if (cancelled) ...[
              gap,
              DeliveryDetailPaymentSection(
                order: order,
                cancelled: true,
                initiallyExpanded: false,
                creditCardDesign: true,
              ),
              gap,
              _buildProductsSection(order),
              gap,
              DeliveryDetailAddressSection(
                order: order,
                deliveryMemo: _deliveryMemo,
                memoEditable: false,
                showChangeButton: false,
                showSameDayShipNote: true,
                creditCardDesign: true,
              ),
              if (isRx) ...[
                gap,
                DeliveryDetailReservationSection(
                  order: order,
                  asHistory: true,
                  showConsultDoneBadge: true,
                  badgeLabel: '상담 전 취소',
                  titleAlign: TextAlign.left,
                  iconColor: DeliveryDetailSectionStyle.muted,
                  creditCardDesign: true,
                ),
              ],
            ] else ...[
              if (showDepositCard) ...[
                gap,
                DeliveryDetailDepositCard(order: order),
              ],
              // 결제대기~상담완료: 예약+상품 합쳐진 카드
              if (isRx &&
                  !delivering &&
                  !completed &&
                  (awaiting || paid || preparing || consultDone)) ...[
                gap,
                if (consultDone) ...[
                  Container(
                    width: double.infinity,
                    padding: EdgeInsets.symmetric(
                      vertical: healthDp(context, 10),
                    ),
                    clipBehavior: Clip.antiAlias,
                    decoration: ShapeDecoration(
                      color: const Color(0x19FF5A8D),
                      shape: RoundedRectangleBorder(
                        borderRadius:
                            BorderRadius.circular(healthDp(context, 10)),
                      ),
                    ),
                    child: Text(
                      '상담완료 후 배송준비중인 상태로\n배송지 변경 또는 취소가 어렵습니다.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: const Color(0xFFFF5A8D),
                        fontSize: healthSp(context, 12),
                        fontFamily: 'Gmarket Sans TTF',
                        fontWeight: FontWeight.w500,
                        height: 1.50,
                      ),
                    ),
                  ),
                  SizedBox(height: healthDp(context, 10)),
                ],
                DeliveryDetailReservationProductsCard(
                  order: order,
                  showChangeButton: !consultDone,
                  onChangeTap: _showReservationTimeChangeDialog,
                  asConsultDone: consultDone,
                  actions: _productActions(order),
                  imageFailureCode: orderDetailProductImageCode,
                  imageFailureReason: orderDetailProductImageReason,
                  creditCardDesign: true,
                  supplyInitiallyExpanded: false,
                ),
                gap,
                DeliveryDetailAddressSection(
                  order: order,
                  deliveryMemo: _deliveryMemo,
                  onMemoChanged:
                      canChangeAddress ? _onDeliveryMemoChanged : null,
                  memoEditable: canChangeAddress,
                  showChangeButton: canChangeAddress,
                  changeButtonPink: false,
                  onChangeTap: _changeDeliveryAddress,
                  showSameDayShipNote: true,
                  creditCardDesign: true,
                ),
                gap,
                DeliveryDetailPaymentSection(
                  order: order,
                  initiallyExpanded: false,
                  creditCardDesign: true,
                  hideDateWhenAwaiting: true,
                ),
              ]
              // 비대면 배송중·배송완료: 주문상품 > 결제 > 주소 > 진료예약내역
              else if (isRx && (delivering || completed)) ...[
                gap,
                _buildProductsSection(order),
                gap,
                DeliveryDetailPaymentSection(
                  order: order,
                  compact: completed,
                  initiallyExpanded: false,
                  creditCardDesign: true,
                  hideDateWhenAwaiting: true,
                ),
                gap,
                DeliveryDetailAddressSection(
                  order: order,
                  deliveryMemo: _deliveryMemo,
                  memoEditable: false,
                  showChangeButton: false,
                  showSameDayShipNote: true,
                  creditCardDesign: true,
                ),
                gap,
                DeliveryDetailReservationSection(
                  order: order,
                  asHistory: true,
                  showConsultDoneBadge: true,
                  titleAlign: TextAlign.left,
                  iconColor: DeliveryDetailSectionStyle.muted,
                  creditCardDesign: true,
                ),
              ]
              // 일반상품 등
              else if (!completed) ...[
                gap,
                if (!isRx && preparing) ...[
                  Container(
                    width: double.infinity,
                    padding: EdgeInsets.symmetric(
                      vertical: healthDp(context, 10),
                    ),
                    clipBehavior: Clip.antiAlias,
                    decoration: ShapeDecoration(
                      color: const Color(0x19FF5A8D),
                      shape: RoundedRectangleBorder(
                        borderRadius:
                            BorderRadius.circular(healthDp(context, 10)),
                      ),
                    ),
                    child: Text(
                      '배송준비중인 상태로\n배송지 변경 또는 취소가 어렵습니다.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: const Color(0xFFFF5A8D),
                        fontSize: healthSp(context, 12),
                        fontFamily: 'Gmarket Sans TTF',
                        fontWeight: FontWeight.w500,
                        height: 1.50,
                      ),
                    ),
                  ),
                  SizedBox(height: healthDp(context, 10)),
                ],
                _buildProductsSection(order),
                gap,
                DeliveryDetailAddressSection(
                  order: order,
                  deliveryMemo: _deliveryMemo,
                  onMemoChanged:
                      canChangeAddress ? _onDeliveryMemoChanged : null,
                  memoEditable: canChangeAddress,
                  showChangeButton: canChangeAddress,
                  changeButtonPink: false,
                  onChangeTap: _changeDeliveryAddress,
                  showSameDayShipNote: false,
                  creditCardDesign: true,
                ),
                gap,
                DeliveryDetailPaymentSection(
                  order: order,
                  initiallyExpanded: false,
                  creditCardDesign: true,
                  hideDateWhenAwaiting: true,
                ),
              ] else ...[
                gap,
                _buildProductsSection(order),
                gap,
                DeliveryDetailPaymentSection(
                  order: order,
                  compact: true,
                  creditCardDesign: true,
                  hideDateWhenAwaiting: true,
                ),
                gap,
                DeliveryDetailAddressSection(
                  order: order,
                  deliveryMemo: _deliveryMemo,
                  memoEditable: false,
                  showChangeButton: false,
                  creditCardDesign: true,
                ),
              ],
            ],
          ],
        ),
      ),
    );
    if (!awaiting) return scroll;
    return RefreshIndicator(
      color: const Color(0xFFFF5A8D),
      onRefresh: () => _loadOrderDetail(silent: true),
      child: scroll,
    );
  }

  List<String> _progressLabels(OrderDetailModel order) {
    // 결제대기중(가상계좌 등)만 5단계. 카드 등 즉시결제는 처음부터 4단계.
    if (_isPaymentWaitingStage(order)) {
      if (order.isPrescriptionOrder) {
        return const ['결제대기중', '결제완료', '상담완료', '배송중', '배송완료'];
      }
      return const ['결제대기중', '결제완료', '배송준비중', '배송중', '배송완료'];
    }
    if (order.isPrescriptionOrder) {
      return const ['결제완료', '상담완료', '배송중', '배송완료'];
    }
    return const ['결제완료', '배송준비중', '배송중', '배송완료'];
  }

  int _progressStep(OrderDetailModel order) {
    if (_isCancelledStage(order)) return 0;
    final labels = _progressLabels(order);
    final fourFromPaid = labels.length == 4 && labels.first == '결제완료';

    if (order.isPrescriptionOrder) {
      if (fourFromPaid) {
        if (_isCompletedStage(order)) return 3;
        if (_isDeliveringStage(order)) return 2;
        if (_isConsultationDoneStage(order)) return 1;
        return 0; // 결제완료
      }
      if (_isCompletedStage(order)) return 4;
      if (_isDeliveringStage(order)) return 3;
      if (_isConsultationDoneStage(order)) return 2;
      if (_isPaidStage(order) ||
          order.odStatus == '입금' ||
          order.odStatus == '준비') {
        return 1;
      }
      return 0;
    }

    if (fourFromPaid) {
      if (_isCompletedStage(order)) return 3;
      if (_isDeliveringStage(order)) return 2;
      if (_isPreparingStage(order)) return 1;
      return 0; // 결제완료
    }
    if (_isCompletedStage(order)) return 4;
    if (_isDeliveringStage(order)) return 3;
    if (_isPreparingStage(order)) return 2;
    if (_isPaidStage(order)) return 1;
    return 0;
  }

  Widget _buildProductsSection(OrderDetailModel order) {
    final actions = _productActions(order);
    if (!order.isPrescriptionOrder) {
      Future<void> Function()? onCancel;
      final rest = <({
        String label,
        Future<void> Function()? onTap,
        DeliveryDetailProductActionStyle style,
      })>[];
      for (final a in actions) {
        if (a.label == '주문취소') {
          onCancel = a.onTap;
        } else {
          rest.add(a);
        }
      }
      return DeliveryDetailGeneralProductsSection(
        order: order,
        onCancelTap: onCancel,
        actions: rest,
        imageFailureCode: orderDetailProductImageCode,
        imageFailureReason: orderDetailProductImageReason,
        creditCardDesign: true,
      );
    }
    return DeliveryDetailProductsSection(
      order: order,
      actions: actions,
      imageFailureCode: orderDetailProductImageCode,
      imageFailureReason: orderDetailProductImageReason,
      creditCardDesign: true,
      supplyInitiallyExpanded: false,
    );
  }

  List<
      ({
        String label,
        Future<void> Function()? onTap,
        DeliveryDetailProductActionStyle style,
      })> _productActions(OrderDetailModel order) {
    if (_isCancelledStage(order)) {
      if (order.isPrescriptionOrder) {
        return [
          (
            label: '다시 진료담기',
            onTap: _reAddPrescriptionToCart,
            style: DeliveryDetailProductActionStyle.outlinePink,
          ),
          (
            label: '처방 예약하기',
            onTap: _rebookPrescription,
            style: DeliveryDetailProductActionStyle.primary,
          ),
        ];
      }
      return [
        (
          label: '재주문하기',
          onTap: _reAddPrescriptionToCart,
          style: DeliveryDetailProductActionStyle.outlinePink,
        ),
      ];
    }

    if (_isCompletedStage(order)) {
      final actions = <({
        String label,
        Future<void> Function()? onTap,
        DeliveryDetailProductActionStyle style
      })>[
        (
          label: '1:1 문의',
          onTap: _openInquiry,
          style: DeliveryDetailProductActionStyle.outlinePink,
        ),
        (
          label: '배송조회',
          onTap: _trackDelivery,
          style: DeliveryDetailProductActionStyle.outlinePink,
        ),
      ];
      if (_showReviewWrite(order)) {
        actions.add((
          label: '리뷰쓰기',
          onTap: _writeReviewFromDetail,
          style: DeliveryDetailProductActionStyle.primary,
        ));
      } else if (_reviewStatusKnown) {
        actions.add((
          label: '다시 담기',
          onTap: _reAddPrescriptionToCart,
          style: DeliveryDetailProductActionStyle.primary,
        ));
      }
      return actions;
    }

    if (_isDeliveringStage(order)) {
      return [
        (
          label: '수령확인',
          onTap: _confirmPurchase,
          style: DeliveryDetailProductActionStyle.outlinePink,
        ),
        (
          label: '배송조회',
          onTap: _trackDelivery,
          style: DeliveryDetailProductActionStyle.primary,
        ),
      ];
    }

    if (_isConsultationDoneStage(order) || _isPreparingStage(order)) {
      return const [];
    }

    if (_isPaymentWaitingStage(order) || _isPaidStage(order)) {
      return [
        (
          label: '주문취소',
          onTap: _cancelOrder,
          style: DeliveryDetailProductActionStyle.outlineGray,
        ),
      ];
    }

    return const [];
  }

  bool _isCancelledStage(OrderDetailModel order) {
    return order.displayStatus.contains('취소') ||
        order.odStatus.contains('취소') ||
        order.displayStatus == '주문 취소' ||
        order.displayStatus == '주문취소';
  }

  bool _isPaymentWaitingStage(OrderDetailModel order) {
    return order.displayStatus == '결제대기중' || order.odStatus == '주문';
  }

  bool _isPaidStage(OrderDetailModel order) {
    if (_isPreparingStage(order) ||
        _isConsultationDoneStage(order) ||
        _isDeliveringStage(order) ||
        _isCompletedStage(order) ||
        _isCancelledStage(order)) {
      return false;
    }
    if (order.isPrescriptionOrder &&
        (order.odStatus == '입금' || order.odStatus == '준비')) {
      return true;
    }
    return order.displayStatus == '결제완료' || order.odStatus == '입금';
  }

  bool _isPreparingStage(OrderDetailModel order) {
    if (order.isPrescriptionOrder) return false;
    return order.displayStatus == '배송준비중' || order.odStatus == '준비';
  }

  bool _isConsultationDoneStage(OrderDetailModel order) {
    if (!order.isPrescriptionOrder) return false;
    if (_isDeliveringStage(order) ||
        _isCompletedStage(order) ||
        _isCancelledStage(order)) {
      return false;
    }
    if (order.isConsultationDone) return true;
    final display = order.displayStatus;
    return display == '상담완료' || display.contains('상담');
  }

  bool _isDeliveringStage(OrderDetailModel order) {
    return order.displayStatus == '배송중' || order.odStatus == '배송';
  }

  bool _isCompletedStage(OrderDetailModel order) {
    return order.displayStatus == '배송완료' || order.odStatus == '완료';
  }

  Future<void> _showReservationTimeChangeDialog() async {
    if (_orderDetail == null) return;
    final reservationDate = _orderDetail!.reservationDate?.trim() ?? '';
    final reservationTime = _orderDetail!.reservationTime?.trim() ?? '';
    if (reservationDate.isEmpty || reservationTime.isEmpty) {
      AppToastOverlay.showAlert(context, '예약 시간을 바꿀 수 없습니다.');
      return;
    }

    final orderIdToUse =
        widget.orderNumber.isNotEmpty ? widget.orderNumber : _orderDetail!.odId;

    final result = await showGeneralDialog<ReservationPickResult?>(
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
              orderId: orderIdToUse,
              currentDate: reservationDate,
              currentTime: reservationTime,
            ),
          ],
        );
      },
    );

    final current = _orderDetail;
    if (result == null || !mounted || current == null) return;

    // 저장 응답을 기다리지 않고 화면의 예약 일정을 먼저 바꾼다.
    setState(() {
      _orderDetail = current.copyWith(
        reservationDate: result.dateYmd,
        reservationTime: result.time,
        reservationEndTime: result.endTime,
      );
    });
    AppToastOverlay.show(context, '예약시간이 변경되었습니다.');

    final saved = await (result.saved ?? Future<bool>.value(true));
    if (saved || !mounted) return;
    // 저장 실패 — 원래 일정으로 되돌리고 안내
    setState(() => _orderDetail = current);
    AppToastOverlay.showAlert(context, '예약 시간을 바꾸지 못했습니다.');
  }

  Future<void> _cancelOrder() async {
    if (_orderDetail == null) return;
    final user = await AuthService.getUser();
    if (!mounted) return;
    if (user == null) {
      AppToastOverlay.show(context, '로그인이 필요합니다.');
      return;
    }

    final ok = await OrderFlowDialogs.runOrderCancelFlow(
      context,
      odId: _orderDetail!.odId,
      mbId: user.id,
      orderDetail: _orderDetail,
      reportCancelFailure: true,
      cancelFailureCode: 'order.cancel',
    );
    if (ok && mounted) {
      await OrderFlowDialogs.openCancelledOrderPage(
        context,
        odId: _orderDetail!.odId,
        isPrescription: _orderDetail!.isPrescriptionOrder,
      );
    }
  }

  Future<void> _confirmPurchase() async {
    if (_orderDetail == null) return;
    final confirmed = await OrderFlowDialogs.showReceiptConfirm(context);
    if (confirmed != true) return;

    final user = await AuthService.getUser();
    if (user == null) {
      if (mounted) {
        AppToastOverlay.showAlert(context, '로그인이 필요합니다.');
      }
      return;
    }

    final current = _orderDetail!;
    final previous = current;
    setState(() => _orderDetail = current.asReceived());
    AppToastOverlay.show(context, '수령 확인되었습니다.');

    final result = await OrderService.confirmPurchase(
      odId: current.odId,
      mbId: user.id,
    );
    if (!mounted) return;
    if (result['success'] == true) {
      Navigator.pop(context, true);
    } else {
      setState(() => _orderDetail = previous);
      final reason = result['message']?.toString().trim() ?? '';
      await FailureLog.record(
        code: 'order.receipt',
        mbId: user.id,
        reason: reason.isEmpty ? '수령 확인을 하지 못했습니다.' : reason,
        detail: {'odId': _orderDetail!.odId},
      );
      if (!mounted) return;
      AppToastOverlay.showAlert(context, '수령 확인을 하지 못했습니다.');
    }
  }

  Future<void> _onDeliveryMemoChanged(String value) async {
    final next = value.trim();
    final prev = _deliveryMemo;
    if (next == prev || _orderDetail == null) return;

    setState(() => _deliveryMemo = next);

    final user = await AuthService.getUser();
    if (user == null) {
      if (mounted) setState(() => _deliveryMemo = prev);
      return;
    }

    final result = await OrderService.updateDeliveryMemo(
      odId: _orderDetail!.odId,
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
        code: 'order.memo',
        mbId: user.id,
        reason: reason.isEmpty ? '배송요청사항을 바꾸지 못했습니다.' : reason,
        detail: {'odId': _orderDetail!.odId},
      );
      if (!mounted) return;
      AppToastOverlay.showAlert(context, '배송요청사항을 바꾸지 못했습니다.');
    }
  }

  Future<void> _changeDeliveryAddress() async {
    if (_orderDetail == null) return;
    final result = await showGeneralDialog<Object?>(
      context: context,
      barrierDismissible: true,
      barrierLabel: '배송지 변경',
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
            DeliveryAddressChangePopup(
              orderId: _orderDetail!.odId,
              recipientName: _orderDetail!.recipientName,
              recipientPhone: _orderDetail!.recipientPhone,
              recipientAddress: _orderDetail!.recipientAddress,
              recipientAddressDetail: _orderDetail!.recipientAddressDetail,
            ),
          ],
        );
      },
    );
    final current = _orderDetail;
    if (!mounted || result is! Map || current == null) return;

    // 저장 응답을 기다리지 않고 화면의 배송지를 먼저 바꾼다.
    setState(() {
      _orderDetail = current.copyWith(
        recipientName: (result['recipientName'] ?? '').toString(),
        recipientPhone: (result['recipientPhone'] ?? '').toString(),
        recipientAddress: (result['recipientAddress'] ?? '').toString(),
        recipientAddressDetail:
            (result['recipientAddressDetail'] ?? '').toString(),
      );
    });
    AppToastOverlay.show(context, '배송지가 변경되었습니다.');

    final savedFuture = result['saved'];
    final failure = savedFuture is Future<String?> ? await savedFuture : null;
    if (failure == null || !mounted) return;
    // 저장 실패 — 원래 배송지로 되돌리고 사유 안내
    setState(() => _orderDetail = current);
    AppToastOverlay.showAlert(context, failure);
  }

  Future<void> _writeReviewFromDetail() async {
    if (_orderDetail == null) return;
    final user = await AuthService.getUser();
    if (user == null) return;

    final check = await ReviewService.checkReviewExists(
      mbId: user.id,
      odId: _orderDetail!.odId,
    );
    if (check['success'] != true) {
      await _reportReviewInfoFailure(
        user.id,
        _orderDetail!.odId,
        check['message']?.toString() ?? '리뷰 정보를 불러오지 못했습니다.',
      );
      return;
    }
    final reviewed =
        (check['reviewedItIds'] as List<String>?) ?? const <String>[];
    final pending = pendingReviewProducts(_orderDetail!, reviewed);
    final products = reviewableOrderProducts(_orderDetail!);
    var existing = ReviewService.reviewsOf(check);
    if (existing.isEmpty && reviewed.isNotEmpty) {
      try {
        existing = await ReviewService.reviewsForOrder(
          mbId: user.id,
          odId: _orderDetail!.odId,
        );
      } catch (e) {
        await _reportReviewInfoFailure(
            user.id, _orderDetail!.odId, e.toString());
        return;
      }
    }

    if (!mounted) return;
    setState(() {
      _reviewStatusKnown = true;
      _reviewedItIds = reviewed;
    });

    if (pending.isEmpty) {
      AppToastOverlay.show(context, '작성할 리뷰가 없습니다.');
      return;
    }

    final reviewWritten = await openOrderReviewWrite(
      context,
      orderDetail: _orderDetail!,
      selectedProducts: products,
      reviewedItIds: reviewed,
      existingReviews: existing,
    );
    if (reviewWritten == true && mounted) _loadOrderDetail();
  }

  Future<void> _openInquiry() async {
    final order = _orderDetail;
    if (order == null) return;
    await openOrderInquiry(
      context: context,
      draft: QaInquiryDraft.fromOrderDetail(order),
    );
  }

  Future<void> _trackDelivery() async {
    final order = _orderDetail;
    final odId = order?.odId ?? '';
    try {
      if (order == null) {
        await _notifyTrackingFailure(odId, '주문 정보가 없습니다.');
        return;
      }
      final company = order.deliveryCompany?.trim() ?? '';
      final tracking = order.trackingNumber?.trim() ?? '';
      if (company.isEmpty) {
        await _notifyTrackingFailure(odId, '택배사 정보가 없습니다.');
        return;
      }
      if (tracking.isEmpty) {
        await _notifyTrackingFailure(
          odId,
          '운송장 번호가 없습니다.',
          company: company,
        );
        return;
      }
      if (!DeliveryTracker.isSupported(company)) {
        await _notifyTrackingFailure(
          odId,
          '지원하지 않는 택배사입니다.',
          company: company,
        );
        return;
      }
      final opened = await DeliveryTracker.openTrackingPage(company, tracking);
      if (!opened) {
        await _notifyTrackingFailure(
          odId,
          '배송 조회 페이지를 열지 못했습니다.',
          company: company,
        );
      }
    } catch (e) {
      await _notifyTrackingFailure(odId, e.toString());
    }
  }

  Future<void> _notifyTrackingFailure(
    String odId,
    String reason, {
    String? company,
  }) async {
    await FailureLog.record(
      code: 'order.tracking',
      mbId: AuthService.currentUser?.id ?? '',
      reason: reason,
      detail: {
        'odId': odId,
        if (company != null && company.isNotEmpty) 'company': company,
      },
    );
    if (!mounted) return;
    AppToastOverlay.show(context, '배송 조회를 실패했습니다.');
  }

  Future<OrderCartAddResult?> _addOrderProductsToCart() async {
    final order = _orderDetail;
    if (order == null || order.products.isEmpty) {
      if (mounted) {
        AppToastOverlay.show(context, '다시 담을 상품 정보가 없습니다.');
      }
      return null;
    }

    final result = await OrderCartAdd.addProducts(
      products: order.products,
      prescription: order.isPrescriptionOrder,
    );
    if (!mounted) return null;
    if (!_showReorderResult(result)) return null;
    return result;
  }

  bool _showReorderResult(OrderCartAddResult result) {
    switch (result.status) {
      case OrderCartAddStatus.needsLogin:
        AppToastOverlay.show(context, '로그인이 필요합니다.');
        return false;
      case OrderCartAddStatus.failed:
        AppToastOverlay.show(context, '장바구니 담기에 실패했습니다.');
        return false;
      case OrderCartAddStatus.partialLeft:
        AppToastOverlay.show(context, '일부 상품이 장바구니에 남아 있습니다.');
        return false;
      case OrderCartAddStatus.success:
        return true;
    }
  }

  Future<void> _reAddPrescriptionToCart() async {
    final result = await _addOrderProductsToCart();
    if (result == null || !mounted) return;
    AppToastOverlay.show(context, '장바구니에 담았습니다.');
    await CartNavigation.openCart(
      context,
      prescriptionTab: _orderDetail?.isPrescriptionOrder ?? false,
    );
  }

  Future<void> _rebookPrescription() async {
    final result = await _addOrderProductsToCart();
    if (result == null || !mounted) return;
    if (result.ctIds.isNotEmpty) {
      await CartService.ensureCartItemsSelected(result.ctIds);
    }
    if (!mounted || result.items.isEmpty) return;

    final items = result.items;
    final main = items.firstWhere(
      (e) => !e.isSupplyAdd,
      orElse: () => items.first,
    );
    final bookingOptions = items
        .where((item) => !item.isSupplyAdd)
        .map(
          (item) => <String, dynamic>{
            'it_id': item.itId,
            'it_name': item.itName,
            'id': item.ioId ?? '',
            'name': item.displayOptionText.isNotEmpty
                ? item.displayOptionText
                : item.itName,
            'price': item.ioPrice ?? 0,
            'quantity': item.ctQty,
            'totalPrice': item.lineAmount,
            'ct_kind': item.ctKind,
          },
        )
        .toList();

    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (context) => PrescriptionProfileScreen(
          productId: main.itId,
          productName: main.itName,
          selectedOptions: bookingOptions,
          cartCtIdsForCheckout: result.ctIds,
          checkoutCartItems: items,
        ),
      ),
    );
  }
}
