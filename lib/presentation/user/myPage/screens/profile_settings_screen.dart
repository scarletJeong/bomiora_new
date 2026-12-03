import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../../auth/widgets/kcp_cert.dart';
import '../../../common/widgets/app_toast_overlay.dart';
import '../../../common/widgets/mobile_layout_wrapper.dart';
import '../../../health/health_common/widgets/health_app_bar.dart';
import '../../../health/health_common/health_responsive_scale.dart';
import '../widgets/my_page_common.dart';
import '../../../common/widgets/centered_empty_state.dart';
import '../../../../core/constants/app_assets.dart';
import '../../../../data/repositories/auth/auth_repository.dart';
import '../../../../data/services/auth_service.dart';
import '../../../../core/validation/app_password_validator.dart';
import '../../../../data/models/user/user_model.dart';

/// 프로필 설정 화면 (개인정보 수정, 비밀번호 변경)
class ProfileSettingsScreen extends StatefulWidget {
  const ProfileSettingsScreen({super.key});

  @override
  State<ProfileSettingsScreen> createState() => _ProfileSettingsScreenState();
}

class _ProfileSettingsScreenState extends State<ProfileSettingsScreen> {
  UserModel? _currentUser;
  bool _profileReady = false;

  // 회원정보 입력 컨트롤러
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _nicknameController = TextEditingController();
  final TextEditingController _phone1Controller = TextEditingController();
  final TextEditingController _phone2Controller = TextEditingController();
  final TextEditingController _phone3Controller = TextEditingController();
  final FocusNode _phone1Focus = FocusNode();
  final FocusNode _phone2Focus = FocusNode();
  final FocusNode _phone3Focus = FocusNode();
  final TextEditingController _verificationController = TextEditingController();
  final TextEditingController _newPasswordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();

  Timer? _verifyTimer;
  int _secondsLeft = 0;
  bool _passwordMismatch = false;
  bool _obscureNewPassword = true;
  bool _obscureConfirmPassword = true;
  bool _contactOtpVerifiedSuccess = false;
  bool _nameKcpBusy = false;
  String? _pendingNameDupinfo;

  static const String _contactOtpPurpose = 'profile_phone';
  static final List<TextInputFormatter> _digitsOnlyFormatters = [
    FilteringTextInputFormatter.digitsOnly,
  ];
  static final List<TextInputFormatter> _nicknameFormatters = [
    FilteringTextInputFormatter.allow(
      RegExp(r'[a-zA-Z0-9ㄱ-ㅎㅏ-ㅣ가-힣]'),
    ),
  ];
  String _originalPhoneDigits = '';
  String _originalNickname = '';
  String _originalName = '';

  /// 인증번호 확인에 성공한 연락처 숫자. 이 번호가 입력란과 같으면 저장할 수 있습니다.
  String? _otpVerifiedDigits;

  /// 서버 `cf_nick_modify` 일수. 세션 응답 전·실패 시 웹 설치 기본값 60.
  static const int _defaultNickModifyDays = 60;
  int _nickModifyDays = _defaultNickModifyDays;
  String? _contactOtpToken;
  bool _contactPhoneVerified = true;
  bool _contactOtpSending = false;
  bool _contactOtpVerifying = false;
  String? _contactOtpErrorText;

  @override
  void initState() {
    super.initState();
    _loadCurrentUser();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _nicknameController.dispose();
    _phone1Controller.dispose();
    _phone2Controller.dispose();
    _phone3Controller.dispose();
    _phone1Focus.dispose();
    _phone2Focus.dispose();
    _phone3Focus.dispose();
    _verificationController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    _verifyTimer?.cancel();
    super.dispose();
  }

  Future<void> _loadCurrentUser() async {
    var user = await AuthService.getUser();
    if (!mounted) return;
    if (user == null) {
      setState(() {
        _profileReady = true;
        _currentUser = null;
      });
      return;
    }

    final refreshed = await AuthService.refreshUserFromServer();
    if (!mounted) return;
    final currentUser = refreshed ?? user;

    final phone = (currentUser.phone ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    final days = currentUser.nickModifyDays;
    setState(() {
      _profileReady = true;
      _currentUser = currentUser;
      _nickModifyDays =
          (days != null && days >= 0) ? days : _defaultNickModifyDays;
      _originalName = currentUser.name.trim();
      _nameController.text = _originalName;
      _pendingNameDupinfo = null;
      _originalNickname = currentUser.nickname ?? '';
      _nicknameController.text = _originalNickname;

      if (phone.length >= 10) {
        _phone1Controller.text = phone.substring(0, 3);
        _phone2Controller.text = phone.substring(3, phone.length - 4);
        _phone3Controller.text = phone.substring(phone.length - 4);
      } else {
        _phone1Controller.text = '';
        _phone2Controller.text = '';
        _phone3Controller.text = '';
      }
      _originalPhoneDigits = phone;
      _otpVerifiedDigits = null;
      _contactPhoneVerified = true;
      _contactOtpToken = null;
      _contactOtpErrorText = null;
      _contactOtpVerifiedSuccess = false;
      _verificationController.clear();
      _secondsLeft = 0;
      _verifyTimer?.cancel();
    });
  }

  String _formatTime(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  void _startVerificationCountdown(int initialSeconds) {
    _verifyTimer?.cancel();
    setState(() => _secondsLeft = initialSeconds);
    _verifyTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      if (_secondsLeft <= 1) {
        timer.cancel();
        setState(() => _secondsLeft = 0);
        return;
      }
      setState(() => _secondsLeft -= 1);
    });
  }

