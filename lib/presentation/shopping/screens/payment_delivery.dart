part of 'payment_screen.dart';

extension _PaymentDelivery on _PaymentScreenState {
  bool get _hasSavedAddress {
    final ad = _defaultAddress;
    if (ad == null) return false;
    final addr = [
      _safe(ad['adAddr1']),
      _safe(ad['adAddr2']),
      _safe(ad['adName']),
    ].any((e) => e.isNotEmpty);
    return addr;
  }

  /// [preserveDeliveryMemo]: 배송지 변경 시 주소북 adMemo가 비어 있으면
  /// 결제 화면에서 고른 배송요청사항(드롭다운)을 유지한다.
  void _applyAddressMode({
    bool preserveDeliveryMemo = false,
    bool refreshShipping = true,
  }) {
    final ad = _defaultAddress;
    _addressNameController.text = _safe(ad?['adSubject']);
    _receiverController.text = _safe(ad?['adName']);
    _phoneController.text = _phoneDigits11(_safe(ad?['adHp']));
    _zipController.text =
        _formatPostalCodeDisplay(_shippingZipFromAddress(ad));
    // od_addr1=기본주소, od_addr2=상세주소(직접입력) — 합치지 않음
    _addressController.text = _safe(ad?['adAddr1']);
    _detailAddressController.text = _safe(ad?['adAddr2']);
    _addr3ForOrder = _safe(ad?['adAddr3']);
    _jibeonForOrder = _safe(ad?['adJibeon']);
    final addressMemo = _safe(ad?['adMemo']);
    if (addressMemo.isNotEmpty || !preserveDeliveryMemo) {
      _deliveryMemo = addressMemo;
      _deliveryMemoCustomSelected =
          DeliveryMemoDropdown.isCustomMemo(addressMemo);
    }
    if (refreshShipping) {
      _loadShippingQuote();
    }
  }

  Future<CartShippingQuote?> _loadShippingQuote({bool retryIfZero = false}) async {
    final quote = await _fetchShippingQuote();
    final missingFee = quote == null || quote.baseShipping <= 0;
    if (!retryIfZero || !missingFee || widget.cartItems.isEmpty) {
      return quote;
    }
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (!mounted) return quote;
    final again = await _fetchShippingQuote();
    return again ?? quote;
  }

  Future<CartShippingQuote?> _fetchShippingQuote() async {
    final gen = ++_shippingQuoteGen;
    final ids = widget.cartItems.map((item) => item.ctId).where((id) => id > 0).toList();
    if (ids.isEmpty) return null;
    final quote = await CartService.getShippingQuote(
      ctIds: ids,
      zip: _zipController.text,
    );
    if (!mounted || gen != _shippingQuoteGen) return quote;
    if (quote == null) return null;
    // 진입 shippingCost와 무관하게 견적 결과를 UI·쿠폰 기준으로 쓴다(0원 무료배송 포함).
    _setState(() {
      _baseShipping = quote.baseShipping < 0 ? 0 : quote.baseShipping;
      _extraShipping = quote.extraShipping < 0 ? 0 : quote.extraShipping;
      _collectShipping = quote.collectItems;
      _choiceShipping = quote.choiceItems;
      _syncCouponLists();
    });
    return quote;
  }

  Future<void> _chooseSendCost(ShippingPayItem item, int sendCost) async {
    if (_updatingSendCost || item.ctIds.isEmpty || item.sendCost == sendCost) return;
    _setState(() => _updatingSendCost = true);
    final ok = await CartService.updateSendCost(
      ctIds: item.ctIds,
      sendCost: sendCost,
    );
    if (!mounted) return;
    if (!ok) {
      _setState(() => _updatingSendCost = false);
      AppToastOverlay.showAlert(context, '배송비 결제 방식을 바꾸지 못했습니다');
      return;
    }
    await _fetchShippingQuote();
    if (!mounted) return;
    _setState(() => _updatingSendCost = false);
  }

