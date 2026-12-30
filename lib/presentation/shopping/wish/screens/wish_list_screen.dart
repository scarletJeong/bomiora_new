import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../../../core/constants/app_assets.dart';
import '../../../../core/logging/failure_log.dart';
import '../../../../core/utils/image_url_helper.dart';
import '../../../../core/utils/node_value_parser.dart';
import '../../../../data/models/content/content_post.dart';
import '../../../../data/models/reserve/reserve_models.dart';
import '../../../../data/services/auth_service.dart';
import '../../../../data/services/reserve_service.dart';
import '../../../../data/services/wish_service.dart';
import '../../../../data/services/content_service.dart';
import '../../../../data/repositories/product/product_repository.dart';
import '../../../common/widgets/app_network_image.dart';
import '../../../common/widgets/mobile_layout_wrapper.dart';
import '../../../common/widgets/app_toast_overlay.dart';
import '../../../common/widgets/centered_empty_state.dart';
import '../../../common/widgets/load_failure_notice.dart';
import '../../../health/health_common/health_responsive_scale.dart';
import '../../../health/health_common/widgets/health_app_bar.dart';

class WishListScreen extends StatefulWidget {
  const WishListScreen({super.key});

  @override
  State<WishListScreen> createState() => _WishListScreenState();
}

class _WishListScreenState extends State<WishListScreen> {
  static const Color _pink = Color(0xFFFF5A8D);
  static const Color _border = Color(0x7FD2D2D2);
  static const Color _textMain = Color(0xFF1A1A1E);
  static const Color _textMuted = Color(0xFF898686);
  static const Color _textSub = Color(0xFF898686);
  static const Color _chipFill = Color(0x0CFF5A8D);

  static const int _pageSize = 5;

  List<Map<String, dynamic>> _wishList = [];
  List<ReserveClinic> _hospitalWishes = [];
  bool _isLoading = true;
  bool _loadFailed = false;
  bool _requiresLogin = false;
  int _visibleCount = _pageSize;

  /// 0: 상품, 1: 병원, 2: 콘텐츠
  int _selectedTabIndex = 0;
  final ScrollController _scrollController = ScrollController();

  /// 콘텐츠 찜 항목 메타 캐시 (bm_content)
  final Map<int, ContentPost> _contentCache = {};
  final Set<int> _contentLoadingIds = {};

  /// 목록·상세 모두 제목이 없는 글. 다시 그리지 않는다.
  final Set<int> _missingContentIds = {};

  /// API `it_kind` 기준 — 비대면: prescription, 스토어: general
  /// 상품은 마스터 `it_kind`를 우선하고, 콘텐츠만 `wi_it_kind`를 본다.
  String _itKindLower(Map<String, dynamic> item) {
    final wishKind = (NodeValueParser.asString(item['wi_it_kind']) ??
            NodeValueParser.asString(item['wiItKind']) ??
            '')
        .toLowerCase()
        .trim();
    if (wishKind == 'content') return 'content';
    final productKind = (NodeValueParser.asString(item['it_kind']) ??
            NodeValueParser.asString(item['product_kind']) ??
            NodeValueParser.asString(item['productKind']) ??
            NodeValueParser.asString(item['ct_kind']) ??
            '')
        .toLowerCase()
        .trim();
    if (productKind.isNotEmpty) return productKind;
    return wishKind;
  }

  List<Map<String, dynamic>> get _productWishes =>
      _wishList.where((e) => !_isContentWish(e)).toList();

  List<Map<String, dynamic>> get _contentWishes =>
      _wishList.where(_isContentWish).where((item) {
        final id = _contentIdFromWish(item);
        if (id != null && _missingContentIds.contains(id)) return false;
        final title = _contentTitleOf(item);
        if (title.isEmpty && id != null) {
          _ensureContentLoaded(id);
          return false;
        }
        return title.isNotEmpty;
      }).toList();

