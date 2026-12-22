import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_svg/flutter_svg.dart';
import '../../../core/logging/failure_log.dart';
import '../../../core/utils/age_verification.dart';
import '../../../data/repositories/auth/auth_repository.dart';
import '../../../data/services/auth_service.dart';
import '../../../data/services/apple_auth_service.dart';
import '../../../data/services/kakao_auth_service.dart';
import '../../../data/services/last_login_via_service.dart';
import '../../../data/services/naver_auth_service.dart';
import '../../../core/utils/web_history.dart';
import '../../../data/models/user/user_model.dart';
import '../../../core/constants/app_assets.dart';
import '../../../core/utils/node_value_parser.dart';
import '../../common/widgets/mobile_layout_wrapper.dart';
import '../../common/widgets/app_alert_dialog.dart';
import '../../common/widgets/app_toast_overlay.dart';
import '../../health/health_common/health_responsive_scale.dart';
import '../widgets/kcp_cert.dart';
import 'signup_screen.dart';
import 'social_naver_link_screen.dart';
import '../../../data/services/pending_product_checkout.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _autoLogin = false;
  String? _loginErrorText;
  String? _returnTo;
  bool _popOnSuccess = false;
  bool _didApplyPrefillEmail = false;
  bool _naverWebResumeStarted = false;
  bool _kakaoWebResumeStarted = false;
  String? _lastLoginVia;

  @override
  void initState() {
    super.initState();
    _loadAutoLoginPref();
    _loadLastLoginVia();
    if (kIsWeb) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _resumeKakaoWebAuthIfNeeded();
        _resumeNaverWebAuthIfNeeded();
      });
    }
  }

  Future<void> _loadAutoLoginPref() async {
    final enabled = await AuthService.isAutoLoginEnabled();
    if (!mounted) return;
    setState(() => _autoLogin = enabled);
  }

  Future<void> _loadLastLoginVia() async {
    final via = await LastLoginViaService.load();
    if (!mounted) return;
    setState(() => _lastLoginVia = via);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final args = ModalRoute.of(context)?.settings.arguments;
    if (args is Map) {
      final backTo = args['returnTo']?.toString();
      if (backTo != null && backTo.isNotEmpty && backTo != '/login') {
        _returnTo = backTo;
      }
      if (args['popOnSuccess'] == true) {
        _popOnSuccess = true;
      }
      final prefill = args['prefillEmail']?.toString().trim();
      if (!_didApplyPrefillEmail &&
          prefill != null &&
          prefill.isNotEmpty &&
          _emailController.text.trim().isEmpty) {
        _emailController.text = prefill;
        _didApplyPrefillEmail = true;
      }
    }

    if (kIsWeb) {
      final queryReturnTo = Uri.base.queryParameters['returnTo']?.trim();
      if (queryReturnTo != null &&
          queryReturnTo.isNotEmpty &&
          queryReturnTo != '/login') {
        _returnTo = queryReturnTo;
      }
    }
  }

  /// 처방 결제 이어하기는 그 상품으로, 일반 상품 상세에서 연 로그인은 그 화면으로 돌아간다.
  /// 그 외에는 홈으로 간다.
  void _goHomeAfterLogin() {
    if (!mounted) return;
    if (PendingProductCheckout.navigateAfterAuth(context)) return;
    final navigator = Navigator.of(context);
    if (_popOnSuccess && navigator.canPop()) {
      navigator.pop(true);
      return;
    }
    final backTo = _returnTo?.trim() ?? '';
    Navigator.of(context).pushNamedAndRemoveUntil(
      backTo.isEmpty ? '/enter-home' : backTo,
      (route) => false,
    );
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final baseTheme = Theme.of(context);
    final gmarketTheme = baseTheme.copyWith(
      textTheme: baseTheme.textTheme.apply(fontFamily: 'Gmarket Sans TTF'),
      primaryTextTheme:
          baseTheme.primaryTextTheme.apply(fontFamily: 'Gmarket Sans TTF'),
    );
    final textScale = healthTextScaleByWidth(MediaQuery.sizeOf(context).width);

    return Theme(
      data: gmarketTheme,
      child: MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: DefaultTextStyle.merge(
          style: const TextStyle(
            fontFamily: 'Gmarket Sans TTF',
            color: Color(0xFF1A1A1A),
          ),
          child: MobileAppLayoutWrapper(
            showSideNav: false,
            backgroundColor: Colors.white,
            child: SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final padH = healthDp(context, 20);
                  final padV = healthDp(context, 20);
                  final centerGap = healthDp(context, 10);
                  final minH = (constraints.maxHeight - padV * 2)
                      .clamp(0.0, double.infinity);
                  final half =
                      ((minH - centerGap) / 2).clamp(0.0, double.infinity);

                  return SingleChildScrollView(
                    padding: EdgeInsets.symmetric(
                      horizontal: padH,
                      vertical: padV,
                    ),
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: minH),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          children: [
                            ConstrainedBox(
                              constraints: BoxConstraints(minHeight: half),
                              child: Align(
                                alignment: Alignment.bottomCenter,
                                child: _buildLoginUpper(),
                              ),
                            ),
                            if (_loginErrorText != null) ...[
                              SizedBox(height: healthDp(context, 4)),
                              ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 650),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    _loginErrorText!,
                                    style: TextStyle(
                                      color: const Color(0xFFFF5A8D),
                                      fontSize: healthSp(context, 12),
                                      fontFamily: 'Gmarket Sans TTF',
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                            SizedBox(height: centerGap),
                            ConstrainedBox(
                              constraints: BoxConstraints(minHeight: half),
                              child: Align(
                                alignment: Alignment.topCenter,
                                child: _buildLoginLower(),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLoginUpper() {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 650),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SvgPicture.asset(
            AppAssets.bomioraPinkLogo,
            height: healthDp(context, 22),
            fit: BoxFit.contain,
          ),
          SizedBox(height: healthDp(context, 40)),
          _buildInputField(
            controller: _emailController,
            hintText: '이메일',
            keyboardType: TextInputType.emailAddress,
            highlightRecent: _lastLoginVia == LastLoginViaService.email,
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return '이메일을 입력해주세요';
              }
              return null;
            },
          ),
          SizedBox(height: healthDp(context, 10)),
          _buildPasswordField(),
        ],
      ),
    );
  }

  Widget _buildLoginLower() {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 650),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: _isLoading
                ? null
                : () => setState(() => _autoLogin = !_autoLogin),
            borderRadius: BorderRadius.circular(healthDp(context, 6)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedContainer(
                  duration: const Duration(milliseconds: 150),
                  width: healthDp(context, 20),
                  height: healthDp(context, 20),
                  decoration: ShapeDecoration(
                    color: _autoLogin ? const Color(0xFFFF5A8D) : Colors.white,
                    shape: RoundedRectangleBorder(
                      side: BorderSide(
                        width: healthDp(context, 0.5),
                        color: _autoLogin
                            ? const Color(0xFFFF5A8D)
                            : const Color(0xFF898686),
                      ),
                      borderRadius: BorderRadius.circular(healthDp(context, 4)),
                    ),
                  ),
                  child: _autoLogin
                      ? Icon(
                          Icons.check,
                          size: healthDp(context, 14),
                          color: Colors.white,
                        )
                      : null,
                ),
                SizedBox(width: healthDp(context, 4)),
                Text(
                  '자동로그인',
                  style: TextStyle(
                    color: const Color(0xFF898686),
                    fontSize: healthSp(context, 12),
                    fontFamily: 'Gmarket Sans TTF',
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: healthDp(context, 24)),
          _buildLoginButton(),
          SizedBox(height: healthDp(context, 20)),
          _buildLinkRow(),
          SizedBox(height: healthDp(context, 48)),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _buildSocialIconButton(
                imagePath: AppAssets.loginNaver,
                onTap: _isLoading ? null : _handleNaverLogin,
                showRecentBadge: _lastLoginVia == LastLoginViaService.naver,
              ),
              SizedBox(width: healthDp(context, 10)),
              _buildSocialIconButton(
                imagePath: AppAssets.loginKakao,
                onTap: _isLoading ? null : _handleKakaoLogin,
                showRecentBadge: _lastLoginVia == LastLoginViaService.kakao,
              ),
              SizedBox(width: healthDp(context, 10)),
              _buildSocialIconButton(
                imagePath: AppAssets.loginApple,
                onTap: _isLoading ? null : _handleAppleLogin,
                showRecentBadge: _lastLoginVia == LastLoginViaService.apple,
              ),
            ],
          ),
          SizedBox(height: healthDp(context, 6)),
        ],
      ),
    );
  }

  void _submitLoginFromKeyboard() {
    if (_isLoading) return;
    _handleLogin();
  }

  bool _beginLoading() {
    if (_isLoading) return false;
    _isLoading = true;
    setState(() {});
    return true;
  }

  void _endLoading() {
    if (!mounted) return;
    setState(() => _isLoading = false);
  }

  static const _wrongPasswordMessage = '가입된 회원이 아니거나 비밀번호가 틀립니다.';

  String _emailLoginErrorText(dynamic error) {
    final message = error?.toString().trim() ?? '';
    if (message.isEmpty || message == _wrongPasswordMessage) {
      return '* 아이디 혹은 비밀번호가 일치하지 않습니다.';
    }
    return message;
  }

  String? _emptyCredentialMessage() {
    final emailEmpty = _emailController.text.trim().isEmpty;
    final passwordEmpty = _passwordController.text.isEmpty;
    if (emailEmpty && passwordEmpty) {
      return '이메일을 입력해 주세요.\n비밀번호를 입력해 주세요.';
    }
    if (emailEmpty) return '이메일을 입력해 주세요.';
    if (passwordEmpty) return '비밀번호를 입력해 주세요.';
    return null;
  }

  Future<void> _handleLogin() async {
    if (_isLoading) return;
    final emptyMessage = _emptyCredentialMessage();
    if (emptyMessage != null) {
      setState(() => _loginErrorText = emptyMessage);
      return;
    }
    if (!_formKey.currentState!.validate()) {
      return;
    }
    if (!_beginLoading()) return;
    setState(() => _loginErrorText = null);

    var done = false;
    try {
      final result = await AuthRepository.login(
        email: _emailController.text.trim(),
        password: _passwordController.text,
      );

      if (result['success']) {
        done = true;
        await _completeSocialLogin(
          result,
          via: LastLoginViaService.email,
        );
      } else if (mounted) {
        setState(() {
          _loginErrorText = _emailLoginErrorText(result['error']);
        });
      }
    } catch (e, stack) {
      await FailureLog.record(
        code: 'auth.login',
        mbId: '',
        reason: e.toString(),
        detail: {
          'email': _emailController.text.trim(),
          'stack': stack.toString(),
        },
      );
      if (mounted) {
        setState(() {
          _loginErrorText = '* 로그인 요청에 실패했습니다. 다시 시도해 주세요.';
        });
      }
    } finally {
      if (!done) _endLoading();
    }
  }

  Widget _buildInputField({
    required TextEditingController controller,
    required String hintText,
    TextInputType? keyboardType,
    required String? Function(String?) validator,
    bool highlightRecent = false,
  }) {
    final radius = healthDp(context, 7);
    final borderColor =
        highlightRecent ? const Color(0xFFFFC4D6) : const Color(0xFFD2D2D2);
    final field = SizedBox(
      width: double.infinity,
      height: healthDp(context, 52),
      child: TextFormField(
        controller: controller,
        keyboardType: keyboardType,
        textInputAction: TextInputAction.next,
        validator: validator,
        onFieldSubmitted: (_) {
          if (_passwordController.text.trim().isNotEmpty) {
            _submitLoginFromKeyboard();
          } else {
            FocusScope.of(context).nextFocus();
          }
        },
        onChanged: (_) {
          if (_loginErrorText != null) {
            setState(() => _loginErrorText = null);
          }
        },
        style: TextStyle(
          color: const Color(0xFF1A1A1A),
          fontSize: healthSp(context, 16),
          fontFamily: 'Gmarket Sans TTF',
          fontWeight: FontWeight.w500,
        ),
        decoration: InputDecoration(
          hintText: hintText,
          hintStyle: TextStyle(
            color: const Color(0xFF898686),
            fontSize: healthSp(context, 16),
            fontFamily: 'Gmarket Sans TTF',
            fontWeight: FontWeight.w300,
          ),
          filled: true,
          fillColor: Colors.white,
          contentPadding: EdgeInsets.symmetric(
            horizontal: healthDp(context, 10),
            vertical: healthDp(context, 14),
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(radius),
            borderSide: BorderSide(color: borderColor),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(radius),
            borderSide: BorderSide(color: borderColor),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(radius),
            borderSide: BorderSide(
              color: highlightRecent
                  ? const Color(0xFFFFA3C0)
                  : const Color(0xFFFF5A8D),
              width: healthDp(context, 1.2),
            ),
          ),
          errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(radius),
            borderSide: const BorderSide(color: Color(0xFFFF5A8D)),
          ),
          focusedErrorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(radius),
            borderSide: BorderSide(
              color: const Color(0xFFFF5A8D),
              width: healthDp(context, 1.2),
            ),
          ),
          errorStyle: const TextStyle(height: 0, fontSize: 0),
        ),
      ),
    );

    if (!highlightRecent) return field;

    return Padding(
      padding: EdgeInsets.only(top: healthDp(context, 10)),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          field,
          Positioned(
            top: healthDp(context, -8),
            right: healthDp(context, 12),
            child: const _RecentLoginBadge(),
          ),
        ],
      ),
    );
  }

  Widget _buildPasswordField() {
    return SizedBox(
      width: double.infinity,
      height: healthDp(context, 52),
      child: TextFormField(
        controller: _passwordController,
        obscureText: _obscurePassword,
        textInputAction: TextInputAction.done,
        validator: (value) {
          if (value == null || value.isEmpty) {
            return '비밀번호를 입력해주세요';
          }
          return null;
        },
        onFieldSubmitted: (_) => _submitLoginFromKeyboard(),
        onChanged: (_) {
          if (_loginErrorText != null) {
            setState(() => _loginErrorText = null);
          }
        },
        style: TextStyle(
          color: const Color(0xFF1A1A1A),
          fontSize: healthSp(context, 16),
          fontFamily: 'Gmarket Sans TTF',
          fontWeight: FontWeight.w500,
        ),
        decoration: InputDecoration(
          hintText: '비밀번호',
          hintStyle: TextStyle(
            color: const Color(0xFF898686),
            fontSize: healthSp(context, 16),
            fontFamily: 'Gmarket Sans TTF',
            fontWeight: FontWeight.w300,
          ),
          filled: true,
          fillColor: Colors.white,
          contentPadding: EdgeInsets.symmetric(
            horizontal: healthDp(context, 10),
            vertical: healthDp(context, 14),
          ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(healthDp(context, 7)),
            borderSide: const BorderSide(color: Color(0xFFD2D2D2)),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(healthDp(context, 7)),
            borderSide: const BorderSide(color: Color(0xFFD2D2D2)),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(healthDp(context, 7)),
            borderSide: BorderSide(
              color: const Color(0xFFFF5A8D),
              width: healthDp(context, 1.2),
            ),
          ),
          errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(healthDp(context, 7)),
            borderSide: const BorderSide(color: Color(0xFFFF5A8D)),
          ),
          focusedErrorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(healthDp(context, 7)),
            borderSide: BorderSide(
              color: const Color(0xFFFF5A8D),
              width: healthDp(context, 1.2),
            ),
          ),
          errorStyle: const TextStyle(height: 0, fontSize: 0),
          suffixIcon: IconButton(
            icon: Icon(
              _obscurePassword
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              color: const Color(0xFF898686),
              size: healthDp(context, 22),
            ),
            onPressed: () {
              setState(() {
                _obscurePassword = !_obscurePassword;
              });
            },
          ),
        ),
      ),
    );
  }

  Widget _buildLoginButton() {
    return SizedBox(
      width: double.infinity,
      height: healthDp(context, 52),
      child: ElevatedButton(
        onPressed: _isLoading ? null : _handleLogin,
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFFFF5A8D),
          disabledBackgroundColor:
              const Color(0xFFFF5A8D).withValues(alpha: 0.7),
          elevation: 0,
          shadowColor: const Color(0x3F000000),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(healthDp(context, 7)),
          ),
        ),
        child: _isLoading
            ? SizedBox(
                height: healthDp(context, 22),
                width: healthDp(context, 22),
                child: CircularProgressIndicator(
                  strokeWidth: healthDp(context, 2),
                  valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
                ),
              )
            : Text(
                '로그인',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: healthSp(context, 16),
                  fontFamily: 'Gmarket Sans TTF',
                  fontWeight: FontWeight.w500,
                ),
              ),
      ),
    );
  }

  // 아이디/비밀번호 찾기, 회원가입 링크
  Widget _buildLinkRow() {
    return SizedBox(
      width: double.infinity,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          GestureDetector(
            onTap: () => Navigator.pushNamed(context, '/find-account'),
            behavior: HitTestBehavior.opaque,
            child: Text(
              '아이디/비밀번호 찾기',
              style: TextStyle(
                color: const Color(0xFF898686),
                fontSize: healthSp(context, 14),
                fontFamily: 'Gmarket Sans TTF',
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Container(
            width: healthDp(context, 1),
            height: healthDp(context, 15),
            margin: EdgeInsets.symmetric(horizontal: healthDp(context, 20)),
            color: const Color(0xFF898686),
          ),
          GestureDetector(
            onTap: _isLoading ? null : _openSignup,
            behavior: HitTestBehavior.opaque,
            child: Text(
              '회원가입',
              style: TextStyle(
                color: const Color(0xFF898686),
                fontSize: healthSp(context, 14),
                fontFamily: 'Gmarket Sans TTF',
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openSignup() async {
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
            flow: 'signup',
            popResultToParent: true,
          );
        },
      ),
    );
    if (!mounted || cert == null) return;

    if (cert['popupBlocked'] == true) {
      AppToastOverlay.showAlert(
        context,
        '팝업이 차단되어 본인인증을 진행할 수 없습니다.',
      );
      return;
    }

    if (cert['duplicate'] == true) {
      await AppAlertDialog.showAlreadyRegisteredThenLogin(context);
      return;
    }

    if (cert['cert_completed'] != true) return;

    // KCP 생년월일이 만 14세 미만이면 회원가입 폼으로 보내지 않는다.
    final certBirthday = ['birthday', 'birth', 'birth_day', 'birthDay']
        .map((k) => cert[k]?.toString())
        .firstWhere((v) => v != null && v.trim().isNotEmpty,
            orElse: () => null);
    if (AgeVerification.isUnder14(certBirthday)) {
      await AppAlertDialog.show(
        context,
        title: '회원가입 불가',
        message: '만 14세 미만은 회원가입이 불가합니다.',
      );
      return;
    }

    await Navigator.push<void>(
      context,
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 120),
        reverseTransitionDuration: const Duration(milliseconds: 120),
        pageBuilder: (context, animation, secondaryAnimation) {
          return SignupScreen(certInfo: cert);
        },
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return FadeTransition(opacity: animation, child: child);
        },
      ),
    );
  }

  Widget _buildSocialIconButton({
    required String imagePath,
    required VoidCallback? onTap,
    bool showRecentBadge = false,
  }) {
    final size = healthDp(context, 54);
    final icon = GestureDetector(
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        decoration: showRecentBadge
            ? BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: const Color(0xFFFFC4D6),
                  width: healthDp(context, 2),
                ),
              )
            : null,
        child: ClipOval(
          child: SvgPicture.asset(
            imagePath,
            width: size,
            height: size,
            fit: BoxFit.fill,
          ),
        ),
      ),
    );

    if (!showRecentBadge) return icon;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const _RecentLoginBadge(),
        SizedBox(height: healthDp(context, 6)),
        icon,
      ],
    );
  }

  Future<void> _completeSocialLogin(
    Map<String, dynamic> result, {
    required String via,
  }) async {
    final resultData = result['data'];
    if (resultData is! Map) {
      throw const FormatException('로그인 응답 형식이 올바르지 않습니다.');
    }
    final userData = NodeValueParser.normalizeMap(
      Map<String, dynamic>.from(resultData),
    );
    final userRaw = userData['user'];
    final userJson = NodeValueParser.normalizeMap(
      userRaw is Map
          ? Map<String, dynamic>.from(userRaw)
          : Map<String, dynamic>.from(userData),
    );

    final userId = NodeValueParser.asString(userJson['mb_id']) ??
        NodeValueParser.asString(userJson['id']) ??
        '';
    userJson['id'] = userId;

    final user = UserModel.fromJson(userJson);
    final token = NodeValueParser.asString(userData['token']);

    await AuthService.saveLoginData(
      user: user,
      token: token,
      autoLogin: _autoLogin,
    );
    await LastLoginViaService.save(via);

    if (!mounted) return;

    _goHomeAfterLogin();
  }

  Future<void> _openSocialSignup({
    required String provider,
    required String identifier,
    String? email,
    String? nickname,
    String? name,
    String? gender,
    String? birthday,
    String? profileImageUrl,
    String? identityToken,
    String? authorizationCode,
    String? oauthKey,
    Map<String, dynamic>? prefill,
  }) async {
    final p = prefill != null ? NodeValueParser.normalizeMap(prefill) : null;
    String? firstText(String? primary, Object? fallback) {
      final left = primary?.trim();
      if (left != null && left.isNotEmpty) return left;
      final right = fallback?.toString().trim();
      if (right != null && right.isNotEmpty) return right;
      return null;
    }

    final safeProvider = provider.trim().toLowerCase();
    await Navigator.pushNamed(
      context,
      '/social-signup?provider=$safeProvider',
      arguments: {
        'provider': provider,
        'identifier': identifier,
        'email': firstText(email, p?['email']),
        'nickname': firstText(nickname, p?['nickname']),
        'name': firstText(name, p?['name']),
        'gender': firstText(gender, p?['gender']),
        'birthday': firstText(birthday, p?['birthday']),
        'profileImageUrl': firstText(profileImageUrl, p?['profileImageUrl']),
        'identityToken': identityToken,
        'authorizationCode': authorizationCode,
        'oauthKey': oauthKey,
      },
    );
  }

  Future<bool> _handleSocialAuthResult(
    Map<String, dynamic> result, {
    required String provider,
    required String identifier,
    String? email,
    String? nickname,
    String? name,
    String? profileImageUrl,
    String? gender,
    String? birthday,
    String? identityToken,
    String? authorizationCode,
    String? oauthKey,
  }) async {
    if (result['success'] == true) {
      await _completeSocialLogin(
        result,
        via: LastLoginViaService.normalize(provider) ??
            LastLoginViaService.kakao,
      );
      return true;
    }

    if (result['needLink'] == true) {
      if (!mounted) return false;
      final rawCandidates = result['candidates'];
      final candidates = rawCandidates is List
          ? rawCandidates
              .whereType<Map>()
              .map((row) => Map<String, dynamic>.from(row))
              .toList()
          : <Map<String, dynamic>>[];
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => SocialNaverLinkScreen(
            identifier: result['identifier']?.toString() ?? identifier,
            email: email,
            nickname: nickname,
            name: name,
            profileImageUrl: profileImageUrl,
            gender: gender,
            birthday: birthday,
            candidates: candidates,
          ),
        ),
      );
      return false;
    }

    if (result['needRegister'] == true) {
      await _openSocialSignup(
        provider: provider,
        identifier: result['identifier']?.toString() ?? identifier,
        email: email,
        nickname: nickname,
        name: name,
        gender: gender,
        birthday: birthday,
        profileImageUrl: profileImageUrl,
        identityToken: identityToken,
        authorizationCode: authorizationCode,
        oauthKey: oauthKey,
        prefill: result['prefill'] is Map
            ? Map<String, dynamic>.from(result['prefill'] as Map)
            : null,
      );
      return false;
    }

    if (!mounted) return false;
    await _showSocialFailure(provider, result);
    return false;
  }

  String _socialFailureLabel(String provider) {
    switch (provider) {
      case 'naver':
      case '네이버':
        return '네이버';
      case 'apple':
      case 'Apple':
        return 'Apple';
      default:
        return '카카오';
    }
  }

  Future<void> _reportSocialLoginFailure(
    String provider,
    Object error, [
    StackTrace? stack,
  ]) async {
    await FailureLog.record(
      code: 'auth.socialLogin',
      mbId: '',
      reason: error.toString(),
      detail: {
        'provider': _socialFailureLabel(provider),
        if (stack != null) 'stack': stack.toString(),
      },
    );
    if (!mounted) return;
    AppToastOverlay.show(
      context,
      '${_socialFailureLabel(provider)} 로그인에 실패했습니다.',
    );
  }

  Future<void> _showSocialFailure(
    String provider,
    Map<String, dynamic> result,
  ) async {
    if (result['transportFailure'] == true) {
      await _reportSocialLoginFailure(
        provider,
        result['error'] ?? 'unknown',
      );
      return;
    }
    if (!mounted) return;
    final msg = result['error']?.toString();
    if (msg != null && msg.isNotEmpty) {
      AppToastOverlay.show(context, msg);
    }
  }

  Future<void> _handleKakaoLogin() async {
    if (!_beginLoading()) return;

    var done = false;
    try {
      final kakaoResult = await KakaoAuthService.login(
        returnToAfterLogin: _returnTo,
      );

      if (kakaoResult['needsRedirect'] == true) {
        final redirectUrl = kakaoResult['redirectUrl']?.toString();
        if (redirectUrl != null && redirectUrl.isNotEmpty) {
          done = true;
          redirectBrowser(redirectUrl);
        }
        return;
      }

      if (!kakaoResult['success']) {
        if (!mounted) return;
        await _showSocialFailure('카카오', kakaoResult);
        return;
      }

      final kakaoData = kakaoResult['data'] as Map<String, dynamic>;
      done = await _completeKakaoLoginFromData(kakaoData);
    } catch (e) {
      done = false;
      await _reportSocialLoginFailure('카카오', e);
    } finally {
      if (!done) _endLoading();
    }
  }

  Future<void> _resumeKakaoWebAuthIfNeeded() async {
    if (!kIsWeb || _kakaoWebResumeStarted || !mounted) return;
    _kakaoWebResumeStarted = true;

    final authError = KakaoAuthService.peekWebAuthError();
    if (authError != null && authError.isNotEmpty) {
      KakaoAuthService.clearWebAuthQueryFromUrl();
      await FailureLog.record(
        code: 'auth.socialLogin',
        mbId: '',
        reason: authError,
        detail: {'provider': '카카오', 'source': 'web-return'},
      );
      if (!mounted) return;
      AppToastOverlay.show(context, authError);
      return;
    }

    final token = KakaoAuthService.peekWebAuthToken();
    if (token == null || token.isEmpty) {
      _kakaoWebResumeStarted = false;
      return;
    }

    KakaoAuthService.clearWebAuthQueryFromUrl();
    if (!_beginLoading()) {
      _kakaoWebResumeStarted = false;
      return;
    }

    var done = false;
    try {
      final kakaoResult = await KakaoAuthService.fetchWebAuthResult(token);
      if (!kakaoResult['success']) {
        if (kakaoResult['transportFailure'] != true) {
          await FailureLog.record(
            code: 'auth.socialLogin',
            mbId: '',
            reason:
                kakaoResult['error']?.toString() ?? '카카오 로그인 결과를 가져오지 못했습니다.',
            detail: {'provider': '카카오', 'source': 'web-return'},
          );
        }
        if (!mounted) return;
        await _showSocialFailure('카카오', kakaoResult);
        return;
      }

      final kakaoData = kakaoResult['data'] as Map<String, dynamic>;
      done = await _completeKakaoLoginFromData(kakaoData);
    } catch (e) {
      await _reportSocialLoginFailure('카카오', e);
    } finally {
      if (!done) _endLoading();
      _kakaoWebResumeStarted = false;
    }
  }

  Future<bool> _completeKakaoLoginFromData(
      Map<String, dynamic> kakaoData) async {
    final kakaoId = kakaoData['kakaoId']?.toString() ?? '';
    final email = kakaoData['email']?.toString();
    final nickname = kakaoData['nickname']?.toString();

    if (kakaoId.isEmpty) {
      await FailureLog.record(
        code: 'auth.socialLogin',
        mbId: '',
        reason: '카카오 사용자 정보를 가져오지 못했습니다.',
        detail: {'provider': '카카오'},
      );
      if (!mounted) return false;
      AppToastOverlay.show(context, '카카오 사용자 정보를 가져오지 못했습니다.');
      return false;
    }

    final result = await AuthRepository.loginWithKakao(
      kakaoId: kakaoId,
      email: email,
      nickname: nickname,
      profileImageUrl: kakaoData['profileImageUrl']?.toString(),
      accessToken: kakaoData['accessToken']?.toString(),
    );

    return _handleSocialAuthResult(
      result,
      provider: 'kakao',
      identifier: kakaoId,
      email: email,
      nickname: nickname,
      profileImageUrl: kakaoData['profileImageUrl']?.toString(),
    );
  }

  Future<void> _resumeNaverWebAuthIfNeeded() async {
    if (!kIsWeb || _naverWebResumeStarted || !mounted) return;
    _naverWebResumeStarted = true;

    final authError = NaverAuthService.peekWebAuthError();
    if (authError != null && authError.isNotEmpty) {
      NaverAuthService.clearWebAuthQueryFromUrl();
      await FailureLog.record(
        code: 'auth.socialLogin',
        mbId: '',
        reason: authError,
        detail: {'provider': '네이버', 'source': 'web-return'},
      );
      if (!mounted) return;
      AppToastOverlay.show(context, authError);
      return;
    }

    final token = NaverAuthService.peekWebAuthToken();
    if (token == null || token.isEmpty) {
      _naverWebResumeStarted = false;
      return;
    }

    NaverAuthService.clearWebAuthQueryFromUrl();
    if (!_beginLoading()) {
      _naverWebResumeStarted = false;
      return;
    }

    var done = false;
    try {
      final naverResult = await NaverAuthService.fetchWebAuthResult(token);
      if (!naverResult['success']) {
        if (naverResult['transportFailure'] != true) {
          await FailureLog.record(
            code: 'auth.socialLogin',
            mbId: '',
            reason:
                naverResult['error']?.toString() ?? '네이버 로그인 결과를 가져오지 못했습니다.',
            detail: {'provider': '네이버', 'source': 'web-return'},
          );
        }
        if (!mounted) return;
        await _showSocialFailure('네이버', naverResult);
        return;
      }

      final naverData = naverResult['data'] as Map<String, dynamic>;
      done = await _completeNaverLoginFromData(naverData);
    } catch (e) {
      await _reportSocialLoginFailure('네이버', e);
    } finally {
      if (!done) _endLoading();
      _naverWebResumeStarted = false;
    }
  }

  Future<bool> _completeNaverLoginFromData(
      Map<String, dynamic> naverData) async {
    final naverId = naverData['naverId']?.toString() ?? '';
    final email = naverData['email']?.toString();
    final nickname = naverData['nickname']?.toString();
    final name = naverData['name']?.toString();

    if (naverId.isEmpty) {
      await FailureLog.record(
        code: 'auth.socialLogin',
        mbId: '',
        reason: '네이버 사용자 정보를 가져오지 못했습니다.',
        detail: {'provider': '네이버'},
      );
      if (!mounted) return false;
      AppToastOverlay.show(context, '네이버 사용자 정보를 가져오지 못했습니다.');
      return false;
    }

    final result = await AuthRepository.loginWithNaver(
      naverId: naverId,
      email: email,
      nickname: nickname,
      name: name,
      profileImageUrl: naverData['profileImageUrl']?.toString(),
      gender: naverData['gender']?.toString(),
      birthday: naverData['birthday']?.toString(),
      accessToken: naverData['accessToken']?.toString(),
      mobile: naverData['mobile']?.toString(),
      oauthKey: naverData['oauthKey']?.toString() ?? 'new',
    );

    return _handleSocialAuthResult(
      result,
      provider: 'naver',
      identifier: naverId,
      email: email,
      nickname: nickname,
      name: name,
      gender: naverData['gender']?.toString(),
      birthday: naverData['birthday']?.toString(),
      profileImageUrl: naverData['profileImageUrl']?.toString(),
      oauthKey: naverData['oauthKey']?.toString() ?? 'new',
    );
  }

  Future<void> _handleAppleLogin() async {
    if (!_beginLoading()) return;

    var done = false;
    try {
      final appleResult = await AppleAuthService.login();
      if (!appleResult['success']) {
        if (!mounted) return;
        if (appleResult['cancelled'] != true) {
          await _showSocialFailure('Apple', appleResult);
        }
        return;
      }

      final appleData = appleResult['data'] as Map<String, dynamic>;
      final appleId = appleData['appleId']?.toString() ?? '';
      if (appleId.isEmpty) {
        await FailureLog.record(
          code: 'auth.socialLogin',
          mbId: '',
          reason: 'Apple 사용자 정보를 가져오지 못했습니다.',
          detail: {'provider': 'Apple'},
        );
        if (!mounted) return;
        AppToastOverlay.show(context, 'Apple 사용자 정보를 가져오지 못했습니다.');
        return;
      }

      final email = appleData['email']?.toString();
      final name = appleData['name']?.toString();
      final result = await AuthRepository.loginWithApple(
        appleId: appleId,
        email: email,
        name: name,
        identityToken: appleData['identityToken']?.toString(),
        authorizationCode: appleData['authorizationCode']?.toString(),
      );

      done = await _handleSocialAuthResult(
        result,
        provider: 'apple',
        identifier: appleId,
        email: email,
        name: name,
        identityToken: appleData['identityToken']?.toString(),
        authorizationCode: appleData['authorizationCode']?.toString(),
      );
    } catch (e) {
      await _reportSocialLoginFailure('Apple', e);
    } finally {
      if (!done) _endLoading();
    }
  }

  Future<void> _handleNaverLogin() async {
    if (!_beginLoading()) return;

    var done = false;
    try {
      final naverResult = await NaverAuthService.login(
        returnToAfterLogin: _returnTo,
      );

      if (naverResult['needsRedirect'] == true) {
        final redirectUrl = naverResult['redirectUrl']?.toString();
        if (redirectUrl != null && redirectUrl.isNotEmpty) {
          done = true;
          redirectBrowser(redirectUrl);
        }
        return;
      }

      if (!naverResult['success']) {
        if (!mounted) return;
        if (naverResult['cancelled'] != true) {
          await _showSocialFailure('네이버', naverResult);
        }
        return;
      }

      final naverData = naverResult['data'] as Map<String, dynamic>;
      done = await _completeNaverLoginFromData(naverData);
    } catch (e) {
      await _reportSocialLoginFailure('네이버', e);
    } finally {
      if (!done) _endLoading();
    }
  }
}

class _RecentLoginBadge extends StatelessWidget {
  const _RecentLoginBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: healthDp(context, 8),
        vertical: healthDp(context, 4),
      ),
      decoration: BoxDecoration(
        color: const Color(0xFFFFEEF3),
        borderRadius: BorderRadius.circular(healthDp(context, 20)),
        border: Border.all(color: const Color(0xFFFFC4D6)),
      ),
      child: Text(
        '최근로그인',
        style: TextStyle(
          color: const Color(0xFFFF7A9E),
          fontSize: healthSp(context, 10),
          fontFamily: 'Gmarket Sans TTF',
          fontWeight: FontWeight.w500,
          height: 1,
        ),
      ),
    );
  }
}
