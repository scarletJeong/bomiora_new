import '../../../core/utils/node_value_parser.dart';
import '../product/product_option_model.dart';

/// 라인아이템의 상품유형 문자열 (`prescription` | `general` | '').
String orderItemProductKind(OrderItem item) {
  final ck = (item.ctKind ?? '').toLowerCase().trim();
  if (ck == 'prescription' || ck == 'general') return ck;
  final ik = (item.itKind ?? '').toLowerCase().trim();
  if (ik == 'prescription' || ik == 'general') return ik;
  return '';
}

/// API 플래그 + 라인아이템 kind로 최종 비대면 여부 결정.
/// kind가 있으면 그걸 우선하고, 전부 비어 있을 때만 health profile 플래그 사용.
bool resolveIsPrescriptionOrder({
  required bool topLevelFlag,
  required List<OrderItem> items,
}) {
  if (items.isEmpty) return topLevelFlag;
  final mains =
      items.where((p) => (p.parent ?? '').toString().trim().isEmpty).toList();
  final check = mains.isNotEmpty ? mains : items;
  final kinds = check.map(orderItemProductKind).toList();
  if (kinds.any((k) => k == 'prescription')) return true;
  if (kinds.any((k) => k == 'general')) return false;
  return topLevelFlag;
}

/// 주문 상품 모델
class OrderItem {
  final int ctId;
  final String itId;
  final String itName;
  final String? itKind;
  final String itSubject;
  final String? ctOption;
  final int ctQty;
  final int ctPrice;
  final int ioPrice;
  final int totalPrice;
  final String? ctStatus;
  final String? imageUrl; // 상품 이미지 URL
  /// 옵션 ID (`io_id`)
  final String? ioId;

  /// 장바구니 kind (`ct_kind`) — prescription | general
  final String? ctKind;

  /// 추가상품이면 부모 상품 it_id, 본품이면 null/빈값
  final String? parent;
  final int ioType;

  /// 장바구니 적립 점수(웹은 개당, 앱 저장은 줄 합일 수 있음)
  final int ctPoint;

  OrderItem({
    required this.ctId,
    required this.itId,
    required this.itName,
    this.itKind,
    required this.itSubject,
    this.ctOption,
    required this.ctQty,
    required this.ctPrice,
    required this.ioPrice,
    required this.totalPrice,
    this.ctStatus,
    this.imageUrl,
    this.ioId,
    this.ctKind,
    this.parent,
    this.ioType = 0,
    this.ctPoint = 0,
  });

  String get displayOptionText => ProductOption.visibleLabel(
        ioId: ioId,
        ctOption: ctOption,
        itId: itId,
      );