  void _openProductDetail(String productId, Map<String, dynamic> item) {
    ProductRepository.rememberProductPreviewJson({
      ...item,
      'id': productId,
      'name': item['product_name'] ?? item['it_name'] ?? '',
      'price': item['product_price'] ?? item['it_price'] ?? 0,
      'it_kind': item['product_kind'] ?? item['it_kind'],
    });
    final route = _itKindLower(item) == 'prescription'
        ? '/product/$productId'
        : '/product-general/$productId';
    Navigator.pushNamed(context, route);
  }

  List<Map<String, dynamic>> get _currentTabList {
    switch (_selectedTabIndex) {
      case 0:
        return _productWishes;
      case 2:
        return _contentWishes;
      default:
        return [];
    }
  }

  int get _currentTabCount {
    if (_selectedTabIndex == 1) return _hospitalWishes.length;
    return _currentTabList.length;
  }

  /// 콘텐츠 찜 — `wi_it_kind`·`product_kind` 또는 wish_type / wr_id / content_id
  bool _isContentWish(Map<String, dynamic> item) {
    if (_itKindLower(item) == 'content') return true;
    final wt = NodeValueParser.asString(item['wish_type']) ??
        NodeValueParser.asString(item['item_type']) ??
        '';
    if (wt.toLowerCase().contains('content')) return true;
    if (item['wr_id'] != null &&
        '${item['wr_id']}'.trim().isNotEmpty &&
        '${item['wr_id']}' != '0') {
      return true;
    }
    if (item['content_id'] != null &&
        '${item['content_id']}'.trim().isNotEmpty &&
        '${item['content_id']}' != '0') {
      return true;
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    _loadWishList();
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToTop() {
    if (!_scrollController.hasClients) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      _scrollController.jumpTo(0);
    });
  }

  void _syncVisibleCount() {
    final n = _currentTabCount;
    _visibleCount = n < _pageSize ? n : _pageSize;
  }

  Future<void> _applyWishRows(List<dynamic> raw,
      {required bool showSpinner}) async {
    if (!mounted) return;
    final list = raw.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    setState(() {
      _wishList = list;
      _selectTabIfCurrentEmpty();
      if (showSpinner) _isLoading = false;
      _loadFailed = false;
      _requiresLogin = false;
      _syncVisibleCount();
    });
  }

  void _selectTabIfCurrentEmpty() {
    if (_currentTabCount > 0) return;
    if (_productWishes.isNotEmpty) {
      _selectedTabIndex = 0;
    } else if (_hospitalWishes.isNotEmpty) {
      _selectedTabIndex = 1;
    } else if (_contentWishes.isNotEmpty) {
      _selectedTabIndex = 2;
    }
  }

  Future<void> _loadWishList() async {
    if (!mounted) return;

    try {
      final user = await AuthService.getUser();
      if (!mounted) return;
      if (user == null) {
        setState(() {
          _requiresLogin = true;
          _loadFailed = false;
          _isLoading = false;
        });
        return;
      }

      final cached = WishService.peekWishList(user.id);
      if (cached != null) {
        await _applyWishRows(cached, showSpinner: true);
      } else if (_wishList.isEmpty) {
        setState(() {
          _isLoading = true;
          _loadFailed = false;
          _requiresLogin = false;
        });
      }
      Object? productError;
      try {
        final raw = await WishService.getWishList(forceRefresh: true);
        if (!mounted) return;
        await _applyWishRows(raw, showSpinner: true);
      } catch (e) {
        productError = e;
        if (_wishList.isNotEmpty) {
          await _notifyWishLoadFailure(e);
        }
      }
      await _loadHospitalWishes();
      if (productError != null &&
          _wishList.isEmpty &&
          _hospitalWishes.isEmpty) {
        throw productError;
      }
      if (productError != null && _wishList.isEmpty && mounted) {
        await _notifyWishLoadFailure(productError);
      }
    } catch (e) {
      if (!mounted) return;
      final message = e.toString();
      if (message.contains('로그인')) {
        setState(() {
          _requiresLogin = true;
          _loadFailed = false;
          _isLoading = false;
        });
        return;
      }
      await FailureLog.record(
        code: 'wish.list',
        mbId: AuthService.currentUser?.id ?? '',
        reason: message,
      );
      if (!mounted) return;
      setState(() {
        _loadFailed = _wishList.isEmpty && _hospitalWishes.isEmpty;
        _requiresLogin = false;
        _isLoading = false;
      });
      if (_wishList.isNotEmpty || _hospitalWishes.isNotEmpty) {
        AppToastOverlay.showAlert(context, '찜 목록을 불러오지 못했습니다.');
      }
    }
  }

