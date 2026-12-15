part of 'payment_screen.dart';

extension _PaymentCheckout on _PaymentScreenState {
  /// 운영 쇼핑몰 `www/shop/orderform.sub.payment.php` 의 `od_settle_case` 값과 동일.
  String get _paymentMethodLabel {
    switch (_paymentMethodIndex) {
      case 1:
        return '계좌이체';
      case 2:
        return '가상계좌';
      default:
        return '신용카드';
    }
  }


  bool get _paymentIsPrescription {
    if (widget.sourceTitle.contains('처방')) return true;
    return widget.cartItems.any(
      (item) => item.isPrescription && !item.isSupplyAdd,
    );
  }

  Future<String> _paymentCartReturnUrl() async {
    final integrated =
        await PrescriptionPurchaseHistoryService.shouldUseIntegratedCart();
    final prescription = _paymentIsPrescription;
    if (integrated) {
      final tab = prescription ? 0 : 1;
      return '${Uri.base.origin}/interCart?tab=$tab';
    }
    return '${Uri.base.origin}${prescription ? '/cart' : '/generalCart'}';
  }

  Future<void> _backToCartAfterPaymentFailure() async {
    if (!mounted) return;
    await CartNavigation.openCart(
      context,
      prescriptionTab: _paymentIsPrescription,
      clearStack: true,
    );
  }

  /// KCP PayPlus hidden `pay_method` (영카트 `www/shop/orderform.sub.php` forderform_check 분기와 동일).
  String get _kcpPayMethodBits {
    switch (_paymentMethodIndex) {
      case 1:
        return '010000000000';
      case 2:
        return '001000000000';
      default:
        return '100000000000';
    }
  }

