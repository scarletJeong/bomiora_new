import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../../core/constants/app_assets.dart';
import '../../../../data/services/auth_service.dart';
import '../../../../data/services/delivery_service.dart';
import '../../../../data/services/coupon_service.dart';
import '../../../../data/services/point_service.dart';
import '../../../../data/services/reserve_service.dart';
import '../../../../data/models/user/user_model.dart';
import 'profile_settings_screen.dart';
import 'address_list_screen.dart';
import '../../../shopping/wish/screens/wish_list_screen.dart';
import 'refund_account_screen.dart';
import '../widgets/my_page_common.dart';
import '../../../health/health_common/health_responsive_scale.dart';
import '../../../common/widgets/app_toast_overlay.dart';
import '../../../common/widgets/confirm_dialog.dart';

class MyPageScreen extends StatefulWidget {
  const MyPageScreen({super.key});

  @override
  State<MyPageScreen> createState() => _MyPageScreenState();
}

class _MyPageScreenState extends State<MyPageScreen> {
  UserModel? _currentUser;
  bool _orderLoading = false;
  bool _bookingLoading = false;
  bool _couponLoading = false;
  bool _pointLoading = false;
  bool _orderFailed = false;
  bool _bookingFailed = false;
  bool _couponFailed = false;
  bool _pointFailed = false;
  int _orderCount = 0;
  int _bookingCount = 0;
  int _couponCount = 0;
  int _pointBalance = 0;

  void _clearStatFailures() {
    _orderLoading = false;
    _bookingLoading = false;
    _couponLoading = false;
    _pointLoading = false;
    _orderFailed = false;
    _bookingFailed = false;
    _couponFailed = false;
    _pointFailed = false;
  }

  Future<void> _loadMyPageStats() async {
    await Future.wait([
      _loadOrderCount(),
      _loadBookingCount(),
      _loadCouponCount(),
      _loadPointBalance(),
    ]);
  }

  Future<void> _loadOrderCount() async {
    final u = _currentUser;
    if (u == null) return;
    setState(() => _orderLoading = true);
    try {
      final result = await OrderService.getOrderStatusCounts(u.id);
      if (!mounted || _currentUser?.id != u.id) return;
      final ok = result['success'] == true;
      setState(() {
        if (ok) {
          _orderCount = OrderService.countOpenOrderHistory(result);
          _orderFailed = false;
        } else {
          _orderFailed = true;
        }
        _orderLoading = false;
      });
    } catch (_) {
      if (!mounted || _currentUser?.id != u.id) return;
      setState(() {
        _orderFailed = true;
        _orderLoading = false;
      });
    }
  }

  Future<void> _loadBookingCount() async {
    final u = _currentUser;
    if (u == null) return;
    setState(() => _bookingLoading = true);
    try {
      final count = await ReserveService.bookingCount();
      if (!mounted || _currentUser?.id != u.id) return;
      setState(() {
        _bookingCount = count;
        _bookingFailed = false;
        _bookingLoading = false;
      });
    } catch (_) {
      if (!mounted || _currentUser?.id != u.id) return;
      setState(() {
        _bookingFailed = true;
        _bookingLoading = false;
      });
    }
  }

  Future<void> _loadCouponCount() async {
    final u = _currentUser;
    if (u == null) return;
    setState(() => _couponLoading = true);
    try {
      final count = await CouponService.getAvailableCouponCount(
        u.id,
        surfaceFailure: true,
      );
      if (!mounted || _currentUser?.id != u.id) return;
      setState(() {
        if (count == null) {
          _couponFailed = true;
        } else {
          _couponCount = count;
          _couponFailed = false;
        }
        _couponLoading = false;
      });
    } catch (_) {
      if (!mounted || _currentUser?.id != u.id) return;
      setState(() {
        _couponFailed = true;
        _couponLoading = false;
      });
    }
  }

  Future<void> _loadPointBalance() async {
    final u = _currentUser;
    if (u == null) return;
    setState(() => _pointLoading = true);
    try {
      final point = await PointService.getUserPoint(u.id);
      if (!mounted || _currentUser?.id != u.id) return;
      setState(() {
        if (point == null) {
          _pointFailed = true;
        } else {
          _pointBalance = point;
          _pointFailed = false;
        }
        _pointLoading = false;
      });
    } catch (_) {
      if (!mounted || _currentUser?.id != u.id) return;
      setState(() {
        _pointFailed = true;
        _pointLoading = false;
      });
    }
  }

  Future<void> _handleLogout() async {
    final confirmed = await ConfirmDialog.show(
      context,
      title: '로그아웃',
      message: '로그아웃 하시겠어요?',
    );
    if (confirmed != true || !mounted) return;
    await AuthService.logout();
    if (!mounted) return;
    setState(() {
      _currentUser = null;
      _orderCount = 0;
      _couponCount = 0;
      _pointBalance = 0;
      _clearStatFailures();
    });
    Navigator.pushNamedAndRemoveUntil(
      context,
      '/home',
      (route) => false,
    );
  }

