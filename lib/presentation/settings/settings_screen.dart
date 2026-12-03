import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import '../common/widgets/app_alert_dialog.dart';
import '../common/widgets/mobile_layout_wrapper.dart';
import '../health/health_common/widgets/health_app_bar.dart';
import 'notification_settings_screen.dart';
import 'policy/screens/terms_of_service_screen.dart';
import 'policy/screens/privacy_policy_screen.dart';
import '../health/health_common/health_responsive_scale.dart';

/// 설정 화면
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  String _appVersion = '';
  static const String _font = 'Gmarket Sans TTF';
  static const Color _kBorder = Color(0xFFD2D2D2);
  static const Color _kText = Color(0xFF1A1A1E);
  static const Color _kMuted = Color(0xFF898686);
  static const Color _kPink = Color(0xFFFF5A8D);

  @override
  void initState() {
    super.initState();
    _loadAppVersion();
  }

  Future<void> _loadAppVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      if (!mounted) return;
      setState(() => _appVersion = info.version);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTextStyle.merge(
      style: const TextStyle(fontFamily: _font),
      child: MobileAppLayoutWrapper(
      appBar: const HealthAppBar(
        title: '설정',
      ),
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          healthDp(context, 20),
          healthDp(context, 20),
          healthDp(context, 20),
          healthDp(context, 48),
        ),
        children: [
          _buildCard(
            context,
            children: [
              _buildRowItem(
                context,
                title: '알림 설정',
                icon: Icons.notifications_none_rounded,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => const NotificationSettingsScreen(),
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: healthDp(context, 14)),
          _buildCard(
            context,
            children: [
              _buildRowItem(
                context,
                title: '공지사항',
                icon: Icons.campaign_outlined,
                onTap: () => Navigator.pushNamed(context, '/announcement'),
              ),
              _buildRowItem(
                context,
                title: '이벤트',
                icon: Icons.local_activity_outlined,
                onTap: () => Navigator.pushNamed(context, '/event'),
              ),
            ],
          ),
          SizedBox(height: healthDp(context, 14)),
          _buildCard(
            context,
            children: [
              _buildRowItem(
                context,
                title: '서비스 이용약관',
                icon: Icons.description_outlined,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => TermsOfServiceScreen()),
                ),
              ),
              _buildRowItem(
                context,
                title: '개인정보처리방침',
                icon: Icons.privacy_tip_outlined,
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const PrivacyPolicyScreen()),
                ),
              ),
            ],
          ),
          SizedBox(height: healthDp(context, 14)),
          _buildCard(
            context,
            children: [
              _buildRowItem(
                context,
                title: '앱정보',
                icon: Icons.info_outline_rounded,
                onTap: _showAppInfoDialog,
                trailing: _appVersion.isEmpty
                    ? const SizedBox.shrink()
                    : Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: healthDp(context, 5),
                          vertical: healthDp(context, 5),
                        ),
                        decoration: ShapeDecoration(
                          color: const Color(0xFFF6F3F2),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              healthDp(context, 20),
                            ),
                          ),
                        ),
                        child: Text(
                          _appVersion,
                          style: TextStyle(
                            color: _kMuted,
                            fontSize: healthSp(context, 12),
                            fontFamily: _font,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ],
      ),
    ),
    );
  }

  Widget _buildCard(
    BuildContext context, {
    required List<Widget> children,
  }) {
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: RoundedRectangleBorder(
          side: BorderSide(
            width: healthDp(context, 0.5),
            color: _kBorder,
          ),
          borderRadius: BorderRadius.circular(healthDp(context, 10)),
        ),
      ),
      child: Padding(
        padding: EdgeInsets.all(healthDp(context, 10)),
        child: Column(
          spacing: healthDp(context, 14),
          children: children,
        ),
      ),
    );
  }

  Widget _buildRowItem(
    BuildContext context, {
    required String title,
    required IconData icon,
    required VoidCallback onTap,
    Widget? trailing,
  }) {
    return InkWell(
      onTap: onTap,
      hoverColor: Colors.transparent,
      focusColor: Colors.transparent,
      borderRadius: BorderRadius.circular(healthDp(context, 10)),
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: healthDp(context, 10)),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(icon, size: healthDp(context, 20), color: _kPink),
                SizedBox(width: healthDp(context, 6)),
                Text(
                  title,
                  style: TextStyle(
                    color: _kText,
                    fontSize: healthSp(context, 14),
                    fontFamily: _font,
                    fontWeight: FontWeight.w300,
                    letterSpacing: -1.26,
                  ),
                ),
              ],
            ),
            trailing ??
                Icon(
                  Icons.chevron_right_rounded,
                  color: _kMuted,
                  size: healthDp(context, 16),
                ),
          ],
        ),
      ),
    );
  }

  Future<void> _showAppInfoDialog() async {
    if (_appVersion.isEmpty) {
      await _loadAppVersion();
    }
    if (!mounted) return;
    AppAlertDialog.show(
      context,
      title: '앱 정보',
      message:
          '보미오라\n버전 $_appVersion\n\n건강한 삶을 위한 스마트한 선택\n보미오라와 함께하세요.',
    );
  }
}
