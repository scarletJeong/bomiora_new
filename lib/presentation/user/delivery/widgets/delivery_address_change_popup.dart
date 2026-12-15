import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/logging/failure_log.dart';
import '../../../common/widgets/app_toast_overlay.dart';
import '../../../common/widgets/daum_postcode_search_dialog.dart';
import '../../../health/health_common/health_responsive_scale.dart';
import '../../../../core/utils/node_value_parser.dart';
import '../../../../data/models/delivery/delivery_model.dart';
import '../../../../data/services/address_service.dart';
import '../../../../data/services/auth_service.dart';
import '../../../../data/services/delivery_service.dart' as order_service;

const String _kFont = 'Gmarket Sans TTF';
const Color _kPink = Color(0xFFFF5A8D);
const Color _kInk = Color(0xFF1A1A1A);
const Color _kMuted = Color(0xFF898686);
const Color _kAddrMuted = Color(0xFF898686);
const Color _kBorder = Color(0xFFD2D2D2);
const Color _kFieldFill = Color(0xFFF8FAFC);
const Color _kSelectedBg = Color(0x0CFF5A8D);
const Color _kSelectedBorder = Color(0xFFFF5A8D);
const Color _kChipTint = Color(0x0CFF5A8D);
const Color _kReadonlyFill = Color(0xFFF8F8F8);

enum _SubjectPreset { none, home, office, custom }

enum _PopupPage { list, form }

/// 주문 배송지 변경 팝업.
///
/// 목록 / 신규·수정 폼이 **동일 고정 크기** 안에서 페이지 전환됩니다.
class DeliveryAddressChangePopup extends StatefulWidget {
  final String orderId;

  /// 이미 알고 있는 주문 수령지 (목록/상세에서 넘기면 주문상세 API 생략)
  final String? recipientName;
  final String? recipientPhone;
  final String? recipientAddress;
  final String? recipientAddressDetail;

  const DeliveryAddressChangePopup({
    super.key,
    required this.orderId,
    this.recipientName,
    this.recipientPhone,
    this.recipientAddress,
    this.recipientAddressDetail,
  });

  @override
  State<DeliveryAddressChangePopup> createState() =>
      _DeliveryAddressChangePopupState();
}