  @override
  void initState() {
    super.initState();
    AuthService.sessionTick.addListener(_onSessionTick);
    _loadCurrentUser();
  }

  @override
  void dispose() {
    AuthService.sessionTick.removeListener(_onSessionTick);
    super.dispose();
  }

  void _onSessionTick() {
    _loadCurrentUser();
  }

  Future<void> _loadCurrentUser() async {
    final user = await AuthService.getUser();
    if (!mounted) return;

    if (user == null) {
      setState(() {
        _currentUser = null;
        _clearStatFailures();
      });
      return;
    }

    setState(() {
      _currentUser = user;
      _orderLoading = true;
      _bookingLoading = true;
      _couponLoading = true;
      _pointLoading = true;
      _orderFailed = false;
      _bookingFailed = false;
      _couponFailed = false;
      _pointFailed = false;
    });
    // 마이페이지는 주문·쿠폰·포인트 숫자만. 찜·배송지 prefetch는 로그인/스플래시에 둔다.
    await Future.wait([
      _loadMyPageStats(),
      _refreshCurrentUserInBackground(),
    ]);
  }

  Future<void> _refreshCurrentUserInBackground() async {
    final refreshed = await AuthService.refreshUserFromServer();
    if (!mounted || refreshed == null) return;
    if (await AuthService.getUser() == null) return;
    if (!mounted) return;
    setState(() => _currentUser = refreshed);
  }

  Future<void> _openLogin() async {
    await Navigator.pushNamed(context, '/login');
    if (!mounted) return;
    await _loadCurrentUser();
  }

  Future<void> _openStatsDetail(String route) async {
    if (_currentUser == null) {
      await _openLogin();
      return;
    }
    await Navigator.pushNamed(context, route);
    if (!mounted || _currentUser == null) return;
    await _loadMyPageStats();
  }

