import 'package:flutter/material.dart';

import '../../health/health_common/health_responsive_scale.dart';
import 'app_clickable.dart';

class ArticleAdjacentItem {
  final String title;
  final VoidCallback onTap;

  const ArticleAdjacentItem({
    required this.title,
    required this.onTap,
  });
}

/// 이벤트 상세와 같은 이전글/다음글 행. 공지·이벤트·건강콘텐츠 공통.
/// Figma 시안: 각 행은 높이 44의 라운디드 박스. 첫 행에만 테두리가 있다.
class ArticleAdjacentNav extends StatelessWidget {
  static const Color _kBorder = Color(0xFFEEECE9);
  static const Color _kLabel = Color(0xFF57524D);
  static const Color _kTitle = Color(0xFF292725);
  static const String _font = 'Gmarket Sans TTF';

  final ArticleAdjacentItem? previous;
  final ArticleAdjacentItem? next;
  final double labelFontBase;
  final double labelTitleGapBase;

  const ArticleAdjacentNav({
    super.key,
    this.previous,
    this.next,
    this.labelFontBase = 14,
    this.labelTitleGapBase = 12,
  });

  bool get hasItems => previous != null || next != null;

  static const double _rowHeight = 44;

  @override
  Widget build(BuildContext context) {
    if (!hasItems) return const SizedBox.shrink();

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (previous != null)
          _buildRow(
            context,
            label: '이전글',
            item: previous!,
            showBorder: true,
          ),
        if (next != null)
          _buildRow(
            context,
            label: '다음글',
            item: next!,
            showBorder: false,
          ),
      ],
    );
  }

  Widget _buildRow(
    BuildContext context, {
    required String label,
    required ArticleAdjacentItem item,
    required bool showBorder,
  }) {
    return AppClickable(
      onTap: item.onTap,
      child: Container(
        height: _rowHeight,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        decoration: ShapeDecoration(
          shape: RoundedRectangleBorder(
            side: showBorder
                ? const BorderSide(width: 1, color: _kBorder)
                : BorderSide.none,
            borderRadius: BorderRadius.circular(8),
          ),
        ),
        child: Row(
          children: [
            Text(
              label,
              style: TextStyle(
                color: _kLabel,
                fontSize: healthSp(context, labelFontBase),
                fontFamily: _font,
                fontWeight: FontWeight.w400,
                height: 1.43,
              ),
            ),
            SizedBox(width: healthDp(context, labelTitleGapBase)),
            Expanded(
              child: Text(
                item.title,
                style: TextStyle(
                  color: _kTitle,
                  fontSize: healthSp(context, labelFontBase),
                  fontFamily: _font,
                  fontWeight: FontWeight.w500,
                  height: 1.43,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
