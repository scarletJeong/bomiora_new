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
  static const _tabs = [
    ('all', '전체'),
    ('requested', '예약 대기'),
    ('confirmed', '예약 확정'),
    ('completed', '상담 완료'),
    ('cancelled', '취소'),
  ];

  static const Color _pink = Color(0xFFFF5A8D);
  static const Color _border = Color(0xFFD2D2D2);
  static const Color _textMain = Color(0xFF1A1A1A);
  static const Color _textMuted = Color(0xFF898686);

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

  List<ReserveBooking> _forTab(String key) {
    if (key == 'all') return _items;
    if (key == 'cancelled') {
      return _items.where((item) => item.isCancelledGroup).toList();
    }
    return _items.where((item) => item.statusKey == key).toList();
  }

  List<ReserveBooking> get _visible => _forTab(_filter);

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
          title: '내 예약',
          leadingIconSize: healthDp(context, 24),
        ),
        child: ColoredBox(
          color: Colors.white,
          child: _needsLogin
              ? CenteredEmptyState(
                  message: '로그인 후 이용 가능합니다.',
                  trailing: [
                    TextButton(onPressed: _load, child: const Text('로그인')),
                  ],
                )
              : Padding(
                  padding: EdgeInsets.fromLTRB(
                    healthDp(context, 20),
                    healthDp(context, 10),
                    healthDp(context, 20),
                    0,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildTabs(),
                      SizedBox(height: healthDp(context, 10)),
                      Expanded(child: _body()),
                    ],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildTabs() {
    return SizedBox(
      height: healthDp(context, 36),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _tabs.length,
        separatorBuilder: (_, __) => SizedBox(width: healthDp(context, 16)),
        itemBuilder: (context, index) {
          final tab = _tabs[index];
          final selected = _filter == tab.$1;
          final count = _loading ? null : _forTab(tab.$1).length;
          return GestureDetector(
            onTap: () => setState(() => _filter = tab.$1),
            behavior: HitTestBehavior.opaque,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(
                  count == null ? tab.$2 : '${tab.$2} $count',
                  style: _text(
                    size: 14,
                    color: selected ? _pink : _textMuted,
                    weight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
                SizedBox(height: healthDp(context, 4)),
                Container(
                  height: healthDp(context, 1),
                  width: healthDp(context, 56),
                  color: selected ? _pink : _border,
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(color: _pink));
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
    return RefreshIndicator(
      color: _pink,
      onRefresh: _load,
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.only(bottom: healthDp(context, 24)),
        itemCount: items.length,
        separatorBuilder: (_, __) => SizedBox(height: healthDp(context, 10)),
        itemBuilder: (context, index) => _bookingCard(items[index]),
      ),
    );
  }

  Widget _bookingCard(ReserveBooking item) {
    return InkWell(
      onTap: () async {
        await Navigator.pushNamed(context, '/my-bookings/${item.id}');
        if (mounted) _load();
      },
      borderRadius: BorderRadius.circular(healthDp(context, 7)),
      child: Container(
        width: double.infinity,
        padding: EdgeInsets.all(healthDp(context, 15)),
        decoration: ShapeDecoration(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            side: BorderSide(width: healthDp(context, 1), color: _border),
            borderRadius: BorderRadius.circular(healthDp(context, 7)),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                _statusBadge(item),
                const Spacer(),
                Text(
                  '예약 상세보기',
                  style: _text(size: 12, color: _textMuted),
                ),
                Icon(
                  Icons.chevron_right,
                  size: healthDp(context, 16),
                  color: _textMuted,
                ),
              ],
            ),
            SizedBox(height: healthDp(context, 10)),
            Text(
              item.statusTitle.isEmpty ? item.hospitalName : item.statusTitle,
              style: _text(
                size: 15,
                color: _textMain,
                weight: FontWeight.w700,
              ),
            ),
            SizedBox(height: healthDp(context, 10)),
            _metaRow('병원명', item.hospitalName),
            _metaRow(
              '희망 일정',
              item.scheduleDot.isEmpty ? item.scheduleLabel : item.scheduleDot,
            ),
            _metaRow('희망 진료', item.consultTitle),
            if (item.isCancelledGroup && item.cancelReason.isNotEmpty)
              _metaRow('취소 사유', item.cancelReason),
          ],
        ),
      ),
    );
  }

  Widget _statusBadge(ReserveBooking item) {
    final colors = _statusColors(item.statusKey);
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
        style: _text(
          size: 11,
          color: colors.$2,
          weight: FontWeight.w700,
        ),
      ),
    );
  }

  (Color, Color) _statusColors(String key) {
    switch (key) {
      case 'confirmed':
        return (const Color(0xFFEFF6FF), const Color(0xFF193CB8));
      case 'completed':
        return (const Color(0xFFECFDF5), const Color(0xFF006045));
      case 'cancelled':
      case 'noshow':
        return (const Color(0xFFFEF2F2), const Color(0xFFC10007));
      default:
        return (const Color(0xFFFFF3E9), const Color(0xFFA64A14));
    }
  }

  Widget _metaRow(String label, String value) {
    return Padding(
      padding: EdgeInsets.only(bottom: healthDp(context, 4)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: healthDp(context, 68),
            child: Text(label, style: _text(size: 12, color: _textMuted)),
          ),
          Expanded(
            child: Text(
              value.isEmpty ? '-' : value,
              style: _text(size: 12, color: _textMain),
            ),
          ),
        ],
      ),
    );
  }
}