  static String _digitsOnly(String s) => s.replaceAll(RegExp(r'[^0-9]'), '');

  DateTime? _parseNicknameChangedAt(String? raw) {
    final text = (raw ?? '').trim();
    if (text.isEmpty || text.startsWith('0000-00-00')) return null;
    final iso = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(text);
    if (iso != null) {
      final y = int.tryParse(iso.group(1)!);
      final m = int.tryParse(iso.group(2)!);
      final d = int.tryParse(iso.group(3)!);
      if (y != null && m != null && d != null) {
        return DateTime(y, m, d);
      }
    }
    final digits = text.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length < 8) return null;
    final y = int.tryParse(digits.substring(0, 4));
    final m = int.tryParse(digits.substring(4, 6));
    final d = int.tryParse(digits.substring(6, 8));
    if (y == null || m == null || d == null) return null;
    return DateTime(y, m, d);
  }

  DateTime? get _nextNicknameChangeDate {
    if (_nickModifyDays <= 0) return null;
    final last = _parseNicknameChangedAt(_currentUser?.nicknameChangedAt);
    if (last == null) return null;
    return DateTime(last.year, last.month, last.day)
        .add(Duration(days: _nickModifyDays));
  }

  bool _canChangeNicknameNow() {
    if (_nickModifyDays <= 0) return true;
    final next = _nextNicknameChangeDate;
    if (next == null) return true;
    final today = DateTime.now();
    final todayDate = DateTime(today.year, today.month, today.day);
    final nextDate = DateTime(next.year, next.month, next.day);
    return !todayDate.isBefore(nextDate);
  }

  String get _nicknameLimitMessage => '닉네임은 $_nickModifyDays일에 1번만 변경할 수 있습니다.';

  bool get _nicknameChanged =>
      _nicknameController.text.trim() != _originalNickname.trim();

  bool get _phoneChanged =>
      _digitsOnly(_enteredPhoneDigits) != _originalPhoneDigits;

  bool get _nicknameReady =>
      _nicknameChanged && _nicknameController.text.trim().isNotEmpty;

  bool get _nameReady {
    final next = _nameController.text.trim();
    if (next.isEmpty || next == _originalName) return false;
    return (_pendingNameDupinfo ?? '').trim().isNotEmpty;
  }

  /// 인증번호 확인이 끝난 현재 연락처면 저장할 수 있습니다.
  bool get _phoneReady {
    if (!_contactOtpVerifiedSuccess || _otpVerifiedDigits == null) return false;
    return _digitsOnly(_enteredPhoneDigits) == _otpVerifiedDigits;
  }

  bool get _passwordInProgress =>
      _newPasswordController.text.isNotEmpty ||
      _confirmPasswordController.text.isNotEmpty;

  bool get _passwordReady {
    final pw = _newPasswordController.text;
    final confirm = _confirmPasswordController.text;
    return pw.isNotEmpty &&
        confirm.isNotEmpty &&
        pw == confirm &&
        isValidAppPassword(pw);
  }

  /// 이름(본인인증), 닉네임, 인증된 연락처, 비밀번호 중 하나라도 저장 가능하면 저장 버튼을 켭니다.
  bool get _hasProfileChanges =>
      _nameReady || _nicknameReady || _phoneReady || _passwordReady;

  String _formatBirthDisplay(String? raw) {
    final digits = (raw ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length < 8) return '';
    return '${digits.substring(0, 4)}.${digits.substring(4, 6)}.${digits.substring(6, 8)}';
  }

  String? _readCertString(Map<String, dynamic> source, List<String> keys) {
    for (final key in keys) {
      final v = source[key];
      if (v == null) continue;
      final s = v.toString().trim();
      if (s.isNotEmpty) return s;
    }
    return null;
  }

  Future<void> _openNameKcpCert() async {
    if (_nameKcpBusy || _currentUser == null) return;
    setState(() => _nameKcpBusy = true);
    try {
      final cert = await Navigator.push<Map<String, dynamic>?>(
        context,
        PageRouteBuilder<Map<String, dynamic>?>(
          opaque: false,
          barrierDismissible: false,
          barrierColor: const Color(0x991A1A1A),
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
          pageBuilder: (context, animation, secondaryAnimation) {
            return const KcpCertWebViewScreen(
              flow: 'profile',
              popResultToParent: true,
            );
          },
        ),
      );
      if (!mounted) return;
      if (cert == null) return;
      if (cert['popupBlocked'] == true) {
        AppToastOverlay.showAlert(
          context,
          '팝업이 차단되어 본인인증을 진행할 수 없습니다.',
        );
        return;
      }
      if (cert['duplicate'] == true) {
        AppToastOverlay.showAlert(
          context,
          '이미 다른 계정에 등록된 본인인증 정보입니다.',
        );
        return;
      }
      if (cert['cert_completed'] != true) return;

      final name = _readCertString(cert, [
            'name',
            'user_name',
            'mem_name',
            'userName',
          ]) ??
          '';
      final dup = _readCertString(cert, [
            'mb_dupinfo',
            'mbDupinfo',
            'di',
            'dupinfo',
          ]) ??
          '';
      if (name.isEmpty || dup.isEmpty) {
        AppToastOverlay.showAlert(context, '본인인증 정보를 확인하지 못했습니다.');
        return;
      }
      setState(() {
        _nameController.text = name;
        _pendingNameDupinfo = dup;
      });
      AppToastOverlay.show(context, '본인인증 이름이 반영되었습니다. 저장해 주세요.');
    } finally {
      if (mounted) setState(() => _nameKcpBusy = false);
    }
  }

  void _onFormChanged() {
    if (mounted) setState(() {});
  }

  String _formatYmdDot(DateTime date) {
    final m = date.month.toString().padLeft(2, '0');
    final d = date.day.toString().padLeft(2, '0');
    return '${date.year}.$m.$d';
  }

  TextStyle _inputHintStyle(BuildContext context) {
    return TextStyle(
      color: const Color(0xFF898686),
      fontSize: healthSp(context, 14),
      fontFamily: 'Gmarket Sans TTF',
      fontWeight: FontWeight.w300,
      height: 1,
    );
  }

  TextStyle _hintWarningStyle(
    BuildContext context, {
    Color color = const Color(0xFF898686),
  }) {
    return TextStyle(
      color: color,
      fontSize: healthSp(context, 10),
      fontFamily: 'Gmarket Sans TTF',
      fontWeight: FontWeight.w300,
      height: 1,
    );
  }

  bool get _confirmOtpActive =>
      !_contactPhoneVerified &&
      _contactOtpToken != null &&
      _contactOtpToken!.isNotEmpty;

  ButtonStyle _confirmOtpButtonStyle() {
    final pink = _confirmOtpActive || _contactOtpVerifying;
    return ElevatedButton.styleFrom(
      backgroundColor: pink ? const Color(0xFFFF5A8D) : const Color(0x7FD2D2D2),
      disabledBackgroundColor:
          pink ? const Color(0xFFFF5A8D) : const Color(0x7FD2D2D2),
      disabledForegroundColor: Colors.white,
      elevation: 0,
      padding: EdgeInsets.symmetric(horizontal: healthDp(context, 20)),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(healthDp(context, 10)),
      ),
    );
  }

  Widget _passwordVisibilityIcon({
    required bool obscure,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Padding(
        padding: EdgeInsets.only(left: healthDp(context, 8)),
        child: Icon(
          obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined,
          size: healthDp(context, 18),
          color: const Color(0xFF898686),
        ),
      ),
    );
  }

  void _showNicknameChangeLimitToast() {
    AppToastOverlay.show(context, _nicknameLimitMessage);
  }

  void _showSaveFailure(Object? message, String fallback) {
    final text = message?.toString().trim() ?? '';
    AppToastOverlay.showAlert(
      context,
      text.isEmpty ? fallback : text,
    );
  }

  String _formatPhoneForApi(String phoneDigits) {
    if (phoneDigits.length == 11) {
      return '${phoneDigits.substring(0, 3)}-${phoneDigits.substring(3, 7)}-${phoneDigits.substring(7)}';
    }
    if (phoneDigits.length == 10) {
      return '${phoneDigits.substring(0, 3)}-${phoneDigits.substring(3, 6)}-${phoneDigits.substring(6)}';
    }
    return phoneDigits;
  }

  String get _enteredPhoneDigits =>
      '${_phone1Controller.text.trim()}${_phone2Controller.text.trim()}${_phone3Controller.text.trim()}';

  void _onPhoneDigitsChanged() {
    final entered = _digitsOnly(_enteredPhoneDigits);
    if (_otpVerifiedDigits != null && entered == _otpVerifiedDigits) {
      if (!_contactPhoneVerified || !_contactOtpVerifiedSuccess) {
        setState(() {
          _contactPhoneVerified = true;
          _contactOtpVerifiedSuccess = true;
        });
      }
      return;
    }
    setState(() {
      if (entered != _originalPhoneDigits) {
        _contactPhoneVerified = false;
        if (_contactOtpVerifiedSuccess || _contactOtpToken != null) {
          _otpVerifiedDigits = null;
          _contactOtpToken = null;
          _contactOtpVerifiedSuccess = false;
          _secondsLeft = 0;
          _verifyTimer?.cancel();
        }
        _contactOtpErrorText = null;
      } else {
        _otpVerifiedDigits = null;
        _contactPhoneVerified = true;
        _contactOtpToken = null;
        _contactOtpErrorText = null;
        _contactOtpVerifiedSuccess = false;
        _secondsLeft = 0;
        _verifyTimer?.cancel();
      }
    });
  }

  Future<void> _requestContactChangeOtp() async {
    if (_currentUser == null) return;
    final name = _currentUser!.name.trim();
    final phoneDigits = _digitsOnly(_enteredPhoneDigits);
    if (name.isEmpty) {
      if (!mounted) return;
      setState(() {
        _contactOtpErrorText = '이름 정보가 없습니다.';
      });
      return;
    }
    if (phoneDigits.length < 10) {
      if (!mounted) return;
      setState(() {
        _contactOtpErrorText = '연락처를 올바르게 입력해 주세요.';
      });
      return;
    }
    final phoneApi = _formatPhoneForApi(phoneDigits);

    setState(() {
      _contactOtpSending = true;
      _contactOtpErrorText = null;
      _contactPhoneVerified = false;
      _otpVerifiedDigits = null;
      _contactOtpToken = null;
      _contactOtpVerifiedSuccess = false;
    });
    final send = await AuthRepository.otpSend(
      purpose: _contactOtpPurpose,
      name: name,
      phone: phoneApi,
    );
    if (!mounted) return;
    setState(() => _contactOtpSending = false);

    if (send['success'] != true) {
      setState(() {
        _contactOtpErrorText = send['error']?.toString() ?? '인증번호 발송에 실패했습니다.';
      });
      return;
    }

    final token = send['otpToken']?.toString();
    if (token == null || token.isEmpty) {
      setState(() {
        _contactOtpErrorText = '인증 응답이 올바르지 않습니다. (otpToken 누락)';
      });
      return;
    }

    final ttl = int.tryParse(send['ttlSeconds']?.toString() ?? '');
    final ttlSeconds = (ttl != null && ttl > 0 && ttl <= 600) ? ttl : 180;

    setState(() {
      _contactOtpToken = token;
      _verificationController.clear();
      _contactOtpErrorText = null;
    });
    _startVerificationCountdown(ttlSeconds);
  }

  Future<void> _confirmContactChangeOtp() async {
    final token = _contactOtpToken;
    final code = _verificationController.text.trim();
    if (token == null || token.isEmpty) {
      if (!mounted) return;
      setState(() {
        _contactOtpErrorText = '변경하기를 눌러 인증번호를 받아 주세요.';
      });
      return;
    }
    if (code.length < 6) {
      if (!mounted) return;
      setState(() {
        _contactOtpErrorText = '인증번호 6자리를 입력해 주세요.';
      });
      return;
    }

    setState(() {
      _contactOtpVerifying = true;
      _contactOtpErrorText = null;
    });
    final verify = await AuthRepository.otpVerify(
      otpToken: token,
      code: code,
      purpose: _contactOtpPurpose,
    );
    if (!mounted) return;
    setState(() => _contactOtpVerifying = false);

    if (verify['success'] != true) {
      final serverError = verify['error']?.toString().trim() ?? '';
      setState(() {
        _contactOtpErrorText =
            verify['transportFailure'] == true || serverError.isEmpty
                ? '인증에 실패했습니다.'
                : serverError;
      });
      return;
    }

    final verifiedDigits = _digitsOnly(_enteredPhoneDigits);
    setState(() {
      _otpVerifiedDigits = verifiedDigits;
      _contactPhoneVerified = true;
      _contactOtpToken = null;
      _secondsLeft = 0;
      _contactOtpErrorText = null;
      _contactOtpVerifiedSuccess = true;
    });
    _verifyTimer?.cancel();
  }

  void _recomputePasswordMismatch() {
    final pw = _newPasswordController.text;
    final confirm = _confirmPasswordController.text;
    final mismatch = confirm.isNotEmpty && pw != confirm;
    if (mismatch != _passwordMismatch) {
      setState(() => _passwordMismatch = mismatch);
    }
  }

  Future<void> _saveProfile() async {
    if (_currentUser == null) return;
    if (!_hasProfileChanges) return;

    if (_nicknameReady && !_canChangeNicknameNow()) {
      _showNicknameChangeLimitToast();
      _nicknameController.text = _originalNickname;
      if (mounted) setState(() {});
      return;
    }

    if (_phoneChanged && !_contactPhoneVerified) {
      if (!mounted) return;
      AppToastOverlay.showAlert(context, '인증번호를 입력하세요');
      return;
    }

    if (_passwordInProgress && !_passwordReady) {
      if (!mounted) return;
      AppToastOverlay.showAlert(context, '비밀번호를 확인해 주세요');
      return;
    }

    var profileSaved = false;
    try {
      if (_nameReady || _nicknameReady || _phoneReady) {
        final phone = _phoneReady
            ? (_otpVerifiedDigits ?? _digitsOnly(_enteredPhoneDigits))
            : _originalPhoneDigits;
        final result = await AuthService.updateProfile(
          mbId: _currentUser!.id,
          name: _nameReady ? _nameController.text.trim() : _originalName,
          nickname: _nicknameController.text
              .trim()
              .replaceAll(RegExp(r'[^a-zA-Z0-9ㄱ-ㅎㅏ-ㅣ가-힣]'), ''),
          phone: phone,
          fromKcp: _nameReady,
          mbDupinfo: _nameReady ? _pendingNameDupinfo : null,
        );

        if (!mounted) return;

        if (result['success'] != true) {
          if (result['code'] == 'NICKNAME_CHANGE_TOO_SOON') {
            _showNicknameChangeLimitToast();
            _nicknameController.text = _originalNickname;
            if (mounted) setState(() {});
          } else {
            _showSaveFailure(result['message'], '프로필 수정에 실패했습니다.');
          }
          return;
        }
        if (_nameReady) {
          _originalName = _nameController.text.trim();
          _pendingNameDupinfo = null;
        }
        profileSaved = true;
      }

      if (_passwordReady) {
        final pwResult = await AuthService.changePassword(
          mbId: _currentUser!.id,
          newPassword: _newPasswordController.text,
        );
        if (!mounted) return;
        if (pwResult['success'] != true) {
          if (profileSaved) await _loadCurrentUser();
          if (!mounted) return;
          _showSaveFailure(pwResult['message'], '비밀번호 변경에 실패했습니다.');
          return;
        }
        _newPasswordController.clear();
        _confirmPasswordController.clear();
        profileSaved = true;
      }

      if (profileSaved) {
        await _loadCurrentUser();
        if (!mounted) return;
        AppToastOverlay.show(context, '저장했습니다.');
      }
    } catch (_) {
      if (profileSaved && mounted) await _loadCurrentUser();
      if (!mounted) return;
      AppToastOverlay.showAlert(context, '저장하지 못했습니다.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return MobileAppLayoutWrapper(
      appBar: const HealthAppBar(title: '개인정보수정'),
      child: DefaultTextStyle.merge(
        style: const TextStyle(fontFamily: 'Gmarket Sans TTF'),
        child: _buildPersonalInfoBody(),
      ),
    );
  }

  Widget _buildPersonalInfoBody() {
    // 사용자 정보가 로드되지 않았으면 로딩 표시
    if (!_profileReady) {
      return const MyPageLoadingIndicator();
    }
    if (_currentUser == null) {
      return CenteredEmptyState(
        iconWidget: CenteredEmptyState.assetIcon(
          context,
          AppAssets.emptySettingIcon,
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
      );
    }

    Widget phoneSegment({
      required TextEditingController controller,
      required FocusNode focusNode,
      required int maxLength,
      FocusNode? nextFocus,
    }) {
      final fontSize = healthSp(context, 16);
      return _InputBox(
        padding: EdgeInsets.symmetric(horizontal: healthDp(context, 2)),
        alignment: Alignment.center,
        child: TextField(
          controller: controller,
          focusNode: focusNode,
          keyboardType: TextInputType.phone,
          textInputAction:
              nextFocus == null ? TextInputAction.done : TextInputAction.next,
          inputFormatters: _digitsOnlyFormatters,
          maxLength: maxLength,
          textAlign: TextAlign.center,
          textAlignVertical: TextAlignVertical.center,
          cursorColor: const Color(0xFF1A1A1A),
          onChanged: (value) {
            _onPhoneDigitsChanged();
            if (value.length == maxLength && nextFocus != null) {
              nextFocus.requestFocus();
            }
          },
          onSubmitted: (_) {
            if (nextFocus != null) {
              nextFocus.requestFocus();
            } else {
              focusNode.unfocus();
            }
          },
          decoration: const InputDecoration(
            counterText: '',
            border: InputBorder.none,
            isCollapsed: true,
            isDense: true,
            contentPadding: EdgeInsets.zero,
          ),
          strutStyle: StrutStyle(
            fontSize: fontSize,
            height: 1,
            forceStrutHeight: true,
            leading: 0,
          ),
          style: TextStyle(
            color: const Color(0xFF1A1A1A),
            fontSize: fontSize,
            fontWeight: FontWeight.w500,
            height: 1,
          ),
        ),
      );
    }

    Widget buildPhoneRow() {
      final gap = healthDp(context, 5);
      return Row(
        children: [
          Expanded(
            child: phoneSegment(
              controller: _phone1Controller,
              focusNode: _phone1Focus,
              maxLength: 3,
              nextFocus: _phone2Focus,
            ),
          ),
          SizedBox(width: gap),
          const _Hyphen(),
          SizedBox(width: gap),
          Expanded(
            child: phoneSegment(
              controller: _phone2Controller,
              focusNode: _phone2Focus,
              maxLength: 4,
              nextFocus: _phone3Focus,
            ),
          ),
          SizedBox(width: gap),
          const _Hyphen(),
          SizedBox(width: gap),
          Expanded(
            child: phoneSegment(
              controller: _phone3Controller,
              focusNode: _phone3Focus,
              maxLength: 4,
            ),
          ),
        ],
      );
    }

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              healthDp(context, 20),
              healthDp(context, 20),
              healthDp(context, 20),
              0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildProfileFormContent(
                  buildPhoneRow: buildPhoneRow,
                ),
                SizedBox(height: healthDp(context, 20)),
                _buildWithdrawMemberLink(),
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
            child: SizedBox(
              width: double.infinity,
              height: healthDp(context, 40),
              child: ElevatedButton(
                onPressed: _hasProfileChanges ? _saveProfile : null,
                style: ElevatedButton.styleFrom(
                  backgroundColor: _hasProfileChanges
                      ? const Color(0xFFFF5A8D)
                      : const Color(0x7FD2D2D2),
                  disabledBackgroundColor: const Color(0x7FD2D2D2),
                  disabledForegroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(healthDp(context, 10)),
                  ),
                ),
                child: Text(
                  '저장',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: healthSp(context, 16),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildWithdrawMemberLink() {
    return Align(
      alignment: Alignment.centerRight,
      child: InkWell(
        onTap: () => Navigator.pushNamed(context, '/withdraw'),
        borderRadius: BorderRadius.circular(healthDp(context, 8)),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: healthDp(context, 6),
            vertical: healthDp(context, 6),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '회원탈퇴',
                style: TextStyle(
                  color: const Color(0xFF898686),
                  fontSize: healthSp(context, 12),
                  fontFamily: 'Gmarket Sans TTF',
                  fontWeight: FontWeight.w500,
                ),
              ),
              SizedBox(width: healthDp(context, 1)),
              Icon(
                Icons.chevron_right,
                size: healthDp(context, 16),
                color: const Color(0xFF898686),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProfileFormContent({
    required Widget Function() buildPhoneRow,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _ProfileHeader(
          name:
              '${(_nameController.text.trim().isNotEmpty ? _nameController.text.trim() : _currentUser!.name)} 님',
          email: _currentUser!.email,
        ),
        SizedBox(height: healthDp(context, 16)),
        Text(
          '이름',
          style: TextStyle(
            color: const Color(0xFF1A1A1A),
            fontSize: healthSp(context, 16),
            fontWeight: FontWeight.w500,
          ),
        ),
        SizedBox(height: healthDp(context, 5)),
        Row(
          children: [
            Expanded(
              child: _InputBox(
                padding:
                    EdgeInsets.symmetric(horizontal: healthDp(context, 10)),
                child: TextField(
                  controller: _nameController,
                  readOnly: true,
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    isCollapsed: true,
                    contentPadding: EdgeInsets.zero,
                    hintText: '본인인증으로 이름을 확인해 주세요',
                    hintStyle: _inputHintStyle(context),
                  ),
                  style: TextStyle(
                    color: const Color(0xFF1A1A1A),
                    fontSize: healthSp(context, 16),
                    fontWeight: FontWeight.w500,
                    height: 1,
                  ),
                ),
              ),
            ),
            SizedBox(width: healthDp(context, 8)),
            SizedBox(
              height: healthDp(context, 40),
              child: ElevatedButton(
                onPressed: _nameKcpBusy ? null : _openNameKcpCert,
                style: MyPageButtonStyles.pinkElevated(
                  padding:
                      EdgeInsets.symmetric(horizontal: healthDp(context, 14)),
                ).copyWith(
                  minimumSize: WidgetStatePropertyAll(
                    Size(0, healthDp(context, 40)),
                  ),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: WidgetStatePropertyAll(
                    RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.circular(healthDp(context, 10)),
                    ),
                  ),
                ),
                child: Text(
                  _nameKcpBusy ? '인증 중…' : '본인인증',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: healthSp(context, 14),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: healthDp(context, 4)),
        Text(
          _nameReady
              ? '*본인인증 이름이 반영되었습니다. 저장하면 적용됩니다.'
              : '*이름은 본인인증으로만 변경할 수 있습니다.',
          style: _hintWarningStyle(
            context,
            color:
                _nameReady ? const Color(0xFFFF5A8D) : const Color(0xFF898686),
          ),
        ),
        if (_formatBirthDisplay(_currentUser!.birthDate).isNotEmpty) ...[
          SizedBox(height: healthDp(context, 16)),
          Text(
            '생년월일',
            style: TextStyle(
              color: const Color(0xFF1A1A1A),
              fontSize: healthSp(context, 16),
              fontWeight: FontWeight.w500,
            ),
          ),
          SizedBox(height: healthDp(context, 5)),
          _InputBox(
            padding: EdgeInsets.symmetric(horizontal: healthDp(context, 10)),
            child: Text(
              _formatBirthDisplay(_currentUser!.birthDate),
              style: TextStyle(
                color: const Color(0xFF898686),
                fontSize: healthSp(context, 16),
                fontWeight: FontWeight.w500,
                height: 1,
              ),
            ),
          ),
          SizedBox(height: healthDp(context, 4)),
          Text(
            '*생년월일은 수정할 수 없습니다.',
            style: _hintWarningStyle(context),
          ),
        ],
        SizedBox(height: healthDp(context, 16)),
        Text(
          '닉네임',
          style: TextStyle(
            color: const Color(0xFF1A1A1A),
            fontSize: healthSp(context, 16),
            fontWeight: FontWeight.w500,
          ),
        ),
        SizedBox(height: healthDp(context, 5)),
        GestureDetector(
          onTap:
              !_canChangeNicknameNow() ? _showNicknameChangeLimitToast : null,
          child: AbsorbPointer(
            absorbing: !_canChangeNicknameNow(),
            child: _InputBox(
              padding: EdgeInsets.symmetric(horizontal: healthDp(context, 10)),
              child: TextField(
                controller: _nicknameController,
                readOnly: !_canChangeNicknameNow(),
                inputFormatters: _nicknameFormatters,
                cursorColor: const Color(0xFF1A1A1A),
                onChanged: (_) => _onFormChanged(),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  isCollapsed: true,
                  contentPadding: EdgeInsets.zero,
                  hintText: '닉네임을 입력해 주세요',
                  hintStyle: _inputHintStyle(context),
                ),
                style: TextStyle(
                  color: !_canChangeNicknameNow()
                      ? const Color(0xFF898686)
                      : const Color(0xFF1A1A1A),
                  fontSize: healthSp(context, 16),
                  fontWeight: FontWeight.w500,
                  height: 1,
                ),
              ),
            ),
          ),
        ),
        if (!_canChangeNicknameNow() && _nextNicknameChangeDate != null) ...[
          SizedBox(height: healthDp(context, 4)),
          Text(
            '*닉네임은 $_nickModifyDays일에 1번 변경할 수 있습니다. \n(다음 변경: ${_formatYmdDot(_nextNicknameChangeDate!)})',
            style: _hintWarningStyle(context),
          ),
        ],
        SizedBox(height: healthDp(context, 16)),
        Text(
          '연락처',
          style: TextStyle(
            color: const Color(0xFF1A1A1A),
            fontSize: healthSp(context, 16),
            fontWeight: FontWeight.w500,
          ),
        ),
        SizedBox(height: healthDp(context, 8)),
        Row(
          children: [
            Expanded(child: buildPhoneRow()),
            SizedBox(width: healthDp(context, 8)),
            SizedBox(
              height: healthDp(context, 40),
              child: ElevatedButton(
                onPressed: _contactOtpSending ? null : _requestContactChangeOtp,
                style: MyPageButtonStyles.pinkElevated(
                  padding:
                      EdgeInsets.symmetric(horizontal: healthDp(context, 14)),
                ).copyWith(
                  minimumSize: WidgetStatePropertyAll(
                    Size(0, healthDp(context, 40)),
                  ),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: WidgetStatePropertyAll(
                    RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.circular(healthDp(context, 10)),
                    ),
                  ),
                ),
                child: Text(
                  _contactOtpSending ? '발송 중…' : '변경하기',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: healthSp(context, 14),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: healthDp(context, 8)),
        Row(
          children: [
            Expanded(
              child: _InputBox(
                borderColor: _contactOtpErrorText != null
                    ? const Color(0xFFFF5A8D)
                    : const Color(0x7FD2D2D2),
                alignment: Alignment.centerLeft,
                padding:
                    EdgeInsets.symmetric(horizontal: healthDp(context, 10)),
                child: TextField(
                  controller: _verificationController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: false,
                    signed: false,
                  ),
                  inputFormatters: _digitsOnlyFormatters,
                  cursorColor: const Color(0xFF1A1A1A),
                  onChanged: (_) {
                    setState(() => _contactOtpErrorText = null);
                  },
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    isCollapsed: true,
                    contentPadding: EdgeInsets.zero,
                    hintText: '인증번호를 입력해 주세요',
                    hintStyle: _inputHintStyle(context),
                  ),
                  style: TextStyle(
                    color: const Color(0xFF1A1A1A),
                    fontSize: healthSp(context, 16),
                    fontWeight: FontWeight.w500,
                    height: 1,
                  ),
                ),
              ),
            ),
            if (_secondsLeft > 0) ...[
              SizedBox(width: healthDp(context, 10)),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.access_time,
                    size: healthDp(context, 14),
                    color: Color(0xFFFF5A8D),
                  ),
                  SizedBox(width: healthDp(context, 2)),
                  Text(
                    _formatTime(_secondsLeft),
                    style: TextStyle(
                      color: Color(0xFFFF5A8D),
                      fontSize: healthSp(context, 12),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ],
            SizedBox(width: healthDp(context, 10)),
            SizedBox(
              height: healthDp(context, 40),
              child: ElevatedButton(
                onPressed: (_confirmOtpActive &&
                        !_contactOtpVerifying &&
                        !_contactOtpSending)
                    ? _confirmContactChangeOtp
                    : null,
                style: _confirmOtpButtonStyle(),
                child: Text(
                  _contactOtpVerifying ? '확인 중…' : '확인',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: healthSp(context, 14),
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ),
          ],
        ),
        if (_contactOtpErrorText != null &&
            _contactOtpErrorText!.isNotEmpty) ...[
          SizedBox(height: healthDp(context, 6)),
          Text(
            _contactOtpErrorText!,
            style: _hintWarningStyle(context, color: const Color(0xFFFF5A8D)),
          ),
        ] else if (_contactOtpVerifiedSuccess) ...[
          SizedBox(height: healthDp(context, 6)),
          Text(
            '인증번호가 확인되었습니다.',
            style: TextStyle(
              color: const Color(0xFF2FAF66),
              fontSize: healthSp(context, 10),
              fontFamily: 'Gmarket Sans TTF',
              fontWeight: FontWeight.w300,
              height: 1,
            ),
          ),
        ],
        SizedBox(height: healthDp(context, 16)),
        Text(
          '비밀번호 설정',
          style: TextStyle(
            color: const Color(0xFF1A1A1A),
            fontSize: healthSp(context, 16),
            fontWeight: FontWeight.w500,
            height: 1,
          ),
        ),
        SizedBox(height: healthDp(context, 8)),
        _InputBox(
          padding: EdgeInsets.symmetric(horizontal: healthDp(context, 10)),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _newPasswordController,
                  obscureText: _obscureNewPassword,
                  cursorColor: const Color(0xFF1A1A1A),
                  onChanged: (_) {
                    _recomputePasswordMismatch();
                    _onFormChanged();
                  },
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    isCollapsed: true,
                    contentPadding: EdgeInsets.zero,
                    hintText: '새 비밀번호를 입력해 주세요.',
                    hintStyle: _inputHintStyle(context),
                  ),
                  style: TextStyle(
                    color: const Color(0xFF1A1A1A),
                    fontSize: healthSp(context, 12),
                    fontWeight: FontWeight.w500,
                    height: 1,
                  ),
                ),
              ),
              _passwordVisibilityIcon(
                obscure: _obscureNewPassword,
                onTap: () => setState(
                  () => _obscureNewPassword = !_obscureNewPassword,
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: healthDp(context, 4)),
        Text(
          '*8~16자/문자,숫자,특수문자 모두 혼용',
          style: _hintWarningStyle(
            context,
            color: _newPasswordController.text.isNotEmpty &&
                    !isValidAppPassword(_newPasswordController.text)
                ? const Color(0xFFFF5A8D)
                : const Color(0xFF898686),
          ),
        ),
        SizedBox(height: healthDp(context, 8)),
        _InputBox(
          borderColor: _passwordMismatch
              ? const Color(0xFFFF5A8D)
              : const Color(0x7FD2D2D2),
          padding: EdgeInsets.symmetric(horizontal: healthDp(context, 10)),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _confirmPasswordController,
                  obscureText: _obscureConfirmPassword,
                  cursorColor: const Color(0xFF1A1A1A),
                  onChanged: (_) {
                    _recomputePasswordMismatch();
                    _onFormChanged();
                  },
                  decoration: InputDecoration(
                    border: InputBorder.none,
                    isCollapsed: true,
                    contentPadding: EdgeInsets.zero,
                    hintText: '다시 한번 입력해 주세요.',
                    hintStyle: _inputHintStyle(context),
                  ),
                  style: TextStyle(
                    color: const Color(0xFF1A1A1A),
                    fontSize: healthSp(context, 12),
                    fontWeight: FontWeight.w500,
                    height: 1,
                  ),
                ),
              ),
              _passwordVisibilityIcon(
                obscure: _obscureConfirmPassword,
                onTap: () => setState(
                  () => _obscureConfirmPassword = !_obscureConfirmPassword,
                ),
              ),
            ],
          ),
        ),
        if (_passwordMismatch) ...[
          SizedBox(height: healthDp(context, 4)),
          Text(
            '비밀번호가 일치하지 않습니다',
            style: _hintWarningStyle(context, color: const Color(0xFFFF5A8D)),
          ),
        ],
      ],
    );
  }
}

class _ProfileHeader extends StatelessWidget {
  const _ProfileHeader({
    required this.name,
    required this.email,
  });

  final String name;
  final String email;

  @override
  Widget build(BuildContext context) {
    final avatarSize = healthDp(context, 77);

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          MyPageAvatarFrame(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(healthDp(context, 45)),
              child: SvgPicture.asset(
                AppAssets.mypagePhotoProfileIcon,
                width: avatarSize,
                height: avatarSize,
                fit: BoxFit.contain,
              ),
            ),
          ),
          SizedBox(height: healthDp(context, 10)),
          Text(
            name,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: const Color(0xFF1A1A1A),
              fontSize: healthSp(context, 16),
              fontWeight: FontWeight.w500,
              height: 1,
            ),
          ),
          SizedBox(height: healthDp(context, 4)),
          Text(
            email,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: const Color(0xFF898686),
              fontSize: healthSp(context, 12),
              fontWeight: FontWeight.w300,
              height: 1,
            ),
          ),
        ],
      ),
    );
  }
}