  factory OrderItem.fromJson(Map<dynamic, dynamic> json) {
    final normalized =
        NodeValueParser.normalizeMap(Map<String, dynamic>.from(json));
    return OrderItem(
      ctId:
          NodeValueParser.asInt(normalized['ctId'] ?? normalized['ct_id']) ?? 0,
      itId:
          NodeValueParser.asString(normalized['itId'] ?? normalized['it_id']) ??
              '',
      itName: NodeValueParser.asString(
            normalized['itName'] ??
                normalized['it_name'] ??
                normalized['item_name'] ??
                normalized['itemName'],
          ) ??
          '',
      itKind: NodeValueParser.asString(
          normalized['itKind'] ?? normalized['it_kind']),
      itSubject: NodeValueParser.asString(
            normalized['itSubject'] ?? normalized['it_subject'],
          ) ??
          '',
      ctOption: NodeValueParser.asString(
          normalized['ctOption'] ?? normalized['ct_option']),
      ctQty:
          NodeValueParser.asInt(normalized['ctQty'] ?? normalized['ct_qty']) ??
              0,
      ctPrice: NodeValueParser.asInt(
              normalized['ctPrice'] ?? normalized['ct_price']) ??
          0,
      ioPrice: NodeValueParser.asInt(
              normalized['ioPrice'] ?? normalized['io_price']) ??
          0,
      totalPrice: NodeValueParser.asInt(
              normalized['totalPrice'] ?? normalized['total_price']) ??
          0,
      ctStatus: NodeValueParser.asString(
          normalized['ctStatus'] ?? normalized['ct_status']),
      imageUrl: NodeValueParser.asString(
        normalized['imageUrl'] ??
            normalized['image_url'] ??
            normalized['itImg1'] ??
            normalized['it_img1'] ??
            normalized['productImage'] ??
            normalized['product_image'],
      ),
      ioId: NodeValueParser.asString(normalized['ioId'] ?? normalized['io_id']),
      ctKind: NodeValueParser.asString(
          normalized['ctKind'] ?? normalized['ct_kind']),
      parent: () {
        final p = NodeValueParser.asString(
              normalized['parent'] ??
                  normalized['parent_it_id'] ??
                  normalized['parentItId'],
            ) ??
            '';
        if (p.trim().isNotEmpty) return p.trim();
        final ck = NodeValueParser.asString(
              normalized['ctKind'] ?? normalized['ct_kind'],
            ) ??
            '';
        if (ck.toLowerCase().startsWith('supply_add|')) {
          final id = ck.substring('supply_add|'.length).trim();
          return id.isEmpty ? null : id;
        }
        return null;
      }(),
      ioType: NodeValueParser.asInt(
              normalized['ioType'] ?? normalized['io_type']) ??
          0,
      ctPoint: NodeValueParser.asInt(
              normalized['ctPoint'] ?? normalized['ct_point']) ??
          0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'ctId': ctId,
      'itId': itId,
      'itName': itName,
      'itKind': itKind,
      'itSubject': itSubject,
      'ctOption': ctOption,
      'ctQty': ctQty,
      'ctPrice': ctPrice,
      'ioPrice': ioPrice,
      'totalPrice': totalPrice,
      'ctStatus': ctStatus,
      'imageUrl': imageUrl,
      'ioId': ioId,
      'ctKind': ctKind,
      'parent': parent,
      'parent_it_id': parent,
      'ioType': ioType,
      'ctPoint': ctPoint,
    };
  }
}

/// 주문 목록 모델
class OrderListModel {
  final String odId; // String으로 변경 (큰 숫자 정밀도 손실 방지)
  final String orderDate; // yyyy.MM.dd
  final String orderDateTime; // yyyy.MM.dd HH:mm
  final String displayStatus;
  final String odStatus;
  final int totalPrice;
  final int deliveryFee;
  final int odCartCount;
  final bool isPrescriptionOrder;

  /// 상담(처방) 완료 — hp_9=prescription + hp_10=completion + hp_mdatetime
  final bool isConsultationDone;
  final List<OrderItem> items;
  final String? firstProductName;
  final String? firstProductOption;
  final int? firstProductQty;
  final int? firstProductPrice;
  final String recipientName;
  final String recipientPhone;
  final String recipientAddress;
  final String recipientAddressDetail;
  final String? reservationDate;
  final String? reservationTime;
  final String? reservationEndTime;
  final String? odBankAccount;

  /// 목록에 없으면 null. 있으면 취소 때 상세를 다시 받지 않는다.
  final String? paymentMethod;

  /// 가상계좌 입금 전. 목록에 없으면 null.
  final bool? awaitingDeposit;

  OrderListModel({
    required this.odId,
    required this.orderDate,
    required this.orderDateTime,
    required this.displayStatus,
    required this.odStatus,
    required this.totalPrice,
    this.deliveryFee = 0,
    required this.odCartCount,
    this.isPrescriptionOrder = false,
    this.isConsultationDone = false,
    required this.items,
    this.firstProductName,
    this.firstProductOption,
    this.firstProductQty,
    this.firstProductPrice,
    this.recipientName = '',
    this.recipientPhone = '',
    this.recipientAddress = '',
    this.recipientAddressDetail = '',
    this.reservationDate,
    this.reservationTime,
    this.reservationEndTime,
    this.odBankAccount,
    this.paymentMethod,
    this.awaitingDeposit,
  });

