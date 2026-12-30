import 'package:flutter/material.dart';

import '../../../data/services/reserve_service.dart';
import '../../common/widgets/mobile_layout_wrapper.dart';
import '../../health/health_common/health_responsive_scale.dart';
import '../../health/health_common/widgets/health_app_bar.dart';
import '../../reserve/reserve_common.dart';

class MyBookingCancelScreen extends StatefulWidget {
  const MyBookingCancelScreen({super.key, required this.bookingId});

  final int bookingId;

  @override
  State<MyBookingCancelScreen> createState() => _MyBookingCancelScreenState();
}

class _MyBookingCancelScreenState extends State<MyBookingCancelScreen> {
  static const Color _pink = Color(0xFFFF5A8D);
  static const Color _border = Color(0xFFD2D2D2);
  static const Color _textMain = Color(0xFF1A1A1A);
  static const Color _textMuted = Color(0xFF898686);

  static const _reasons = {
    'personal': '개인 사정으로 상담이 어려워졌어요.',
    'change_consult': '다른 진료·상담 항목으로 변경하고 싶어요.',
    'schedule': '일정이 맞지 않아요.',
    'no_call': '예정된 시간에 진료 전화가 오지 않았어요.',
    'improved': '증상이 나아져 조금 더 고민해 볼게요.',
    'custom': '직접 입력',
  };

  String _reason = '';
  final _custom = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_reason.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('취소 사유를 선택해 주세요.')),
      );
      return;
    }
    final text = _reason == 'custom' ? _custom.text.trim() : _reasons[_reason]!;
    if (text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('취소 사유를 입력해 주세요.')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await ReserveService.cancelBooking(widget.bookingId, text);
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString())),
      );
    }
  }

  TextStyle _text({
    required double size,
    required Color color,
    FontWeight weight = FontWeight.w500,
  }) {
    return TextStyle(
      fontFamily: 'Gmarket Sans TTF',
      fontSize: healthSp(context, size),
      color: color,
      fontWeight: weight,
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTextStyle.merge(
      style: const TextStyle(
        fontFamily: 'Gmarket Sans TTF',
        color: _textMain,
      ),
      child: MobileAppLayoutWrapper(
        backgroundColor: Colors.white,
        appBar: HealthAppBar(
          title: '예약 취소',
          leadingIconSize: healthDp(context, 24),
        ),
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            healthDp(context, 20),
            healthDp(context, 16),
            healthDp(context, 20),
            healthDp(context, 24),
          ),
          children: [
            Text(
              '예약을 취소하는 이유를 선택해 주세요.',
              style: _text(
                size: 16,
                color: _textMain,
                weight: FontWeight.w700,
              ),
            ),
            SizedBox(height: healthDp(context, 12)),
            Container(
              decoration: ShapeDecoration(
                color: Colors.white,
                shape: RoundedRectangleBorder(
                  side: BorderSide(width: healthDp(context, 1), color: _border),
                  borderRadius: BorderRadius.circular(healthDp(context, 7)),
                ),
              ),
              child: Column(
                children: _reasons.entries
                    .map(
                      (entry) => RadioListTile<String>(
                        value: entry.key,
                        groupValue: _reason,
                        activeColor: _pink,
                        title: Text(
                          entry.value,
                          style: _text(size: 13, color: _textMain),
                        ),
                        onChanged: (value) =>
                            setState(() => _reason = value ?? ''),
                      ),
                    )
                    .toList(),
              ),
            ),
            if (_reason == 'custom') ...[
              SizedBox(height: healthDp(context, 12)),
              TextField(
                controller: _custom,
                maxLines: 3,
                style: _text(size: 13, color: _textMain),
                decoration: InputDecoration(
                  hintText: '취소 사유를 입력해 주세요',
                  hintStyle: _text(size: 13, color: _textMuted),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(healthDp(context, 7)),
                    borderSide: const BorderSide(color: _border),
                  ),
                ),
              ),
            ],
            SizedBox(height: healthDp(context, 20)),
            reservePrimaryButton(
              context: context,
              label: '예약 취소하기',
              onPressed: _saving ? null : _submit,
            ),
          ],
        ),
      ),
    );
  }
}