  Future<void> _openInfluencerAdmin() async {
    const url =
        'https://bomiora.cafe24.com/inf_adm/influencer_exhaustion_list.php';
    final opened = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
    if (opened || !mounted) return;
    AppToastOverlay.show(
      context,
      '인플루언서 페이지를 열 수 없습니다.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final baseTheme = Theme.of(context);
    final gmarketTheme = baseTheme.copyWith(
      textTheme: baseTheme.textTheme.apply(fontFamily: 'Gmarket Sans TTF'),
      primaryTextTheme:
          baseTheme.primaryTextTheme.apply(fontFamily: 'Gmarket Sans TTF'),
    );

    return Theme(
      data: gmarketTheme,
      child: DefaultTextStyle.merge(
        style: const TextStyle(fontFamily: 'Gmarket Sans TTF'),
        child: ColoredBox(
          color: Colors.white,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    healthDp(context, 20),
                    healthDp(context, 20),
                    healthDp(context, 20),
                    0,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_currentUser == null)
                        _buildGuestHeader()
                      else
                        _buildProfileHeader(),
                      SizedBox(height: healthDp(context, 30)),
                      _buildStatsRow(),
                      SizedBox(height: healthDp(context, 20)),
                      if (_currentUser?.isInfluencer == true) ...[
                        MyPageLineMenuItem(
                          title: '인플루언서 관리',
                          onTap: _openInfluencerAdmin,
                        ),
                        SizedBox(height: healthDp(context, 20)),
                      ],
                      // 자주 쓰는 쇼핑 기능 → 구매 후 활동 → 문의 → 환불(비빈도)
                      MyPageLineMenuItem(
                        title: '찜 목록',
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (context) => const WishListScreen()),
                          );
                        },
                      ),
                      SizedBox(height: healthDp(context, 20)),
                      MyPageLineMenuItem(
                        title: '배송지 관리',
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (context) =>
                                    const AddressManagementScreen()),
                          );
                        },
                      ),
                      SizedBox(height: healthDp(context, 20)),
                      MyPageLineMenuItem(
                        title: '내 리뷰 활동',
                        onTap: () =>
                            Navigator.pushNamed(context, '/my_reviews'),
                      ),
                      SizedBox(height: healthDp(context, 20)),
                      MyPageLineMenuItem(
                        title: '1:1 문의',
                        onTap: () => Navigator.pushNamed(context, '/qa'),
                      ),
                      SizedBox(height: healthDp(context, 20)),
                      MyPageLineMenuItem(
                        title: '환불 계좌 관리',
                        isLast: true,
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                                builder: (context) =>
                                    const RefundAccountScreen()),
                          );
                        },
                      ),
                      if (_currentUser != null) ...[
                        SizedBox(height: healthDp(context, 20)),
                        Align(
                          alignment: Alignment.centerRight,
                          child: InkWell(
                            onTap: _handleLogout,
                            borderRadius:
                                BorderRadius.circular(healthDp(context, 8)),
                            child: Padding(
                              padding: EdgeInsets.symmetric(
                                horizontal: healthDp(context, 6),
                                vertical: healthDp(context, 6),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    '로그아웃',
                                    style: TextStyle(
                                      color: const Color(0xFF898686),
                                      fontSize: healthSp(context, 12),
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  SizedBox(width: healthDp(context, 2)),
                                  Icon(
                                    Icons.chevron_right,
                                    size: healthDp(context, 18),
                                    color: const Color(0xFF898686),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                      SizedBox(height: healthDp(context, 24)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildProfilePhotoIcon() {
    final size = healthDp(context, 77);
    return SvgPicture.asset(
      AppAssets.mypagePhotoProfileIcon,
      width: size,
      height: size,
      fit: BoxFit.contain,
    );
  }

  Widget _buildPersonalInfoChip() {
    return InkWell(
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => const ProfileSettingsScreen(),
          ),
        ).then((_) => _loadCurrentUser());
      },
      borderRadius: BorderRadius.circular(healthDp(context, 20)),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: healthDp(context, 6),
          vertical: healthDp(context, 3),
        ),
        decoration: ShapeDecoration(
          shape: RoundedRectangleBorder(
            side: BorderSide(
              width: healthDp(context, 1),
              color: const Color(0xFFF1F1F1),
            ),
            borderRadius: BorderRadius.circular(healthDp(context, 20)),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '개인정보 수정',
              style: TextStyle(
                color: const Color(0xFF898686),
                fontSize: healthSp(context, 10),
                fontWeight: FontWeight.w500,
              ),
            ),
            Icon(
              Icons.chevron_right,
              size: healthDp(context, 16),
              color: const Color(0xFF898686),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfluencerBadge() {
    final size = healthDp(context, 20);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFFFF5A8D),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: healthDp(context, 1.5)),
      ),
      child: Text(
        'V',
        style: TextStyle(
          color: Colors.white,
          fontSize: healthSp(context, 11),
          fontWeight: FontWeight.w700,
          height: 1,
        ),
      ),
    );
  }

  Widget _buildProfileAvatar({required Widget child}) {
    return MyPageAvatarFrame(child: child);
  }

  Widget _buildProfileHeader() {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(healthDp(context, 10)),
      decoration: ShapeDecoration(
        shape: RoundedRectangleBorder(
          side: BorderSide(
            width: healthDp(context, 1),
            color: const Color(0x7FD2D2D2),
          ),
          borderRadius: BorderRadius.circular(healthDp(context, 10)),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _buildProfileAvatar(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(healthDp(context, 45)),
              child: _buildProfilePhotoIcon(),
            ),
          ),
          SizedBox(width: healthDp(context, 10)),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(height: healthDp(context, 5)),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            '${_currentUser?.name ?? ''} 님',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: const Color(0xFF1A1A1E),
                              fontSize: healthSp(context, 16),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        if (_currentUser?.isInfluencer == true) ...[
                          SizedBox(width: healthDp(context, 4)),
                          _buildInfluencerBadge(),
                        ],
                      ],
                    ),
                    SizedBox(height: healthDp(context, 2)),
                    Text(
                      _currentUser?.email ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: const Color(0xFF898686),
                        fontSize: healthSp(context, 10),
                        fontWeight: FontWeight.w300,
                        height: 1,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: healthDp(context, 10)),
                _buildPersonalInfoChip(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGuestHeader() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: Row(
            children: [
              _buildProfileAvatar(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(healthDp(context, 45)),
                  child: _buildProfilePhotoIcon(),
                ),
              ),
              SizedBox(width: healthDp(context, 10)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '로그인이 필요해요',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: const Color(0xFF1A1A1E),
                        fontSize: healthSp(context, 16),
                        fontWeight: FontWeight.w500,
                        height: 1,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        SizedBox(width: healthDp(context, 8)),
        ElevatedButton(
          onPressed: _openLogin,
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFFFF5A8D),
            padding: EdgeInsets.symmetric(
              horizontal: healthDp(context, 14),
              vertical: healthDp(context, 10),
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(healthDp(context, 8)),
            ),
            elevation: 0,
          ),
          child: Text(
            '로그인',
            style: TextStyle(
              fontSize: healthSp(context, 13),
              fontWeight: FontWeight.w500,
              color: Colors.white,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStatsRow() {
    final loggedIn = _currentUser != null;
    final orderVal = !loggedIn
        ? '-'
        : _orderLoading
            ? '…'
            : _orderFailed
                ? '다시 시도'
                : '$_orderCount';
    final bookingVal = !loggedIn
        ? '-'
        : _bookingLoading
            ? '…'
            : _bookingFailed
                ? '다시 시도'
                : '$_bookingCount';
    final couponVal = !loggedIn
        ? '-'
        : _couponLoading
            ? '…'
            : _couponFailed
                ? '다시 시도'
                : '$_couponCount';
    final pointVal = !loggedIn
        ? '-'
        : _pointLoading
            ? '…'
            : _pointFailed
                ? '다시 시도'
                : PointService.formatPoint(_pointBalance);

    Widget statCard({
      required String icon,
      required double iconWidth375,
      required double iconHeight375,
      required String value,
      required String unit,
      required String label,
      required VoidCallback onTap,
    }) {
      final iconW = healthDp(context, iconWidth375);
      final iconH = healthDp(context, iconHeight375);

      return Expanded(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(healthDp(context, 8)),
          child: AspectRatio(
            // 카드가 너무 세로로 길면 아이콘~텍스트 빈 간격이 커진다.
            aspectRatio: 1.35,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final cardHeight = constraints.maxHeight;
                final iconTop = (cardHeight * -0.18).clamp(-16.0, -8.0);
                final contentTop =
                    (iconTop + iconH + cardHeight * 0.04).clamp(8.0, 20.0);
                final contentBottom = (cardHeight * 0.08).clamp(4.0, 10.0);
                final valueLabelGap = (cardHeight * 0.05).clamp(2.0, 6.0);
                return Stack(
                  fit: StackFit.expand,
                  clipBehavior: Clip.none,
                  children: [
                    SvgPicture.asset(
                      AppAssets.mypageMenuBorder,
                      fit: BoxFit.fill,
                    ),
                    Positioned(
                      top: iconTop,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: SvgPicture.asset(
                          icon,
                          width: iconW,
                          height: iconH,
                          fit: BoxFit.contain,
                        ),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        healthDp(context, 10),
                        contentTop,
                        healthDp(context, 10),
                        contentBottom,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  value,
                                  style: TextStyle(
                                    color: const Color(0xFFFF5A8D),
                                    fontSize: healthSp(context, 16),
                                    fontWeight: FontWeight.w700,
                                    height: 1,
                                  ),
                                ),
                                SizedBox(width: healthDp(context, 2)),
                                Text(
                                  unit,
                                  style: TextStyle(
                                    color: const Color(0xFF898686),
                                    fontSize: healthSp(context, 12),
                                    fontWeight: FontWeight.w300,
                                    height: 1,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          SizedBox(height: valueLabelGap),
                          Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.black,
                              fontSize: healthSp(context, 10),
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.start,
      children: [
        statCard(
          icon: AppAssets.deliveryMain,
          iconWidth375: 32,
          iconHeight375: 32,
          value: orderVal,
          unit: !loggedIn || _orderFailed ? '' : '건',
          label: '주문/배송내역',
          onTap: !loggedIn
              ? _openLogin
              : _orderLoading
                  ? () {}
                  : _orderFailed
                      ? _loadOrderCount
                      : () => _openStatsDetail('/order'),
        ),
        SizedBox(width: healthDp(context, 8)),
        statCard(
          icon: AppAssets.bookingMain,
          iconWidth375: 32,
          iconHeight375: 32,
          value: bookingVal,
          unit: !loggedIn || _bookingFailed ? '' : '건',
          label: '내 예약',
          onTap: !loggedIn
              ? _openLogin
              : _bookingLoading
                  ? () {}
                  : _bookingFailed
                      ? _loadBookingCount
                      : () => _openStatsDetail('/my-bookings'),
        ),
        SizedBox(width: healthDp(context, 8)),
        statCard(
          icon: AppAssets.couponMain,
          iconWidth375: 32,
          iconHeight375: 32,
          value: couponVal,
          unit: !loggedIn || _couponFailed ? '' : '장',
          label: '쿠폰',
          onTap: !loggedIn
              ? _openLogin
              : _couponLoading
                  ? () {}
                  : _couponFailed
                      ? _loadCouponCount
                      : () => _openStatsDetail('/coupon'),
        ),
        SizedBox(width: healthDp(context, 8)),
        statCard(
          icon: AppAssets.pointMain,
          iconWidth375: 32,
          iconHeight375: 32,
          value: pointVal,
          unit: !loggedIn || _pointFailed ? '' : 'P',
          label: '포인트',
          onTap: !loggedIn
              ? _openLogin
              : _pointLoading
                  ? () {}
                  : _pointFailed
                      ? _loadPointBalance
                      : () => _openStatsDetail('/point'),
        ),
      ],
    );
  }
}
