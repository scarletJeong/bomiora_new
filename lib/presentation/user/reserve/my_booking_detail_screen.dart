import 'package:flutter/material.dart';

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

  @override
  Widget build(BuildContext context) {
    final item = _item;
    return MobileAppLayoutWrapper(
      appBar: const HealthAppBar(title: '예약 상세'),
      child: _loading
          ? const Center(child: CircularProgressIndicator(color: kReservePink))
          : _error != null
              ? CenteredEmptyState(message: _error!)
              : ListView(
                  padding: EdgeInsets.all(healthDp(context, 16)),
                  children: [
                    Text(
                      item!.statusLabel,
                      style: TextStyle(
                        color: kReservePink,
                        fontWeight: FontWeight.w700,
                        fontSize: healthSp(context, 13),
                      ),
                    ),
                    SizedBox(height: healthDp(context, 6)),
                    Text(
                      item.statusTitle,
                      style: TextStyle(
                        fontSize: healthSp(context, 20),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: healthDp(context, 6)),
                    Text(item.statusDesc),
                    SizedBox(height: healthDp(context, 18)),
                    _row('병원', item.hospitalName),
                    _row('주소', item.hospitalAddress),
                    _row('담당', item.doctorName),
                    _row(
                      '희망 일정',
                      item.scheduleDot.isEmpty
                          ? item.scheduleLabel
                          : item.scheduleDot,
                    ),
                    _row('진료 항목', item.consultTitle),
                    _row('신청자', item.applicant),
                    _row('연락처', item.phone),
                    if (item.tmAreaLabel.isNotEmpty)
                      _row('거주 지역', item.tmAreaLabel),
                    if (item.tmSpecialLabel.isNotEmpty)
                      _row('해당 사항', item.tmSpecialLabel),
                    if (item.cancelReason.isNotEmpty)
                      _row('취소 사유', item.cancelReason),
                    if (item.canCancel) ...[
                      SizedBox(height: healthDp(context, 20)),
                      OutlinedButton(
                        onPressed: () async {
                          await Navigator.pushNamed(
                            context,
                            '/my-bookings/${item.id}/cancel',
                          );
                          if (mounted) _load();
                        },
                        child: const Text('예약 취소'),
                      ),
                    ],
                  ],
                ),
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: EdgeInsets.only(bottom: healthDp(context, 10)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: healthDp(context, 84),
            child: Text(label, style: const TextStyle(color: kReserveMuted)),
          ),
          Expanded(child: Text(value.isEmpty ? '-' : value)),
        ],
      ),
    );
  }
}
