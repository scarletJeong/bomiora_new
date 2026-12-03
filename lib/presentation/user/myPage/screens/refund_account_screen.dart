import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../../../core/constants/app_assets.dart';
import '../../../../core/constants/refund_bank_names.dart';
import '../../../../data/services/auth_service.dart';
import '../../../../data/services/refund_account_service.dart';
import '../../../common/widgets/dropdown_btn.dart';
import '../../../common/widgets/mobile_layout_wrapper.dart';
import '../../../common/widgets/app_toast_overlay.dart';
import '../../../common/widgets/centered_empty_state.dart';
import '../../../common/widgets/load_failure_notice.dart';
import '../../../health/health_common/health_responsive_scale.dart';
import '../../../health/health_common/widgets/health_app_bar.dart';

class RefundAccountScreen extends StatefulWidget {
  const RefundAccountScreen({super.key});

  @override
  State<RefundAccountScreen> createState() => _RefundAccountScreenState();
}

class _RefundAccountScreenState extends State<RefundAccountScreen> {
  final _formKey = GlobalKey<FormState>();
  final _ownerController = TextEditingController();
  final _accountController = TextEditingController();

  static const String _bankEmptyHint = '은행을 선택하세요';

  String _selectedBank = '';
  String _mbId = '';
  bool _isLoggedIn = false;
  bool _loadingRefund = true;
  bool _loadFailed = false;
  bool _saving = false;

  int get _accountDigitCount =>
      _accountController.text.replaceAll(RegExp(r'[^0-9]'), '').length;

  bool get _canSubmit =>
      _selectedBank.trim().isNotEmpty &&
      _accountDigitCount >= 10 &&
      _ownerController.text.trim().isNotEmpty;

  List<String> get _bankItemsForDropdown =>
      RefundBankNames.withCurrent(_selectedBank);

  @override
  void initState() {
    super.initState();
    _ownerController.addListener(_onFormChanged);
    _accountController.addListener(_onFormChanged);
    _loadUser();
  }

  void _onFormChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _loadUser() async {
    final user = await AuthService.getUser();
    if (!mounted) return;
    if (user == null) {
      setState(() {
        _isLoggedIn = false;
        _loadingRefund = false;
      });
      return;
    }
    setState(() {
      _isLoggedIn = true;
      _mbId = user.id;
      _loadingRefund = true;
      _loadFailed = false;
    });
    await _loadRefund(user.id);
  }

  Future<void> _loadRefund(String mbId) async {
    setState(() {
      _loadingRefund = true;
      _loadFailed = false;
    });
    try {
      final data = await RefundAccountService.fetch(mbId);
      if (!mounted) return;
      if (data['success'] == true) {
        final bank =
            '${data['refundBank'] ?? data['mb_refund_bank'] ?? ''}'.trim();
        final acc =
            '${data['refundAccount'] ?? data['mb_refund_account'] ?? ''}'
                .trim();
        final holder =
            '${data['refundHolder'] ?? data['mb_refund_holder'] ?? ''}'.trim();
        setState(() {
          _selectedBank = bank;
          _loadFailed = false;
        });
        _accountController.text = acc;
        _ownerController.text = holder;
      } else {
        setState(() => _loadFailed = true);
      }
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
    } finally {
      if (mounted) {
        setState(() => _loadingRefund = false);
      }
    }
  }

  @override
  void dispose() {
    _ownerController.removeListener(_onFormChanged);
    _accountController.removeListener(_onFormChanged);
    _ownerController.dispose();
    _accountController.dispose();
    super.dispose();
  }

  String _saveFailureMessage(Object? raw) {
    final text = raw?.toString().trim() ?? '';
    if (text.isEmpty || RegExp(r'\(\d{3}\)').hasMatch(text)) {
      return '환불계좌를 저장하지 못했습니다.';
    }
    return text;
  }