  String _kcpMobileUserAgent() {
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1';
    }
    return 'Mozilla/5.0 (Linux; Android 14; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Mobile Safari/537.36';
  }

  String _kcpDesktopUserAgent() {
    return 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/123.0.0.0 Safari/537.36';
  }

  String _kcpRequestUserAgent({required bool mobile}) =>
      mobile ? _kcpMobileUserAgent() : _kcpDesktopUserAgent();


  /// 앱 패널(최대 650)은 모바일 KCP. 넓은 PC 창만 표준창.
  bool _useMobileKcpPay(BuildContext context) =>
      MediaQuery.sizeOf(context).width <= 650;

  bool _validateBeforePay() {
    if (_addressLoadFailed) {
      AppToastOverlay.showAlert(context, '배송지를 불러오지 못했습니다.');
      return false;
    }
    final receiverEmpty = _receiverController.text.trim().isEmpty;
    final phoneDigits =
        _phoneController.text.replaceAll(RegExp(r'[^0-9]'), '');
    final zipEmpty = _zipController.text.trim().isEmpty;
    final addressEmpty = _addressController.text.trim().isEmpty;

    if (receiverEmpty) {
      AppToastOverlay.showAlert(context, '받는 분을 입력해 주세요.');
      return false;
    }
    if (phoneDigits.length != 11) {
      AppToastOverlay.showAlert(context, '연락처 11자리를 입력해 주세요.');
      return false;
    }
    if (zipEmpty || addressEmpty) {
      AppToastOverlay.showAlert(context, '배송지 주소를 검색해 주세요.');
      return false;
    }
    if (!_hasSavedAddress && _detailAddressController.text.trim().isEmpty) {
      AppToastOverlay.showAlert(context, '상세주소를 입력해 주세요.');
      return false;
    }
    if (_finalAmount < _minPayableAmount) {
      AppToastOverlay.showAlert(
        context,
        '최종 결제금액은 ${PriceFormatter.format(_minPayableAmount)}원 이상이어야 합니다.',
      );
      return false;
    }
    if (_pointSettings.hopeDateUse && _hopeDate == null) {
      AppToastOverlay.showAlert(context, '희망배송일을 선택하여 주십시오.');
      return false;
    }
    return true;
  }

  Future<void> _requestKcpPayment() async {
    if (_submitting) return;
    _submitting = true;
    _setState(() {});
    if (!_validateBeforePay()) {
      if (mounted) {
        _setState(() {
          _submitting = false;
        });
      }
      return;
    }

    final user = await AuthService.getUser();
    if (user == null || user.id.trim().isEmpty) {
      if (mounted) {
        AppToastOverlay.showAlert(context, '로그인 정보를 확인할 수 없습니다.');
        _setState(() {
          _submitting = false;
        });
      }
      return;
    }

    final cartIds = widget.cartItems.map((e) => e.ctId).toList();
    if (cartIds.isEmpty) {
      if (mounted) {
        AppToastOverlay.showAlert(context, '결제할 상품이 없습니다.');
        _setState(() {
          _submitting = false;
        });
      }
      return;
    }

    try {
      final useMobilePay = _useMobileKcpPay(context);
      final quote = await _loadShippingQuote();
      if (!mounted) return;
      if (quote == null) {
        await _retryShippingQuote();
        return;
      }
      final baseShipping = quote.baseShipping;
      final extraShipping = quote.extraShipping;
      final addressSaved = await _maybeSaveDefaultAddress(user.id);
      if (!mounted) return;
      if (!addressSaved) {
        AppToastOverlay.showAlert(context, '배송지를 저장하지 못했습니다');
        return;
      }
      Future<KcpPaySession> bootstrap() async {
        final cartReturnUrl = kIsWeb ? await _paymentCartReturnUrl() : '';
        await rememberKcpPayCart(prescriptionTab: _paymentIsPrescription);
        final response = await ApiClient.post(
          ApiEndpoints.kcpPayRequest,
          {
            'mb_id': user.id,
            'cart_ids': cartIds,
            'payment_method': _paymentMethodLabel,
            'pay_method': _kcpPayMethodBits,
            'escrow_use': _pointSettings.escrowUse && _useEscrow,
            'shipping_cost': baseShipping + extraShipping,
            'base_shipping_cost': baseShipping,
            'extra_shipping_cost': extraShipping,
            'coupon_discount':
                _productCouponDiscount + _shippingCouponDiscount,
            'cp_ids': _selectedCoupons
                .map((c) => c.id.trim())
                .where((id) => id.isNotEmpty)
                .toList(),
            'coupons': _checkoutCouponPayload(),
            'used_point': _pointDiscount,
            'final_amount': _finalAmount,
            'goods_name': widget.cartItems.length == 1
                ? widget.cartItems.first.itName
                : '${widget.cartItems.first.itName} 외 ${widget.cartItems.length - 1}건',
            'orderer': {
              'name': user.name,
              'email': user.email,
              'tel': user.phone ?? _phoneController.text.trim(),
              'hp': user.phone ?? _phoneController.text.trim(),
            },
            'od_memo': _deliveryRequestMemo,
            if (_pointSettings.hopeDateUse && _hopeDateLabel.isNotEmpty)
              'od_hope_date': _hopeDateLabel,
            'receiver': {
              'name': _receiverController.text.trim(),
              'tel': _phoneController.text.trim(),
              'hp': _phoneController.text.trim(),
              'zip': _zipController.text.trim(),
              // char(3)+char(3) 대비: 서버가 다시 나눠도, 클라이언트가 먼저 3+2로 보냄
              'zip1': _splitZipForApi(_zipController.text.trim())['zip1'] ?? '',
              'zip2': _splitZipForApi(_zipController.text.trim())['zip2'] ?? '',
              'addr1': _addressController.text.trim(),
              'addr2': _detailAddressController.text.trim(),
              'addr3': _addr3ForOrder.trim(),
              'jibeon': _jibeonForOrder.trim(),
              'memo': _deliveryRequestMemo,
            },
            'user_agent': useMobilePay
                ? (defaultTargetPlatform == TargetPlatform.iOS
                    ? 'iPhone'
                    : 'Android')
                : 'Windows',
            'is_mobile': useMobilePay,
            if (kIsWeb) 'return_url': cartReturnUrl,
          },
          additionalHeaders: <String, String>{
            'User-Agent': _kcpRequestUserAgent(mobile: useMobilePay),
          },
        );

        final data = jsonDecode(response.body) as Map<String, dynamic>;
        if (response.statusCode != 200 || data['success'] != true) {
          final serverMessage =
              (data['message'] ?? '결제 요청에 실패했습니다.').toString();
          final quotedBase = data['base_shipping_cost'];
          final quotedExtra = data['extra_shipping_cost'];
          if (serverMessage.contains('배송비가 변경') &&
              quotedBase != null &&
              quotedExtra != null) {
            throw KcpPayStartException(
              '배송비가 변경되었습니다',
              errorCode: 'SHIPPING_CHANGED',
              baseShipping: _paymentMoney(quotedBase),
              extraShipping: _paymentMoney(quotedExtra),
            );
          }
          final amountQuote = _amountQuoteOf(data['expected']);
          if ((data['error_code'] ?? '').toString() == 'AMOUNT_MISMATCH' ||
              serverMessage.contains('결제 금액 검증')) {
            if (amountQuote != null) {
              throw KcpPayStartException(
                '결제 금액이 변경되었습니다',
                errorCode: 'AMOUNT_CHANGED',
                expectedAmount: amountQuote.finalAmount,
                cartPrice: amountQuote.cartPrice,
                baseShipping: amountQuote.baseShipping,
                extraShipping: amountQuote.extraShipping,
                productCoupon: amountQuote.productCoupon,
                shippingCoupon: amountQuote.shippingCoupon,
                usedPoint: amountQuote.usedPoint,
              );
            }
          }
          throw KcpPayStartException(
            serverMessage,
            errorCode: (data['error_code'] ?? '').toString(),
          );
        }
        final html = (data['html'] ?? '').toString();
        final token = (data['token'] ?? '').toString();
        if (html.isEmpty || token.isEmpty) {
          throw KcpPayStartException('KCP 결제 요청 응답이 올바르지 않습니다.');
        }
        return KcpPaySession(html: html, token: token);
      }

      final payScreen = KcpPayWebViewScreen(
        usePcLayout: !useMobilePay,
        bootstrap: bootstrap(),
      );
      dynamic result;
      if (kIsWeb) {
        result = await Navigator.of(context).push<Map<String, dynamic>>(
          PageRouteBuilder(
            opaque: true,
            fullscreenDialog: true,
            pageBuilder: (context, animation, secondaryAnimation) {
              return payScreen;
            },
            transitionsBuilder:
                (context, animation, secondaryAnimation, child) {
              return FadeTransition(opacity: animation, child: child);
            },
          ),
        );
      } else {
        result = await Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => payScreen),
        );
      }

      if (!mounted) return;
      if (result == null) {
        await clearKcpPayToken();
        if (!mounted) return;
        AppToastOverlay.showAlert(context, '결제가 완료되지 않았습니다.');
        return;
      }
      final resultMap = result is Map
          ? Map<String, dynamic>.from(result)
          : <String, dynamic>{};
      final success = resultMap['success'] == true;
      final message = (resultMap['message'] ?? '').toString();
      final errorCode = (resultMap['error_code'] ?? '').toString().trim();
      var orderId = (resultMap['order_id'] ?? '').toString().trim();
      final token = (resultMap['token'] ?? '').toString().trim();

      if (success) {
        await clearKcpPayToken();
        // 가상계좌 등에서 order_id 누락 시 결과 API로 한 번 더 보정
        if (orderId.isEmpty && token.isNotEmpty) {
          try {
            final retry = await ApiClient.get(ApiEndpoints.kcpPayResult(token));
            if (retry.statusCode == 200) {
              final retryData = jsonDecode(retry.body) as Map<String, dynamic>;
              orderId = (retryData['order_id'] ?? '').toString().trim();
            }
          } catch (e) {
            await FailureLog.record(
              code: 'payment.result',
              mbId: user.id,
              reason: e.toString(),
              detail: {'token': token},
            );
          }
        }

        await _clearCheckoutAddressDraft();
        if (!mounted) return;
        OrderService.invalidateOrderList(user.id);
        CartService.invalidateCartCache();
        PointService.invalidate(user.id);
        try {
          final paidUser = await AuthService.getUser();
          if (paidUser != null) {
            CouponService.clearMemberCache(paidUser.id);
          }
        } catch (e) {
          await FailureLog.record(
            code: 'payment.coupon.cache',
            mbId: user.id,
            reason: e.toString(),
          );
        }
        if (orderId.isNotEmpty) {
          Navigator.of(context).pushNamedAndRemoveUntil(
            '/payment-complete',
            (route) => route.isFirst,
            arguments: {'orderId': orderId},
          );
        } else {
          // 성공인데 주문번호가 없으면 주문내역으로 (메인으로 떨어지지 않게)
          Navigator.of(context).pushNamedAndRemoveUntil(
            '/order',
            (route) => route.isFirst,
          );
        }
      } else {
        final code = _resolvePaymentErrorCode(errorCode, message);
        if (code == 'SHIPPING_CHANGED' || message.contains('배송비가 변경')) {
          await _applyReturnedShipping(resultMap, user.id);
          return;
        }
        if (code == 'AMOUNT_CHANGED' ||
            message.contains('결제 금액이 변경') ||
            message.contains('결제 금액 검증')) {
          await _applyReturnedAmount(resultMap);
          return;
        }
        if (code == 'STOCK') {
          await AppAlertDialog.show(
            context,
            title: '결제할 수 없습니다',
            message: '결제 요청에 실패했습니다.',
          );
          await _backToCartAfterPaymentFailure();
          return;
        }
        if (code == '3001' || code == 'USER_CANCELLED') {
          await clearKcpPayToken();
          if (!mounted) return;
          AppToastOverlay.show(context, '결제가 완료되지 않았습니다.');
          return;
        }
        await clearKcpPayToken();
        if (!mounted) return;

        AppToastOverlay.show(
          context,
          message == '결제 요청에 실패했습니다.'
              ? '결제 요청에 실패했습니다.'
              : '결제가 완료되지 않았습니다.',
        );
        await _backToCartAfterPaymentFailure();
      }
    } catch (e) {
      await FailureLog.record(
        code: 'payment.request',
        mbId: user.id,
        reason: e.toString(),
      );
      if (!mounted) return;
      final raw = e is KcpPayStartException ? e.message.trim() : '';
      final keepNotice = e is KcpPayStartException &&
          (e.errorCode == 'SHIPPING_CHANGED' ||
              e.errorCode == 'AMOUNT_CHANGED' ||
              raw.contains('배송비가 변경') ||
              raw.contains('결제 금액이 변경') ||
              raw.contains('결제 금액 검증'));
      final message = keepNotice
          ? raw
          : e is KcpPayStartException
              ? '결제 요청에 실패했습니다.'
              : '결제 요청 중 오류가 발생했습니다.';
      AppToastOverlay.showAlert(context, message);
    } finally {
      if (mounted) {
        _setState(() {
          _submitting = false;
        });
      }
    }
  }

  _AmountQuote? _amountQuoteOf(dynamic expected) {
    if (expected is Map) {
      final finalRaw = expected['final_amount'];
      if (finalRaw == null) return null;
      return _AmountQuote(
        finalAmount: _paymentMoney(finalRaw),
        cartPrice: expected.containsKey('cart_price')
            ? _paymentMoney(expected['cart_price'])
            : null,
        baseShipping: expected.containsKey('base_shipping_cost')
            ? _paymentMoney(expected['base_shipping_cost'])
            : null,
        extraShipping: expected.containsKey('extra_shipping_cost')
            ? _paymentMoney(expected['extra_shipping_cost'])
            : null,
        productCoupon: expected.containsKey('coupon_discount')
            ? _paymentMoney(expected['coupon_discount'])
            : null,
        shippingCoupon: expected.containsKey('shipping_coupon_discount')
            ? _paymentMoney(expected['shipping_coupon_discount'])
            : null,
        usedPoint: expected.containsKey('used_point')
            ? _paymentMoney(expected['used_point'])
            : null,
      );
    }
    if (expected is num || expected is String) {
      return _AmountQuote(finalAmount: _paymentMoney(expected));
    }
    return null;
  }

  Future<void> _applyReturnedAmount(Map<String, dynamic> resultMap) async {
    final quote = _amountQuoteOf(resultMap['expected']) ??
        (resultMap['expected_amount'] == null
            ? null
            : _AmountQuote(finalAmount: _paymentMoney(resultMap['expected_amount'])));
    if (quote != null) {
      final cartPrice = resultMap.containsKey('cart_price')
          ? _paymentMoney(resultMap['cart_price'])
          : quote.cartPrice;
      final productCoupon = resultMap.containsKey('product_coupon_discount')
          ? _paymentMoney(resultMap['product_coupon_discount'])
          : quote.productCoupon;
      final shippingCoupon = resultMap.containsKey('shipping_coupon_discount')
          ? _paymentMoney(resultMap['shipping_coupon_discount'])
          : quote.shippingCoupon;
      final usedPoint = resultMap.containsKey('used_point')
          ? _paymentMoney(resultMap['used_point'])
          : quote.usedPoint;
      final baseShipping = resultMap.containsKey('base_shipping_cost')
          ? _paymentMoney(resultMap['base_shipping_cost'])
          : quote.baseShipping;
      final extraShipping = resultMap.containsKey('extra_shipping_cost')
          ? _paymentMoney(resultMap['extra_shipping_cost'])
          : quote.extraShipping;
      final currentProduct = productCoupon ?? _productCouponDiscount;
      final currentShippingCoupon =
          shippingCoupon ?? _shippingCouponDiscount;
      final currentPoint = usedPoint ?? _pointDiscount;
      final purchase = cartPrice ??
          (quote.finalAmount -
              (baseShipping ?? _baseShipping) -
              (extraShipping ?? _extraShipping) +
              currentProduct +
              currentShippingCoupon +
              currentPoint);
      _setState(() {
        _quotedPurchaseAmount = purchase < 0 ? 0 : purchase;
        if (baseShipping != null) _baseShipping = baseShipping;
        if (extraShipping != null) _extraShipping = extraShipping;
        _quotedProductCoupon = currentProduct < 0 ? 0 : currentProduct;
        _quotedShippingCoupon =
            currentShippingCoupon < 0 ? 0 : currentShippingCoupon;
        _quotedPointDiscount = currentPoint < 0 ? 0 : currentPoint;
        _usedPoint = _quotedPointDiscount!;
        _writePointField(_usedPoint);
        _quotedFinalAmount = quote.finalAmount;
      });
    }
    if (!mounted) return;
    await AppAlertDialog.show(
      context,
      title: '',
      message: '결제 금액이 변경되었습니다',
      confirmText: '확인',
    );
  }

  Future<void> _retryShippingQuote() async {
    final retry = await AppAlertDialog.show(
      context,
      title: '',
      message: '배송비를 확인하지 못했습니다',
      confirmText: '다시 시도',
    );
    if (retry != true || !mounted) return;
    final again = await _loadShippingQuote();
    if (!mounted || again != null) return;
    await AppAlertDialog.show(
      context,
      title: '',
      message: '배송비를 확인하지 못했습니다',
    );
  }

  Future<void> _applyReturnedShipping(
    Map<String, dynamic> resultMap,
    String mbId,
  ) async {
    final hasBase = resultMap.containsKey('base_shipping_cost');
    final hasExtra = resultMap.containsKey('extra_shipping_cost');
    if (hasBase && hasExtra) {
      _setState(() {
        _baseShipping = _paymentMoney(resultMap['base_shipping_cost']);
        _extraShipping = _paymentMoney(resultMap['extra_shipping_cost']);
        _syncCouponLists();
      });
    }
    await FailureLog.record(
      code: 'payment.shipping',
      mbId: mbId,
      reason: '배송비가 변경되었습니다',
      detail: {
        'base': _baseShipping,
        'extra': _extraShipping,
      },
    );
    if (!mounted) return;
    AppToastOverlay.showAlert(context, '배송비가 변경되었습니다');
  }

  int _paymentMoney(dynamic raw) {
    final value = raw is num ? raw.toInt() : int.tryParse('$raw'.trim()) ?? 0;
    return value < 0 ? 0 : value;
  }

  String _resolvePaymentErrorCode(String rawCode, String message) {
    final code = rawCode.trim();
    if (code.isNotEmpty) return code;

    final match = RegExp(r'\[([A-Za-z0-9_]+)\]').firstMatch(message);
    if (match != null) {
      return (match.group(1) ?? '').trim();
    }
    if (message.contains('NO_CODE')) return 'NO_CODE';
    return 'UNKNOWN';
  }
}

class _AmountQuote {
  const _AmountQuote({
    required this.finalAmount,
    this.cartPrice,
    this.baseShipping,
    this.extraShipping,
    this.productCoupon,
    this.shippingCoupon,
    this.usedPoint,
  });

  final int finalAmount;
  final int? cartPrice;
  final int? baseShipping;
  final int? extraShipping;
  final int? productCoupon;
  final int? shippingCoupon;
  final int? usedPoint;
}
