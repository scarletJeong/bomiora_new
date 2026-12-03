import 'package:flutter/material.dart';
import '../../../../core/constants/app_assets.dart';
import '../../../common/widgets/mobile_layout_wrapper.dart';
import '../../../common/widgets/confirm_dialog.dart';
import '../../../common/widgets/app_alert_dialog.dart';
import '../../../common/widgets/app_toast_overlay.dart';
import '../../../common/widgets/centered_empty_state.dart';
import '../../../common/widgets/load_failure_notice.dart';
import '../../../health/health_common/health_responsive_scale.dart';
import '../../../health/health_common/widgets/health_app_bar.dart';
import '../../../../data/models/address/shipping_address.dart';
import '../../../../data/services/auth_service.dart';
import '../../../../data/services/address_service.dart';
import '../../../../data/models/user/user_model.dart';

/// 배송지 관리 화면
class AddressManagementScreen extends StatefulWidget {
  const AddressManagementScreen({super.key});

  @override
  State<AddressManagementScreen> createState() =>
      _AddressManagementScreenState();
}

class _AddressManagementScreenState extends State<AddressManagementScreen> {
  static const double _confirmDialogWidth = 272;
  static const int _pageSize = 4;

  UserModel? _currentUser;
  List<ShippingAddress> _addresses = [];
  bool _isLoadingAddresses = false;
  bool _loadFailed = false;
  int _visibleCount = _pageSize;

  @override
  void initState() {
    super.initState();
    _loadCurrentUser();
  }

  bool _isFormSuccess(dynamic result) {
    if (result == true) return true;
    if (result is Map && result['ok'] == true) return true;
    return false;
  }

  void _handleFormResult(dynamic result) {
    if (!_isFormSuccess(result)) return;
    _loadAddresses();
  }

  Future<void> _loadCurrentUser() async {
    final user = await AuthService.getUser();
    if (!mounted) return;

    setState(() {
      _currentUser = user;
    });

    if (user != null) {
      _loadAddresses();
    }
  }

  Future<void> _loadAddresses({bool forceRefresh = false}) async {
    if (_currentUser == null) return;
    final id = _currentUser!.id;
    final fresh = forceRefresh ? null : AddressService.peekFreshAddressList(id);
    if (fresh != null) {
      _loadFailed = false;
      _applyAddresses(fresh, loading: false);
      return;
    }
    if (!_isLoadingAddresses && mounted) {
      setState(() {
        _isLoadingAddresses = true;
        _loadFailed = false;
      });
    }

    final loaded = await AddressService.loadAddresses(
      id,
      forceRefresh: forceRefresh,
    );
    if (!mounted) return;
    if (!loaded.ok) {
      setState(() {
        _isLoadingAddresses = false;
        _loadFailed = true;
      });
      return;
    }
    _loadFailed = false;
    _applyAddresses(loaded.items, loading: false);
  }

  void _applyAddresses(List<Map<String, dynamic>> addresses,
      {required bool loading}) {
    final sorted = addresses.map(ShippingAddress.fromMap).toList();
    sorted.sort((a, b) {
      final ad = a.isDefault ? 0 : 1;
      final bd = b.isDefault ? 0 : 1;
      if (ad != bd) return ad.compareTo(bd);
      return (b.id ?? 0).compareTo(a.id ?? 0);
    });
    setState(() {
      _addresses = sorted;
      _isLoadingAddresses = loading;
      if (_visibleCount < _pageSize) {
        _visibleCount = _pageSize;
      } else if (_visibleCount > sorted.length && sorted.isNotEmpty) {
        _visibleCount = sorted.length;
      }
    });
  }

  Future<void> _goToRegister() async {
    if (_addresses.length >= 10) {
      if (!mounted) return;
      AppToastOverlay.showAlert(context, '배송지는 최대 10개까지 등록할 수 있습니다.');
      return;
    }

    final result = await Navigator.pushNamed(context, '/address/edit');
    if (!mounted) return;
    _handleFormResult(result);
  }

  Future<void> _goToEdit(ShippingAddress address) async {
    final result = await Navigator.pushNamed(
      context,
      '/address/edit',
      arguments: address,
    );
    if (!mounted) return;
    _handleFormResult(result);
  }

  Future<void> _deleteAddress(ShippingAddress address) async {
    if (_currentUser == null) return;
    final id = address.id;
    if (id == null) return;

    final isDefault = address.isDefault;
    if (isDefault) {
      await AppAlertDialog.show(
        context,
        title: '기본 배송지 삭제 불가',
        message: '다른 배송지를 기본 배송지로 \n설정 후 삭제해주세요.',
        width: _confirmDialogWidth,
      );
      return;
    }

    final confirmed = await ConfirmDialog.show(
      context,
      title: '배송지 삭제',
      message: '선택한 주소를 삭제하시겠습니까?',
      width: _confirmDialogWidth,
    );
    if (!confirmed) return;

    final result = await AddressService.deleteAddress(id, _currentUser!.id);
    if (!mounted) return;
    if (result['success'] == true) {
      setState(() {
        _addresses = _addresses.where((a) => a.id != id).toList();
        if (_visibleCount > _addresses.length) {
          _visibleCount =
              _addresses.length < _pageSize ? _pageSize : _addresses.length;
        }
      });
      AppToastOverlay.show(context, '배송지가 삭제됐어요.');
    } else {
      AppToastOverlay.showAlert(
        context,
        AddressService.failureToast(result['message']),
      );
    }
  }

