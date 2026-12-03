import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../../../../core/constants/app_assets.dart';
import '../../../../core/logging/failure_log.dart';
import '../../../../data/models/health/weight/weight_record_model.dart';
import '../../../../data/services/auth_service.dart';
import '../../../../data/services/health_profile_service.dart';
import '../../../../data/services/shop_default_service.dart';
import '../../../../data/models/user/user_model.dart';
import '../models/health_profile_model.dart';
import '../widgets/health_profile_common.dart';
import '../widgets/health_profile_form_flow.dart';
import '../widgets/health_profile_payload.dart';
import '../widgets/health_profile_prescription_booking_args.dart';
import 'health_profile_form1_screen.dart';
import '../../../common/widgets/mobile_layout_wrapper.dart';
import '../../../common/widgets/load_failure_notice.dart';
import '../../../common/widgets/login_required_dialog.dart';
import '../../../common/widgets/centered_empty_state.dart';
import '../../../common/widgets/app_alert_dialog.dart';
import '../../../health/health_common/health_responsive_scale.dart';
import '../../../health/health_common/widgets/health_app_bar.dart';
import '../../../common/screens/consultation_prepare_splash.dart';
import '../../../shopping/screens/prescription_booking/prescription_time_screen.dart';
import '../../../shopping/widgets/prescription_booking_progress_bar.dart';

export '../widgets/health_profile_prescription_booking_args.dart';

class HealthProfileListScreen extends StatefulWidget {
  final String appBarTitle;
  final HealthProfilePrescriptionBookingArgs? prescriptionBooking;

  const HealthProfileListScreen({
    super.key,
    this.appBarTitle = '문진표',
    this.prescriptionBooking,
  });

  @override
  State<HealthProfileListScreen> createState() =>
      _HealthProfileListScreenState();
}

class _HealthProfileListScreenState extends State<HealthProfileListScreen> {
  static const Color _kPink = Color(0xFFFF5A8D);
  static const Color _kInk = Color(0xFF1A1A1A);
  static const Color _kMuted = Color(0xFF898686);
  static const Color _kBorderSoft = Color(0xFFD2D2D2);
  static const Color _kCardBorder = Color(0xFFF1F5F9);
  static const Color _kChipBg = Color(0xFFFAFAFA);
  static const String _kFont = 'Gmarket Sans TTF';

  UserModel? _currentUser;
  HealthProfileModel? _healthProfile;
  bool _isLoading = true;
  bool _loadFailed = false;
  bool _initialPromptShown = false;
  bool _belowFoldReady = false;

  /// 스크롤 진행률 — setState 없이 프로그레스바만 갱신(스크롤 끊김 방지)
  final ValueNotifier<double> _scrollProgress = ValueNotifier(0);
  final GlobalKey _listScrollKey = GlobalKey();
  final GlobalKey _sectionKeyBasic = GlobalKey();
  final GlobalKey _sectionKeyDietExercise = GlobalKey();
  final GlobalKey _sectionKeyHealth = GlobalKey();

  bool get _isPrescriptionBooking => widget.prescriptionBooking != null;

