import 'dart:ui';

import 'package:flutter/material.dart';

import '../../health/health_common/health_responsive_scale.dart';

/// 공백에서만 줄이 바뀌게 한다. 한글이 글자 중간에서 끊기지 않는다.
String keepTextWordsTogether(String text) {
  if (text.length < 2) return text;
  final buffer = StringBuffer();
  final units = text.characters.toList();
  for (var i = 0; i < units.length; i++) {
    buffer.write(units[i]);
    final hasNext = i + 1 < units.length;
    if (hasNext &&
        units[i].trim().isNotEmpty &&
        units[i + 1].trim().isNotEmpty) {
      buffer.write('\u2060');
    }
  }
  return buffer.toString();
}

class DropdownBtn extends StatefulWidget {
  static OverlayEntry? _sharedOverlayEntry;

  final List<String> items;
  final String value;
  final ValueChanged<String> onChanged;
  final double buttonHeight;

  /// [scrollWhenItemCountExceeds] 미사용 시 패널 최대 높이(px)
  final double? panelMaxHeight;
  final String emptyText;
  final bool enabled;

  /// 375 기준 글자 크기 ([healthSp]로 스케일)
  final double itemFontSizeBase;
  final TextAlign itemTextAlign;
  final Widget? Function(String item)? leadingBuilder;

  /// 375 기준 간격 ([healthDp]로 스케일)
  final double itemLeadingGapBase;
  final EdgeInsetsGeometry? itemPadding;

  /// 미선택(플레이스홀더) 텍스트 색 — null이면 `#898686`
  final Color? emptyTextColor;

  /// 선택된 값 텍스트 색 — null이면 `#1A1A1A`
  final Color? valueTextColor;

  /// 테두리 색 — null이면 `#D2D2D2`
  final Color? borderColor;

  /// 버튼 배경 — null이면 흰색
  final Color? backgroundColor;

  /// 미선택 글자 굵기 — null이면 w500
  final FontWeight? emptyFontWeight;

  /// 선택값 글자 굵기 — null이면 w500
  final FontWeight? valueFontWeight;

  /// 비활성일 때 전체를 흐리게. false면 [backgroundColor]만으로 비활성을 표현한다.
  final bool dimWhenDisabled;

  /// 제목·옵션처럼 긴 글은 단어(공백) 단위로만 줄바꿈한다.
  final bool wrapAtWords;

  /// true면 공간과 상관없이 항상 버튼 바로 아래로 메뉴를 연다.
  final bool preferBelow;

  /// 아이템 수가 이 값을 **초과**하면 스크롤 모드.
  /// 예: 6 → 7개 이상일 때 [maxVisibleItemsWhenScrolling]개만 노출
  final int? scrollWhenItemCountExceeds;

  /// 스크롤 모드일 때 보이는 아이템 수 (예: 5.5, 4.5)
  final double? maxVisibleItemsWhenScrolling;

  /// 아이템 1개당 예상 높이 (패딩 + 텍스트 + divider)
  static double estimateItemExtent({
    required BuildContext context,
    required double itemFontSizeBase,
    required EdgeInsetsGeometry itemPadding,
  }) {
    final pad = itemPadding.resolve(TextDirection.ltr);
    final textH = healthSp(context, itemFontSizeBase) * 1.2;
    final dividerW = healthDp(context, 0.5);
    return pad.vertical + textH + dividerW;
  }

  /// 패널 maxHeight 계산
  static double resolvePanelMaxHeight({
    required BuildContext context,
    required int itemCount,
    required double itemFontSizeBase,
    required EdgeInsetsGeometry itemPadding,
    double? panelMaxHeight,
    int? scrollWhenItemCountExceeds,
    double? maxVisibleItemsWhenScrolling,
  }) {
    final extent = estimateItemExtent(
      context: context,
      itemFontSizeBase: itemFontSizeBase,
      itemPadding: itemPadding,
    );

    if (scrollWhenItemCountExceeds != null &&
        maxVisibleItemsWhenScrolling != null &&
        itemCount > 0) {
      if (itemCount > scrollWhenItemCountExceeds) {
        return extent * maxVisibleItemsWhenScrolling;
      }
      return extent * itemCount;
    }

    return panelMaxHeight ?? healthDp(context, 260);
  }