class _DeliveryAddressChangePopupState extends State<DeliveryAddressChangePopup>
    with SingleTickerProviderStateMixin {
  bool _isLoading = true;
  bool _listFailed = false;
  bool _needsLogin = false;
  bool _isSubmitting = false;
  List<Map<String, dynamic>> _addresses = [];
  int? _selectedAddressId;

  _PopupPage _page = _PopupPage.list;
  Map<String, dynamic>? _editingAddress;

  final _pageController = PageController();
  final _formScrollController = ScrollController();
  final _addr2FieldKey = GlobalKey();
  final _subjectFocusNode = FocusNode();
  final _nameFocusNode = FocusNode();
  final _phoneFocusNode = FocusNode();
  final _addr2FocusNode = FocusNode();
  final _subjectController = TextEditingController();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _zipController = TextEditingController();
  final _addr1Controller = TextEditingController();
  final _addr2Controller = TextEditingController();
  String _addr3 = '';
  String _jibeon = '';

  _SubjectPreset _subjectPreset = _SubjectPreset.none;
  bool _isDefault = false;
  bool _wasDefault = false;

  late final AnimationController _pulseCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );
  Set<String> _pulseFields = {};

  bool get _isEditForm => _editingAddress != null;

  String get _formTitle => _isEditForm ? '배송지 수정' : '배송지 신규 입력';

  @override
  void initState() {
    super.initState();
    _nameController.addListener(_onFormChanged);
    _phoneController.addListener(_onFormChanged);
    _addr1Controller.addListener(_onFormChanged);
    _addr2Controller.addListener(_onFormChanged);
    _subjectController.addListener(_onFormChanged);
    _addr2FocusNode.addListener(_onAddr2FocusChanged);
    _loadData();
  }

  void _onFormChanged() {
    if (mounted) setState(() {});
  }

  void _onAddr2FocusChanged() {
    if (_addr2FocusNode.hasFocus) {
      _scrollToAddr2Field(alignment: 0.08);
    }
  }

  /// 상세주소 입력칸이 키패드 위에 보이도록 폼을 스크롤
  Future<void> _scrollToAddr2Field({double alignment = 0.08}) async {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (!mounted) return;
    final target = _addr2FieldKey.currentContext;
    if (target == null) {
      if (_formScrollController.hasClients) {
        await _formScrollController.animateTo(
          _formScrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      }
      return;
    }
    await Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      alignment: alignment,
    );
  }

  /// 주소검색 종료 후: 상세주소 노출 → 스크롤 → 키패드 오픈
  Future<void> _focusDetailAddressAfterSearch() async {
    // setState로 상세주소 칸이 그려질 때까지 대기
    await Future<void>.delayed(const Duration(milliseconds: 80));
    if (!mounted) return;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;

    await _scrollToAddr2Field(alignment: 0.05);
    if (!mounted) return;

    _addr2FocusNode.requestFocus();

    // 키패드가 올라온 뒤 한 번 더 올려 상세주소가 키패드 위에 오도록
    await Future<void>.delayed(const Duration(milliseconds: 380));
    if (!mounted || !_addr2FocusNode.hasFocus) return;
    await _scrollToAddr2Field(alignment: 0.05);
  }

  void _moveFocus(FocusNode next) {
    FocusScope.of(context).requestFocus(next);
  }

  @override
  void dispose() {
    _nameController.removeListener(_onFormChanged);
    _phoneController.removeListener(_onFormChanged);
    _addr1Controller.removeListener(_onFormChanged);
    _addr2Controller.removeListener(_onFormChanged);
    _subjectController.removeListener(_onFormChanged);
    _addr2FocusNode.removeListener(_onAddr2FocusChanged);
    _pageController.dispose();
    _formScrollController.dispose();
    _subjectFocusNode.dispose();
    _nameFocusNode.dispose();
    _phoneFocusNode.dispose();
    _addr2FocusNode.dispose();
    _subjectController.dispose();
    _nameController.dispose();
    _phoneController.dispose();
    _zipController.dispose();
    _addr1Controller.dispose();
    _addr2Controller.dispose();
    _pulseCtrl.stop();
    _pulseCtrl.dispose();
    super.dispose();
  }

  /// 제목 + 신규입력 + 카드 3개 분량 + 푸터 (스케일 적용, 고정)
  double _fixedPopupHeight(BuildContext context) {
    final pad = healthDp(context, 20);
    final titleH = healthDp(context, 30);
    final addH = healthDp(context, 42);
    final cardH = healthDp(context, 112);
    final cardGap = healthDp(context, 8);
    final listViewport = cardH * 3 + cardGap * 2;
    final footer = healthDp(context, 50);
    return pad +
        titleH +
        healthDp(context, 16) +
        addH +
        healthDp(context, 12) +
        listViewport +
        healthDp(context, 12) +
        footer;
  }

  int? _asAddressId(dynamic value) {
    if (value is int) return value;
    return int.tryParse('$value');
  }

  bool _hasAddressId(int? id) =>
      id != null && _addresses.any((a) => _asAddressId(a['adId']) == id);

  static String _normText(String value) =>
      value.replaceAll(RegExp(r'\s+'), '').trim();

  Future<void> _loadData({
    int? preferSelectId,
    bool matchOrder = true,
    bool forceRefresh = false,
  }) async {
    final user = await AuthService.getUser();
    if (user == null) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _needsLogin = true;
        _listFailed = false;
      });
      AppToastOverlay.showAlert(context, '로그인이 필요합니다.');
      return;
    }

    final loaded = await AddressService.loadAddresses(
      user.id,
      forceRefresh: forceRefresh,
    );
    if (!mounted) return;
    if (!loaded.ok) {
      final keepList = _addresses.isNotEmpty;
      setState(() {
        _isLoading = false;
        _needsLogin = false;
        _listFailed = !keepList;
      });
      if (keepList) {
        AppToastOverlay.showAlert(context, '배송지를 불러오지 못했습니다.');
      }
      return;
    }

    _addresses = loaded.items;
    _listFailed = false;
    _needsLogin = false;

    // 현재 주문과 매칭되는 배송지를 맨 위로 올림
    final initialMatchedId = _matchAddressIdFromSnapshot(
      name: widget.recipientName ?? '',
      phone: widget.recipientPhone ?? '',
      addr1: widget.recipientAddress ?? '',
      addr2: widget.recipientAddressDetail ?? '',
    );
    if (initialMatchedId != null) {
      final idx = _addresses
          .indexWhere((a) => _asAddressId(a['adId']) == initialMatchedId);
      if (idx > 0) {
        final item = _addresses.removeAt(idx);
        _addresses.insert(0, item);
      }
    }

    if (preferSelectId != null && _hasAddressId(preferSelectId)) {
      _selectedAddressId = preferSelectId;
    } else {
      _selectedAddressId = _pickInitialAddressId();
    }
    setState(() => _isLoading = false);

    // 신규/수정 직후 강제 선택이 있으면 주문 매칭으로 덮지 않음
    if (!matchOrder || preferSelectId != null) return;

    // 주문 수령지 매칭은 UI 표시 후 백그라운드에서 보정
    final matchedId = await _matchOrderAddressId(user.id);
    if (!mounted || matchedId == null) return;
    if (_hasAddressId(matchedId)) {
      if (_selectedAddressId != matchedId) {
        setState(() => _selectedAddressId = matchedId);
      }

      // 백그라운드 매칭 시에도 해당 배송지를 상단으로 이동
      final idx =
          _addresses.indexWhere((a) => _asAddressId(a['adId']) == matchedId);
      if (idx > 0) {
        setState(() {
          final item = _addresses.removeAt(idx);
          _addresses.insert(0, item);
        });
      }
    }
  }

  int? _pickInitialAddressId() {
    if (_addresses.isEmpty) return null;
    if (_hasAddressId(_selectedAddressId)) return _selectedAddressId;

    // 지금 주문에 적용된 수령지만 선택. 기본배송지는 그 주소와 같을 때만 선택된다.
    return _matchAddressIdFromSnapshot(
      name: widget.recipientName ?? '',
      phone: widget.recipientPhone ?? '',
      addr1: widget.recipientAddress ?? '',
      addr2: widget.recipientAddressDetail ?? '',
    );
  }

  int? _matchAddressIdFromSnapshot({
    required String name,
    required String phone,
    required String addr1,
    required String addr2,
  }) {
    final oName = name.trim();
    final oPhone = phone.replaceAll(RegExp(r'[^0-9]'), '');
    final oAddr1 = _normText(addr1);
    final oAddr2 = _normText(addr2);
    if (oName.isEmpty && oPhone.isEmpty && oAddr1.isEmpty) return null;

    int? bestId;
    var bestScore = 0;
    for (final a in _addresses) {
      final aName = (a['adName'] ?? '').toString().trim();
      final aPhone = (a['adHp'] ?? a['adTel'] ?? '')
          .toString()
          .replaceAll(RegExp(r'[^0-9]'), '');
      final a1 = _normText((a['adAddr1'] ?? '').toString());
      final a2 = _normText((a['adAddr2'] ?? '').toString());
      final id = _asAddressId(a['adId']);
      if (id == null) continue;

      final nameOk = oName.isEmpty || oName == aName;
      final phoneOk = oPhone.isEmpty || oPhone == aPhone;
      if (!nameOk || !phoneOk) continue;

      final score = _addressMatchScore(
        orderAddr1: oAddr1,
        orderAddr2: oAddr2,
        cardAddr1: a1,
        cardAddr2: a2,
      );
      if (score > bestScore) {
        bestScore = score;
        bestId = id;
      }
    }
    return bestId;
  }

  /// 이름·전화번호만 같고 주소가 다른 카드(기본배송지)는 선택하지 않습니다.
  static int _addressMatchScore({
    required String orderAddr1,
    required String orderAddr2,
    required String cardAddr1,
    required String cardAddr2,
  }) {
    if (orderAddr1.isEmpty && orderAddr2.isEmpty) return 0;
    if (orderAddr1 == cardAddr1 && orderAddr2 == cardAddr2) return 100;
    if (orderAddr1 == cardAddr1 && (orderAddr2.isEmpty || cardAddr2.isEmpty)) {
      return 80;
    }
    final combined = '$cardAddr1$cardAddr2';
    if (orderAddr1.isNotEmpty && orderAddr1 == combined) return 90;
    if (orderAddr1.isNotEmpty &&
        cardAddr1.isNotEmpty &&
        orderAddr1.startsWith(cardAddr1)) {
      final rest = orderAddr1.substring(cardAddr1.length);
      if (cardAddr2.isNotEmpty && rest.contains(cardAddr2)) return 70;
    }
    return 0;
  }

  /// 주문에 현재 적용된 배송지와 동일한 주소 카드 id를 찾습니다.
  Future<int?> _matchOrderAddressId(String mbId) async {
    final fromSnapshot = _matchAddressIdFromSnapshot(
      name: widget.recipientName ?? '',
      phone: widget.recipientPhone ?? '',
      addr1: widget.recipientAddress ?? '',
      addr2: widget.recipientAddressDetail ?? '',
    );
    if (fromSnapshot != null) return fromSnapshot;

    final orderId = widget.orderId.trim();
    if (orderId.isEmpty) return null;

    try {
      final result = await order_service.OrderService.getOrderDetail(
        odId: orderId,
        mbId: mbId,
      );
      if (result['success'] != true) return null;
      final order = result['order'];
      if (order is! OrderDetailModel) return null;

      return _matchAddressIdFromSnapshot(
        name: order.recipientName,
        phone: order.recipientPhone,
        addr1: order.recipientAddress,
        addr2: order.recipientAddressDetail,
      );
    } catch (_) {
      return null;
    }
  }

  void _resetForm() {
    _subjectController.clear();
    _nameController.clear();
    _phoneController.clear();
    _zipController.clear();
    _addr1Controller.clear();
    _addr2Controller.clear();
    _addr3 = '';
    _jibeon = '';
    _subjectPreset = _SubjectPreset.none;
    _isDefault = false;
    _wasDefault = false;
    _pulseFields = {};
    _editingAddress = null;
  }

  void _loadFormFromExisting(Map<String, dynamic> m) {
    _editingAddress = m;
    _nameController.text = (m['adName'] ?? '').toString().trim();
    _phoneController.text = (m['adHp'] ?? m['adTel'] ?? '').toString().trim();
    final z1 = (m['adZip1'] ?? '').toString().replaceAll(RegExp(r'\D'), '');
    final z2 = (m['adZip2'] ?? '').toString().replaceAll(RegExp(r'\D'), '');
    _zipController.text = z1.length >= 5 ? z1 : '$z1$z2';
    _addr1Controller.text = (m['adAddr1'] ?? '').toString().trim();
    _addr2Controller.text = (m['adAddr2'] ?? '').toString().trim();
    _addr3 = (m['adAddr3'] ?? '').toString().trim();
    _jibeon = (m['adJibeon'] ?? '').toString().trim();
    _isDefault = m['adDefault'] == 1;
    _wasDefault = _isDefault;

    final subject = (m['adSubject'] ?? '').toString().trim();
    if (subject.isEmpty) {
      _subjectPreset = _SubjectPreset.none;
      _subjectController.clear();
    } else if (subject == '집') {
      _subjectPreset = _SubjectPreset.home;
      _subjectController.text = '집';
    } else if (subject == '회사') {
      _subjectPreset = _SubjectPreset.office;
      _subjectController.text = '회사';
    } else {
      _subjectPreset = _SubjectPreset.custom;
      _subjectController.text = subject;
    }
  }

  Future<void> _goToForm({Map<String, dynamic>? existing}) async {
    setState(() {
      if (existing != null) {
        _loadFormFromExisting(existing);
      } else {
        _resetForm();
      }
      _page = _PopupPage.form;
    });
    await _pageController.animateToPage(
      1,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _goToList() async {
    await _pageController.animateToPage(
      0,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
    if (!mounted) return;
    setState(() {
      _page = _PopupPage.list;
      _resetForm();
    });
  }

  Future<void> _changeOrderAddress(int addressId) async {
    final user = await AuthService.getUser();
    if (user == null) {
      if (!mounted) return;
      AppToastOverlay.showAlert(context, '로그인이 필요합니다.');
      return;
    }

    // 저장 응답을 기다리지 않고 바로 닫는다. 결과(`saved`: 성공이면 null,
    // 실패면 사유)는 호출 측이 받아 화면을 먼저 바꾼 뒤 실패 시 되돌린다.
    Map<String, dynamic>? selected;
    for (final a in _addresses) {
      if (_asAddressId(a['adId']) == addressId) {
        selected = a;
        break;
      }
    }
    final orderId = widget.orderId;
    final saved = _saveInBackground(
      orderId: orderId,
      mbId: user.id,
      addressId: addressId,
    );
    Navigator.pop(context, <String, Object>{
      'recipientName': (selected?['adName'] ?? '').toString().trim(),
      'recipientPhone': (selected?['adHp'] ?? '').toString().trim(),
      'recipientAddress': (selected?['adAddr1'] ?? '').toString().trim(),
      'recipientAddressDetail': [
        (selected?['adAddr2'] ?? '').toString().trim(),
        (selected?['adAddr3'] ?? '').toString().trim(),
      ].where((e) => e.isNotEmpty).join(' '),
      'saved': saved,
    });
  }

  /// 성공이면 null, 실패면 사용자에게 보여 줄 사유.
  static Future<String?> _saveInBackground({
    required String orderId,
    required String mbId,
    required int addressId,
  }) async {
    const fallback = '배송지를 바꾸지 못했습니다.';
    try {
      final result = await order_service.OrderService.changeDeliveryAddress(
        odId: orderId,
        mbId: mbId,
        addressId: addressId,
      );
      if (result['success'] == true) return null;

      final reason = result['message']?.toString().trim() ?? '';
      await FailureLog.record(
        code: 'order.address',
        mbId: mbId,
        reason: reason.isEmpty ? fallback : reason,
        detail: {'odId': orderId, 'addressId': addressId},
      );
      return reason.isEmpty ? fallback : reason;
    } catch (e) {
      await FailureLog.record(
        code: 'order.address',
        mbId: mbId,
        reason: e.toString(),
        detail: {'odId': orderId, 'addressId': addressId},
      );
      return fallback;
    }
  }

  Future<void> _submitList() async {
    if (_selectedAddressId == null || _isSubmitting) return;
    setState(() => _isSubmitting = true);
    try {
      await _changeOrderAddress(_selectedAddressId!);
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  /// 이름·연락처·상세주소(+기본주소) 필수. 하나라도 비면 저장/수정 불가.
  bool get _isFormComplete {
    if (_nameController.text.trim().isEmpty) return false;
    if (_phoneController.text.trim().isEmpty) return false;
    if (_addr1Controller.text.trim().isEmpty) return false;
    if (_addr2Controller.text.trim().isEmpty) return false;
    if (_subjectPreset == _SubjectPreset.custom &&
        _subjectController.text.trim().isEmpty) {
      return false;
    }
    return true;
  }

  Future<void> _submitForm() async {
    if (_isSubmitting) return;
    if (!_isFormComplete) {
      final nameEmpty = _nameController.text.trim().isEmpty;
      final phoneEmpty = _phoneController.text.trim().isEmpty;
      final addressEmpty = _addr1Controller.text.trim().isEmpty;
      final addr2Empty = _addr2Controller.text.trim().isEmpty;
      final subjectEmpty = _subjectPreset == _SubjectPreset.custom &&
          _subjectController.text.trim().isEmpty;
      await _triggerPulse({
        if (nameEmpty) 'name',
        if (phoneEmpty) 'phone',
        if (addressEmpty) 'address',
        if (addr2Empty) 'addr2',
        if (subjectEmpty) 'subject',
      });
      return;
    }

    final phoneDigits = _phoneController.text.replaceAll(RegExp(r'[^0-9]'), '');
    if (phoneDigits.length != 11) {
      await _triggerPulse({'phone'});
      if (!mounted) return;
      AppToastOverlay.showAlert(context, '연락처 11자리를 확인해 주세요.');
      return;
    }

    final wasEdit = _isEditForm;
    setState(() => _isSubmitting = true);
    try {
      final user = await AuthService.getUser();
      if (user == null) {
        if (mounted) {
          AppToastOverlay.showAlert(context, '로그인이 필요합니다.');
        }
        return;
      }

      final subject = _subjectPreset == _SubjectPreset.none
          ? ''
          : _subjectController.text.trim();

      final zipDigits =
          _zipController.text.trim().replaceAll(RegExp(r'\D'), '');
      final zip1 =
          zipDigits.length >= 5 ? zipDigits.substring(0, 3) : zipDigits;
      final zip2 = zipDigits.length >= 5 ? zipDigits.substring(3) : '';
      final payload = {
        'mbId': user.id,
        'adSubject': subject,
        'adDefault': _isDefault ? 1 : 0,
        'ad_default': _isDefault ? 1 : 0,
        'adName': _nameController.text.trim(),
        'adTel': _phoneController.text.trim(),
        'adHp': _phoneController.text.trim(),
        'adZip1': zip1,
        'adZip2': zip2,
        'adAddr1': _addr1Controller.text.trim(),
        'adAddr2': _addr2Controller.text.trim(),
        'adAddr3': _addr3.trim(),
        'adJibeon': _jibeon.trim(),
        'adMemo': '',
      };

      final editingId = _asAddressId(_editingAddress?['adId']);
      final result = wasEdit
          ? await AddressService.updateAddress(editingId!, payload)
          : await AddressService.addAddress(payload);

      if (!mounted) return;
      if (result['success'] != true) {
        AppToastOverlay.showAlert(context, '배송지를 저장하지 못했습니다.');
        return;
      }

      int? addressId;
      if (wasEdit) {
        addressId = editingId;
      } else {
        final raw = result['data'];
        if (raw is Map) {
          addressId = NodeValueParser.asInt(raw['adId'] ?? raw['ad_id']);
        }
      }

      setState(() => _isLoading = true);
      // 신규/수정한 배송지를 목록에서 선택 상태로 유지
      await _loadData(preferSelectId: addressId, matchOrder: false);
      if (!mounted) return;
      if (!_hasAddressId(_selectedAddressId) &&
          !wasEdit &&
          _addresses.isNotEmpty) {
        setState(() {
          _selectedAddressId = _asAddressId(_addresses.last['adId']);
        });
      }
      if (!mounted) return;

      // 배송지 변경 모드에서는 신규입력/수정 완료 시 즉시 주문 수령지로 적용하고 팝업 종료
      if (addressId != null) {
        await _changeOrderAddress(addressId);
        return;
      }

      final defaultChanged = _isDefault && !_wasDefault;
      await _goToList();
      if (!mounted) return;
      AppToastOverlay.show(
        context,
        defaultChanged
            ? '기본배송지가 변경되었어요.'
            : (wasEdit ? '배송지를 수정했습니다.' : '배송지를 추가했습니다.'),
      );
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  void _onCancel() {
    if (_page == _PopupPage.form) {
      _goToList();
      return;
    }
    Navigator.pop(context, false);
  }

  void _onConfirm() {
    if (_page == _PopupPage.form) {
      _submitForm();
      return;
    }
    _submitList();
  }

  Future<void> _triggerPulse(Set<String> fields) async {
    setState(() => _pulseFields = fields);
    for (var i = 0; i < 3; i++) {
      if (!mounted) return;
      await _pulseCtrl.forward(from: 0);
      if (!mounted) return;
      await _pulseCtrl.reverse();
    }
    if (mounted) setState(() => _pulseFields = {});
  }

  static String _formatPostalCodeDisplay(String postalCode) {
    return postalCode.replaceAll(RegExp(r'[^0-9]'), '').trim();
  }

  Future<void> _openAddressSearch() async {
    // 검색 중에는 기존 키패드 숨김
    FocusScope.of(context).unfocus();

    final selected = await showDaumPostcodeSearchDialog(context);
    if (!mounted || selected == null) return;

    final parsed = daumSelectedAddress(selected);

    setState(() {
      _zipController.text = _formatPostalCodeDisplay(parsed.postalCode);
      _addr1Controller.text = parsed.address;
      _addr2Controller.clear();
      _addr3 = parsed.addr3;
      _jibeon = parsed.jibeon;
      if (_pulseFields.contains('address')) {
        _pulseFields = {..._pulseFields}..remove('address');
      }
    });

    // 다이얼로그 완전히 닫힌 뒤 상세주소 포커스 + 키패드
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusDetailAddressAfterSearch();
    });
  }

  // —— UI bits ——

  Widget _buildAddButton(BuildContext context) {
    return InkWell(
      onTap: () => _goToForm(),
      borderRadius: BorderRadius.circular(healthDp(context, 8)),
      child: Container(
        width: double.infinity,
        height: healthDp(context, 35),
        clipBehavior: Clip.antiAlias,
        decoration: ShapeDecoration(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            side: BorderSide(width: healthDp(context, 1), color: _kBorder),
            borderRadius: BorderRadius.circular(healthDp(context, 8)),
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          '+ 배송지 신규입력',
          style: TextStyle(
            color: _kMuted,
            fontSize: healthSp(context, 10),
            fontFamily: _kFont,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _buildEditButton(BuildContext context, Map<String, dynamic> a) {
    return InkWell(
      onTap: () => _goToForm(existing: a),
      borderRadius: BorderRadius.circular(healthDp(context, 4)),
      child: Container(
        width: healthDp(context, 44),
        height: healthDp(context, 24),
        clipBehavior: Clip.antiAlias,
        decoration: ShapeDecoration(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            side: BorderSide(width: healthDp(context, 1), color: _kBorder),
            borderRadius: BorderRadius.circular(healthDp(context, 4)),
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          '수정',
          style: TextStyle(
            color: _kBorder,
            fontSize: healthSp(context, 11),
            fontFamily: _kFont,
            fontWeight: FontWeight.w500,
            height: 1.0,
          ),
        ),
      ),
    );
  }

  Widget _buildAddressCard(BuildContext context, Map<String, dynamic> a) {
    final adId = _asAddressId(a['adId']);
    final selected = _selectedAddressId != null && _selectedAddressId == adId;
    final subject = (a['adSubject'] ?? '').toString().trim();
    final name = (a['adName'] ?? '').toString().trim();
    final title = subject.isNotEmpty ? '$name($subject)' : name;
    final phone = (a['adHp'] ?? '').toString().trim();
    final fullAddress = [
      (a['adAddr1'] ?? '').toString().trim(),
      (a['adAddr2'] ?? '').toString().trim(),
      (a['adAddr3'] ?? '').toString().trim(),
    ].where((e) => e.isNotEmpty).join(' ');
    final isDefault = a['adDefault'] == 1;

    return InkWell(
      onTap:
          adId == null ? null : () => setState(() => _selectedAddressId = adId),
      borderRadius: BorderRadius.circular(healthDp(context, 12)),
      child: Container(
        width: double.infinity,
        clipBehavior: Clip.antiAlias,
        decoration: ShapeDecoration(
          color: selected ? _kSelectedBg : Colors.white,
          shape: RoundedRectangleBorder(
            side: BorderSide(
              width: healthDp(context, 1),
              color: selected ? _kSelectedBorder : _kBorder,
            ),
            borderRadius: BorderRadius.circular(healthDp(context, 12)),
          ),
        ),
        child: Stack(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(
                healthDp(context, 12),
                healthDp(context, 12),
                isDefault ? healthDp(context, 72) : healthDp(context, 12),
                healthDp(context, 12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title.isEmpty ? '수령인' : title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: const Color(0xFF1A1A1A),
                            fontSize: healthSp(context, 14),
                            fontFamily: _kFont,
                            fontWeight: FontWeight.w500,
                            height: 1.0,
                          ),
                        ),
                        SizedBox(height: healthDp(context, 8)),
                        if (phone.isNotEmpty) ...[
                          Text(
                            phone,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: _kAddrMuted,
                              fontSize: healthSp(context, 12),
                              fontFamily: _kFont,
                              fontWeight: FontWeight.w500,
                              height: 1.0,
                            ),
                          ),
                          SizedBox(height: healthDp(context, 4)),
                        ],
                        Text(
                          fullAddress.isEmpty ? '-' : fullAddress,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: _kAddrMuted,
                            fontSize: healthSp(context, 12),
                            fontFamily: _kFont,
                            fontWeight: FontWeight.w500,
                            height: 1.3,
                          ),
                        ),
                        SizedBox(height: healthDp(context, 8)),
                        _buildEditButton(context, a),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (isDefault)
              Positioned(
                top: healthDp(context, 10),
                right: healthDp(context, 10),
                child: _defaultBadge(context),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildListPage(BuildContext context) {
    final pad20 = healthDp(context, 20);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(pad20, pad20, pad20, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '배송지 변경',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: _kInk,
                  fontSize: healthSp(context, 20),
                  fontFamily: _kFont,
                  fontWeight: FontWeight.w700,
                ),
              ),
              SizedBox(height: healthDp(context, 16)),
              _buildAddButton(context),
              SizedBox(height: healthDp(context, 12)),
            ],
          ),
        ),
        Expanded(
          child: _isLoading
              ? const Center(
                  child:
                      CircularProgressIndicator(color: const Color(0xFFFF5A8D)))
              : _addresses.isEmpty
                  ? Center(
                      child: _listFailed
                          ? Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '배송지를 불러오지 못했습니다.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: _kMuted,
                                    fontSize: healthSp(context, 12),
                                    fontFamily: _kFont,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                SizedBox(height: healthDp(context, 8)),
                                GestureDetector(
                                  onTap: () {
                                    setState(() {
                                      _isLoading = true;
                                      _listFailed = false;
                                    });
                                    _loadData(forceRefresh: true);
                                  },
                                  child: Text(
                                    '다시 시도',
                                    style: TextStyle(
                                      color: _kPink,
                                      fontSize: healthSp(context, 12),
                                      fontFamily: _kFont,
                                      fontWeight: FontWeight.w500,
                                      decoration: TextDecoration.underline,
                                      decorationColor: _kPink,
                                    ),
                                  ),
                                ),
                              ],
                            )
                          : Text(
                              _needsLogin ? '로그인이 필요합니다.' : '등록된 배송지가 없습니다.',
                              style: TextStyle(
                                color: _kMuted,
                                fontSize: healthSp(context, 12),
                                fontFamily: _kFont,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                    )
                  : ListView.separated(
                      padding: EdgeInsets.fromLTRB(
                        pad20,
                        0,
                        pad20,
                        healthDp(context, 12),
                      ),
                      itemCount: _addresses.length,
                      separatorBuilder: (_, __) =>
                          SizedBox(height: healthDp(context, 8)),
                      itemBuilder: (context, i) =>
                          _buildAddressCard(context, _addresses[i]),
                    ),
        ),
      ],
    );
  }

  Color _pulseBorderColor(String key) {
    if (_pulseFields.contains(key)) {
      return Color.lerp(_kBorder, _kPink, _pulseCtrl.value) ?? _kBorder;
    }
    return _kBorder;
  }

  Widget _requiredLabel(BuildContext context, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          text,
          style: TextStyle(
            color: _kMuted,
            fontSize: healthSp(context, 12),
            fontFamily: _kFont,
            fontWeight: FontWeight.w500,
          ),
        ),
        Text(
          ' *',
          style: TextStyle(
            color: _kPink,
            fontSize: healthSp(context, 12),
            fontFamily: _kFont,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  static double _fieldHeight(BuildContext context) => healthDp(context, 45);

  Widget _field({
    required BuildContext context,
    required TextEditingController controller,
    required String hint,
    required String pulseKey,
    TextInputType? keyboardType,
    List<TextInputFormatter>? inputFormatters,
    Color fillColor = Colors.white,
    FocusNode? focusNode,
    Key? key,
    TextInputAction textInputAction = TextInputAction.next,
    VoidCallback? onSubmitted,
  }) {
    final borderColor = _pulseBorderColor(pulseKey);
    final radius = healthDp(context, 10);
    final fieldH = _fieldHeight(context);
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    // 배송지명 칩과 같은 높이. 입력 테두리는 글자 높이에 붙지 않게 바깥 박스에 둔다.
    return Container(
      key: key,
      width: double.infinity,
      height: fieldH,
      alignment: Alignment.centerLeft,
      padding: EdgeInsets.symmetric(horizontal: healthDp(context, 10)),
      decoration: BoxDecoration(
        color: fillColor,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor),
      ),
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        keyboardType: keyboardType,
        inputFormatters: inputFormatters,
        textInputAction: textInputAction,
        textAlignVertical: TextAlignVertical.center,
        maxLines: 1,
        cursorColor: _kPink,
        scrollPadding: EdgeInsets.only(
          bottom: keyboardInset + healthDp(context, 180),
        ),
        style: TextStyle(
          color: _kInk,
          fontSize: healthSp(context, 12),
          fontFamily: _kFont,
          fontWeight: FontWeight.w500,
          height: 1.0,
        ),
        onTap: () {
          if (pulseKey == 'addr2') {
            _scrollToAddr2Field(alignment: 0.05);
          }
        },
        onEditingComplete: onSubmitted,
        onSubmitted: (_) => onSubmitted?.call(),
        onChanged: (_) {
          if (_pulseFields.contains(pulseKey)) {
            setState(
              () => _pulseFields = {..._pulseFields}..remove(pulseKey),
            );
          }
        },
        decoration: InputDecoration(
          isDense: true,
          isCollapsed: true,
          contentPadding: EdgeInsets.zero,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          errorBorder: InputBorder.none,
          focusedErrorBorder: InputBorder.none,
          hintText: hint,
          hintStyle: TextStyle(
            color: _kMuted,
            fontSize: healthSp(context, 12),
            fontFamily: _kFont,
            fontWeight: FontWeight.w300,
            height: 1.0,
          ),
        ),
      ),
    );
  }

  Widget _defaultBadge(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: healthDp(context, 8),
        vertical: healthDp(context, 4),
      ),
      decoration: BoxDecoration(
        color: _kPink,
        borderRadius: BorderRadius.circular(healthDp(context, 999)),
      ),
      child: Text(
        '기본배송지',
        style: TextStyle(
          color: Colors.white,
          fontSize: healthSp(context, 10),
          fontFamily: _kFont,
          fontWeight: FontWeight.w500,
          height: 1.0,
        ),
      ),
    );
  }

  /// '주소 검색' 버튼 고정 폭 (입력칸 정렬용)
  double _addressSearchButtonWidth(BuildContext context) {
    final style = TextStyle(
      fontSize: healthSp(context, 12),
      fontFamily: _kFont,
      fontWeight: FontWeight.w500,
    );
    final painter = TextPainter(
      text: TextSpan(text: '주소 검색', style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    return painter.width + healthDp(context, 14) * 2;
  }

  Widget _addressSearchButton(BuildContext context) {
    final radius = healthDp(context, 10);
    final fieldH = _fieldHeight(context);
    final btnW = _addressSearchButtonWidth(context);
    return InkWell(
      onTap: _openAddressSearch,
      borderRadius: BorderRadius.circular(radius),
      child: Container(
        width: btnW,
        height: fieldH,
        clipBehavior: Clip.antiAlias,
        decoration: ShapeDecoration(
          color: _kPink,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radius),
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          '주소 검색',
          style: TextStyle(
            color: Colors.white,
            fontSize: healthSp(context, 12),
            fontFamily: _kFont,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _addressSearchRow(BuildContext context) {
    final addressText = _addr1Controller.text.trim();
    final borderColor = _pulseBorderColor('address');
    final radius = healthDp(context, 10);
    final fieldH = _fieldHeight(context);

    return Row(
      children: [
        Expanded(
          child: InkWell(
            onTap: _openAddressSearch,
            borderRadius: BorderRadius.circular(radius),
            child: Container(
              height: fieldH,
              padding: EdgeInsets.symmetric(horizontal: healthDp(context, 10)),
              clipBehavior: Clip.antiAlias,
              decoration: ShapeDecoration(
                color: _kReadonlyFill,
                shape: RoundedRectangleBorder(
                  side: BorderSide(color: borderColor),
                  borderRadius: BorderRadius.circular(radius),
                ),
              ),
              alignment: Alignment.centerLeft,
              child: Text(
                addressText.isEmpty ? '주소를 검색해 주세요' : addressText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: addressText.isEmpty ? _kMuted : _kInk,
                  fontSize: healthSp(context, 12),
                  fontFamily: _kFont,
                  fontWeight:
                      addressText.isEmpty ? FontWeight.w300 : FontWeight.w500,
                  height: 1.2,
                ),
              ),
            ),
          ),
        ),
        SizedBox(width: healthDp(context, 8)),
        _addressSearchButton(context),
      ],
    );
  }

  Widget _subjectChip(
      BuildContext context, String label, _SubjectPreset preset) {
    final selected = _subjectPreset == preset;
    final h = _fieldHeight(context);
    return InkWell(
      onTap: () {
        setState(() {
          if (preset == _SubjectPreset.custom) {
            _subjectPreset = _SubjectPreset.custom;
            if (_subjectController.text == '집' ||
                _subjectController.text == '회사') {
              _subjectController.clear();
            }
          } else {
            _subjectPreset = preset;
            _subjectController.text = label;
          }
        });
      },
      borderRadius: BorderRadius.circular(healthDp(context, 10)),
      child: SizedBox(
        height: h,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: selected ? _kChipTint : Colors.white,
            borderRadius: BorderRadius.circular(healthDp(context, 10)),
            border: Border.all(color: selected ? _kPink : _kBorder),
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: healthDp(context, 14)),
            child: Center(
              child: Text(
                label,
                style: TextStyle(
                  color: selected ? const Color(0xFF1A1A1A) : _kAddrMuted,
                  fontSize: healthSp(context, 12),
                  fontFamily: _kFont,
                  fontWeight: FontWeight.w500,
                  height: 1.0,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _defaultCheckbox(BuildContext context) {
    return InkWell(
      onTap: () => setState(() => _isDefault = !_isDefault),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: healthDp(context, 20),
            height: healthDp(context, 20),
            decoration: ShapeDecoration(
              color: Colors.white,
              shape: RoundedRectangleBorder(
                side: BorderSide(
                  width: healthDp(context, 1.5),
                  // 체크해도 테두리는 회색 유지
                  color: _kBorder,
                ),
                borderRadius: BorderRadius.circular(healthDp(context, 4)),
              ),
            ),
            alignment: Alignment.center,
            child: _isDefault
                ? Icon(Icons.check, size: healthDp(context, 14), color: _kPink)
                : null,
          ),
          SizedBox(width: healthDp(context, 8)),
          Text(
            '기본 배송지로 설정',
            style: TextStyle(
              color: _kMuted,
              fontSize: healthSp(context, 12),
              fontFamily: _kFont,
              fontWeight: FontWeight.w300,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFormPage(BuildContext context) {
    final pad20 = healthDp(context, 20);
    final hasAddress = _addr1Controller.text.trim().isNotEmpty;
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(pad20, pad20, pad20, 0),
          child: Text(
            _formTitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _kInk,
              fontSize: healthSp(context, 20),
              fontFamily: _kFont,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        Expanded(
          child: AnimatedBuilder(
            animation: _pulseCtrl,
            builder: (context, _) {
              return SingleChildScrollView(
                controller: _formScrollController,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: EdgeInsets.fromLTRB(
                  pad20,
                  healthDp(context, 16),
                  pad20,
                  healthDp(context, 12) + keyboardInset + healthDp(context, 24),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '배송지',
                      style: TextStyle(
                        color: _kInk,
                        fontSize: healthSp(context, 16),
                        fontFamily: _kFont,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    SizedBox(height: healthDp(context, 10)),
                    Text(
                      '배송지명 (선택)',
                      style: TextStyle(
                        color: _kMuted,
                        fontSize: healthSp(context, 12),
                        fontFamily: _kFont,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    SizedBox(height: healthDp(context, 8)),
                    SizedBox(
                      height: _fieldHeight(context),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _subjectChip(context, '집', _SubjectPreset.home),
                          SizedBox(width: healthDp(context, 8)),
                          _subjectChip(context, '회사', _SubjectPreset.office),
                          SizedBox(width: healthDp(context, 8)),
                          _subjectChip(context, '직접입력', _SubjectPreset.custom),
                        ],
                      ),
                    ),
                    if (_subjectPreset == _SubjectPreset.custom) ...[
                      SizedBox(height: healthDp(context, 8)),
                      _field(
                        context: context,
                        controller: _subjectController,
                        hint: '배송지명을 입력해 주세요.',
                        pulseKey: 'subject',
                        focusNode: _subjectFocusNode,
                        textInputAction: TextInputAction.next,
                        onSubmitted: () => _moveFocus(_nameFocusNode),
                      ),
                    ],
                    SizedBox(height: healthDp(context, 16)),
                    _requiredLabel(context, '받으시는 분'),
                    SizedBox(height: healthDp(context, 8)),
                    _field(
                      context: context,
                      controller: _nameController,
                      hint: '수령인의 이름을 입력해 주세요.',
                      pulseKey: 'name',
                      focusNode: _nameFocusNode,
                      textInputAction: TextInputAction.next,
                      onSubmitted: () => _moveFocus(_phoneFocusNode),
                    ),
                    SizedBox(height: healthDp(context, 16)),
                    _requiredLabel(context, '연락처'),
                    SizedBox(height: healthDp(context, 8)),
                    _field(
                      context: context,
                      controller: _phoneController,
                      hint: "'-' 없이 기입해 주세요.",
                      pulseKey: 'phone',
                      focusNode: _phoneFocusNode,
                      keyboardType: TextInputType.phone,
                      textInputAction: hasAddress
                          ? TextInputAction.next
                          : TextInputAction.done,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(11),
                      ],
                      onSubmitted: () {
                        if (hasAddress) {
                          _moveFocus(_addr2FocusNode);
                          _scrollToAddr2Field(alignment: 0.05);
                        } else {
                          // 주소 미선택이면 검색으로 유도
                          _phoneFocusNode.unfocus();
                          _openAddressSearch();
                        }
                      },
                    ),
                    SizedBox(height: healthDp(context, 16)),
                    _requiredLabel(context, '배송지 주소'),
                    SizedBox(height: healthDp(context, 8)),
                    _addressSearchRow(context),
                    if (hasAddress) ...[
                      SizedBox(height: healthDp(context, 8)),
                      _field(
                        context: context,
                        controller: _addr2Controller,
                        hint: '상세 주소를 입력해 주세요.',
                        pulseKey: 'addr2',
                        key: _addr2FieldKey,
                        focusNode: _addr2FocusNode,
                        textInputAction: TextInputAction.done,
                        onSubmitted: () => _addr2FocusNode.unfocus(),
                      ),
                    ],
                    SizedBox(height: healthDp(context, 16)),
                    _defaultCheckbox(context),
                    // 키패드 올라왔을 때 상세주소가 위로 스크롤될 여유
                    SizedBox(height: healthDp(context, 160)),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildFooter(BuildContext context) {
    final confirmEnabled =
        _page == _PopupPage.form ? _isFormComplete : _selectedAddressId != null;
    return SizedBox(
      height: healthDp(context, 50),
      child: Row(
        children: [
          Expanded(
            child: Material(
              color: const Color(0xFFF7F7F7),
              child: InkWell(
                onTap: _isSubmitting ? null : _onCancel,
                child: Center(
                  child: Text(
                    '취소',
                    style: TextStyle(
                      color: _kMuted,
                      fontSize: healthSp(context, 16),
                      fontFamily: _kFont,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: Material(
              color: confirmEnabled ? _kPink : _kPink.withValues(alpha: 0.45),
              child: InkWell(
                onTap: (_isSubmitting || !confirmEnabled) ? null : _onConfirm,
                child: Center(
                  child: _isSubmitting
                      ? SizedBox(
                          width: healthDp(context, 20),
                          height: healthDp(context, 20),
                          child: const CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(
                          '확인',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: healthSp(context, 16),
                            fontFamily: _kFont,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final popupWidth = healthDp(context, 361);
    final baseHeight = _fixedPopupHeight(context);
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    // 키패드 높이만큼 팝업을 줄여 상단이 잘리지 않게 하고, 내부 스크롤로 상세주소 노출
    final popupHeight = keyboardInset > 0
        ? (baseHeight - keyboardInset * 0.55)
            .clamp(healthDp(context, 300), baseHeight)
        : baseHeight;
    final popupRadius = healthDp(context, 20);

    return Material(
      type: MaterialType.transparency,
      child: AnimatedPadding(
        // 키패드가 올라오면 팝업 전체를 위로 밀어 상세주소가 보이게
        duration: const Duration(milliseconds: 120),
        curve: Curves.easeOut,
        padding: EdgeInsets.only(bottom: keyboardInset * 0.45),
        child: Center(
          child: Container(
            width: popupWidth,
            height: popupHeight,
            clipBehavior: Clip.antiAlias,
            decoration: ShapeDecoration(
              color: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(popupRadius),
              ),
              shadows: const [
                BoxShadow(
                  color: Color(0x19000000),
                  blurRadius: 8.14,
                  offset: Offset.zero,
                ),
              ],
            ),
            child: Column(
              children: [
                Expanded(
                  child: PageView(
                    controller: _pageController,
                    physics: const NeverScrollableScrollPhysics(),
                    children: [
                      _buildListPage(context),
                      _buildFormPage(context),
                    ],
                  ),
                ),
                _buildFooter(context),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