  factory OrderListModel.fromJson(Map<dynamic, dynamic> json) {
    final normalized =
        NodeValueParser.normalizeMap(Map<String, dynamic>.from(json));
    List<OrderItem> itemList = [];

    List<OrderItem> parseItemArray(dynamic raw) {
      if (raw is! List) return [];
      return raw
          .whereType<Map>()
          .map((item) => OrderItem.fromJson(Map<String, dynamic>.from(item)))
          .toList();
    }

    if (normalized['items'] != null) {
      itemList = parseItemArray(normalized['items']);
    }
    if (itemList.isEmpty && normalized['products'] != null) {
      itemList = parseItemArray(normalized['products']);
    }
    if (itemList.isEmpty && normalized['cart'] != null) {
      itemList = parseItemArray(normalized['cart']);
    }
    if (itemList.isEmpty && normalized['orderItems'] != null) {
      itemList = parseItemArray(normalized['orderItems']);
    }

    final parsedTotalPrice = NodeValueParser.asInt(normalized['totalPrice']) ??
        NodeValueParser.asInt(normalized['total_price']) ??
        NodeValueParser.asInt(normalized['odReceiptPrice']) ??
        NodeValueParser.asInt(normalized['od_receipt_price']) ??
        0;
    final parsedDeliveryFee =
        NodeValueParser.asInt(normalized['deliveryFee']) ??
            NodeValueParser.asInt(normalized['delivery_fee']) ??
            NodeValueParser.asInt(normalized['odSendCost']) ??
            NodeValueParser.asInt(normalized['od_send_cost']) ??
            0;
    final itemsTotalPrice =
        itemList.fold<int>(0, (sum, item) => sum + item.totalPrice);
    final resolvedTotalPrice = parsedTotalPrice > 0
        ? parsedTotalPrice
        : (itemsTotalPrice > 0 ? itemsTotalPrice : 0);

    final topLevelPrescription =
        (NodeValueParser.asInt(normalized['isPrescriptionOrder']) ?? 0) == 1 ||
            (NodeValueParser.asString(normalized['isPrescriptionOrder']) ?? '')
                    .toLowerCase() ==
                'true';
    final consultationDone =
        (NodeValueParser.asInt(normalized['isConsultationDone']) ?? 0) == 1 ||
            (NodeValueParser.asString(normalized['isConsultationDone']) ?? '')
                    .toLowerCase() ==
                'true' ||
            (NodeValueParser.asInt(normalized['is_consultation_done']) ?? 0) ==
                1;

    bool listFlag(dynamic value) {
      if (value is bool) return value;
      if (value is num) return value != 0;
      final text = NodeValueParser.asString(value)?.toLowerCase() ?? '';
      return text == 'true' || text == '1';
    }

    return OrderListModel(
      odId: NodeValueParser.asString(normalized['odId']) ??
          '0', // String으로 변환 (int도 처리)
      orderDate: NodeValueParser.asString(normalized['orderDate']) ?? '',
      orderDateTime:
          NodeValueParser.asString(normalized['orderDateTime']) ?? '',
      displayStatus:
          NodeValueParser.asString(normalized['displayStatus']) ?? '',
      odStatus: NodeValueParser.asString(normalized['odStatus']) ?? '',
      totalPrice: resolvedTotalPrice,
      deliveryFee: parsedDeliveryFee,
      odCartCount: NodeValueParser.asInt(normalized['odCartCount']) ?? 0,
      isPrescriptionOrder: resolveIsPrescriptionOrder(
        topLevelFlag: topLevelPrescription,
        items: itemList,
      ),
      isConsultationDone: consultationDone,
      items: itemList,
      firstProductName:
          NodeValueParser.asString(normalized['firstProductName']),
      firstProductOption:
          NodeValueParser.asString(normalized['firstProductOption']),
      firstProductQty: NodeValueParser.asInt(normalized['firstProductQty']),
      firstProductPrice: NodeValueParser.asInt(normalized['firstProductPrice']),
      recipientName:
          NodeValueParser.asString(normalized['recipientName']) ?? '',
      recipientPhone:
          NodeValueParser.asString(normalized['recipientPhone']) ?? '',
      recipientAddress:
          NodeValueParser.asString(normalized['recipientAddress']) ?? '',
      recipientAddressDetail:
          NodeValueParser.asString(normalized['recipientAddressDetail']) ?? '',
      reservationDate: NodeValueParser.asString(normalized['reservationDate']),
      reservationTime: NodeValueParser.asString(normalized['reservationTime']),
      reservationEndTime:
          NodeValueParser.asString(normalized['reservationEndTime']),
      odBankAccount: NodeValueParser.asString(
        normalized['odBankAccount'] ?? normalized['od_bank_account'],
      ),
      paymentMethod: normalized.containsKey('paymentMethod')
          ? (NodeValueParser.asString(normalized['paymentMethod']) ?? '')
          : null,
      awaitingDeposit: normalized.containsKey('awaitingDeposit')
          ? listFlag(normalized['awaitingDeposit'])
          : null,
    );
  }

