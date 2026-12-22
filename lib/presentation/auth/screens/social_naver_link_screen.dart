import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../data/models/user/user_model.dart';
import '../../../data/repositories/auth/auth_repository.dart';
import '../../../data/services/auth_service.dart';
import '../../../data/services/last_login_via_service.dart';
import '../../../data/services/pending_product_checkout.dart';
import '../../../core/utils/node_value_parser.dart';
import '../../common/widgets/mobile_layout_wrapper.dart';
import '../../health/health_common/health_responsive_scale.dart';
import '../../health/health_common/widgets/health_app_bar.dart';

/// 신키 네이버 첫 로그인: 기존 회원이면 휴대폰 인증 후 new_identifier 에 연결한다.
class SocialNaverLinkScreen extends StatefulWidget {
  final String identifier;
  final String? email;
  final String? nickname;
  final String? name;
  final String? profileImageUrl;
  final String? gender;
  final String? birthday;
  final List<Map<String, dynamic>> candidates;

  const SocialNaverLinkScreen({
    super.key,
    required this.identifier,
    this.email,
    this.nickname,
    this.name,
    this.profileImageUrl,
    this.gender,
    this.birthday,
    this.candidates = const [],
  });

  @override
  State<SocialNaverLinkScreen> createState() => _SocialNaverLinkScreenState();
}

class _SocialNaverLinkScreenState extends State<SocialNaverLinkScreen> {
  final _hp1 = TextEditingController(text: '010');
  final _hp2 = TextEditingController();
  final _hp3 = TextEditingController();
  final _codeController = TextEditingController();

  Timer? _verifyTimer;
  int _secondsLeft = 0;
  String? _otpToken;
  String? _otpVerifiedDigits;
  bool _otpSending = false;
  bool _otpVerifying = false;
  bool _linking = false;
  String? _errorText;

  String get _phoneDigits =>
      '${_hp1.text.trim()}${_hp2.text.trim()}${_hp3.text.trim()}';

  bool get _phoneReady =>
      _hp1.text.trim().length == 3 &&
      _hp2.text.trim().length == 4 &&
      _hp3.text.trim().length == 4;

  bool get _phoneVerified =>
      _otpVerifiedDigits != null && _otpVerifiedDigits == _phoneDigits;

  String _formatPhone(String digits) {
    if (digits.length == 11) {
      return '${digits.substring(0, 3)}-${digits.substring(3, 7)}-${digits.substring(7)}';
    }
    return digits;
  }

  @override
  void dispose() {
    _hp1.dispose();
    _hp2.dispose();
    _hp3.dispose();
    _codeController.dispose();
    _verifyTimer?.cancel();
    super.dispose();
  }