class _Hyphen extends StatelessWidget {
  const _Hyphen();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: healthDp(context, 10),
      height: healthDp(context, 1),
      color: const Color(0xFFD9D9D9),
    );
  }
}

class _InputBox extends StatefulWidget {
  const _InputBox({
    required this.child,
    this.borderColor = const Color(0x7FD2D2D2),
    this.padding,
    this.alignment = Alignment.centerLeft,
  });

  final Widget child;
  final Color borderColor;
  final EdgeInsetsGeometry? padding;
  final AlignmentGeometry alignment;

  @override
  State<_InputBox> createState() => _InputBoxState();
}

class _InputBoxState extends State<_InputBox> {
  bool _focused = false;

  static const _error = Color(0xFFFF5A8D);
  static const _pink = Color(0xFFFF5A8D);

  @override
  Widget build(BuildContext context) {
    final h = healthDp(context, 40);
    final pad = widget.padding ??
        EdgeInsets.symmetric(
          horizontal: healthDp(context, 10),
          vertical: healthDp(context, 10),
        );
    final radius = healthDp(context, 10);
    final isError = widget.borderColor == _error;
    final borderColor =
        isError ? widget.borderColor : (_focused ? _pink : widget.borderColor);
    return Focus(
      onFocusChange: (focused) {
        if (_focused == focused) return;
        setState(() => _focused = focused);
      },
      child: Container(
        height: h,
        clipBehavior: Clip.antiAlias,
        padding: pad,
        decoration: ShapeDecoration(
          color: Colors.white,
          shape: RoundedRectangleBorder(
            side: BorderSide(width: healthDp(context, 1), color: borderColor),
            borderRadius: BorderRadius.circular(radius),
          ),
        ),
        child: Align(
          alignment: widget.alignment,
          child: widget.child,
        ),
      ),
    );
  }
}