  /// 마이페이지·주문내역 전체: 결제완료 / 상담완료 / 배송준비중 / 배송중만
  bool get countsAsOpenOrderHistory {
    final display = displayStatus.trim();
    final od = odStatus.trim();
    if (display.contains('취소') || od.contains('취소') || od.contains('반품')) {
      return false;
    }
    if (display == '결제대기중' || od == '주문') return false;
    if (display == '배송완료') return false;

    if (display == '배송중' || od == '배송') return true;
    if (display == '상담완료' || display.contains('상담') || isConsultationDone) {
      return true;
    }
    if (display == '배송준비중' || od == '준비') return true;
    if (display == '결제완료' || od == '입금') return true;
    return false;
  }

  /// 가상계좌 입금 전 (결제대기) — 즉시 취소, 환불계좌 불필요
  bool get isAwaitingVirtualDeposit {
    final display = displayStatus.trim();
    final od = odStatus.trim();
    return display == '결제대기중' || od == '주문';
  }

  Map<String, dynamic> toJson() {
    return {
      'odId': odId,
      'orderDate': orderDate,
      'orderDateTime': orderDateTime,
      'displayStatus': displayStatus,
      'odStatus': odStatus,
      'totalPrice': totalPrice,
      'deliveryFee': deliveryFee,
      'odCartCount': odCartCount,
      'isPrescriptionOrder': isPrescriptionOrder,
      'isConsultationDone': isConsultationDone,
      'items': items.map((item) => item.toJson()).toList(),
      'firstProductName': firstProductName,
      'firstProductOption': firstProductOption,
      'firstProductQty': firstProductQty,
      'firstProductPrice': firstProductPrice,
      'recipientName': recipientName,
      'recipientPhone': recipientPhone,
      'recipientAddress': recipientAddress,
      'recipientAddressDetail': recipientAddressDetail,
      'reservationDate': reservationDate,
      'reservationTime': reservationTime,
      'reservationEndTime': reservationEndTime,
      'odBankAccount': odBankAccount,
      'paymentMethod': paymentMethod,
      'awaitingDeposit': awaitingDeposit,
    };
  }

  OrderListModel copyWith({
    String? displayStatus,
    String? odStatus,
    String? recipientName,
    String? recipientPhone,
    String? recipientAddress,
    String? recipientAddressDetail,
    String? reservationDate,
    String? reservationTime,
    String? reservationEndTime,
    String? odBankAccount,
  }) {
    return OrderListModel(
      odId: odId,
      orderDate: orderDate,
      orderDateTime: orderDateTime,
      displayStatus: displayStatus ?? this.displayStatus,
      odStatus: odStatus ?? this.odStatus,
      totalPrice: totalPrice,
      deliveryFee: deliveryFee,
      odCartCount: odCartCount,
      isPrescriptionOrder: isPrescriptionOrder,
      isConsultationDone: isConsultationDone,
      items: items,
      firstProductName: firstProductName,
      firstProductOption: firstProductOption,
      firstProductQty: firstProductQty,
      firstProductPrice: firstProductPrice,
      recipientName: recipientName ?? this.recipientName,
      recipientPhone: recipientPhone ?? this.recipientPhone,
      recipientAddress: recipientAddress ?? this.recipientAddress,
      recipientAddressDetail:
          recipientAddressDetail ?? this.recipientAddressDetail,
      reservationDate: reservationDate ?? this.reservationDate,
      reservationTime: reservationTime ?? this.reservationTime,
      reservationEndTime: reservationEndTime ?? this.reservationEndTime,
      odBankAccount: odBankAccount ?? this.odBankAccount,
      paymentMethod: paymentMethod,
      awaitingDeposit: awaitingDeposit,
    );
  }
}