  /// 앵커 위젯 기준으로 드롭다운 메뉴 표시
  static void showMenu({
    required BuildContext context,
    GlobalKey? anchorKey,
    BuildContext? anchorContext,
    required List<String> items,
    required ValueChanged<String> onSelected,
    double? gap,
    double? panelMaxHeight,
    double? menuWidth,
    double itemFontSizeBase = 14,
    String itemFontFamily = 'Gmarket Sans TTF',
    FontWeight itemFontWeight = FontWeight.w300,
    TextAlign itemTextAlign = TextAlign.center,
    Widget? Function(String item)? leadingBuilder,
    double itemLeadingGapBase = 8,
    EdgeInsetsGeometry? itemPadding,
    String? selectedValue,
    bool blurBackdrop = false,
    double blurSigma = 4,
    double backdropOpacity = 0.72,
    int? scrollWhenItemCountExceeds,
    double? maxVisibleItemsWhenScrolling,
    LayerLink? layerLink,
    bool alignRight = false,
    bool wrapAtWords = false,
    bool preferBelow = false,
  }) {
    closeMenu();

    final ctx = anchorContext ?? anchorKey?.currentContext;
    if (ctx == null || items.isEmpty) return;
    final box = ctx.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;

    final menuGap = gap ?? healthDp(context, 6);
    final menuRadius = healthDp(context, 10);
    final itemFontSize = healthSp(context, itemFontSizeBase);
    final itemLeadingGap = healthDp(context, itemLeadingGapBase);
    final resolvedItemPadding = itemPadding ??
        EdgeInsets.symmetric(
          vertical: healthDp(context, 10),
          horizontal: healthDp(context, 8),
        );
    final dividerWidth = healthDp(context, 0.5);

    final size = box.size;
    final globalOffset = box.localToGlobal(Offset.zero);
    final panelWidth = menuWidth ?? size.width;

    final overlay = Overlay.of(context);
    final overlayRender = overlay.context.findRenderObject();
    final overlayBox = overlayRender is RenderBox ? overlayRender : null;
    final anchorInOverlay = overlayBox != null && overlayBox.hasSize
        ? overlayBox.globalToLocal(globalOffset)
        : globalOffset;

    final media = MediaQuery.of(context);
    final boundsW = overlayBox?.size.width ?? media.size.width;
    final boundsH = overlayBox?.size.height ?? media.size.height;
    final safeBottom = media.padding.bottom;
    final safeTop = media.padding.top;

    // 기본은 버튼 왼쪽, alignRight 면 버튼 오른쪽에 맞춘다.
    double menuLeft = alignRight
        ? anchorInOverlay.dx + size.width - panelWidth
        : anchorInOverlay.dx;
    if (menuLeft + panelWidth > boundsW) {
      menuLeft = boundsW - panelWidth;
    }
    if (menuLeft < 0) menuLeft = 0;

    var maxPanelH = resolvePanelMaxHeight(
      context: context,
      itemCount: items.length,
      itemFontSizeBase: itemFontSizeBase,
      itemPadding: resolvedItemPadding,
      panelMaxHeight: panelMaxHeight,
      scrollWhenItemCountExceeds: scrollWhenItemCountExceeds,
      maxVisibleItemsWhenScrolling: maxVisibleItemsWhenScrolling,
    );

    final spaceBelow =
        boundsH - safeBottom - (anchorInOverlay.dy + size.height + menuGap);
    final spaceAbove = anchorInOverlay.dy - safeTop - menuGap;

    // 아래 공간이 부족하고 위 공간이 더 많으면 위로 열기
    bool openUpwards = false;
    // [preferBelow]면 항상 버튼 아래로 연다 (공간이 모자라면 목록을 줄인다).
    if (!preferBelow && spaceBelow < maxPanelH && spaceAbove > spaceBelow) {
      openUpwards = true;
      if (maxPanelH > spaceAbove) {
        maxPanelH = spaceAbove.clamp(healthDp(context, 100), double.infinity);
      }
    } else {
      if (spaceBelow > 0 && maxPanelH > spaceBelow) {
        maxPanelH = spaceBelow.clamp(healthDp(context, 100), double.infinity);
      }
    }

    final menuTop = openUpwards
        ? anchorInOverlay.dy - maxPanelH - menuGap
        : anchorInOverlay.dy + size.height + menuGap;

    void close() {
      closeMenu();
    }

    _sharedOverlayEntry = OverlayEntry(
      builder: (overlayContext) {
        if (!overlayContext.mounted) {
          return const SizedBox.shrink();
        }
        return Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: close,
                child: blurBackdrop
                    ? BackdropFilter(
                        filter: ImageFilter.blur(
                          sigmaX: blurSigma,
                          sigmaY: blurSigma,
                        ),
                        child: Container(
                          color:
                              Colors.white.withValues(alpha: backdropOpacity),
                        ),
                      )
                    : const ColoredBox(color: Colors.transparent),
              ),
            ),
            if (layerLink != null)
              CompositedTransformFollower(
                link: layerLink,
                showWhenUnlinked: false,
                targetAnchor:
                    openUpwards ? Alignment.topLeft : Alignment.bottomLeft,
                followerAnchor:
                    openUpwards ? Alignment.bottomLeft : Alignment.topLeft,
                child: Material(
                  color: Colors.white,
                  elevation: 4,
                  borderRadius: BorderRadius.circular(menuRadius),
                  clipBehavior: Clip.antiAlias,
                  child: SizedBox(
                    width: panelWidth,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: maxPanelH),
                      child: SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (int i = 0; i < items.length; i++)
                              _DropdownHoverItem(
                                label: items[i],
                                selected: selectedValue != null &&
                                    selectedValue.isNotEmpty &&
                                    items[i] == selectedValue,
                                showDivider: i != items.length - 1,
                                dividerWidth: dividerWidth,
                                itemPadding: resolvedItemPadding,
                                itemFontSize: itemFontSize,
                                itemFontFamily: itemFontFamily,
                                itemFontWeight: itemFontWeight,
                                itemTextAlign: itemTextAlign,
                                leading: leadingBuilder?.call(items[i]),
                                itemLeadingGap: itemLeadingGap,
                                wrapAtWords: wrapAtWords,
                                onTap: () {
                                  onSelected(items[i]);
                                  close();
                                },
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              )
            else
              Positioned(
                left: menuLeft,
                top: menuTop,
                width: panelWidth,
                child: Material(
                  color: Colors.white,
                  elevation: 4,
                  borderRadius: BorderRadius.circular(menuRadius),
                  clipBehavior: Clip.antiAlias,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: maxPanelH),
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (int i = 0; i < items.length; i++)
                            _DropdownHoverItem(
                              label: items[i],
                              selected: selectedValue != null &&
                                  selectedValue.isNotEmpty &&
                                  items[i] == selectedValue,
                              showDivider: i != items.length - 1,
                              dividerWidth: dividerWidth,
                              itemPadding: resolvedItemPadding,
                              itemFontSize: itemFontSize,
                              itemFontFamily: itemFontFamily,
                              itemFontWeight: itemFontWeight,
                              itemTextAlign: itemTextAlign,
                              leading: leadingBuilder?.call(items[i]),
                              itemLeadingGap: itemLeadingGap,
                              wrapAtWords: wrapAtWords,
                              onTap: () {
                                onSelected(items[i]);
                                close();
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );

    overlay.insert(_sharedOverlayEntry!);
  }

  /// 아래로 열 공간이 부족하면 조상 [Scrollable]을 스크롤해 여유를 만든다.
  static Future<void> ensureSpaceBelowForMenu({
    required BuildContext context,
    GlobalKey? anchorKey,
    BuildContext? anchorContext,
    required double neededHeight,
    double? gap,
  }) async {
    final ctx = anchorContext ?? anchorKey?.currentContext;
    if (ctx == null || !ctx.mounted) return;
    final box = ctx.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;

    final menuGap = gap ?? healthDp(context, 6);
    final media = MediaQuery.of(context);
    final screenH = media.size.height;
    final safeBottom = media.padding.bottom;
    final offset = box.localToGlobal(Offset.zero);
    final size = box.size;
    final spaceBelow =
        screenH - safeBottom - (offset.dy + size.height + menuGap);
    if (spaceBelow >= neededHeight) return;

    final scrollable = Scrollable.maybeOf(ctx);
    if (scrollable == null) return;
    final position = scrollable.position;
    if (!position.hasContentDimensions) return;

    final deficit = neededHeight - spaceBelow + healthDp(context, 12);
    final target = (position.pixels + deficit).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    );
    if ((target - position.pixels).abs() < 1) return;

    await position.animateTo(
      target,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
    );
    // 레이아웃 반영 대기
    await Future<void>.delayed(Duration.zero);
  }

  static void closeMenu() {
    final entry = _sharedOverlayEntry;
    if (entry == null) return;
    _sharedOverlayEntry = null;
    try {
      entry.remove();
    } catch (_) {
      // Hot reload 중 overlay가 이미 제거된 경우 무시
    }
  }

  const DropdownBtn({
    super.key,
    required this.items,
    required this.value,
    required this.onChanged,
    this.buttonHeight = 36,
    this.panelMaxHeight,
    this.emptyText = '선택',
    this.enabled = true,
    this.itemFontSizeBase = 14,
    this.itemTextAlign = TextAlign.center,
    this.leadingBuilder,
    this.itemLeadingGapBase = 8,
    this.itemPadding,
    this.emptyTextColor,
    this.valueTextColor,
    this.borderColor,
    this.backgroundColor,
    this.emptyFontWeight,
    this.valueFontWeight,
    this.dimWhenDisabled = true,
    this.wrapAtWords = false,
    this.preferBelow = false,
    this.scrollWhenItemCountExceeds,
    this.maxVisibleItemsWhenScrolling,
  });

  @override
  State<DropdownBtn> createState() => _DropdownBtnState();
}

class _DropdownBtnState extends State<DropdownBtn> {
  static const String _fontFamily = 'Gmarket Sans TTF';

  final GlobalKey _anchorKey = GlobalKey();

  bool get _open => DropdownBtn._sharedOverlayEntry != null;

  @override
  void dispose() {
    DropdownBtn.closeMenu();
    super.dispose();
  }

  void _closeAndRebuild() {
    DropdownBtn.closeMenu();
    if (mounted) setState(() {});
  }

  Future<void> _toggle() async {
    if (!widget.enabled || widget.items.isEmpty) return;
    if (_open) {
      _closeAndRebuild();
      return;
    }

    final itemPadding = widget.itemPadding ??
        EdgeInsets.symmetric(
          vertical: healthDp(context, 10),
          horizontal: healthDp(context, 8),
        );

    final neededHeight = DropdownBtn.resolvePanelMaxHeight(
      context: context,
      itemCount: widget.items.length,
      itemFontSizeBase: widget.itemFontSizeBase,
      itemPadding: itemPadding,
      panelMaxHeight: widget.panelMaxHeight,
      scrollWhenItemCountExceeds: widget.scrollWhenItemCountExceeds,
      maxVisibleItemsWhenScrolling: widget.maxVisibleItemsWhenScrolling,
    );

    await DropdownBtn.ensureSpaceBelowForMenu(
      context: context,
      anchorKey: _anchorKey,
      neededHeight: neededHeight,
    );
    if (!mounted) return;

    DropdownBtn.showMenu(
      context: context,
      anchorKey: _anchorKey,
      items: widget.items,
      selectedValue: widget.value,
      panelMaxHeight: widget.panelMaxHeight,
      itemFontSizeBase: widget.itemFontSizeBase,
      itemTextAlign: widget.itemTextAlign,
      leadingBuilder: widget.leadingBuilder,
      itemLeadingGapBase: widget.itemLeadingGapBase,
      itemPadding: itemPadding,
      scrollWhenItemCountExceeds: widget.scrollWhenItemCountExceeds,
      maxVisibleItemsWhenScrolling: widget.maxVisibleItemsWhenScrolling,
      wrapAtWords: widget.wrapAtWords,
      preferBelow: widget.preferBelow,
      onSelected: (item) {
        widget.onChanged(item);
        if (mounted) setState(() {});
      },
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final hasValue = widget.value.trim().isNotEmpty;
    final display = hasValue ? widget.value : widget.emptyText;
    final canOpen = widget.enabled && widget.items.isNotEmpty;
    final displayColor = !widget.enabled && widget.dimWhenDisabled
        ? const Color(0xFFBDBDBD)
        : (hasValue
            ? (widget.valueTextColor ?? const Color(0xFF1A1A1A))
            : (widget.emptyTextColor ?? const Color(0xFF898686)));
    final displayWeight = hasValue
        ? (widget.valueFontWeight ?? FontWeight.w500)
        : (widget.emptyFontWeight ?? FontWeight.w500);
    final leading = hasValue && widget.leadingBuilder != null
        ? widget.leadingBuilder!(widget.value)
        : null;

    final radius = healthDp(context, 10);
    final padH = healthDp(context, 10);
    final borderW = healthDp(context, 1);
    final borderColor = widget.borderColor ?? const Color(0xFFD2D2D2);
    final chevronSize = healthDp(context, 16);
    final itemFontSize = healthSp(context, widget.itemFontSizeBase);
    final itemLeadingGap = healthDp(context, widget.itemLeadingGapBase);

    return InkWell(
      borderRadius: BorderRadius.circular(radius),
      onTap: canOpen ? _toggle : null,
      child: Opacity(
        opacity: widget.enabled || !widget.dimWhenDisabled ? 1 : 0.55,
        child: Container(
          key: _anchorKey,
          alignment: Alignment.center,
          constraints: widget.wrapAtWords
              ? BoxConstraints(minHeight: widget.buttonHeight)
              : BoxConstraints.tightFor(height: widget.buttonHeight),
          padding: EdgeInsets.symmetric(
            horizontal: padH,
            vertical: widget.wrapAtWords ? healthDp(context, 8) : 0,
          ),
          decoration: ShapeDecoration(
            color: widget.backgroundColor ?? Colors.white,
            shape: RoundedRectangleBorder(
              side: BorderSide(width: borderW, color: borderColor),
              borderRadius: BorderRadius.circular(radius),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              if (leading != null) ...[
                leading,
                SizedBox(width: itemLeadingGap),
              ],
              Expanded(
                child: Text(
                  widget.wrapAtWords ? keepTextWordsTogether(display) : display,
                  overflow: TextOverflow.ellipsis,
                  maxLines: widget.wrapAtWords ? 4 : null,
                  softWrap: true,
                  textAlign: widget.itemTextAlign,
                  style: TextStyle(
                    color: displayColor,
                    fontSize: itemFontSize,
                    fontFamily: _fontFamily,
                    fontWeight: displayWeight,
                    height: widget.wrapAtWords ? 1.3 : 1.0,
                  ),
                ),
              ),
              Icon(
                _open
                    ? Icons.keyboard_arrow_up_rounded
                    : Icons.keyboard_arrow_down_rounded,
                size: chevronSize,
                color:
                    canOpen ? const Color(0xFF898686) : const Color(0xFFBDBDBD),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DropdownHoverItem extends StatefulWidget {
  const _DropdownHoverItem({
    required this.label,
    this.selected = false,
    required this.showDivider,
    required this.dividerWidth,
    required this.itemPadding,
    required this.itemFontSize,
    required this.itemFontFamily,
    required this.itemFontWeight,
    required this.itemTextAlign,
    required this.onTap,
    this.leading,
    this.itemLeadingGap = 0,
    this.wrapAtWords = false,
  });

  final String label;
  final bool selected;
  final bool showDivider;
  final double dividerWidth;
  final EdgeInsetsGeometry itemPadding;
  final double itemFontSize;
  final String itemFontFamily;
  final FontWeight itemFontWeight;
  final TextAlign itemTextAlign;
  final VoidCallback onTap;
  final Widget? leading;
  final double itemLeadingGap;
  final bool wrapAtWords;

  @override
  State<_DropdownHoverItem> createState() => _DropdownHoverItemState();
}

class _DropdownHoverItemState extends State<_DropdownHoverItem> {
  bool _hovered = false;

  void _setHovered(bool value) {
    if (_hovered == value) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _hovered == value) return;
      setState(() => _hovered = value);
    });
  }

  @override
  Widget build(BuildContext context) {
    final highlighted = _hovered || widget.selected;
    return MouseRegion(
      onEnter: (_) => _setHovered(true),
      onExit: (_) => _setHovered(false),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: widget.onTap,
          splashColor: Colors.transparent,
          highlightColor: Colors.transparent,
          hoverColor: Colors.transparent,
          overlayColor: const WidgetStatePropertyAll(Colors.transparent),
          child: Container(
            width: double.infinity,
            padding: widget.itemPadding,
            decoration: highlighted
                ? const ShapeDecoration(
                    color: Color(0x19FF5A8D),
                    shape: RoundedRectangleBorder(
                      side: BorderSide(
                        width: 0.30,
                        color: Color(0x7FD2D2D2),
                      ),
                    ),
                  )
                : BoxDecoration(
                    color: Colors.white,
                    border: Border(
                      bottom: BorderSide(
                        width: widget.showDivider ? widget.dividerWidth : 0,
                        color: const Color(0x7FD2D2D2),
                      ),
                    ),
                  ),
            child: Row(
              mainAxisAlignment: widget.itemTextAlign == TextAlign.center
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                if (widget.leading != null) ...[
                  widget.leading!,
                  SizedBox(width: widget.itemLeadingGap),
                ],
                Flexible(
                  child: Text(
                    widget.wrapAtWords
                        ? keepTextWordsTogether(widget.label)
                        : widget.label,
                    textAlign: widget.itemTextAlign,
                    softWrap: true,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: const Color(0xFF1A1A1A),
                      fontSize: widget.itemFontSize,
                      fontFamily: widget.itemFontFamily,
                      fontWeight: widget.itemFontWeight,
                      height: 1.2,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