  Widget _buildMoreButton() {
    final radius = BorderRadius.circular(healthDp(context, 10));
    return InkWell(
      onTap: () => setState(() {
        _visibleCount = (_visibleCount + _pageSize).clamp(0, _addresses.length);
      }),
      borderRadius: radius,
      child: Container(
        width: double.infinity,
        height: healthDp(context, 40),
        padding: EdgeInsets.all(healthDp(context, 10)),
        clipBehavior: Clip.antiAlias,
        alignment: Alignment.center,
        decoration: ShapeDecoration(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            side: BorderSide(
              width: healthDp(context, 1),
              color: const Color(0x7FD2D2D2),
            ),
            borderRadius: radius,
          ),
        ),
        child: Text(
          '더보기',
          textAlign: TextAlign.center,
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            color: const Color(0xFF898686),
            fontSize: healthSp(context, 16),
            fontFamily: 'Gmarket Sans TTF',
            fontWeight: FontWeight.w500,
            height: 1,
          ),
        ),
      ),
    );
  }

  Widget _buildAddAddressButton() {
    final radius = BorderRadius.circular(healthDp(context, 50));
    final iconSize = healthDp(context, 12);
    return InkWell(
      onTap: _goToRegister,
      borderRadius: radius,
      child: Container(
        width: double.infinity,
        height: healthDp(context, 44),
        alignment: Alignment.center,
        decoration: ShapeDecoration(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            side: BorderSide(
              width: healthDp(context, 1.5),
              color: const Color(0xFFFF5A8D),
            ),
            borderRadius: radius,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: iconSize,
              height: iconSize,
              child: const CustomPaint(
                painter: _AddAddressPlusPainter(
                  color: Color(0xFFFF5A8D),
                ),
              ),
            ),
            SizedBox(width: healthDp(context, 4)),
            Text(
              '배송지 신규입력',
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                color: const Color(0xFFFF5A8D),
                fontSize: healthSp(context, 12),
                fontFamily: 'Gmarket Sans TTF',
                fontWeight: FontWeight.w500,
                height: 1.0,
                leadingDistribution: TextLeadingDistribution.even,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCardActionButton({
    required String label,
    required Color labelColor,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(healthDp(context, 8)),
      child: Container(
        padding: EdgeInsets.symmetric(
          horizontal: healthDp(context, 10),
          vertical: healthDp(context, 8),
        ),
        clipBehavior: Clip.antiAlias,
        decoration: ShapeDecoration(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            side: BorderSide(
              width: healthDp(context, 1),
              color: const Color(0x7FD2D2D2),
            ),
            borderRadius: BorderRadius.circular(healthDp(context, 8)),
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            color: labelColor,
            fontSize: healthSp(context, 12),
            fontFamily: 'Gmarket Sans TTF',
            fontWeight: FontWeight.w500,
            height: 1.0,
          ),
        ),
      ),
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
      child: MobileAppLayoutWrapper(
        appBar: HealthAppBar(
          title: '배송지 관리',
          leadingIconSize: healthDp(context, 24),
        ),
        child: DefaultTextStyle.merge(
          style: const TextStyle(fontFamily: 'Gmarket Sans TTF'),
          child: _isLoadingAddresses
              ? Center(
                  child: SizedBox(
                    width: healthDp(context, 36),
                    height: healthDp(context, 36),
                    child: const CircularProgressIndicator(
                      color: Color(0xFFFF5A8D),
                    ),
                  ),
                )
              : _loadFailed
                  ? Center(
                      child: LoadFailureNotice(
                        message: '배송지를 불러오지 못했습니다.',
                        onRetry: () => _loadAddresses(forceRefresh: true),
                      ),
                    )
                  : _currentUser == null
                      ? CenteredEmptyState(
                          iconWidget: CenteredEmptyState.assetIcon(
                            context,
                            AppAssets.emptyAddressIcon,
                          ),
                          message: '로그인 후 이용 가능합니다.',
                          trailing: CenteredEmptyState.loginButtonTrailing(
                            context,
                            onPressed: () async {
                              await Navigator.pushNamed(context, '/login');
                              if (!mounted) return;
                              await _loadCurrentUser();
                            },
                          ),
                        )
                      : LayoutBuilder(
                          builder: (context, constraints) {
                            final contentPadding = EdgeInsets.fromLTRB(
                              healthDp(context, 20),
                              healthDp(context, 10),
                              healthDp(context, 20),
                              healthDp(context, 10),
                            );

                            if (_addresses.isEmpty) {
                              return Stack(
                                fit: StackFit.expand,
                                children: [
                                  Padding(
                                    padding: contentPadding,
                                    child: Align(
                                      alignment: Alignment.topCenter,
                                      child: _buildAddAddressButton(),
                                    ),
                                  ),
                                  PageCenteredEmptyOverlay(
                                    child: CenteredEmptyState(
                                      iconWidget: CenteredEmptyState.assetIcon(
                                        context,
                                        AppAssets.emptyAddressIcon,
                                      ),
                                      message: '등록된 배송지가 없습니다',
                                      subtitle: '배송지를 등록해주세요',
                                    ),
                                  ),
                                ],
                              );
                            }

                            final visibleAddresses =
                                _addresses.length <= _visibleCount
                                    ? _addresses
                                    : _addresses.take(_visibleCount).toList();
                            final showMoreButton =
                                _addresses.length > _visibleCount;

                            return SingleChildScrollView(
                              padding: contentPadding,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _buildAddAddressButton(),
                                  SizedBox(height: healthDp(context, 20)),
                                  ...visibleAddresses
                                      .asMap()
                                      .entries
                                      .map((entry) {
                                    final isLast = entry.key ==
                                            visibleAddresses.length - 1 &&
                                        !showMoreButton;
                                    return Padding(
                                      padding: EdgeInsets.only(
                                        bottom:
                                            isLast ? 0 : healthDp(context, 10),
                                      ),
                                      child: _buildAddressCard(entry.value),
                                    );
                                  }),
                                  if (showMoreButton) _buildMoreButton(),
                                ],
                              ),
                            );
                          },
                        ),
        ),
      ),
    );
  }

  Widget _buildAddressCard(ShippingAddress address) {
    final String subject = address.subject.trim();
    final String recipient = address.name.trim();
    final String phone = address.phone.trim();
    final String address1 = address.addr1.trim();
    final String detail = address.detailAddress;
    final bool isDefault = address.isDefault;

    final titleName = recipient.isEmpty ? '수령인' : recipient;
    final titleText = subject.isEmpty ? titleName : '$titleName ($subject)';
    final fullAddress = detail.isEmpty ? address1 : '$address1 $detail';

    const bodyStyle = TextStyle(
      color: Color(0xFF898686),
      fontSize: 12,
      fontFamily: 'Gmarket Sans TTF',
      fontWeight: FontWeight.w500,
    );

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(healthDp(context, 10)),
      decoration: ShapeDecoration(
        color: isDefault ? const Color(0x0CFF5A8D) : Colors.white,
        shape: RoundedRectangleBorder(
          side: BorderSide(
            width: healthDp(context, 1),
            color:
                isDefault ? const Color(0xFFFF5A8D) : const Color(0x7FD2D2D2),
          ),
          borderRadius: BorderRadius.circular(healthDp(context, 12)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  titleText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: const Color(0xFF1A1A1A),
                    fontSize: healthSp(context, 14),
                    fontFamily: 'Gmarket Sans TTF',
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
              if (isDefault) ...[
                SizedBox(width: healthDp(context, 4)),
                Container(
                  padding: EdgeInsets.all(healthDp(context, 5)),
                  decoration: ShapeDecoration(
                    color: const Color(0x0CFF5A8D),
                    shape: RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.circular(healthDp(context, 50)),
                    ),
                  ),
                  child: Text(
                    '기본배송지',
                    style: TextStyle(
                      color: const Color(0xFFFF5A8D),
                      fontSize: healthSp(context, 10),
                      fontFamily: 'Gmarket Sans TTF',
                      fontWeight: FontWeight.w500,
                      height: 1.0,
                    ),
                  ),
                ),
              ],
            ],
          ),
          SizedBox(height: healthDp(context, 10)),
          if (phone.isNotEmpty) ...[
            Text(
              phone,
              style: bodyStyle.copyWith(fontSize: healthSp(context, 12)),
            ),
            SizedBox(height: healthDp(context, 5)),
          ],
          Text(
            fullAddress.isEmpty ? '-' : fullAddress,
            style: bodyStyle.copyWith(fontSize: healthSp(context, 12)),
          ),
          SizedBox(height: healthDp(context, 10)),
          Container(
            width: double.infinity,
            height: healthDp(context, 1),
            color: const Color(0x7FD2D2D2),
          ),
          SizedBox(height: healthDp(context, 10)),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              _buildCardActionButton(
                label: '삭제',
                labelColor: const Color(0xFF898686),
                onTap: () => _deleteAddress(address),
              ),
              SizedBox(width: healthDp(context, 5)),
              _buildCardActionButton(
                label: '수정',
                labelColor: const Color(0xFFFF5A8D),
                onTap: () => _goToEdit(address),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AddAddressPlusPainter extends CustomPainter {
  const _AddAddressPlusPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    final cx = size.width / 2;
    final cy = size.height / 2;
    final arm = size.shortestSide / 2 - paint.strokeWidth / 2;
    canvas.drawLine(Offset(cx - arm, cy), Offset(cx + arm, cy), paint);
    canvas.drawLine(Offset(cx, cy - arm), Offset(cx, cy + arm), paint);
  }

  @override
  bool shouldRepaint(covariant _AddAddressPlusPainter oldDelegate) =>
      oldDelegate.color != color;
}