/// 주문 상세 모델
class OrderDetailModel {
  final String odId; // String으로 변경 (큰 숫자 정밀도 손실 방지)
  final String orderDate;
  final String displayStatus;
  final String odStatus;
  final String recipientName;
  final String recipientPhone;
  final String recipientAddress;
  final String recipientAddressDetail;
  final String? deliveryMessage;
  final String? deliveryCompany;
  final String? trackingNumber;
  final List<OrderItem> products;
  final int productPrice;
  final int deliveryFee;
  final int discountAmount;

  /// 쿠폰 합계 (장바구니·배송비·주문 쿠폰)
  final int couponDiscount;

  /// 배송비 쿠폰 (`od_send_coupon`). 기본 배송비에서만 빠진다.
  final int sendCoupon;

  /// 포인트 사용액
  final int pointDiscount;
  final int totalPrice;

  /// 취소 금액 (`od_cancel_price`). 없거나 숫자가 아니면 0.
  final int cancelPrice;

  /// 취소 금액 필드가 없거나 숫자로 읽히지 않음
  final bool cancelPriceMissing;
  final bool isPrescriptionOrder;

  /// 상담(처방) 완료 — hp_9=prescription + hp_10=completion + hp_mdatetime
  final bool isConsultationDone;
  final String paymentMethod;
  final String? paymentMethodDetail;

  /// KCP 거래번호 (`od_tno`) — 영수증 URL 등
  final String? odTno;

  /// 카드 승인번호 (`od_app_no`)
  final String? odAppNo;

  /// 가상계좌 등 원문 `od_bank_account` (은행/계좌/입금기한)
  final String? odBankAccount;

  /// 가상계좌 예금주 (`od_deposit_name`)
  final String? odDepositName;

  /// 카드 매출전표/영수증 URL (백엔드가 내려주는 경우)
  final String? cardReceiptUrl;
  final String ordererName;
  final String ordererPhone;
  final String ordererEmail;
  final String? cancelReason;
  final String? cancelType;

  /// 취소일시 (`od_shop_memo` / `od_mod_history`에서 추출)
  final String? cancelDate;

  /// 표시용 취소 사유: 고객요청 / 입금기한만료 / 고객요청(관리자) / 기타
  final String? cancelReasonLabel;
  final String? reservationDate; // 예약 날짜 (hp_rsvt_date)
  final String? reservationTime; // 예약 시작 (hp_rsvt_stime)
  final String? reservationEndTime; // 예약 종료 (hp_rsvt_etime)

  OrderDetailModel({
    required this.odId,
    required this.orderDate,
    required this.displayStatus,
    required this.odStatus,
    required this.recipientName,
    required this.recipientPhone,
    required this.recipientAddress,
    required this.recipientAddressDetail,
    this.deliveryMessage,
    this.deliveryCompany,
    this.trackingNumber,
    required this.products,
    required this.productPrice,
    required this.deliveryFee,
    required this.discountAmount,
    this.couponDiscount = 0,
    this.sendCoupon = 0,
    this.pointDiscount = 0,
    required this.totalPrice,
    this.cancelPrice = 0,
    this.cancelPriceMissing = false,
    this.isPrescriptionOrder = false,
    this.isConsultationDone = false,
    required this.paymentMethod,
    this.paymentMethodDetail,
    this.odTno,
    this.odAppNo,
    this.odBankAccount,
    this.odDepositName,
    this.cardReceiptUrl,
    required this.ordererName,
    required this.ordererPhone,
    required this.ordererEmail,
    this.cancelReason,
    this.cancelType,
    this.cancelDate,
    this.cancelReasonLabel,
    this.reservationDate,
    this.reservationTime,
    this.reservationEndTime,
  });