  Future<void> _openDeliveryAddressChangePopup() async {
    final result = await showDialog<dynamic>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => DeliveryAddressChangePopup(
        initiallySelectedAddress: _defaultAddress,
      ),
    );
    if (!mounted) return;
    if (result is Map<String, dynamic>) {
      _setState(() {
        _defaultAddress = result;
        _applyAddressMode(preserveDeliveryMemo: true);
      });
      _persistCheckoutAddressDraft();
    }
  }

  String get _checkoutAddressDraftKey =>
      AddressService.checkoutAddressDraftKey(_checkoutMbId);

  String _addressIdentity(Map<String, dynamic>? ad) {
    final zip = _shippingZipFromAddress(ad);
    return [
      _safe(ad?['adName']),
      _phoneDigits11(_safe(ad?['adHp'])),
      zip,
      _safe(ad?['adAddr1']),
      _safe(ad?['adAddr2']),
      _safe(ad?['adAddr3']),
    ].join('|');
  }

  Map<String, dynamic> _checkoutAddressDraft() {
    final base = Map<String, dynamic>.from(_defaultAddress ?? {});
    final zip = _splitZipForApi(_zipController.text.trim());
    base['adSubject'] = _addressNameController.text.trim();
    base['adName'] = _receiverController.text.trim();
    base['adHp'] = _phoneController.text.trim();
    base['adTel'] = _phoneController.text.trim();
    base['adZip1'] = zip['zip1'] ?? '';
    base['adZip2'] = zip['zip2'] ?? '';
    base['adAddr1'] = _addressController.text.trim();
    base['adAddr2'] = _detailAddressController.text.trim();
    base['adAddr3'] = _addr3ForOrder.trim();
    base['adJibeon'] = _jibeonForOrder.trim();
    base['adMemo'] = _deliveryRequestMemo;
    return base;
  }

  bool _draftHasAddress(Map<String, dynamic> draft) {
    return _safe(draft['adAddr1']).isNotEmpty ||
        _shippingZipFromAddress(draft).isNotEmpty;
  }

  void _persistCheckoutAddressDraft() {
    final mbId = _checkoutMbId.trim();
    if (!_checkoutAddressReady || mbId.isEmpty) return;
    final draft = _checkoutAddressDraft();
    if (!_draftHasAddress(draft)) return;
    try {
      final raw = jsonEncode(draft);
      SharedPreferences.getInstance().then((prefs) {
        prefs.setString(_checkoutAddressDraftKey, raw);
      });
    } catch (_) {}
  }

  Future<void> _clearCheckoutAddressDraft() async {
    await AddressService.clearCheckoutAddressDraft(_checkoutMbId);
  }

  Future<void> _offerPreviousCheckoutAddress() async {
    final mbId = _checkoutMbId.trim();
    if (!mounted || mbId.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_checkoutAddressDraftKey);
    if (raw == null || raw.isEmpty) return;
    Map<String, dynamic> saved;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      saved = Map<String, dynamic>.from(decoded);
    } catch (_) {
      return;
    }
    if (!_draftHasAddress(saved)) return;
    final current = _checkoutAddressDraft();
    if (_addressIdentity(saved) == _addressIdentity(current)) return;
    if (!mounted) return;
    final keep = await ConfirmDialog.show(
      context,
      title: '배송지',
      message: '이전에 입력한 배송지를 유지할까요?',
      cancelText: '아니오',
      confirmText: '예',
    );
    if (!mounted) return;
    if (!keep) {
      await _clearCheckoutAddressDraft();
      return;
    }
    _setState(() {
      _defaultAddress = saved;
      _applyAddressMode();
    });
  }


  /// 배송요청사항 드롭다운 선택값 → 주문 `od_memo`
  String get _deliveryRequestMemo => _deliveryMemo.trim();

  DateTime get _hopeDateMin {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return today.add(Duration(days: _pointSettings.hopeDateAfter));
  }

  DateTime get _hopeDateMax =>
      _hopeDateMin.add(const Duration(days: 6));

  String get _hopeDateLabel {
    final d = _hopeDate;
    if (d == null) return '';
    final y = d.year.toString().padLeft(4, '0');
    final m = d.month.toString().padLeft(2, '0');
    final day = d.day.toString().padLeft(2, '0');
    return '$y-$m-$day';
  }

  Future<void> _pickHopeDate() async {
    if (!_pointSettings.hopeDateUse) return;
    final min = _hopeDateMin;
    final max = _hopeDateMax;
    var initial = _hopeDate ?? min;
    if (initial.isBefore(min)) initial = min;
    if (initial.isAfter(max)) initial = max;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: min,
      lastDate: max,
      helpText: '희망배송일',
      cancelText: '취소',
      confirmText: '선택',
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: _pink,
              onPrimary: Colors.white,
              onSurface: _figmaDark,
            ),
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
    );
    if (!mounted || picked == null) return;
    _setState(() {
      _hopeDate = DateTime(picked.year, picked.month, picked.day);
    });
  }

  Widget _buildHopeDateField(BuildContext context) {
    if (!_pointSettings.hopeDateUse) return const SizedBox.shrink();
    final label = _hopeDateLabel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(height: healthDp(context, 10)),
        _requiredLabel(context, '희망배송일'),
        SizedBox(height: healthDp(context, 2)),
        _deliveryFieldBox(
          onTap: _pickHopeDate,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  label.isEmpty ? '날짜를 선택해 주세요' : '$label 이후로 배송 바랍니다.',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: label.isEmpty ? _muted : Colors.black,
                    fontSize: healthSp(context, 12),
                    fontFamily: 'Gmarket Sans TTF',
                    fontWeight:
                        label.isEmpty ? FontWeight.w300 : FontWeight.w500,
                    height: 1,
                    leadingDistribution: TextLeadingDistribution.even,
                  ),
                ),
              ),
              Icon(
                Icons.calendar_today_outlined,
                size: healthDp(context, 16),
                color: _muted,
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _safe(dynamic value) => (value ?? '').toString().trim();

  String _postalDigits(String raw) =>
      raw.replaceAll(RegExp(r'[^0-9]'), '');

  String _phoneDigits11(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length <= 11) return digits;
    return digits.substring(0, 11);
  }


  /// 웹 주문서와 같이 `ad_zip1 + ad_zip2` 전체로 도서·산간 추가배송비를 조회한다.
  /// 5자리가 `adZip1`에만 있으면 그 값을 쓰고, 3+2로 나뉜 주소는 이어 붙인다.
  String _shippingZipFromAddress(Map<String, dynamic>? ad) {
    final z1 = _postalDigits(_safe(ad?['adZip1']));
    final z2 = _postalDigits(_safe(ad?['adZip2']));
    if (z1.length >= 5) return z1;
    return '$z1$z2';
  }

  String _formatPostalCodeDisplay(String postalCode) {
    final t = _postalDigits(postalCode);
    if (t.length == 5) {
      return '${t.substring(0, 3)}-${t.substring(3)}';
    }
    return t;
  }

  String _formatPhoneDisplay(String raw) {
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length == 11) {
      return '${digits.substring(0, 3)}-${digits.substring(3, 7)}-${digits.substring(7)}';
    }
    if (digits.length == 10) {
      return '${digits.substring(0, 3)}-${digits.substring(3, 6)}-${digits.substring(6)}';
    }
    return raw;
  }

  String _fullDeliveryAddressText() {
    return [
      _addressController.text.trim(),
      _detailAddressController.text.trim(),
    ].where((e) => e.isNotEmpty).join(' ');
  }


  Map<String, String> _splitZipForApi(String raw) {
    var t = raw.replaceAll(RegExp(r'\s'), '');
    if (t.isEmpty) return {'zip1': '', 'zip2': ''};
    if (t.contains('-')) {
      final i = t.indexOf('-');
      return {'zip1': t.substring(0, i), 'zip2': t.substring(i + 1)};
    }
    if (t.length == 5) {
      return {'zip1': t.substring(0, 3), 'zip2': t.substring(3)};
    }
    return {'zip1': t, 'zip2': ''};
  }

  /// 기본 배송지로 저장하기로 한 경우만 결과를 본다. 실패하면 false.
  Future<bool> _maybeSaveDefaultAddress(String mbId) async {
    if (!_saveAsDefault) return true;
    final zipParts = _splitZipForApi(_zipController.text.trim());
    final subject = _addressNameController.text.trim().isNotEmpty
        ? _addressNameController.text.trim()
        : _addressLabelChip;
    final result = await AddressService.addAddress({
      'mbId': mbId,
      'adSubject': subject,
      'adDefault': 1,
      'ad_default': 1,
      'adName': _receiverController.text.trim(),
      'adTel': _phoneController.text.trim(),
      'adHp': _phoneController.text.trim(),
      'adZip1': zipParts['zip1'] ?? '',
      'adZip2': zipParts['zip2'] ?? '',
      'adAddr1': _addressController.text.trim(),
      'adAddr2': _detailAddressController.text.trim(),
      'adAddr3': _addr3ForOrder.trim(),
      'adJibeon': _jibeonForOrder.trim(),
      'adMemo': _deliveryRequestMemo,
    });
    if (result['success'] == true) return true;
    final cause = (result['cause'] ?? result['message'] ?? '').toString().trim();
    await FailureLog.record(
      code: 'payment.address',
      mbId: mbId,
      reason: cause.isEmpty ? '배송지를 저장하지 못했습니다' : cause,
    );
    return false;
  }

  Widget _addressChangeButton(BuildContext context) => InkWell(
        onTap: _openDeliveryAddressChangePopup,
        borderRadius: BorderRadius.circular(healthDp(context, 9999)),
        child: Container(
          width: healthDp(context, 94),
          height: healthDp(context, 30),
          alignment: Alignment.center,
          decoration: ShapeDecoration(
            shape: RoundedRectangleBorder(
              side: const BorderSide(width: 1, color: Color(0xFFD2D2D2)),
              borderRadius: BorderRadius.circular(healthDp(context, 9999)),
            ),
          ),
          child: Text(
            '배송지 변경',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: _muted,
              fontSize: healthSp(context, 12),
              fontFamily: 'Gmarket Sans TTF',
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      );

  Widget _addressLabelChipBtn(BuildContext context, String label) {
    final selected = (!_showCustomAddressName && _addressLabelChip == label) ||
        (_showCustomAddressName && label == '직접입력');
    return InkWell(
      onTap: () {
        _setState(() {
          if (label == '직접입력') {
            _showCustomAddressName = true;
            _addressLabelChip = '직접입력';
            if (_addressNameController.text == '집' ||
                _addressNameController.text == '회사') {
              _addressNameController.clear();
            }
          } else {
            _showCustomAddressName = false;
            _addressLabelChip = label;
            _addressNameController.text = label;
          }
        });
      },
      borderRadius: BorderRadius.circular(healthDp(context, 15)),
      child: Container(
        height: healthDp(context, _kDeliveryFieldHeight),
        padding: EdgeInsets.symmetric(horizontal: healthDp(context, 14)),
        decoration: ShapeDecoration(
          color: selected ? const Color(0x0CFF5A8D) : Colors.white,
          shape: RoundedRectangleBorder(
            side: BorderSide(
              width: 1,
              color: selected ? _pink : _border,
            ),
            borderRadius: BorderRadius.circular(healthDp(context, 15)),
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            color: selected
                ? const Color(0xFF1A1A1A)
                : const Color(0xFF898686),
            fontSize: healthSp(context, 12),
            fontFamily: 'Gmarket Sans TTF',
            fontWeight: FontWeight.w500,
            height: 1.2,
          ),
        ),
      ),
    );
  }


  /// 높이 45 고정 박스 (테두리·배경). TextField Outline은 높이 무시하므로 사용하지 않음.
  Widget _deliveryFieldBox({
    required Widget child,
    Color? fillColor,
    Color? borderColor,
    VoidCallback? onTap,
  }) {
    final h = healthDp(context, _kDeliveryFieldHeight);
    final r = healthDp(context, 10);
    final pad = healthDp(context, 10);
    final box = Container(
      width: double.infinity,
      height: h,
      padding: EdgeInsets.all(pad),
      clipBehavior: Clip.antiAlias,
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: fillColor ?? _kDeliveryFieldFill,
        borderRadius: BorderRadius.circular(r),
        border: Border.all(width: 1, color: borderColor ?? _border),
      ),
      child: child,
    );
    if (onTap == null) return box;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(r),
      child: box,
    );
  }

  Widget _buildDeliveryMemoDropdown() {
    return DeliveryMemoDropdown(
      value: _deliveryMemo,
      customSelected: _deliveryMemoCustomSelected,
      commitCustomOnUnfocus: false,
      onCustomModeChanged: (selected) {
        if (_deliveryMemoCustomSelected == selected) return;
        _setState(() => _deliveryMemoCustomSelected = selected);
      },
      onChanged: (value) {
        _setState(() => _deliveryMemo = value);
        _persistCheckoutAddressDraft();
      },
    );
  }

  Widget _deliveryTextField({
    required TextEditingController controller,
    required String hint,
    TextInputType? keyboardType,
    List<TextInputFormatter>? inputFormatters,
  }) {
    final fs = healthSp(context, 12);
    return _deliveryFieldBox(
      child: TextField(
        controller: controller,
        keyboardType: keyboardType,
        inputFormatters: inputFormatters,
        textAlignVertical: TextAlignVertical.center,
        strutStyle: StrutStyle(
          fontSize: fs,
          height: 1,
          forceStrutHeight: true,
        ),
        style: TextStyle(
          fontSize: fs,
          fontFamily: 'Gmarket Sans TTF',
          fontWeight: FontWeight.w500,
          height: 1,
          leadingDistribution: TextLeadingDistribution.even,
          color: const Color(0xFF1A1A1A),
        ),
        decoration: InputDecoration(
          isDense: true,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          errorBorder: InputBorder.none,
          focusedErrorBorder: InputBorder.none,
          // Gmarket Sans 광학 보정 — 글자를 살짝 위로
          contentPadding: EdgeInsets.only(bottom: healthDp(context, 2)),
          isCollapsed: true,
          hintText: hint,
          hintStyle: TextStyle(
            color: _muted,
            fontSize: fs,
            fontFamily: 'Gmarket Sans TTF',
            fontWeight: FontWeight.w300,
            height: 1,
            leadingDistribution: TextLeadingDistribution.even,
          ),
        ),
      ),
    );
  }

  Widget _buildDeliverySection(BuildContext context) {
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: healthDp(context, 20)),
      child: _addressLoadFailed
          ? _sectionCard(
              child: Text(
                '배송지를 불러오지 못했습니다.',
                style: TextStyle(
                  color: _muted,
                  fontSize: healthSp(context, 14),
                  fontFamily: 'Gmarket Sans TTF',
                  fontWeight: FontWeight.w500,
                ),
              ),
            )
          : _hasSavedAddress
              ? _buildDeliveryFilledCard(context)
              : _buildDeliveryEmptyForm(context),
    );
  }

  Widget _buildDeliveryFilledCard(BuildContext context) {
    final name = _receiverController.text.trim();
    final label = _addressNameController.text.trim();
    final title = label.isEmpty ? name : '$name ($label)';
    final phone = _formatPhoneDisplay(_phoneController.text.trim());
    final fullAddress = _fullDeliveryAddressText();
    return _sectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  title.isEmpty ? '배송지' : title,
                  style: TextStyle(
                    color: const Color(0xFF1A1A1A),
                    fontSize: healthSp(context, 16),
                    fontFamily: 'Gmarket Sans TTF',
                    fontWeight: FontWeight.w500,
                    height: 1.75,
                  ),
                ),
              ),
              _addressChangeButton(context),
            ],
          ),
          SizedBox(height: healthDp(context, 5)),
          if (phone.isNotEmpty)
            Text(
              phone,
              style: TextStyle(
                color: const Color(0xFF1A1A1A),
                fontSize: healthSp(context, 12),
                fontFamily: 'Gmarket Sans TTF',
                fontWeight: FontWeight.w500,
              ),
            ),
          if (fullAddress.isNotEmpty) ...[
            SizedBox(height: healthDp(context, 4)),
            Text(
              fullAddress,
              style: TextStyle(
                color: const Color(0xFF1A1A1A),
                fontSize: healthSp(context, 12),
                fontFamily: 'Gmarket Sans TTF',
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
          SizedBox(height: healthDp(context, 10)),
          _buildDeliveryMemoDropdown(),
          _buildHopeDateField(context),
          SizedBox(height: healthDp(context, 5)),
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              '※ 영업일 기준 오후 2시 이전 처방완료 시 당일 발송',
              style: TextStyle(
                color: _muted,
                fontSize: healthSp(context, 10),
                fontFamily: 'Gmarket Sans TTF',
                fontWeight: FontWeight.w300,
                letterSpacing: -0.40,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDeliveryEmptyForm(BuildContext context) {
    final addressDisplay = _addressController.text.trim();

    return _sectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '배송지',
            style: TextStyle(
              color: const Color(0xFF1A1A1A),
              fontSize: healthSp(context, 16),
              fontFamily: 'Gmarket Sans TTF',
              fontWeight: FontWeight.w500,
              letterSpacing: -1.44,
            ),
          ),
          SizedBox(height: healthDp(context, 10)),
          Text(
            '배송지명 (선택)',
            style: TextStyle(
              color: _muted,
              fontSize: healthSp(context, 12),
              fontFamily: 'Gmarket Sans TTF',
              fontWeight: FontWeight.w500,
            ),
          ),
          SizedBox(height: healthDp(context, 2)),
          Row(
            children: [
              _addressLabelChipBtn(context, '집'),
              SizedBox(width: healthDp(context, 8)),
              _addressLabelChipBtn(context, '회사'),
              SizedBox(width: healthDp(context, 8)),
              _addressLabelChipBtn(context, '직접입력'),
            ],
          ),
          if (_showCustomAddressName) ...[
            SizedBox(height: healthDp(context, 10)),
            _deliveryTextField(
              controller: _addressNameController,
              hint: '예) 집, 회사 등 배송지명을 입력해 주세요',
            ),
          ],
          SizedBox(height: healthDp(context, 10)),
          _requiredLabel(context, '받으시는 분'),
          SizedBox(height: healthDp(context, 2)),
          _deliveryTextField(
            controller: _receiverController,
            hint: '수령인의 이름을 입력해 주세요.',
          ),
          SizedBox(height: healthDp(context, 10)),
          _requiredLabel(context, '연락처'),
          SizedBox(height: healthDp(context, 2)),
          _deliveryTextField(
            controller: _phoneController,
            hint: '‘-’없이 기입해주세요.',
            keyboardType: TextInputType.phone,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(11),
            ],
          ),
          SizedBox(height: healthDp(context, 10)),
          _requiredLabel(context, '배송지 주소'),
          SizedBox(height: healthDp(context, 2)),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: _deliveryFieldBox(
                  onTap: _openAddressSearch,
                  fillColor: const Color(0xFFF8FAFC),
                  child: Text(
                    addressDisplay.isEmpty ? '주소를 검색해 주세요' : addressDisplay,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: addressDisplay.isEmpty
                          ? _muted
                          : Colors.black,
                      fontSize: healthSp(context, 12),
                      fontFamily: 'Gmarket Sans TTF',
                      fontWeight: addressDisplay.isEmpty
                          ? FontWeight.w300
                          : FontWeight.w500,
                      height: 1,
                      leadingDistribution: TextLeadingDistribution.even,
                    ),
                  ),
                ),
              ),
              SizedBox(width: healthDp(context, 10)),
              Material(
                color: _pink,
                borderRadius: BorderRadius.circular(healthDp(context, 10)),
                child: InkWell(
                  onTap: _openAddressSearch,
                  borderRadius: BorderRadius.circular(healthDp(context, 10)),
                  child: SizedBox(
                    height: healthDp(context, _kDeliveryFieldHeight),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: healthDp(context, 10),
                      ),
                      child: Center(
                        child: Text(
                          '주소 검색',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: healthSp(context, 12),
                            fontFamily: 'Gmarket Sans TTF',
                            fontWeight: FontWeight.w500,
                            height: 1.2,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (_addressController.text.trim().isNotEmpty) ...[
            SizedBox(height: healthDp(context, 10)),
            _deliveryTextField(
              controller: _detailAddressController,
              hint: '상세주소를 입력해 주세요.',
            ),
          ],
          SizedBox(height: healthDp(context, 10)),
          _buildDeliveryMemoDropdown(),
          _buildHopeDateField(context),
          SizedBox(height: healthDp(context, 10)),
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              '※ 영업일 기준 오후 2시 이전 처방완료 시 당일 발송',
              style: TextStyle(
                color: _muted,
                fontSize: healthSp(context, 10),
                fontFamily: 'Gmarket Sans TTF',
                fontWeight: FontWeight.w300,
                letterSpacing: -0.40,
              ),
            ),
          ),
          SizedBox(height: healthDp(context, 10)),
          InkWell(
            onTap: () {
              if (_saveAsDefault && !_hasSavedAddress) {
                AppToastOverlay.show(
                  context,
                  '기본 배송지는 한 개 이상 있어야 합니다.',
                );
                return;
              }
              _setState(() => _saveAsDefault = !_saveAsDefault);
            },
            child: Row(
              children: [
                Container(
                  width: healthDp(context, 20),
                  height: healthDp(context, 20),
                  decoration: ShapeDecoration(
                    color: Colors.white,
                    shape: RoundedRectangleBorder(
                      side: const BorderSide(width: 1, color: _border),
                      borderRadius: BorderRadius.circular(healthDp(context, 4)),
                    ),
                  ),
                  child: _saveAsDefault
                      ? Icon(Icons.check,
                          size: healthDp(context, 14), color: _pink)
                      : null,
                ),
                SizedBox(width: healthDp(context, 5)),
                Text(
                  '기본 배송지로 설정',
                  style: TextStyle(
                    color: const Color(0xFF1A1A1A),
                    fontSize: healthSp(context, 12),
                    fontFamily: 'Gmarket Sans TTF',
                    fontWeight: FontWeight.w300,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openAddressSearch() async {
    final selected = await showDaumPostcodeSearchDialog(context);
    if (!mounted || selected == null) return;

    final parsed = daumSelectedAddress(selected);

    _setState(() {
      _zipController.text = _formatPostalCodeDisplay(parsed.postalCode);
      _addressController.text = parsed.address;
      _detailAddressController.clear();
      _addr3ForOrder = parsed.addr3;
      _jibeonForOrder = parsed.jibeon;
    });
    _loadShippingQuote();
  }
}