  Future<void> _submit() async {
    if (_saving || !_canSubmit) return;
    if (!_formKey.currentState!.validate()) return;

    final user = await AuthService.getUser();
    if (!mounted) return;
    if (user == null) {
      return;
    }

    final digitsOnly =
        _accountController.text.replaceAll(RegExp(r'[^0-9]'), '');

    _saving = true;
    setState(() {});
    try {
      final data = await RefundAccountService.save(
        mbId: user.id,
        refundBank: _selectedBank.trim(),
        refundAccountDigits: digitsOnly,
        refundHolder: _ownerController.text.trim(),
      );
      if (!mounted) return;
      if (data['success'] == true) {
        AppToastOverlay.show(context, '환불계좌 등록이 완료되었습니다.');
        Navigator.pop(context, true);
        return;
      }
      AppToastOverlay.showAlert(context, _saveFailureMessage(data['message']));
    } catch (_) {
      if (!mounted) return;
      AppToastOverlay.showAlert(context, '환불계좌를 저장하지 못했습니다.');
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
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
          title: '환불 계좌 관리',
          leadingIconSize: healthDp(context, 24),
        ),
        child: DefaultTextStyle.merge(
          style: const TextStyle(fontFamily: 'Gmarket Sans TTF'),
          child: _isLoggedIn
              ? _loadingRefund
                  ? Center(
                      child: SizedBox(
                        width: healthDp(context, 36),
                        height: healthDp(context, 36),
                        child: const CircularProgressIndicator(
                            color: Color(0xFFFF5A8D)),
                      ),
                    )
                  : _loadFailed
                      ? Center(
                          child: LoadFailureNotice(
                            message: '환불계좌를 불러오지 못했습니다.',
                            onRetry: () {
                              if (_mbId.isEmpty) return;
                              _loadRefund(_mbId);
                            },
                          ),
                        )
                      : Column(
                          children: [
                            Expanded(
                              child: Form(
                                key: _formKey,
                                child: ListView(
                                  padding: EdgeInsets.fromLTRB(
                                    healthDp(context, 20),
                                    healthDp(context, 10),
                                    healthDp(context, 20),
                                    healthDp(context, 20),
                                  ),
                                  children: [
                                    const _FieldLabel('은행 선택'),
                                    SizedBox(height: healthDp(context, 5)),
                                    DropdownBtn(
                                      items: _bankItemsForDropdown,
                                      value: _selectedBank,
                                      emptyText: _bankEmptyHint,
                                      buttonHeight: healthDp(context, 40),
                                      panelMaxHeight: healthDp(context, 320),
                                      itemFontSizeBase: 12,
                                      itemTextAlign: TextAlign.start,
                                      itemLeadingGapBase: 8,
                                      leadingBuilder: (name) =>
                                          _BankIconLeading(
                                        bankName: name,
                                        size: healthDp(context, 22),
                                      ),
                                      onChanged: (v) =>
                                          setState(() => _selectedBank = v),
                                    ),
                                    SizedBox(height: healthDp(context, 20)),
                                    const _FieldLabel('계좌번호'),
                                    SizedBox(height: healthDp(context, 5)),
                                    _BoxField(
                                      controller: _accountController,
                                      hintText: '계좌번호를 입력해주세요.(- 는 제외)',
                                      keyboardType: TextInputType.number,
                                      inputFormatters: [
                                        FilteringTextInputFormatter.digitsOnly,
                                      ],
                                      validator: (v) {
                                        final digits = (v ?? '').replaceAll(
                                          RegExp(r'[^0-9]'),
                                          '',
                                        );
                                        if (digits.isEmpty) {
                                          return '계좌번호를 입력해주세요';
                                        }
                                        if (digits.length < 10) {
                                          return '계좌번호는 10자리 이상이어야 합니다.';
                                        }
                                        return null;
                                      },
                                    ),
                                    const SizedBox(height: 20),
                                    const _FieldLabel('예금주명'),
                                    SizedBox(height: healthDp(context, 5)),
                                    _BoxField(
                                      controller: _ownerController,
                                      hintText: '예금주 이름을 입력해주세요.',
                                      isLast: true,
                                      validator: (v) =>
                                          (v == null || v.trim().isEmpty)
                                              ? '예금주명을 입력해주세요'
                                              : null,
                                    ),
                                    SizedBox(height: healthDp(context, 10)),
                                    Text(
                                      '*환불 처리를 위해 정확한 계좌정보를 입력해 주세요.',
                                      style: TextStyle(
                                        color: const Color(0xFF898686),
                                        fontSize: healthSp(context, 10),
                                        fontWeight: FontWeight.w300,
                                      ),
                                    ),
                                    SizedBox(height: healthDp(context, 10)),
                                    Text(
                                      '입력하신 정보가 부정확할 경우 환불이 지연되거나 처리되지 않을 수 있으며, 이에 대한 책임은 입력자 본인에게 있습니다.',
                                      style: TextStyle(
                                        color: const Color(0xFF898686),
                                        fontSize: healthSp(context, 10),
                                        fontWeight: FontWeight.w300,
                                        height: 1.1,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            SafeArea(
                              top: false,
                              child: Padding(
                                padding: EdgeInsets.fromLTRB(
                                  healthDp(context, 20),
                                  healthDp(context, 10),
                                  healthDp(context, 20),
                                  healthDp(context, 10),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: _RefundFormButton(
                                        label: '취소',
                                        filled: false,
                                        onTap: () => Navigator.pop(context),
                                      ),
                                    ),
                                    SizedBox(width: healthDp(context, 20)),
                                    Expanded(
                                      child: _RefundFormButton(
                                        label: '확인',
                                        filled: true,
                                        enabled: _canSubmit && !_saving,
                                        onTap: _submit,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        )
              : CenteredEmptyState(
                  iconWidget: CenteredEmptyState.assetIcon(
                    context,
                    AppAssets.emptyRefundIcon,
                  ),
                  message: '로그인 후 이용 가능합니다.',
                  trailing: CenteredEmptyState.loginButtonTrailing(
                    context,
                    onPressed: () async {
                      await Navigator.pushNamed(context, '/login');
                      if (!mounted) return;
                      await _loadUser();
                    },
                  ),
                ),
        ),
      ),
    );
  }
}

class _BankIconLeading extends StatelessWidget {
  const _BankIconLeading({
    required this.bankName,
    required this.size,
  });

  final String bankName;
  final double size;

  @override
  Widget build(BuildContext context) {
    final asset = AppAssets.bankIconForName(bankName);
    if (asset == null) {
      return SizedBox(width: size, height: size);
    }
    final scale = AppAssets.bankIconVisualScale(bankName);
    final Widget image = asset.endsWith('.png')
        ? Padding(
            padding: EdgeInsets.all(size * 0.18),
            child: Image.asset(asset, fit: BoxFit.contain),
          )
        : SvgPicture.asset(
            asset,
            width: size,
            height: size,
            fit: BoxFit.contain,
          );
    return SizedBox(
      width: size,
      height: size,
      child: scale == 1 ? image : Transform.scale(scale: scale, child: image),
    );
  }
}

class _RefundFormButton extends StatelessWidget {
  const _RefundFormButton({
    required this.label,
    required this.filled,
    required this.onTap,
    this.enabled = true,
  });

  final String label;
  final bool filled;
  final VoidCallback onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final height = healthDp(context, 40);
    final radius = healthDp(context, 10);
    final borderW = healthDp(context, 0.5);
    final canTap = enabled;
    final Color fillColor;
    if (!filled) {
      fillColor = Colors.white;
    } else if (!canTap) {
      fillColor = const Color(0x7FD2D2D2);
    } else {
      fillColor = const Color(0xFFFF5A8D);
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: canTap ? onTap : null,
        borderRadius: BorderRadius.circular(radius),
        child: Ink(
          height: height,
          decoration: ShapeDecoration(
            color: fillColor,
            shape: RoundedRectangleBorder(
              side: filled
                  ? BorderSide.none
                  : BorderSide(
                      width: borderW,
                      color: const Color(0x7FD2D2D2),
                    ),
              borderRadius: BorderRadius.circular(radius),
            ),
          ),
          child: Center(
            child: Text(
              label,
              textAlign: TextAlign.center,
              textHeightBehavior: const TextHeightBehavior(
                applyHeightToFirstAscent: false,
                applyHeightToLastDescent: false,
              ),
              style: TextStyle(
                color: filled ? Colors.white : const Color(0xFF898686),
                fontSize: healthSp(context, 16),
                fontWeight: FontWeight.w500,
                height: 1.0,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        color: const Color(0xFF898686),
        fontSize: healthSp(context, 14),
        fontWeight: FontWeight.w500,
        height: 1.57,
      ),
    );
  }
}

class _BoxField extends StatefulWidget {
  const _BoxField({
    required this.controller,
    required this.hintText,
    this.keyboardType,
    this.inputFormatters,
    this.validator,
    this.isLast = false,
  });

  final TextEditingController controller;
  final String hintText;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final String? Function(String?)? validator;
  final bool isLast;

  @override
  State<_BoxField> createState() => _BoxFieldState();
}

class _BoxFieldState extends State<_BoxField> {
  late final FocusNode _focusNode;
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode();
    _focusNode.addListener(_onFocusChanged);
  }

  void _onFocusChanged() {
    final focused = _focusNode.hasFocus;
    if (_focused == focused) return;
    setState(() => _focused = focused);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fieldHeight = healthDp(context, 40);
    final radius = healthDp(context, 10);
    final borderWidth = healthDp(context, 1);

    return FormField<String>(
      initialValue: widget.controller.text,
      validator: (v) => widget.validator?.call(widget.controller.text),
      builder: (field) {
        final borderColor = (field.hasError || _focused)
            ? const Color(0xFFFF5A8D)
            : const Color(0x7FD2D2D2);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: double.infinity,
              height: fieldHeight,
              alignment: Alignment.centerLeft,
              padding: EdgeInsets.symmetric(horizontal: healthDp(context, 10)),
              decoration: ShapeDecoration(
                color: Colors.white,
                shape: RoundedRectangleBorder(
                  side: BorderSide(width: borderWidth, color: borderColor),
                  borderRadius: BorderRadius.circular(radius),
                ),
              ),
              child: TextField(
                controller: widget.controller,
                focusNode: _focusNode,
                keyboardType: widget.keyboardType,
                textInputAction:
                    widget.isLast ? TextInputAction.done : TextInputAction.next,
                inputFormatters: widget.inputFormatters,
                cursorColor: const Color(0xFF1A1A1A),
                style: TextStyle(
                  color: const Color(0xFF1A1A1A),
                  fontSize: healthSp(context, 12),
                  fontWeight: FontWeight.w500,
                  height: 1.2,
                  fontFamily: 'Gmarket Sans TTF',
                ),
                decoration: InputDecoration(
                  isCollapsed: true,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  errorBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  hintText: widget.hintText,
                  hintStyle: TextStyle(
                    color: const Color(0xFF898686),
                    fontSize: healthSp(context, 12),
                    fontWeight: FontWeight.w300,
                    height: 1.2,
                    fontFamily: 'Gmarket Sans TTF',
                  ),
                ),
                onChanged: (value) {
                  field.didChange(value);
                  if (field.hasError) field.validate();
                },
                onSubmitted: (_) {
                  if (widget.isLast) {
                    _focusNode.unfocus();
                  } else {
                    FocusScope.of(context).nextFocus();
                  }
                },
              ),
            ),
            if (field.hasError)
              Padding(
                padding: EdgeInsets.only(top: healthDp(context, 4)),
                child: Text(
                  field.errorText ?? '',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: const Color(0xFFFF5A8D),
                    fontSize: healthSp(context, 11),
                    fontWeight: FontWeight.w300,
                    fontFamily: 'Gmarket Sans TTF',
                    height: 1.0,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}