  /// 목록 카드 정보로 상세 화면을 즉시 그릴 때 사용 (이후 상세 API로 덮어씀)
  factory OrderDetailModel.fromListPreview(OrderListModel order) {
    return OrderDetailModel(
      odId: order.odId,
      orderDate: order.orderDateTime.isNotEmpty
          ? order.orderDateTime
          : order.orderDate,
      displayStatus: order.displayStatus,
      odStatus: order.odStatus,
      recipientName: order.recipientName,
      recipientPhone: order.recipientPhone,
      recipientAddress: order.recipientAddress,
      recipientAddressDetail: order.recipientAddressDetail,
      products: List<OrderItem>.from(order.items),
      productPrice: 0,
      deliveryFee: order.deliveryFee,
      discountAmount: 0,
      totalPrice: order.totalPrice,
      isPrescriptionOrder: order.isPrescriptionOrder,
      isConsultationDone: order.isConsultationDone,
      paymentMethod: order.paymentMethod ?? '',
      ordererName: '',
      ordererPhone: '',
      ordererEmail: '',
      reservationDate: order.reservationDate,
      reservationTime: order.reservationTime,
      reservationEndTime: order.reservationEndTime,
      odBankAccount: order.odBankAccount,
    );
  }

  /// 배송지·예약 일정만 바꾼 복사본 — 변경 직후 화면을 즉시 갱신할 때 사용
  OrderDetailModel copyWith({
    String? recipientName,
    String? recipientPhone,
    String? recipientAddress,
    String? recipientAddressDetail,
    String? reservationDate,
    String? reservationTime,
    String? reservationEndTime,
  }) {
    return OrderDetailModel(
      odId: odId,
      orderDate: orderDate,
      displayStatus: displayStatus,
      odStatus: odStatus,
      recipientName: recipientName ?? this.recipientName,
      recipientPhone: recipientPhone ?? this.recipientPhone,
      recipientAddress: recipientAddress ?? this.recipientAddress,
      recipientAddressDetail:
          recipientAddressDetail ?? this.recipientAddressDetail,
      deliveryMessage: deliveryMessage,
      deliveryCompany: deliveryCompany,
      trackingNumber: trackingNumber,
      products: products,
      productPrice: productPrice,
      deliveryFee: deliveryFee,
      discountAmount: discountAmount,
      couponDiscount: couponDiscount,
      sendCoupon: sendCoupon,
      pointDiscount: pointDiscount,
      totalPrice: totalPrice,
      cancelPrice: cancelPrice,
      cancelPriceMissing: cancelPriceMissing,
      isPrescriptionOrder: isPrescriptionOrder,
      isConsultationDone: isConsultationDone,
      paymentMethod: paymentMethod,
      paymentMethodDetail: paymentMethodDetail,
      odTno: odTno,
      odAppNo: odAppNo,
      odBankAccount: odBankAccount,
      odDepositName: odDepositName,
      cardReceiptUrl: cardReceiptUrl,
      ordererName: ordererName,
      ordererPhone: ordererPhone,
      ordererEmail: ordererEmail,
      cancelReason: cancelReason,
      cancelType: cancelType,
      cancelDate: cancelDate,
      cancelReasonLabel: cancelReasonLabel,
      reservationDate: reservationDate ?? this.reservationDate,
      reservationTime: reservationTime ?? this.reservationTime,
      reservationEndTime: reservationEndTime ?? this.reservationEndTime,
    );
  }

