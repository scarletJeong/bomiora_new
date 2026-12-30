import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../data/models/reserve/reserve_models.dart';
import '../../../data/services/reserve_service.dart';
import '../../common/widgets/centered_empty_state.dart';
import '../../common/widgets/mobile_layout_wrapper.dart';
import '../../health/health_common/health_responsive_scale.dart';
import '../../health/health_common/widgets/health_app_bar.dart';
import '../../reserve/reserve_common.dart';

class MyBookingDetailScreen extends StatefulWidget {
  const MyBookingDetailScreen({super.key, required this.bookingId});

  final int bookingId;

  @override
  State<MyBookingDetailScreen> createState() => _MyBookingDetailScreenState();
}

class _MyBookingDetailScreenState extends State<MyBookingDetailScreen> {
  static const Color _pink = Color(0xFFFF5A8D);
  static const Color _border = Color(0xFFD2D2D2);
  static const Color _textMain = Color(0xFF1A1A1A);
  static const Color _textMuted = Color(0xFF898686);

  ReserveBooking? _item;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    if (!await reserveEnsureLogin(context)) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '로그인이 필요합니다.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final item = await ReserveService.bookingDetail(widget.bookingId);
      if (!mounted) return;
      setState(() {
        _item = item;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  TextStyle _text({
    required double size,
    required Color color,
    FontWeight weight = FontWeight.w500,
    double? height,
  }) {
    return TextStyle(
      fontFamily: 'Gmarket Sans TTF',
      fontSize: healthSp(context, size),
      color: color,
      fontWeight: weight,
      height: height,
    );
  }

  int _progressStep(ReserveBooking item) {
    switch (item.statusKey) {
      case 'confirmed':
        return 2;
      case 'completed':
        return 3;
      default:
        return 1;
    }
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
          title: '예약 상세',
          leadingIconSize: healthDp(context, 24),
        ),
        child: _loading
            ? const Center(child: CircularProgressIndicator(color: _pink))
            : _error != null
                ? CenteredEmptyState(message: _error!)
                : _content(_item!),
      ),
    );
  }

  Widget _content(ReserveBooking item) {
    return ListView(
      padding: EdgeInsets.fromLTRB(
        healthDp(context, 20),
        healthDp(context, 10),
        healthDp(context, 20),
        healthDp(context, 24),
      ),
      children: [
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _statusBadge(item),
              SizedBox(height: healthDp(context, 10)),
              Text(
                item.statusTitle,
                style: _text(
                  size: 16,
                  color: _textMain,
                  weight: FontWeight.w700,
                ),
              ),
              if (item.statusDesc.isNotEmpty) ...[
                SizedBox(height: healthDp(context, 6)),
                Text(
                  item.statusDesc,
                  style: _text(size: 13, color: _textMuted, height: 1.4),
                ),
              ],
              if (!item.isCancelledGroup) ...[
                SizedBox(height: healthDp(context, 16)),
                _progress(item),
              ],
              if (item.isCancelledGroup) ...[
                SizedBox(height: healthDp(context, 12)),
                _metaRow(
                  '취소 사유',
                  item.cancelReason.isEmpty ? '-' : item.cancelReason,
                ),
              ],
            ],
          ),
        ),
        SizedBox(height: healthDp(context, 10)),
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '예약 정보',
                style: _text(
                  size: 15,
                  color: _textMain,
                  weight: FontWeight.w700,
                ),
              ),
              SizedBox(height: healthDp(context, 12)),
              _metaRow('병원명', item.hospitalName),
              _metaRow('주소', item.hospitalAddress),
              _metaRow('담당', item.doctorName),
              _metaRow(
                '희망 일정',
                item.scheduleDot.isEmpty
                    ? item.scheduleLabel
                    : item.scheduleDot,
              ),
              _metaRow('희망 진료', item.consultTitle),
            ],
          ),
        ),
        SizedBox(height: healthDp(context, 10)),
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '신청자 정보',
                style: _text(
                  size: 15,
                  color: _textMain,
                  weight: FontWeight.w700,
                ),
              ),
              SizedBox(height: healthDp(context, 12)),
              _metaRow('이름', item.applicant),
              _metaRow('휴대전화', item.phone),
              _metaRow('거주 지역', item.tmAreaLabel),
              _metaRow('자격 확인', item.tmSpecialLabel),
            ],
          ),
        ),
        SizedBox(height: healthDp(context, 16)),
        if (item.hospitalPhone.isNotEmpty)
          SizedBox(
            width: double.infinity,
            height: healthDp(context, 48),
            child: OutlinedButton(
              onPressed: () =>
                  launchUrl(Uri.parse('tel:${item.hospitalPhone}')),
              style: OutlinedButton.styleFrom(
                foregroundColor: _textMain,
                side: const BorderSide(color: _border),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(healthDp(context, 10)),
                ),
              ),
              child: Text(
                '병원에 전화 문의',
                style: _text(
                  size: 14,
                  color: _textMain,
                  weight: FontWeight.w700,
                ),
              ),
            ),
          ),
        if (item.canCancel) ...[
          SizedBox(height: healthDp(context, 8)),
          reservePrimaryButton(
            context: context,
            label: '예약 취소',
            onPressed: () async {
              await Navigator.pushNamed(
                context,
                '/my-bookings/${item.id}/cancel',
              );
              if (mounted) _load();
            },
          ),
        ],
      ],
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(healthDp(context, 15)),
      decoration: ShapeDecoration(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          side: BorderSide(width: healthDp(context, 1), color: _border),
          borderRadius: BorderRadius.circular(healthDp(context, 7)),
        ),
      ),
      child: child,
    );
  }

  Widget _progress(ReserveBooking item) {
    const labels = ['신청 완료', '일정 확정', '상담 완료'];
    final step = _progressStep(item);
    return Row(
      children: [
        for (var i = 0; i < labels.length; i++) ...[
          if (i > 0)
            Expanded(
              child: Container(
                height: healthDp(context, 1),
                color: i < step ? _pink : _border,
              ),
            ),
          Column(
            children: [
              Container(
                width: healthDp(context, 22),
                height: healthDp(context, 22),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: i < step ? _pink : Colors.white,
                  shape: BoxShape.circle,
                  border: Border.all(color: i < step ? _pink : _border),
                ),
                child: Text(
                  '${i + 1}',
                  style: _text(
                    size: 11,
                    color: i < step ? Colors.white : _textMuted,
                    weight: FontWeight.w700,
                  ),
                ),
              ),
              SizedBox(height: healthDp(context, 4)),
              Text(
                labels[i],
                style: _text(
                  size: 10,
                  color: i < step ? _pink : _textMuted,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _statusBadge(ReserveBooking item) {
    final colors = switch (item.statusKey) {
      'confirmed' => (const Color(0xFFEFF6FF), const Color(0xFF193CB8)),
      'completed' => (const Color(0xFFECFDF5), const Color(0xFF006045)),
      'cancelled' || 'noshow' => (
          const Color(0xFFFEF2F2),
          const Color(0xFFC10007)
        ),
      _ => (const Color(0xFFFFF3E9), const Color(0xFFA64A14)),
    };
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: healthDp(context, 8),
        vertical: healthDp(context, 4),
      ),
      decoration: BoxDecoration(
        color: colors.$1,
        borderRadius: BorderRadius.circular(healthDp(context, 6)),
      ),
      child: Text(
        item.statusLabel,
        style: _text(size: 11, color: colors.$2, weight: FontWeight.w700),
      ),
    );
  }

  Widget _metaRow(String label, String value) {
    return Padding(
      padding: EdgeInsets.only(bottom: healthDp(context, 8)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: healthDp(context, 72),
            child: Text(label, style: _text(size: 13, color: _textMuted)),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '-' : value,
              style: _text(size: 13, color: _textMain),
            ),
          ),
        ],
      ),
    );
  }
}
