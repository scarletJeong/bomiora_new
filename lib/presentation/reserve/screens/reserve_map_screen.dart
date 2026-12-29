import 'package:flutter/material.dart';

import 'reserve_list_screen.dart';

/// 예전 지도검색 경로. 병원예약 화면의 지도 보기로 연다.
class ReserveMapScreen extends StatelessWidget {
  const ReserveMapScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const ReserveListScreen(initialMap: true);
  }
}