  factory OrderDetailModel.fromJson(Map<dynamic, dynamic> json) {
    final normalized =
        NodeValueParser.normalizeMap(Map<String, dynamic>.from(json));
    List<OrderItem> productList = [];
    if (normalized['products'] != null) {
      productList = (normalized['products'] as List)
          .whereType<Map>()
          .map((item) => OrderItem.fromJson(Map<String, dynamic>.from(item)))
          .toList();
    }

    // odId를 안전하게 String으로 변환 (큰 숫자 정밀도 손실 방지)
    final odIdString = NodeValueParser.asString(normalized['odId']) ?? '0';

    final topLevelPrescription =
        (NodeValueParser.asInt(normalized['isPrescriptionOrder']) ?? 0) == 1 ||
            (NodeValueParser.asString(normalized['isPrescriptionOrder']) ?? '')
                    .toLowerCase() ==
                'true';
    final consultationDone =
        (NodeValueParser.asInt(normalized['isConsultationDone']) ?? 0) == 1 ||
            (NodeValueParser.asString(normalized['isConsultationDone']) ?? '')
                    .toLowerCase() ==
                'true' ||
            (NodeValueParser.asInt(normalized['is_consultation_done']) ?? 0) ==
                1;
    final parsedCancelPrice = NodeValueParser.asInt(
      normalized['cancelPrice'] ?? normalized['od_cancel_price'],
    );

    final receiptUrl = NodeValueParser.asString(normalized['cardReceiptUrl']) ??
        NodeValueParser.asString(normalized['card_receipt_url']) ??
        NodeValueParser.asString(normalized['receiptUrl']) ??
        NodeValueParser.asString(normalized['receipt_url']) ??
        NodeValueParser.asString(normalized['kcpReceiptUrl']) ??
        NodeValueParser.asString(normalized['kcp_receipt_url']);

    return OrderDetailModel(
      odId: odIdString,
      orderDate: NodeValueParser.asString(normalized['orderDate']) ?? '',
      displayStatus:
          NodeValueParser.asString(normalized['displayStatus']) ?? '',
      odStatus: NodeValueParser.asString(normalized['odStatus']) ?? '',
      recipientName:
          NodeValueParser.asString(normalized['recipientName']) ?? '',
      recipientPhone:
          NodeValueParser.asString(normalized['recipientPhone']) ?? '',
      recipientAddress:
          NodeValueParser.asString(normalized['recipientAddress']) ?? '',
      recipientAddressDetail:
          NodeValueParser.asString(normalized['recipientAddressDetail']) ?? '',
      deliveryMessage: NodeValueParser.asString(normalized['deliveryMessage']),
      deliveryCompany: NodeValueParser.asString(normalized['deliveryCompany']),
      trackingNumber: NodeValueParser.asString(normalized['trackingNumber']),
      products: productList,
      productPrice: NodeValueParser.asInt(normalized['productPrice']) ?? 0,
      deliveryFee: NodeValueParser.asInt(normalized['deliveryFee']) ?? 0,
      discountAmount: NodeValueParser.asInt(normalized['discountAmount']) ?? 0,
      couponDiscount: NodeValueParser.asInt(
              normalized['couponDiscount'] ?? normalized['coupon_discount']) ??
          0,
      sendCoupon: NodeValueParser.asInt(
              normalized['sendCoupon'] ?? normalized['od_send_coupon']) ??
          0,
      pointDiscount: NodeValueParser.asInt(
              normalized['pointDiscount'] ?? normalized['point_discount']) ??
          0,
      totalPrice: NodeValueParser.asInt(normalized['totalPrice']) ?? 0,
      cancelPrice: parsedCancelPrice ?? 0,
      cancelPriceMissing: parsedCancelPrice == null,
      isPrescriptionOrder: resolveIsPrescriptionOrder(
        topLevelFlag: topLevelPrescription,
        items: productList,
      ),
      isConsultationDone: consultationDone,
      paymentMethod:
          NodeValueParser.asString(normalized['paymentMethod']) ?? '',
      paymentMethodDetail:
          NodeValueParser.asString(normalized['paymentMethodDetail']),
      odTno:
          NodeValueParser.asString(normalized['odTno'] ?? normalized['od_tno']),
      odAppNo: NodeValueParser.asString(
          normalized['odAppNo'] ?? normalized['od_app_no']),
      odBankAccount: NodeValueParser.asString(
          normalized['odBankAccount'] ?? normalized['od_bank_account']),
      odDepositName: NodeValueParser.asString(
        normalized['odDepositName'] ?? normalized['od_deposit_name'],
      ),
      cardReceiptUrl: receiptUrl,
      ordererName: NodeValueParser.asString(normalized['ordererName']) ?? '',
      ordererPhone: NodeValueParser.asString(normalized['ordererPhone']) ?? '',
      ordererEmail: NodeValueParser.asString(normalized['ordererEmail']) ?? '',
      cancelReason: NodeValueParser.asString(normalized['cancelReason']),
      cancelType: NodeValueParser.asString(normalized['cancelType']),
      cancelDate: NodeValueParser.asString(
        normalized['cancelDate'] ?? normalized['cancel_date'],
      ),
      cancelReasonLabel: NodeValueParser.asString(
        normalized['cancelReasonLabel'] ?? normalized['cancel_reason_label'],
      ),
      reservationDate: NodeValueParser.asString(normalized['reservationDate']),
      reservationTime: NodeValueParser.asString(normalized['reservationTime']),
      reservationEndTime: NodeValueParser.asString(
        normalized['reservationEndTime'] ?? normalized['reservation_end_time'],
      ),
    );
  }

