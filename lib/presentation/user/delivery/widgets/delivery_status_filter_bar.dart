import 'package:flutter/material.dart';

import '../../../common/widgets/web_dragscroll.dart';
import '../../../health/health_common/health_responsive_scale.dart';

/// 주문 유형: 비대면 진료 / 일반상품
class DeliveryProductType {
  static const prescription = 'prescription';
  static const general = 'general';
}

/// 주문 목록 상단 — 상품유형 + 배송/주문 상태 필터
class DeliveryStatusFilterBar extends StatefulWidget {
  const DeliveryStatusFilterBar({
    super.key,
    required this.selectedProductType,
    required this.onProductTypeSelected,
    required this.selectedKey,
    required this.onSelected,
    this.prescriptionOpenCount = 0,
    this.generalOpenCount = 0,
  });

  final String selectedProductType;
  final ValueChanged<String> onProductTypeSelected;
  final String selectedKey;
  final ValueChanged<String> onSelected;

  /// 진행중 주문 수 (취소·결제대기·배송완료 제외)
  final int prescriptionOpenCount;
  final int generalOpenCount;

  static const List<MapEntry<String, String>> prescriptionStatusEntries = [
    MapEntry('all', '전체'),
    MapEntry('payment_waiting', '결제대기중'),
    MapEntry('paid', '결제완료'),
    MapEntry('consultation_done', '상담완료'),
    MapEntry('delivering', '배송중'),
    MapEntry('completed', '배송완료'),
    MapEntry('cancelled', '주문취소'),
  ];

  static const List<MapEntry<String, String>> generalStatusEntries = [
    MapEntry('all', '전체'),
    MapEntry('payment_waiting', '결제대기중'),
    MapEntry('paid', '결제완료'),
    MapEntry('preparing', '배송준비중'),
    MapEntry('delivering', '배송중'),
    MapEntry('completed', '배송완료'),
    MapEntry('cancelled', '주문취소'),
  ];

  @override
  State<DeliveryStatusFilterBar> createState() =>
      _DeliveryStatusFilterBarState();
}

class _DeliveryStatusFilterBarState extends State<DeliveryStatusFilterBar> {
  static const Color _kPink = Color(0xFFFF5A8D);
  static const Color _kMuted = Color(0xFF898686);
  static const Color _kTabBorder = Color(0xFFD2D2D2);

  late String _productType;
  late String _statusKey;

  @override
  void initState() {
    super.initState();
    _productType = widget.selectedProductType;
    _statusKey = widget.selectedKey;
  }

  @override
  void didUpdateWidget(covariant DeliveryStatusFilterBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 부모 prop이 바뀔 때만 동기화 (낙관적 로컬 선택을 덮어쓰지 않음)
    if (widget.selectedProductType != oldWidget.selectedProductType) {
      _productType = widget.selectedProductType;
    }
    if (widget.selectedKey != oldWidget.selectedKey) {
      _statusKey = widget.selectedKey;
    }
  }

  void _selectProductType(String key) {
    if (_productType == key) return;
    setState(() {
      _productType = key;
      _statusKey = 'all';
    });
    widget.onProductTypeSelected(key);
  }

  void _selectStatus(String key) {
    if (_statusKey == key) return;
    setState(() => _statusKey = key);
    widget.onSelected(key);
  }

  @override
  Widget build(BuildContext context) {
    final padH = healthDp(context, 20);
    final chipGap = healthDp(context, 10);
    // 로컬 유형 기준 — 탭 전환 직후 부모 리빌드 전에도 칩 목록이 바로 바뀜
    final entries = _productType == DeliveryProductType.general
        ? DeliveryStatusFilterBar.generalStatusEntries
        : DeliveryStatusFilterBar.prescriptionStatusEntries;

    return ColoredBox(
      color: Colors.white,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 앱바와 탭 사이 간격
          Padding(
            padding: EdgeInsets.fromLTRB(
              padH,
              healthDp(context, 10),
              padH,
              0,
            ),
            child: Row(
              children: [
                Expanded(
                  child: _productTypeTab(
                    context,
                    key: DeliveryProductType.prescription,
                    label: '비대면 진료',
                    count: widget.prescriptionOpenCount,
                  ),
                ),
                Expanded(
                  child: _productTypeTab(
                    context,
                    key: DeliveryProductType.general,
                    label: '일반상품',
                    count: widget.generalOpenCount,
                  ),
                ),
              ],
            ),
          ),
          // 상태 탭과 카드 사이: 필터 하단 10 + 리스트 상단 10 = 20
          Padding(
            padding: EdgeInsets.fromLTRB(
              padH,
              healthDp(context, 16),
              padH,
              healthDp(context, 10),
            ),
            child: WebDragScrollConfiguration(
              child: ClipRect(
                child: SingleChildScrollView(
                  key: ValueKey(_productType),
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var i = 0; i < entries.length; i++) ...[
                        if (i > 0) SizedBox(width: chipGap),
                        _statusChip(
                          context,
                          entries[i].key,
                          entries[i].value,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 주문내역 스니펫: 각 탭 하단에 1px 밑줄, 선택만 핑크
  Widget _productTypeTab(
    BuildContext context, {
    required String key,
    required String label,
    required int count,
  }) {
    final selected = _productType == key;
    final safeCount = count < 0 ? 0 : count;
    final title = '$label $safeCount';

    return GestureDetector(
      onTap: () => _selectProductType(key),
      behavior: HitTestBehavior.opaque,
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.only(bottom: healthDp(context, 10)),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              width: healthDp(context, 1),
              color: selected ? _kPink : _kTabBorder,
            ),
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          title,
          style: TextStyle(
            color: selected ? _kPink : _kMuted,
            fontSize: healthSp(context, 14),
            fontFamily: 'Gmarket Sans TTF',
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }

  /// 주문내역 스니펫: 선택 시 14 w700 핑크 pill, 미선택은 12 w500 텍스트
  Widget _statusChip(BuildContext context, String key, String label) {
    final selected = _statusKey == key;

    return GestureDetector(
      onTap: () => _selectStatus(key),
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: selected
            ? EdgeInsets.symmetric(
                horizontal: healthDp(context, 10),
                vertical: healthDp(context, 4),
              )
            : EdgeInsets.only(bottom: healthDp(context, 3)),
        decoration: selected
            ? ShapeDecoration(
                color: const Color(0xFFFF5B8C),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(healthDp(context, 20)),
                ),
              )
            : null,
        child: Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 1,
          softWrap: false,
          style: TextStyle(
            color: selected ? Colors.white : _kMuted,
            fontSize: healthSp(context, selected ? 14 : 12),
            fontFamily: 'Gmarket Sans TTF',
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            height: 1.2,
          ),
        ),
      ),
    );
  }
}
