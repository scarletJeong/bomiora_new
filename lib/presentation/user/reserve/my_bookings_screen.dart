import 'package:flutter/material.dart';

import '../../../data/models/reserve/reserve_models.dart';
import '../../../data/services/reserve_service.dart';
import '../../common/widgets/centered_empty_state.dart';
import '../../common/widgets/mobile_layout_wrapper.dart';
import '../../health/health_common/health_responsive_scale.dart';
import '../../health/health_common/widgets/health_app_bar.dart';
import '../../reserve/reserve_common.dart';

class MyBookingsScreen extends StatefulWidget {
  const MyBookingsScreen({super.key});

  @override
  State<MyBookingsScreen> createState() => _MyBookingsScreenState();
}

class _MyBookingsScreenState extends State<MyBookingsScreen> {
  static const _tabs = {
    'all': '전체',
    'requested': '예약 대기',
    'confirmed': '예약 확정',
    'completed': '상담 완료',
    'cancelled': '취소',
  };

  List<ReserveBooking> _items = [];
  String _filter = 'all';
  bool _loading = true;
  bool _needsLogin = false;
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
        _needsLogin = true;
      });
      return;
    }
    if (mounted) setState(() => _needsLogin = false);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await ReserveService.bookings();
      if (!mounted) return;
      setState(() {
        _items = items;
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

  List<ReserveBooking> get _visible {
    if (_filter == 'all') return _items;
    if (_filter == 'cancelled') {
      return _items.where((item) => item.isCancelledGroup).toList();
    }
    return _items.where((item) => item.statusKey == _filter).toList();
  }

  @override
  Widget build(BuildContext context) {
    return MobileAppLayoutWrapper(
      appBar: const HealthAppBar(title: '내 예약'),
      child: Column(
        children: [
          SizedBox(
            height: healthDp(context, 48),
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.symmetric(horizontal: healthDp(context, 12)),
              children: _tabs.entries
                  .map(
                    (entry) => Padding(
                      padding: EdgeInsets.only(right: healthDp(context, 8)),
                      child: ChoiceChip(
                        label: Text(entry.value),
                        selected: _filter == entry.key,
                        onSelected: (_) => setState(() => _filter = entry.key),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Center(
          child: CircularProgressIndicator(color: kReservePink));
    }
    if (_needsLogin) {
      return CenteredEmptyState(
        message: '로그인이 필요합니다.',
        trailing: [
          TextButton(onPressed: _load, child: const Text('로그인')),
        ],
      );
    }
    if (_error != null) {
      return CenteredEmptyState(
        message: _error!,
        trailing: [
          TextButton(onPressed: _load, child: const Text('다시 시도')),
        ],
      );
    }
    final items = _visible;
    if (items.isEmpty) {
      return const CenteredEmptyState(message: '예약 내역이 없습니다.');
    }
    return ListView.separated(
      padding: EdgeInsets.all(healthDp(context, 16)),
      itemCount: items.length,
      separatorBuilder: (_, __) => SizedBox(height: healthDp(context, 10)),
      itemBuilder: (context, index) {
        final item = items[index];
        return InkWell(
          onTap: () async {
            await Navigator.pushNamed(context, '/my-bookings/${item.id}');
            if (mounted) _load();
          },
          child: Container(
            padding: EdgeInsets.all(healthDp(context, 14)),
            decoration: BoxDecoration(
              border: Border.all(color: kReserveLine),
              borderRadius: BorderRadius.circular(healthDp(context, 12)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.statusLabel,
                  style: TextStyle(
                    color: kReservePink,
                    fontSize: healthSp(context, 12),
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: healthDp(context, 4)),
                Text(
                  item.hospitalName,
                  style: TextStyle(
                    fontSize: healthSp(context, 15),
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(item.scheduleDot.isEmpty
                    ? item.scheduleLabel
                    : item.scheduleDot),
                Text(
                  item.consultTitle,
                  style: TextStyle(
                    fontSize: healthSp(context, 12),
                    color: kReserveMuted,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