  void _startCountdown(int seconds) {
    _verifyTimer?.cancel();
    setState(() => _secondsLeft = seconds);
    _verifyTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_secondsLeft <= 1) {
        timer.cancel();
        setState(() => _secondsLeft = 0);
        return;
      }
      setState(() => _secondsLeft -= 1);
    });
  }

  Future<void> _sendOtp() async {
    if (_otpSending || !_phoneReady) {
      setState(() => _errorText = '휴대폰 번호를 올바르게 입력해 주세요.');
      return;
    }
    setState(() {
      _otpSending = true;
      _errorText = null;
      _otpToken = null;
      _otpVerifiedDigits = null;
    });
    final name = (widget.name ?? widget.nickname ?? '회원').trim();
    final send = await AuthRepository.otpSend(
      purpose: 'social_link',
      name: name.isEmpty ? '회원' : name,
      phone: _formatPhone(_phoneDigits),
    );
    if (!mounted) return;
    setState(() => _otpSending = false);
    if (send['success'] != true) {
      setState(() {
        _errorText = send['error']?.toString() ?? '인증번호 발송에 실패했습니다.';
      });
      return;
    }
    final token = send['otpToken']?.toString();
    if (token == null || token.isEmpty) {
      setState(() => _errorText = '인증 응답이 올바르지 않습니다.');
      return;
    }
    final ttl = int.tryParse(send['ttlSeconds']?.toString() ?? '');
    setState(() {
      _otpToken = token;
      _codeController.clear();
    });
    _startCountdown((ttl != null && ttl > 0 && ttl <= 600) ? ttl : 180);
  }

  Future<void> _verifyOtp() async {
    final token = _otpToken;
    final code = _codeController.text.trim();
    if (token == null || token.isEmpty) {
      setState(() => _errorText = '인증번호를 받아 주세요.');
      return;
    }
    if (code.length < 6) {
      setState(() => _errorText = '인증번호 6자리를 입력해 주세요.');
      return;
    }
    setState(() {
      _otpVerifying = true;
      _errorText = null;
    });
    final verify = await AuthRepository.otpVerify(
      otpToken: token,
      code: code,
      purpose: 'social_link',
    );
    if (!mounted) return;
    setState(() => _otpVerifying = false);
    if (verify['success'] != true) {
      setState(() {
        _errorText = verify['error']?.toString() ??
            verify['data']?['message']?.toString() ??
            '인증에 실패했습니다.';
      });
      return;
    }
    _verifyTimer?.cancel();
    setState(() {
      _otpVerifiedDigits = _phoneDigits;
      _secondsLeft = 0;
    });
  }

  Future<void> _link() async {
    if (!_phoneVerified || _otpToken == null) {
      setState(() => _errorText = '휴대폰 인증을 먼저 완료해 주세요.');
      return;
    }
    setState(() {
      _linking = true;
      _errorText = null;
    });
    final result = await AuthRepository.linkNaverAccount(
      identifier: widget.identifier,
      phone: _formatPhone(_phoneDigits),
      otpToken: _otpToken!,
      email: widget.email,
      nickname: widget.nickname,
      name: widget.name,
      profileImageUrl: widget.profileImageUrl,
    );
    if (!mounted) return;
    setState(() => _linking = false);

    if (result['success'] == true) {
      final data = NodeValueParser.normalizeMap(
        Map<String, dynamic>.from(result['data'] as Map? ?? {}),
      );
      final userRaw = data['user'];
      final userJson = NodeValueParser.normalizeMap(
        userRaw is Map
            ? Map<String, dynamic>.from(userRaw)
            : Map<String, dynamic>.from(data),
      );
      final userId = NodeValueParser.asString(userJson['mb_id']) ??
          NodeValueParser.asString(userJson['id']) ??
          '';
      if (userId.isEmpty) {
        setState(() => _errorText = '계정 연결에 실패했습니다.');
        return;
      }
      userJson['id'] = userId;
      await AuthService.saveLoginData(
        user: UserModel.fromJson(userJson),
        token: NodeValueParser.asString(data['token']),
      );
      await LastLoginViaService.save(LastLoginViaService.naver);
      if (!mounted) return;
      if (PendingProductCheckout.navigateAfterAuth(context)) return;
      Navigator.of(context).pushNamedAndRemoveUntil(
        '/enter-home',
        (route) => false,
      );
      return;
    }

    if (result['needRegister'] == true) {
      await _openSignup();
      return;
    }

    setState(() {
      _errorText = result['error']?.toString() ?? '계정 연결에 실패했습니다.';
    });
  }

  Future<void> _openSignup() async {
    await Navigator.pushNamed(
      context,
      '/social-signup?provider=naver',
      arguments: {
        'provider': 'naver',
        'identifier': widget.identifier,
        'email': widget.email,
        'nickname': widget.nickname,
        'name': widget.name,
        'gender': widget.gender,
        'birthday': widget.birthday,
        'profileImageUrl': widget.profileImageUrl,
        'oauthKey': 'new',
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final hints = widget.candidates
        .map((row) {
          final email = row['maskedEmail']?.toString() ?? '';
          final phone = row['maskedPhone']?.toString() ?? '';
          return [email, phone].where((v) => v.isNotEmpty).join(' / ');
        })
        .where((v) => v.isNotEmpty)
        .toList();

    return MobileAppLayoutWrapper(
      backgroundColor: Colors.white,
      appBar: HealthAppBar(
        title: '네이버 계정 연결',
        leadingIconSize: healthDp(context, 24),
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            healthDp(context, 20),
            healthDp(context, 24),
            healthDp(context, 20),
            healthDp(context, 32),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '기존 보미오라 회원이면 가입 때 등록한 휴대폰으로 인증해 주세요.',
                style: TextStyle(
                  fontFamily: 'Gmarket Sans TTF',
                  fontSize: healthSp(context, 15),
                  height: 1.45,
                  color: const Color(0xFF1A1A1A),
                ),
              ),
              if (hints.isNotEmpty) ...[
                SizedBox(height: healthDp(context, 12)),
                Text(
                  '확인된 기존 계정: ${hints.join(', ')}',
                  style: TextStyle(
                    fontFamily: 'Gmarket Sans TTF',
                    fontSize: healthSp(context, 13),
                    color: const Color(0xFF898686),
                  ),
                ),
              ],
              SizedBox(height: healthDp(context, 24)),
              Row(
                children: [
                  _phoneBox(_hp1, 3),
                  SizedBox(width: healthDp(context, 8)),
                  _phoneBox(_hp2, 4),
                  SizedBox(width: healthDp(context, 8)),
                  _phoneBox(_hp3, 4),
                ],
              ),
              SizedBox(height: healthDp(context, 12)),
              SizedBox(
                width: double.infinity,
                height: healthDp(context, 48),
                child: OutlinedButton(
                  onPressed: _otpSending ? null : _sendOtp,
                  child: Text(_otpSending ? '발송 중' : '인증번호 받기'),
                ),
              ),
              SizedBox(height: healthDp(context, 12)),
              TextField(
                controller: _codeController,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(6),
                ],
                decoration: InputDecoration(
                  hintText: _secondsLeft > 0
                      ? '인증번호 6자리 ($_secondsLeft초)'
                      : '인증번호 6자리',
                  border: const OutlineInputBorder(),
                ),
              ),
              SizedBox(height: healthDp(context, 12)),
              SizedBox(
                width: double.infinity,
                height: healthDp(context, 48),
                child: OutlinedButton(
                  onPressed:
                      _otpVerifying || _phoneVerified ? null : _verifyOtp,
                  child: Text(_phoneVerified ? '인증 완료' : '인증 확인'),
                ),
              ),
              if (_errorText != null) ...[
                SizedBox(height: healthDp(context, 12)),
                Text(
                  _errorText!,
                  style: TextStyle(
                    color: const Color(0xFFFF5A8D),
                    fontSize: healthSp(context, 13),
                  ),
                ),
              ],
              SizedBox(height: healthDp(context, 24)),
              SizedBox(
                width: double.infinity,
                height: healthDp(context, 48),
                child: FilledButton(
                  onPressed: _linking || !_phoneVerified ? null : _link,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFFF5A8D),
                  ),
                  child: Text(_linking ? '연결 중' : '기존 계정에 연결'),
                ),
              ),
              SizedBox(height: healthDp(context, 12)),
              TextButton(
                onPressed: _linking ? null : _openSignup,
                child: const Text('처음 이용하는 경우 회원가입'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _phoneBox(TextEditingController controller, int maxLen) {
    return Expanded(
      child: TextField(
        controller: controller,
        keyboardType: TextInputType.number,
        textAlign: TextAlign.center,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(maxLen),
        ],
        decoration: const InputDecoration(border: OutlineInputBorder()),
        onChanged: (_) => setState(() {}),
      ),
    );
  }
}
