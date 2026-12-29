import 'package:flutter/material.dart';

import '../../data/services/auth_service.dart';
import '../health/health_common/health_responsive_scale.dart';

const Color kReservePink = Color(0xFFFF5A8D);
const Color kReserveText = Color(0xFF1A1A1A);
const Color kReserveMuted = Color(0xFF7A7A7A);
const Color kReserveLine = Color(0xFFF0F0F0);

const Map<String, String> kReserveDayLabels = {
  'mon': '월',
  'tue': '화',
  'wed': '수',
  'thu': '목',
  'fri': '금',
  'sat': '토',
  'sun': '일',
  'holiday': '공휴일',
};

Future<bool> reserveEnsureLogin(BuildContext context) async {
  final restored = AuthService.currentUser ?? await AuthService.getUser();
  if ((restored?.id ?? '').trim().isNotEmpty) return true;
  if (!context.mounted) return false;
  await Navigator.pushNamed(context, '/login');
  final after = AuthService.currentUser ?? await AuthService.getUser();
  return (after?.id ?? '').trim().isNotEmpty;
}

String reserveHoursLine(Map<String, dynamic> hours, String key) {
  final slot = hours[key];
  if (slot is! Map) return '휴진';
  final open = '${slot['open'] ?? ''}'.trim();
  final close = '${slot['close'] ?? ''}'.trim();
  if (open.isEmpty || close.isEmpty) return '휴진';
  return '$open – $close';
}

Widget reservePrimaryButton({
  required BuildContext context,
  required String label,
  required VoidCallback? onPressed,
}) {
  return SizedBox(
    width: double.infinity,
    height: healthDp(context, 48),
    child: ElevatedButton(
      onPressed: onPressed,
      style: ElevatedButton.styleFrom(
        backgroundColor: kReservePink,
        foregroundColor: Colors.white,
        disabledBackgroundColor: const Color(0xFFFFC1D4),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(healthDp(context, 10)),
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: healthSp(context, 15),
          fontWeight: FontWeight.w700,
        ),
      ),
    ),
  );
}