  /// 가상계좌 입금 전 (결제대기) — 즉시 취소, 환불계좌 불필요
  bool get isAwaitingVirtualDeposit {
    final display = displayStatus.trim();
    final od = odStatus.trim();
    return display == '결제대기중' || od == '주문';
  }

  Map<String, dynamic> toJson() {
    return {
      'odId': odId,
      'orderDate': orderDate,
      'displayStatus': displayStatus,
      'odStatus': odStatus,
      'recipientName': recipientName,
      'recipientPhone': recipientPhone,
      'recipientAddress': recipientAddress,
      'recipientAddressDetail': recipientAddressDetail,
      'deliveryMessage': deliveryMessage,
      'deliveryCompany': deliveryCompany,
      'trackingNumber': trackingNumber,
      'products': products.map((item) => item.toJson()).toList(),
      'productPrice': productPrice,
      'deliveryFee': deliveryFee,
      'discountAmount': discountAmount,
      'couponDiscount': couponDiscount,
      'sendCoupon': sendCoupon,
      'pointDiscount': pointDiscount,
      'totalPrice': totalPrice,
      'cancelPrice': cancelPrice,
      'isPrescriptionOrder': isPrescriptionOrder,
      'isConsultationDone': isConsultationDone,
      'paymentMethod': paymentMethod,
      'paymentMethodDetail': paymentMethodDetail,
      'odTno': odTno,
      'odAppNo': odAppNo,
      'odBankAccount': odBankAccount,
      'odDepositName': odDepositName,
      'cardReceiptUrl': cardReceiptUrl,
      'ordererName': ordererName,
      'ordererPhone': ordererPhone,
      'ordererEmail': ordererEmail,
      'cancelReason': cancelReason,
      'cancelType': cancelType,
      'cancelDate': cancelDate,
      'cancelReasonLabel': cancelReasonLabel,
      'reservationDate': reservationDate,
      'reservationTime': reservationTime,
      'reservationEndTime': reservationEndTime,
    };
  }

  /// 수령 확인을 화면에 먼저 반영할 때 사용한다.
  OrderDetailModel asReceived() {
    return OrderDetailModel(
      odId: odId,
      orderDate: orderDate,
      displayStatus: '배송완료',
      odStatus: '완료',
      recipientName: recipientName,
      recipientPhone: recipientPhone,
      recipientAddress: recipientAddress,
      recipientAddressDetail: recipientAddressDetail,
      deliveryMessage: deliveryMessage,
      deliveryCompany: deliveryCompany,
      trackingNumber: trackingNumber,
      products: products,
      productPrice: productPrice,
      deliveryFee: deliveryFee,
      discountAmount: discountAmount,
      couponDiscount: couponDiscount,
      sendCoupon: sendCoupon,
      pointDiscount: pointDiscount,
      totalPrice: totalPrice,
      cancelPrice: cancelPrice,
      cancelPriceMissing: cancelPriceMissing,
      isPrescriptionOrder: isPrescriptionOrder,
      isConsultationDone: isConsultationDone,
      paymentMethod: paymentMethod,
      paymentMethodDetail: paymentMethodDetail,
      odTno: odTno,
      odAppNo: odAppNo,
      odBankAccount: odBankAccount,
      odDepositName: odDepositName,
      cardReceiptUrl: cardReceiptUrl,
      ordererName: ordererName,
      ordererPhone: ordererPhone,
      ordererEmail: ordererEmail,
      cancelReason: cancelReason,
      cancelType: cancelType,
      cancelDate: cancelDate,
      cancelReasonLabel: cancelReasonLabel,
      reservationDate: reservationDate,
      reservationTime: reservationTime,
      reservationEndTime: reservationEndTime,
    );
  }
}