  Future<void> _loadHospitalWishes() async {
    try {
      final items = await ReserveService.favorites();
      if (!mounted) return;
      setState(() {
        _hospitalWishes = items;
        _selectTabIfCurrentEmpty();
        _syncVisibleCount();
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _hospitalWishes = []);
    }
  }

  Future<void> _notifyWishLoadFailure(Object error) async {
    await FailureLog.record(
      code: 'wish.list',
      mbId: AuthService.currentUser?.id ?? '',
      reason: error.toString(),
    );
    if (!mounted) return;
    setState(() => _isLoading = false);
    AppToastOverlay.showAlert(context, '찜 목록을 불러오지 못했습니다.');
  }

  void _loadMore() {
    setState(() {
      _visibleCount += _pageSize;
      final len = _currentTabCount;
      if (_visibleCount > len) {
        _visibleCount = len;
      }
    });
  }

  Future<void> _removeHospitalWish(int clinicId) async {
    final index = _hospitalWishes.indexWhere((item) => item.id == clinicId);
    if (index < 0) return;
    final removed = _hospitalWishes[index];
    setState(() {
      _hospitalWishes.removeAt(index);
      _syncVisibleCount();
    });
    try {
      await ReserveService.toggleFavorite(clinicId);
      if (!mounted) return;
      AppToastOverlay.show(context, '찜을 해제했습니다.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        final i =
            index > _hospitalWishes.length ? _hospitalWishes.length : index;
        _hospitalWishes.insert(i, removed);
        _syncVisibleCount();
      });
      AppToastOverlay.showAlert(context, '찜을 삭제하지 못했습니다.');
    }
  }