  @override
  void initState() {
    super.initState();
    final known = AuthService.currentUser;
    if (known != null && HealthProfileService.hasFresh(known.id)) {
      _currentUser = known;
      _healthProfile = HealthProfileService.peek(known.id);
      _isLoading = false;
      _loadFailed = false;
    }
    if (_isPrescriptionBooking) {
      unawaited(
        ShopDefaultService.getReservationSettings(forceRefresh: true),
      );
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _belowFoldReady) return;
      setState(() => _belowFoldReady = true);
    });
    _loadData();
  }

  @override
  void dispose() {
    _scrollProgress.dispose();
    super.dispose();
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (!_isPrescriptionBooking) return false;
    // 중첩 스크롤 무시
    if (notification.depth != 0) return false;
    if (notification.metrics.axis != Axis.vertical) return false;
    if (notification is! ScrollUpdateNotification &&
        notification is! ScrollEndNotification) {
      return false;
    }
    final next = prescriptionBookingScrollProgress(notification.metrics);
    if ((next - _scrollProgress.value).abs() < 0.01) return false;
    _scrollProgress.value = next;
    return false;
  }

  Future<void> _loadData() async {
    final keepShown = !_isLoading && !_loadFailed && _currentUser != null;
    if (!keepShown && mounted && !_isLoading) {
      setState(() => _isLoading = true);
    }
    try {
      final known = _currentUser ?? AuthService.currentUser;
      final earlyProfile = known == null
          ? null
          : HealthProfileService.getHealthProfile(known.id);
      final user = await AuthService.getUser();
      if (!mounted) return;
      if (user != null) {
        _currentUser = user;
        if (earlyProfile != null && known != null && known.id == user.id) {
          try {
            _healthProfile = await earlyProfile;
            _loadFailed = false;
          } catch (e) {
            _healthProfile = null;
            _loadFailed = true;
            await FailureLog.record(
              code: 'health_profile.list',
              mbId: user.id,
              reason: e.toString(),
            );
          }
        } else {
          await _loadHealthProfile();
        }
      } else {
        _currentUser = null;
        _healthProfile = null;
        _loadFailed = false;
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
    await _maybePromptInitialQuestionnaire();
  }

  Future<void> _maybePromptInitialQuestionnaire() async {
    if (!mounted || !_isPrescriptionBooking || _currentUser == null) return;
    if (_initialPromptShown || _loadFailed) return;

    final needsInitial =
        _healthProfile == null || _healthProfile!.needsInitialQuestionnaire;
    if (!needsInitial) return;

    // 라우트 push 직후 showDialog가 무시되는 경우(웹 등) 방지
    await Future<void>.delayed(const Duration(milliseconds: 80));
    if (!mounted || _initialPromptShown) return;
    _initialPromptShown = true;
    await _promptInitialQuestionnaire();
  }

  Future<void> _promptInitialQuestionnaire() async {
    await AppAlertDialog.show(
      context,
      title: '',
      message: '초진으로 문진표를 작성해야합니다',
      useRootNavigator: true,
    );
    if (!mounted) return;
    _openPrescriptionFormReplace();
  }

  /// 문진표 목록을 폼으로 교체 (완료 시 폼에서 날짜/시간으로 이동)
  void _openPrescriptionFormReplace() {
    final booking = widget.prescriptionBooking;
    if (booking == null) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: HealthProfileForm1Screen.routeName),
        builder: (context) => HealthProfileForm1Screen(
          prescriptionBooking: booking,
          existingProfile: _healthProfile,
        ),
      ),
    );
  }

  Future<void> _loadHealthProfile() async {
    try {
      _healthProfile =
          await HealthProfileService.getHealthProfile(_currentUser!.id);
      _loadFailed = false;
    } catch (e) {
      _healthProfile = null;
      _loadFailed = true;
      await FailureLog.record(
        code: 'health_profile.list',
        mbId: _currentUser?.id ?? '',
        reason: e.toString(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final baseTheme = Theme.of(context);
    final gmarketTheme = baseTheme.copyWith(
      textTheme: baseTheme.textTheme.apply(fontFamily: _kFont),
      primaryTextTheme: baseTheme.primaryTextTheme.apply(fontFamily: _kFont),
    );
    return Theme(
      data: gmarketTheme,
      child: MobileAppLayoutWrapper(
        appBar: HealthAppBar(
          title: widget.appBarTitle,
          leadingIconSize: healthDp(context, 24),
          onBack: () {
            final navigator = Navigator.of(context);
            if (navigator.canPop()) {
              navigator.pop();
              return;
            }
            navigator.pushNamedAndRemoveUntil(
              '/enter-home',
              (route) => false,
            );
          },
          bottom: _isPrescriptionBooking
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(
                    PrescriptionBookingProgressBar.preferredHeight,
                  ),
                  child: ValueListenableBuilder<double>(
                    valueListenable: _scrollProgress,
                    builder: (context, progress, _) {
                      return PrescriptionBookingProgressBar(
                        currentStep: PrescriptionBookingSteps.questionnaire,
                        stepProgress: progress,
                      );
                    },
                  ),
                )
              : null,
        ),
        child: _isLoading
            ? const Center(child: CircularProgressIndicator(color: _kPink))
            : NotificationListener<ScrollNotification>(
                onNotification: _handleScrollNotification,
                child: _buildContent(),
              ),
      ),
    );
  }

  Widget _buildContent() {
    if (_currentUser == null) {
      return CenteredEmptyState(
        iconWidget: CenteredEmptyState.assetIcon(
          context,
          AppAssets.emptyHealthIcon,
        ),
        message: '로그인 후 이용 가능합니다.',
        fillAvailable: true,
        trailing: CenteredEmptyState.loginButtonTrailing(
          context,
          onPressed: () async {
            await Navigator.pushNamed(context, '/login');
            if (!mounted) return;
            await _loadData();
          },
        ),
      );
    }
    if (_loadFailed) {
      return Center(
        child: LoadFailureNotice(
          message: '문진표를 불러오지 못했습니다',
          onRetry: _loadData,
        ),
      );
    }
    if (_healthProfile == null || _healthProfile!.needsInitialQuestionnaire) {
      return _buildNoProfileState();
    }
    return _buildProfileCard();
  }

  Widget _buildNoProfileState() {
    return CenteredEmptyState(
      iconWidget: CenteredEmptyState.assetIcon(
        context,
        AppAssets.emptyHealthIcon,
      ),
      message: '상담을 위해 문진표를 작성해주세요',
      fillAvailable: true,
      trailing: [
        ElevatedButton.icon(
          onPressed:
              _healthProfile == null ? _navigateToForm : _navigateToEditForm,
          icon: Icon(Icons.add, size: healthDp(context, 22)),
          label: Text(
            '문진표 작성하기',
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              fontSize: healthSp(context, 12),
              fontFamily: _kFont,
              fontWeight: FontWeight.w500,
            ),
          ),
          style: ElevatedButton.styleFrom(
            backgroundColor: _kPink,
            foregroundColor: Colors.white,
            padding: EdgeInsets.symmetric(
              horizontal: healthDp(context, 20),
              vertical: healthDp(context, 12),
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(healthDp(context, 8)),
            ),
          ),
        ),
      ],
    );
  }

  // ─── Profile layout (Figma) ─────────────────────────────────────────────

  Widget _buildProfileCard() {
    final profile = _healthProfile!;

    return ColoredBox(
      color: Colors.white,
      child: SingleChildScrollView(
        primary: false,
        padding: EdgeInsets.fromLTRB(
          healthDp(context, 20),
          healthDp(context, 10),
          healthDp(context, 20),
          healthDp(context, 20) + MediaQuery.paddingOf(context).bottom,
        ),
        child: Column(
          key: _listScrollKey,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _sectionBlock(
              key: _sectionKeyBasic,
              title: '기본정보',
              onEdit: () => _openSectionForEdit([0], screenTitle: '기본정보'),
              child: _buildBasicInfoCard(profile),
            ),
            if (_belowFoldReady) ...[
              SizedBox(height: healthDp(context, 30)),
              _sectionBlock(
                key: _sectionKeyDietExercise,
                title: '식습관 및 운동',
                onEdit: () => _openSectionForEdit(
                  [1, 2],
                  screenTitle: '식습관 및 운동',
                ),
                child: _buildDietExerciseCard(profile),
              ),
              SizedBox(height: healthDp(context, 30)),
              _sectionBlock(
                key: _sectionKeyHealth,
                title: '건강 정보',
                onEdit: () => _openSectionForEdit(
                  [3],
                  screenTitle: '건강 정보',
                ),
                child: _buildHealthInfoCard(profile),
              ),
              SizedBox(height: healthDp(context, 30)),
              _buildBottomActions(),
            ],
          ],
        ),
      ),
    );
  }

  Widget _sectionBlock({
    Key? key,
    required String title,
    required VoidCallback onEdit,
    required Widget child,
  }) {
    return Column(
      key: key,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              width: healthDp(context, 1),
              height: healthDp(context, 16),
              margin: EdgeInsets.only(right: healthDp(context, 6)),
              decoration: BoxDecoration(
                color: _kInk,
                borderRadius: BorderRadius.circular(healthDp(context, 50)),
              ),
            ),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  color: _kInk,
                  fontSize: healthSp(context, 16),
                  fontFamily: _kFont,
                  fontWeight: FontWeight.w500,
                  letterSpacing: healthSp(context, -1.44),
                ),
              ),
            ),
            SizedBox(width: healthDp(context, 8)),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onEdit,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: healthDp(context, 4),
                  vertical: healthDp(context, 4),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '수정',
                      style: TextStyle(
                        color: _kMuted,
                        fontSize: healthSp(context, 14),
                        fontFamily: _kFont,
                        fontWeight: FontWeight.w500,
                        letterSpacing: healthSp(context, -1.26),
                      ),
                    ),
                    SizedBox(width: healthDp(context, 4)),
                    SvgPicture.asset(
                      AppAssets.appbarBackIconGray,
                      width: healthDp(context, 5),
                      height: healthDp(context, 9),
                      fit: BoxFit.contain,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        SizedBox(height: healthDp(context, 14)),
        child,
      ],
    );
  }

  BoxDecoration get _cardDecoration => BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(healthDp(context, 12)),
        border: Border.all(color: _kCardBorder, width: healthDp(context, 1)),
        boxShadow: [
          BoxShadow(
            color: const Color(0x14000000),
            blurRadius: healthDp(context, 3),
            offset: Offset(0, healthDp(context, 1)),
          ),
        ],
      );

  // ─── 기본정보 ───────────────────────────────────────────────────────────

  Widget _buildBasicInfoCard(HealthProfileModel profile) {
    final name = (_currentUser?.name.trim().isNotEmpty ?? false)
        ? _currentUser!.name.trim()
        : '-';
    final genderLabel = profile.answer2 == 'M'
        ? '남'
        : profile.answer2 == 'F'
            ? '여'
            : '-';
    final nameGender = genderLabel == '-' ? name : '$name ($genderLabel)';

    final height = _asDouble(profile.answer4);
    final weight = _asDouble(profile.answer5);
    final a3 = _asDouble(profile.answer3);
    final bmi = WeightRecord.calculateBMI(weight ?? 0, height);
    final bmiLabel = HealthProfileFormCommon.bmiCategory(bmi);

    // answer3: 신규=목표 체중, 레거시=감량량(작은 값). 목표 체중 / 목표까지 잔량 분리.
    double? goalWeight;
    double? remaining;
    if (a3 != null && weight != null) {
      if (a3 >= 30 && a3 <= 250) {
        goalWeight = a3;
        remaining = weight - a3;
      } else {
        remaining = a3;
        goalWeight = weight - a3;
      }
    } else if (a3 != null) {
      goalWeight = a3;
    }
    final toGoal = remaining != null ? -remaining : null;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(healthDp(context, 14)),
      decoration: _cardDecoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _infoUnderlineRow('이름/성별', nameGender),
          _infoUnderlineRow('생년월일', _birthDots(profile.answer1)),
          _infoUnderlineRow(
            '키',
            height != null
                ? '${_trimNum(height)} cm'
                : (profile.answer4.trim().isEmpty
                    ? '-'
                    : '${profile.answer4.trim()} cm'),
          ),
          SizedBox(height: healthDp(context, 20)),
          Container(
            width: double.infinity,
            padding: EdgeInsets.all(healthDp(context, 10)),
            decoration: BoxDecoration(
              color: _kChipBg,
              borderRadius: BorderRadius.circular(healthDp(context, 10)),
              border: Border.all(
                  color: const Color(0x0F000000),
                  width: healthDp(context, 0.5)),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    Text(
                      'BMI',
                      style: TextStyle(
                        color: _kMuted,
                        fontSize: healthSp(context, 12),
                        fontFamily: _kFont,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    SizedBox(width: healthDp(context, 10)),
                    if (bmiLabel != null)
                      Container(
                        width: healthDp(context, 51),
                        height: healthDp(context, 24),
                        padding: EdgeInsets.symmetric(
                          horizontal: healthDp(context, 4),
                        ),
                        alignment: Alignment.center,
                        decoration: ShapeDecoration(
                          color: bmiLabel.$2,
                          shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(healthDp(context, 50)),
                          ),
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            bmiLabel.$1,
                            maxLines: 1,
                            softWrap: false,
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: healthSp(context, 11),
                              fontFamily: _kFont,
                              fontWeight: FontWeight.w700,
                              height: 1,
                            ),
                          ),
                        ),
                      ),
                    const Spacer(),
                    Text(
                      bmi != null ? bmi.toStringAsFixed(1) : '-',
                      style: TextStyle(
                        color: const Color(0xFF1A1A1A),
                        fontSize: healthSp(context, 16),
                        fontFamily: _kFont,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: healthDp(context, 15)),
                Row(
                  children: [
                    Expanded(
                      child: _weightStatCell(
                        label: '현재 체중',
                        value: weight != null ? _trimNum(weight) : '-',
                        valueColor: _kInk,
                      ),
                    ),
                    Container(
                      width: healthDp(context, 1),
                      height: healthDp(context, 46),
                      color: _kBorderSoft,
                    ),
                    Expanded(
                      child: _weightStatCell(
                        label: '목표 체중까지',
                        value: toGoal != null
                            ? (toGoal > 0
                                ? '+${_trimNum(toGoal)}'
                                : _trimNum(toGoal))
                            : '-',
                        valueColor: _kPink,
                        unitColor: _kInk,
                      ),
                    ),
                    Container(
                      width: healthDp(context, 1),
                      height: healthDp(context, 46),
                      color: _kBorderSoft,
                    ),
                    Expanded(
                      child: _weightStatCell(
                        label: '목표 체중',
                        value: goalWeight != null ? _trimNum(goalWeight) : '-',
                        valueColor: _kInk,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: healthDp(context, 10)),
                Row(
                  children: [
                    Text(
                      '감량 기간',
                      style: TextStyle(
                        color: _kMuted,
                        fontSize: healthSp(context, 12),
                        fontFamily: _kFont,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      profile.answer6.trim().isEmpty
                          ? '-'
                          : profile.answer6.trim(),
                      style: TextStyle(
                        color: const Color(0xFF1A1A1A),
                        fontSize: healthSp(context, 14),
                        fontFamily: _kFont,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _weightStatCell({
    required String label,
    required String value,
    required Color valueColor,
    Color unitColor = const Color(0xFF1A1A1A),
  }) {
    return Column(
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
              color: _kMuted,
              fontSize: healthSp(context, 12),
              fontFamily: _kFont,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
        SizedBox(height: healthDp(context, 10)),
        Center(
          child: Container(
            width: healthDp(context, 84),
            padding: EdgeInsets.symmetric(
              horizontal: healthDp(context, 14),
              vertical: healthDp(context, 4),
            ),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(healthDp(context, 10)),
            ),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: value,
                    style: TextStyle(
                      color: valueColor,
                      fontSize: healthSp(context, 16),
                      fontFamily: _kFont,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (value != '-')
                    TextSpan(
                      text: ' kg',
                      style: TextStyle(
                        color: unitColor,
                        fontSize: healthSp(context, 12),
                        fontFamily: _kFont,
                        fontWeight: FontWeight.w300,
                      ),
                    ),
                ],
              ),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ],
    );
  }

  // ─── 식습관 및 운동 ─────────────────────────────────────────────────────

  Widget _buildDietExerciseCard(HealthProfileModel profile) {
    final mealLabel =
        profile.answer7.trim().isEmpty ? '-' : profile.answer7.trim();
    final mealTimes = _mealTimes(profile.answer71);
    final habits = _listItemsFromPipe(profile.answer8);
    final foods = _listItemsFromPipe(profile.answer9);
    final freq = _exerciseFrequencyDisplay(profile.answer10);
    final types = _exerciseTypeItems(profile);

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(healthDp(context, 14)),
      decoration: _cardDecoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _infoUnderlineRow(
            '하루식사',
            mealLabel,
            valueHeight: 0,
            showUnderline: false,
          ),
          if (mealTimes.isNotEmpty) ...[
            SizedBox(height: healthDp(context, 10)),
            _mealTimeChipRow(mealTimes),
          ],
          SizedBox(height: healthDp(context, 20)),
          _labeledChipBlock('식습관', habits, labelGap: 4),
          SizedBox(height: healthDp(context, 20)),
          _labeledChipBlock('자주 먹는 음식', foods, labelGap: 4),
          SizedBox(height: healthDp(context, 12)),
          Container(
            width: double.infinity,
            height: healthDp(context, 1),
            color: _kBorderSoft,
          ),
          SizedBox(height: healthDp(context, 20)),
          _infoUnderlineRow(
            '운동 습관',
            freq.isEmpty ? '-' : freq,
            valueHeight: 0,
            showUnderline: false,
          ),
          if (types.isNotEmpty) ...[
            SizedBox(height: healthDp(context, 10)),
            _chipWrap(types),
          ],
        ],
      ),
    );
  }

  // ─── 건강 정보 ──────────────────────────────────────────────────────────

  Widget _buildHealthInfoCard(HealthProfileModel profile) {
    final diseases = _healthItems(profile.answer11);
    final meds = _healthItems(profile.answer12);
    final a13 = profile.answer13.trim();
    final hasDietDrug = a13 == '2' || a13 == '있음';

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(healthDp(context, 14)),
      decoration: _cardDecoration,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _labeledChipBlock('현재 질환', diseases),
          SizedBox(height: healthDp(context, 20)),
          _labeledChipBlock('복용 중인 약', meds),
          SizedBox(height: healthDp(context, 20)),
          Container(
            width: double.infinity,
            height: healthDp(context, 1),
            color: _kBorderSoft,
          ),
          SizedBox(height: healthDp(context, 20)),
          _infoUnderlineRow(
            '다이어트 약 복용 경험',
            hasDietDrug ? '있음' : '없음',
            valueHeight: 0,
            labelWidth: 128,
            showUnderline: false,
          ),
          if (hasDietDrug) ...[
            SizedBox(height: healthDp(context, 10)),
            Container(
              width: double.infinity,
              padding: EdgeInsets.symmetric(horizontal: healthDp(context, 10)),
              decoration: BoxDecoration(
                color: _kChipBg,
                borderRadius: BorderRadius.circular(healthDp(context, 15)),
                border: Border.all(
                    color: const Color(0x0F000000),
                    width: healthDp(context, 0.5)),
              ),
              child: Column(
                children: [
                  _infoUnderlineRow(
                    '복용 약명',
                    _dash(profile.answer13Medicine),
                  ),
                  _infoUnderlineRow(
                    '복용 기간',
                    _dash(profile.answer13Period),
                  ),
                  _infoUnderlineRow(
                    '복용 횟수',
                    _dash(profile.answer13Dosage),
                  ),
                  _infoUnderlineRow(
                    '부작용',
                    _dash(profile.answer13Sideeffect),
                    showUnderline: false,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildBottomActions() {
    final booking = widget.prescriptionBooking;
    if (booking != null) {
      return SizedBox(
        width: double.infinity,
        child: Row(
          children: [
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: _navigateToEditForm,
                borderRadius: BorderRadius.circular(healthDp(context, 8)),
                child: Container(
                  height: healthDp(context, 45),
                  padding: EdgeInsets.symmetric(
                    horizontal: healthDp(context, 10),
                  ),
                  alignment: Alignment.center,
                  decoration: ShapeDecoration(
                    shape: RoundedRectangleBorder(
                      side: BorderSide(
                        width: healthDp(context, 1),
                        color: const Color(0xFFD2D2D2),
                      ),
                      borderRadius: BorderRadius.circular(healthDp(context, 8)),
                    ),
                  ),
                  child: Text(
                    '전체 수정',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: const Color(0xFF898686),
                      fontSize: healthSp(context, 16),
                      fontFamily: _kFont,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(width: healthDp(context, 10)),
            Expanded(
              child: Material(
                color: _kPink,
                borderRadius: BorderRadius.circular(healthDp(context, 8)),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => _goToPrescriptionTime(booking),
                  child: Container(
                    height: healthDp(context, 45),
                    padding: EdgeInsets.all(healthDp(context, 10)),
                    alignment: Alignment.center,
                    child: Text(
                      '다음',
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

    return SizedBox(
      width: double.infinity,
      height: healthDp(context, 40),
      child: OutlinedButton(
        onPressed: _navigateToEditForm,
        style: OutlinedButton.styleFrom(
          foregroundColor: _kMuted,
          side: BorderSide(
              width: healthDp(context, 0.5), color: const Color(0xFFD2D2D2)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(healthDp(context, 10)),
          ),
          padding: EdgeInsets.all(healthDp(context, 10)),
        ),
        child: Text(
          '문진표 전체 수정',
          style: TextStyle(
            color: _kMuted,
            fontSize: healthSp(context, 16),
            fontFamily: _kFont,
            fontWeight: FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Future<void> _goToPrescriptionTime(
    HealthProfilePrescriptionBookingArgs booking,
  ) async {
    final profile = _healthProfile;
    if (_loadFailed) return;
    if (profile == null || profile.needsInitialQuestionnaire) {
      await _promptInitialQuestionnaire();
      return;
    }
    await openPrescriptionTimeAfterPrepare(
      context: context,
      booking: booking,
      buildNext: (items) {
        final selectedOptions = booking.selectedOptions is List &&
                (booking.selectedOptions as List).isNotEmpty
            ? booking.selectedOptions
            : HealthProfilePrescriptionBookingArgs.optionMapsFromItems(items);
        return PrescriptionTimeScreen(
          productId: booking.productId,
          productName: booking.productName,
          selectedOptions: selectedOptions,
          formData: HealthProfilePayload.formDataFromProfile(profile),
          existingProfile: profile,
          cartCtIdsForCheckout: items.map((e) => e.ctId).toList(),
          checkoutCartItems: items,
          checkoutShippingCost: booking.checkoutShippingCost,
        );
      },
    );
  }

  // ─── Shared UI bits ─────────────────────────────────────────────────────

  Widget _infoUnderlineRow(
    String label,
    String value, {
    double? valueHeight = 45,
    bool showUnderline = true,
    double labelWidth = 88,
  }) {
    return Container(
      width: double.infinity,
      decoration: showUnderline
          ? BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  width: healthDp(context, 1),
                  color: _kBorderSoft,
                ),
              ),
            )
          : null,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          SizedBox(
            width: healthDp(context, labelWidth),
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.visible,
              style: TextStyle(
                color: _kMuted,
                fontSize: healthSp(context, 12),
                fontFamily: _kFont,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          //SizedBox(width: healthDp(context, 8)),
          Expanded(
            child: Container(
              constraints: valueHeight == 0
                  ? null
                  : BoxConstraints(
                      minHeight: valueHeight == null
                          ? healthDp(context, 36)
                          : healthDp(context, valueHeight),
                    ),
              alignment: Alignment.centerRight,
              padding: valueHeight == 0
                  ? EdgeInsets.zero
                  : EdgeInsets.symmetric(vertical: healthDp(context, 10)),
              child: Text(
                value,
                textAlign: TextAlign.right,
                style: TextStyle(
                  color: _kInk,
                  fontSize: healthSp(context, 14),
                  fontFamily: _kFont,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _labeledChipBlock(
    String label,
    List<String> items, {
    double labelGap = 12,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: _kMuted,
            fontSize: healthSp(context, 12),
            fontFamily: _kFont,
            fontWeight: FontWeight.w500,
            height: 1,
          ),
        ),
        SizedBox(height: healthDp(context, 10)),
        if (items.isEmpty)
          Text(
            '-',
            style: TextStyle(
              color: _kInk,
              fontSize: healthSp(context, 14),
              fontFamily: _kFont,
              fontWeight: FontWeight.w500,
            ),
          )
        else
          _chipWrap(items),
      ],
    );
  }

  Widget _chipWrap(List<String> items) {
    return Wrap(
      spacing: healthDp(context, 8),
      runSpacing: healthDp(context, 8),
      children: items.map(_pillChip).toList(),
    );
  }

  /// 식사시간 칩. 1~3개여도 칸 너비는 4개일 때와 같다.
  Widget _mealTimeChipRow(List<String> items) {
    if (items.isEmpty) return const SizedBox.shrink();
    const slotCount = 4;
    final slots = items.length > slotCount ? items.length : slotCount;
    final gap = healthDp(context, 8);
    return Row(
      children: [
        for (var i = 0; i < slots; i++) ...[
          if (i > 0) SizedBox(width: gap),
          Expanded(
            child: i < items.length
                ? _mealTimeChip(items[i])
                : const SizedBox.shrink(),
          ),
        ],
      ],
    );
  }

  Widget _mealTimeChip(String text) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: healthDp(context, 6),
        vertical: healthDp(context, 8),
      ),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: _kChipBg,
        borderRadius: BorderRadius.circular(healthDp(context, 50)),
        border: Border.all(
          color: const Color(0x0F000000),
          width: healthDp(context, 0.5),
        ),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          text,
          maxLines: 1,
          softWrap: false,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: _kInk,
            fontSize: healthSp(context, 14),
            fontFamily: _kFont,
            fontWeight: FontWeight.w500,
            height: 1.2,
          ),
        ),
      ),
    );
  }

  Widget _pillChip(String text) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: healthDp(context, 14),
        vertical: healthDp(context, 8),
      ),
      decoration: BoxDecoration(
        color: _kChipBg,
        borderRadius: BorderRadius.circular(healthDp(context, 50)),
        border: Border.all(
            color: const Color(0x0F000000), width: healthDp(context, 0.5)),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: _kInk,
          fontSize: healthSp(context, 14),
          fontFamily: _kFont,
          fontWeight: FontWeight.w500,
          height: 1.2,
        ),
      ),
    );
  }

  // ─── Data helpers ───────────────────────────────────────────────────────

  double? _asDouble(String raw) {
    final t = raw.trim().replaceAll(',', '');
    if (t.isEmpty) return null;
    return double.tryParse(t);
  }

  String _trimNum(double v) {
    if (v == v.roundToDouble()) return v.toStringAsFixed(0);
    return v.toStringAsFixed(1);
  }

  List<String> _pipeParts(String s) {
    if (s.isEmpty) return [];
    return s
        .split('|')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  List<String> _listItemsFromPipe(String raw) {
    final p = _pipeParts(raw);
    if (p.isNotEmpty) return p;
    final t = raw.trim();
    return t.isEmpty ? [] : [t];
  }

  List<String> _healthItems(String raw) {
    final t = raw.trim();
    if (t.isEmpty || t == '없음' || t == '해당 없음' || t == '해당없음') {
      return ['해당 없음'];
    }
    return _listItemsFromPipe(t).map((e) {
      if (e.startsWith('기타:')) {
        final name = e.substring(3).trim();
        return name.isEmpty ? '기타' : name;
      }
      return e;
    }).toList();
  }

  List<String> _mealTimes(String answer71) {
    return answer71
        .split('|')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty && e != '-')
        .toList();
  }

  String _birthDots(String raw) {
    if (raw.isEmpty) return '-';
    if (raw.length == 8) {
      return '${raw.substring(0, 4)}.${raw.substring(4, 6)}.${raw.substring(6, 8)}';
    }
    return raw.replaceAll('-', '.');
  }

  String _dash(String v) => v.trim().isEmpty ? '-' : v.trim();

  String _exerciseFrequencyDisplay(String answer10) {
    var raw = answer10.trim();
    if (raw.contains('###')) {
      raw = raw.split('###').first.trim();
    }
    if (raw == '일주일 4회 이상') return '일주일 4회 ~ 6회';
    if (raw == '일주일 2~3회' || raw == '일주일 2~ 3회') {
      return '일주일 2회 ~ 3회';
    }
    return raw;
  }

  List<String> _exerciseTypeItems(HealthProfileModel profile) {
    final from102 = _listItemsFromPipe(profile.answer102);
    if (from102.isNotEmpty) return from102;
    final a10 = profile.answer10.trim();
    if (!a10.contains('###')) return [];
    final p = a10.split('###');
    if (p.length < 2) return [];
    final rest = p[1].trim();
    if (rest.isEmpty) return [];
    return rest
        .split(RegExp(r'\s*[,|]\s*'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  // ─── Navigation ─────────────────────────────────────────────────────────

  void _navigateToForm() async {
    if (_currentUser == null) {
      await showLoginRequiredDialog(
        context,
        message: '건강프로필 작성은 로그인 후\n이용할 수 있습니다.',
      );
      return;
    }
    if (_isPrescriptionBooking) {
      _openPrescriptionFormReplace();
      return;
    }
    await HealthProfileFormFlow.open(
      context,
    );
    if (mounted) await _reloadAfterForm(scrollToTop: true);
  }

  void _navigateToEditForm() async {
    await HealthProfileFormFlow.open(
      context,
      existingProfile: _healthProfile,
      prescriptionBooking: widget.prescriptionBooking,
    );
    if (mounted) await _reloadAfterForm(scrollToTop: true);
  }

  void _openSectionForEdit(
    List<int> sectionIndices, {
    String? screenTitle,
  }) async {
    if (sectionIndices.isEmpty) return;
    final savedOffset = _listScrollPosition?.pixels;
    await HealthProfileFormFlow.open(
      context,
      existingProfile: _healthProfile,
      initialSectionIndices: sectionIndices,
      editScreenTitle: screenTitle,
    );
    if (!mounted) return;
    await _reloadAfterForm(
      scrollToTop: false,
      restoreOffset: savedOffset,
      sectionKey: _sectionKeyFor(sectionIndices),
    );
  }

  GlobalKey _sectionKeyFor(List<int> sectionIndices) {
    final first = sectionIndices.first;
    if (first == 0) return _sectionKeyBasic;
    if (first == 1 || first == 2) return _sectionKeyDietExercise;
    return _sectionKeyHealth;
  }

  /// 저장 후 목록만 갱신. 전체 작성/전체 수정은 맨 위, 섹션 수정은 보던 자리 유지.
  Future<void> _reloadAfterForm({
    required bool scrollToTop,
    double? restoreOffset,
    GlobalKey? sectionKey,
  }) async {
    await _loadHealthProfile();
    if (!mounted) return;
    setState(() {});
    _applyListScroll(
      scrollToTop: scrollToTop,
      restoreOffset: restoreOffset,
      sectionKey: sectionKey,
      attempt: 0,
    );
  }

  void _applyListScroll({
    required bool scrollToTop,
    double? restoreOffset,
    GlobalKey? sectionKey,
    required int attempt,
  }) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final position = _listScrollPosition;
      if (scrollToTop) {
        if (position != null) {
          position.jumpTo(0);
          return;
        }
        final topCtx = _sectionKeyBasic.currentContext;
        if (topCtx != null) {
          Scrollable.ensureVisible(
            topCtx,
            alignment: 0,
            duration: Duration.zero,
          );
          return;
        }
      } else if (position != null && restoreOffset != null) {
        position.jumpTo(restoreOffset.clamp(0.0, position.maxScrollExtent));
        return;
      } else {
        final ctx = sectionKey?.currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(ctx, alignment: 0, duration: Duration.zero);
          return;
        }
      }
      if (attempt < 2) {
        _applyListScroll(
          scrollToTop: scrollToTop,
          restoreOffset: restoreOffset,
          sectionKey: sectionKey,
          attempt: attempt + 1,
        );
      }
    });
  }

  ScrollPosition? get _listScrollPosition {
    final ctx = _listScrollKey.currentContext;
    if (ctx == null) return null;
    return Scrollable.maybeOf(ctx)?.position;
  }
}
