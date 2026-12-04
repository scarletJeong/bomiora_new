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
/// 좌우 테두리 없이, 각 항목 위에 가로선만 둔다.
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

    return Padding(
      padding: EdgeInsets.symmetric(vertical: healthDp(context, 10)),
      child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          width: double.infinity,
          height: 1,
          color: _kBorder,
        ),
        if (previous != null)
          _buildRow(
            context,
            label: '이전글',
            item: previous!,
          ),
        if (previous != null && next != null)
          Container(
            width: double.infinity,
            height: 1,
            color: _kBorder,
          ),
        if (next != null)
          _buildRow(
            context,
            label: '다음글',
            item: next!,
          ),
      ],
      ),
    );
  }

  Widget _buildRow(
    BuildContext context, {
    required String label,
    required ArticleAdjacentItem item,
  }) {
    return AppClickable(
      onTap: item.onTap,
      child: Container(
        height: _rowHeight,
        padding: EdgeInsets.symmetric(horizontal: healthDp(context, 6)),
        alignment: Alignment.centerLeft,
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