  Future<void> _removeWishItem(String productId) async {
    final id = productId.trim();
    if (id.isEmpty) return;
    final index =
        _wishList.indexWhere((e) => (e['it_id']?.toString() ?? '') == id);
    if (index < 0) return;
    final removed = Map<String, dynamic>.from(_wishList[index]);
    setState(() {
      _wishList.removeAt(index);
      _syncVisibleCount();
    });
    WishService.removeFromLocalList(id);
    try {
      await WishService.removeFromWish(id);
      if (!mounted) return;
      AppToastOverlay.show(context, '찜을 해제했습니다.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        final i = index > _wishList.length ? _wishList.length : index;
        _wishList.insert(i, removed);
        _syncVisibleCount();
      });
      WishService.restoreLocalListItem(index, removed);
      await FailureLog.record(
        code: 'wish.remove',
        mbId: AuthService.currentUser?.id ?? '',
        reason: e.toString(),
      );
      if (!mounted) return;
      AppToastOverlay.showAlert(context, '찜을 삭제하지 못했습니다.');
    }
  }

  List<Map<String, dynamic>> get _visibleItems {
    final list = _currentTabList;
    if (list.isEmpty) return [];
    final end = _visibleCount > list.length ? list.length : _visibleCount;
    return list.sublist(0, end);
  }

  List<ReserveClinic> get _visibleHospitals {
    if (_hospitalWishes.isEmpty) return [];
    final end = _visibleCount > _hospitalWishes.length
        ? _hospitalWishes.length
        : _visibleCount;
    return _hospitalWishes.sublist(0, end);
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
      child: MobileAppLayoutWrapper(
        appBar: HealthAppBar(
          title: '찜목록',
          leadingIconSize: healthDp(context, 24),
        ),
        child: DefaultTextStyle.merge(
          style: const TextStyle(fontFamily: 'Gmarket Sans TTF'),
          child: ColoredBox(
            color: Colors.white,
            child: _isLoading
                ? Center(
                    child: SizedBox(
                      width: healthDp(context, 36),
                      height: healthDp(context, 36),
                      child: const CircularProgressIndicator(color: _pink),
                    ),
                  )
                : (_requiresLogin || AuthService.currentUser == null)
                    ? _buildLoginMessage()
                    : _loadFailed &&
                            _wishList.isEmpty &&
                            _hospitalWishes.isEmpty
                        ? Center(
                            child: LoadFailureNotice(
                              message: '찜 목록을 불러오지 못했습니다.',
                              onRetry: _loadWishList,
                            ),
                          )
                        : _buildContent(),
          ),
        ),
      ),
    );
  }

  Widget _buildLoginMessage() {
    return CenteredEmptyState(
      iconWidget: CenteredEmptyState.assetIcon(
        context,
        AppAssets.emptyWishlistIcon,
      ),
      message: '로그인 후 이용 가능합니다.',
      trailing: CenteredEmptyState.loginButtonTrailing(
        context,
        onPressed: () async {
          await Navigator.pushNamed(context, '/login');
          if (!mounted) return;
          await _loadWishList();
        },
      ),
    );
  }

  String _emptyMessageForTab() {
    switch (_selectedTabIndex) {
      case 0:
        return '찜한 상품이 없습니다.';
      case 1:
        return '찜한 병원이 없습니다.';
      case 2:
        return '찜한 콘텐츠가 없습니다.';
      default:
        return '찜한 항목이 없습니다.';
    }
  }

  Widget _buildContent() {
    final listCount = _currentTabCount;
    final hasMore = _visibleCount < listCount;

    return Stack(
      fit: StackFit.expand,
      children: [
        Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                healthDp(context, 20),
                healthDp(context, 10),
                healthDp(context, 20),
                healthDp(context, 20),
              ),
              child: _buildTabs(),
            ),
            if (listCount == 0)
              const Expanded(child: SizedBox.shrink())
            else
              Expanded(
                child: SingleChildScrollView(
                  controller: _scrollController,
                  padding: EdgeInsets.only(
                    left: healthDp(context, 20),
                    right: healthDp(context, 20),
                    bottom: healthDp(context, 20),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      if (_selectedTabIndex == 1)
                        for (var i = 0; i < _visibleHospitals.length; i++) ...[
                          if (i > 0) SizedBox(height: healthDp(context, 20)),
                          _buildHospitalWishCard(_visibleHospitals[i]),
                        ]
                      else
                        for (var i = 0; i < _visibleItems.length; i++) ...[
                          if (i > 0) SizedBox(height: healthDp(context, 20)),
                          _buildWishCard(_visibleItems[i]),
                        ],
                      if (hasMore) ...[
                        SizedBox(height: healthDp(context, 20)),
                        _buildLoadMoreButton(),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        ),
        if (listCount == 0)
          PageCenteredEmptyOverlay(
            child: CenteredEmptyState(
              iconWidget: CenteredEmptyState.assetIcon(
                context,
                AppAssets.emptyWishlistIcon,
              ),
              message: _emptyMessageForTab(),
            ),
          ),
      ],
    );
  }

  Widget _buildTabs() {
    Widget tabCell({
      required int index,
      required String label,
      required int count,
    }) {
      final selected = _selectedTabIndex == index;
      return GestureDetector(
        onTap: () {
          setState(() {
            _selectedTabIndex = index;
            _syncVisibleCount();
          });
          _scrollToTop();
        },
        behavior: HitTestBehavior.opaque,
        child: Container(
          width: double.infinity,
          alignment: Alignment.center,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                selected ? '$label$count' : label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected ? _pink : _textSub,
                  fontSize: healthSp(context, 14),
                  fontFamily: 'Gmarket Sans TTF',
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
              SizedBox(height: healthDp(context, 4)),
              Container(
                width: double.infinity,
                height: healthDp(context, 1),
                color: selected ? _pink : const Color(0xFFD2D2D2),
              ),
            ],
          ),
        ),
      );
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: tabCell(
            index: 0,
            label: '상품',
            count: _productWishes.length,
          ),
        ),
        Expanded(
          child: tabCell(
            index: 1,
            label: '병원',
            count: _hospitalWishes.length,
          ),
        ),
        Expanded(
          child: tabCell(
            index: 2,
            label: '콘텐츠',
            count: _contentWishes.length,
          ),
        ),
      ],
    );
  }

  BorderRadius get _cardBottomRadius => BorderRadius.only(
        bottomLeft: Radius.circular(healthDp(context, 10)),
        bottomRight: Radius.circular(healthDp(context, 10)),
      );

  /// 375에서 좌우 여백 20을 뺀 335 중 카드는 321, 이미지는 200.
  /// 화면이 넓어지면 그 비율 그대로 커진다.
  Widget _scaledWishCard({
    required Widget Function(double cardW, double imageH) builder,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final available = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : healthDp(context, 335);
        final cardW = available * (321 / 335);
        final imageH = cardW * (200 / 321);
        return Align(
          alignment: Alignment.center,
          child: SizedBox(
            width: cardW,
            child: builder(cardW, imageH),
          ),
        );
      },
    );
  }

  Widget _wishCardImage({
    required String imageUrl,
    required BoxFit fit,
    required double width,
    required double height,
    VoidCallback? onTap,
  }) {
    final radius = healthDp(context, 10);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: ClipRRect(
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(radius),
          topRight: Radius.circular(radius),
        ),
        child: SizedBox(
          width: width,
          height: height,
          child: imageUrl.isEmpty
              ? const ColoredBox(color: Color(0xFFF5F5F5))
              : ProgressiveNetworkImage(
                  previewUrl: ImageUrlHelper.productPreviewThumbUrl(imageUrl),
                  fullUrl: imageUrl,
                  fit: fit,
                  width: width,
                  height: height,
                  logFetchTiming: true,
                  loadingBuilder: (context, child, loadingProgress) {
                    if (loadingProgress == null) return child;
                    return ColoredBox(
                      color: const Color(0xFFF5F5F5),
                      child: Center(
                        child: SizedBox(
                          width: healthDp(context, 28),
                          height: healthDp(context, 28),
                          child: CircularProgressIndicator(
                            strokeWidth: healthDp(context, 2),
                            color: _pink,
                          ),
                        ),
                      ),
                    );
                  },
                  errorBuilder: (_, __, ___) => ColoredBox(
                    color: const Color(0xFFF0F0F0),
                    child: Icon(
                      Icons.image_not_supported,
                      size: healthDp(context, 48),
                      color: Colors.grey,
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  Widget _wishCardBody({
    required VoidCallback? onTextTap,
    required VoidCallback? onUnwish,
    required List<Widget> textChildren,
  }) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(healthDp(context, 10)),
      decoration: ShapeDecoration(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          side: BorderSide(
            width: healthDp(context, 1),
            color: _border,
          ),
          borderRadius: _cardBottomRadius,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          GestureDetector(
            onTap: onTextTap,
            behavior: HitTestBehavior.opaque,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: textChildren,
            ),
          ),
          SizedBox(height: healthDp(context, 10)),
          _unwishButton(onTap: onUnwish),
        ],
      ),
    );
  }

  Widget _unwishButton({required VoidCallback? onTap}) {
    final iconSize = healthDp(context, 24);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(healthDp(context, 4)),
        child: Container(
          width: double.infinity,
          padding: EdgeInsets.symmetric(vertical: healthDp(context, 5)),
          decoration: ShapeDecoration(
            color: _chipFill,
            shape: RoundedRectangleBorder(
              side: BorderSide(width: healthDp(context, 1), color: _pink),
              borderRadius: BorderRadius.circular(healthDp(context, 4)),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: iconSize,
                height: iconSize,
                child: Center(
                  child: SvgPicture.asset(
                    AppAssets.heartIconFilled,
                    width: healthDp(context, 18),
                    height: healthDp(context, 18),
                    colorFilter: const ColorFilter.mode(_pink, BlendMode.srcIn),
                  ),
                ),
              ),
              SizedBox(width: healthDp(context, 5)),
              Text(
                '찜 해제',
                style: TextStyle(
                  color: _pink,
                  fontSize: healthSp(context, 12),
                  fontFamily: 'Gmarket Sans TTF',
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _wishMetaText(String text) {
    return Text(
      text,
      style: TextStyle(
        color: _textMuted,
        fontSize: healthSp(context, 10),
        fontFamily: 'Gmarket Sans TTF',
        fontWeight: FontWeight.w500,
      ),
    );
  }

  Widget _wishTitleText(String text) {
    return Text(
      text,
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: _textMain,
        fontSize: healthSp(context, 14),
        fontFamily: 'Gmarket Sans TTF',
        fontWeight: FontWeight.w500,
        letterSpacing: healthSp(context, -0.56),
      ),
    );
  }

  Widget _buildHospitalWishCard(ReserveClinic clinic) {
    void openDetail() => Navigator.pushNamed(context, '/reserve/${clinic.id}');
    final specialty = clinic.specialty.join(' · ');
    final address =
        clinic.fullAddress.isEmpty ? clinic.regionLabel : clinic.fullAddress;
    return _scaledWishCard(
      builder: (cardW, imageH) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _wishCardImage(
            imageUrl: clinic.coverImage,
            fit: BoxFit.cover,
            width: cardW,
            height: imageH,
            onTap: openDetail,
          ),
          _wishCardBody(
            onTextTap: openDetail,
            onUnwish: () => _removeHospitalWish(clinic.id),
            textChildren: [
              _wishMetaText(specialty.isNotEmpty ? specialty : '병원'),
              SizedBox(height: healthDp(context, 4)),
              _wishTitleText(clinic.name.isNotEmpty ? clinic.name : '병원'),
              if (address.isNotEmpty) ...[
                SizedBox(height: healthDp(context, 4)),
                Text(
                  address,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _textSub,
                    fontSize: healthSp(context, 12),
                    fontFamily: 'Gmarket Sans TTF',
                    fontWeight: FontWeight.w300,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildWishCard(Map<String, dynamic> item) {
    if (_isContentWish(item)) {
      return _buildContentWishCard(item);
    }

    final productId = item['it_id']?.toString() ?? '';
    final productName =
        item['product_name']?.toString() ?? item['it_name']?.toString() ?? '';
    final subject = item['it_subject']?.toString() ?? '';
    final descriptionLine = (item['it_basic']?.toString() ?? '').trim();
    final productImage = item['image_url']?.toString() ??
        item['it_img1']?.toString() ??
        item['it_img']?.toString() ??
        '';
    final openDetail =
        productId.isEmpty ? null : () => _openProductDetail(productId, item);

    return _scaledWishCard(
      builder: (cardW, imageH) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _wishCardImage(
            imageUrl: ImageUrlHelper.productGridThumbUrl(
              ImageUrlHelper.getImageUrl(productImage),
            ),
            fit: BoxFit.fill,
            width: cardW,
            height: imageH,
            onTap: openDetail,
          ),
          _wishCardBody(
            onTextTap: openDetail,
            onUnwish:
                productId.isEmpty ? null : () => _removeWishItem(productId),
            textChildren: [
              _wishMetaText(
                subject.trim().isNotEmpty ? subject.trim() : '보미오라 한의원',
              ),
              SizedBox(height: healthDp(context, 4)),
              _wishTitleText(productName.isNotEmpty ? productName : '상품'),
              if (descriptionLine.isNotEmpty) ...[
                SizedBox(height: healthDp(context, 4)),
                Text(
                  descriptionLine,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: _textSub,
                    fontSize: healthSp(context, 12),
                    fontFamily: 'Gmarket Sans TTF',
                    fontWeight: FontWeight.w300,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  int? _contentIdFromWish(Map<String, dynamic> item) {
    final raw =
        item['content_id'] ?? item['wr_id'] ?? item['it_id'] ?? item['itId'];
    if (raw is num) return raw.toInt();
    return int.tryParse('${raw ?? ''}');
  }

  String _contentTitleOf(Map<String, dynamic> item) {
    final cached = _contentIdFromWish(item) == null
        ? null
        : _contentCache[_contentIdFromWish(item)!];
    final fromCache = cached?.title.trim() ?? '';
    if (fromCache.isNotEmpty) return fromCache;
    return (item['title'] ?? '').toString().trim();
  }

  void _ensureContentLoaded(int contentId) {
    if (_contentCache.containsKey(contentId)) return;
    if (_missingContentIds.contains(contentId)) return;
    if (_contentLoadingIds.contains(contentId)) return;
    _contentLoadingIds.add(contentId);
    Future.microtask(() async {
      final beforeCount = _contentWishes.length;
      final showingAll = _visibleCount >= beforeCount;
      try {
        final r = await ContentService.getContentDetail(contentId);
        final post = r.post;
        final title = post?.title.trim() ?? '';
        if (!mounted) return;
        setState(() {
          if (title.isEmpty || !r.success || post == null) {
            _missingContentIds.add(contentId);
            _contentCache.remove(contentId);
          } else {
            _contentCache[contentId] = post;
            _missingContentIds.remove(contentId);
            if (showingAll && _selectedTabIndex == 2) {
              _visibleCount = _contentWishes.length;
            }
          }
        });
      } catch (_) {
        if (!mounted) return;
        setState(() => _missingContentIds.add(contentId));
      } finally {
        _contentLoadingIds.remove(contentId);
      }
    });
  }

  Widget _buildContentWishCard(Map<String, dynamic> item) {
    final contentId = _contentIdFromWish(item);
    final idStr = contentId?.toString() ?? (item['it_id']?.toString() ?? '');
    final cached = contentId != null ? _contentCache[contentId] : null;

    final cachedCategory = cached?.category.trim() ?? '';
    final category = cachedCategory.isNotEmpty
        ? cachedCategory
        : (item['category'] ?? '').toString().trim();
    final title = _contentTitleOf(item);
    final thumbRaw =
        (item['thumbnail'] ?? item['thumbnail_url'] ?? cached?.thumbnailUrl)
            ?.toString();
    final resolvedThumb = ContentService.resolveThumbnailUrl(
      thumbRaw,
      fallback: '',
    );
    final imageUrl = resolvedThumb.trim();
    if (contentId != null && imageUrl.isEmpty) {
      _ensureContentLoaded(contentId);
    }

    final detailImageUrl = resolvedThumb.isEmpty
        ? ''
        : ImageUrlHelper.contentListThumbUrl(resolvedThumb, width: 480);
    final openDetail = contentId == null
        ? null
        : () {
            Navigator.pushNamed(
              context,
              '/content/detail',
              arguments: {
                'id': contentId,
                if (detailImageUrl.isNotEmpty) 'imageUrl': detailImageUrl,
              },
            );
          };

    return _scaledWishCard(
      builder: (cardW, imageH) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _ContentWishImage(
            imageUrl: imageUrl,
            width: cardW,
            height: imageH,
            onTap: openDetail,
          ),
          _wishCardBody(
            onTextTap: openDetail,
            onUnwish: idStr.isEmpty ? null : () => _removeWishItem(idStr),
            textChildren: [
              _wishMetaText(category.isNotEmpty ? category : '콘텐츠'),
              SizedBox(height: healthDp(context, 4)),
              _wishTitleText(title),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLoadMoreButton() {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _loadMore,
        borderRadius: BorderRadius.circular(healthDp(context, 10)),
        child: Container(
          width: double.infinity,
          height: healthDp(context, 40),
          padding: EdgeInsets.all(healthDp(context, 10)),
          clipBehavior: Clip.antiAlias,
          decoration: ShapeDecoration(
            color: Colors.white,
            shape: RoundedRectangleBorder(
              side: BorderSide(
                width: healthDp(context, 0.5),
                color: const Color(0xFFD2D2D2),
              ),
              borderRadius: BorderRadius.circular(healthDp(context, 10)),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Text(
                '더보기',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: const Color(0xFF898686),
                  fontSize: healthSp(context, 16),
                  fontFamily: 'Gmarket Sans TTF',
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 찜 콘텐츠 카드. 원본 대신 가로 480px 썸네일을 받고, 실패하면 원본을 한 번 시도한다.
class _ContentWishImage extends StatefulWidget {
  const _ContentWishImage({
    required this.imageUrl,
    required this.width,
    required this.height,
    this.onTap,
  });

  final String imageUrl;
  final double width;
  final double height;
  final VoidCallback? onTap;

  @override
  State<_ContentWishImage> createState() => _ContentWishImageState();
}

class _ContentWishImageState extends State<_ContentWishImage> {
  late String _url;
  var _usedOriginal = false;

  @override
  void initState() {
    super.initState();
    _url = _thumbUrl(widget.imageUrl);
  }

  @override
  void didUpdateWidget(covariant _ContentWishImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl) {
      _usedOriginal = false;
      _url = _thumbUrl(widget.imageUrl);
    }
  }

  String _thumbUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    return ImageUrlHelper.contentListThumbUrl(trimmed, width: 480);
  }

  String _originalUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final direct = ImageUrlHelper.browserImageSrc(trimmed);
    return direct.isEmpty ? trimmed : direct;
  }

  @override
  Widget build(BuildContext context) {
    final radius = healthDp(context, 10);
    final width = widget.width;
    final height = widget.height;
    return GestureDetector(
      onTap: widget.onTap,
      behavior: HitTestBehavior.opaque,
      child: ClipRRect(
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(radius),
          topRight: Radius.circular(radius),
        ),
        child: SizedBox(
          width: width,
          height: height,
          child: _url.isEmpty
              ? const ColoredBox(color: Color(0xFFF5F5F5))
              : AppNetworkImage(
                  url: _url,
                  fit: BoxFit.cover,
                  width: width,
                  height: height,
                  decodeWidthLogical: width,
                  decodeHeightLogical: height,
                  loadingBuilder: (context, child, loadingProgress) {
                    if (loadingProgress == null) return child;
                    return ColoredBox(
                      color: const Color(0xFFF5F5F5),
                      child: Center(
                        child: SizedBox(
                          width: healthDp(context, 28),
                          height: healthDp(context, 28),
                          child: CircularProgressIndicator(
                            strokeWidth: healthDp(context, 2),
                            color: const Color(0xFFFF5A8D),
                          ),
                        ),
                      ),
                    );
                  },
                  errorBuilder: (_, __, ___) {
                    final original = _originalUrl(widget.imageUrl);
                    if (!_usedOriginal &&
                        original.isNotEmpty &&
                        original != _url) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (!mounted) return;
                        setState(() {
                          _usedOriginal = true;
                          _url = original;
                        });
                      });
                      return const ColoredBox(color: Color(0xFFF5F5F5));
                    }
                    return ColoredBox(
                      color: const Color(0xFFF0F0F0),
                      child: Icon(
                        Icons.image_not_supported,
                        size: healthDp(context, 48),
                        color: Colors.grey,
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }
}
