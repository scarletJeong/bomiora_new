import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../data/models/reserve/reserve_models.dart';
import '../../../data/services/reserve_service.dart';
import '../../common/widgets/app_network_image.dart';
import '../../common/widgets/centered_empty_state.dart';
import '../../common/widgets/mobile_layout_wrapper.dart';
import '../../health/health_common/health_responsive_scale.dart';
import '../../health/health_common/widgets/health_app_bar.dart';
import '../reserve_common.dart';

class ReserveDetailScreen extends StatefulWidget {
  const ReserveDetailScreen({super.key, required this.clinicId});

  final int clinicId;

  @override
  State<ReserveDetailScreen> createState() => _ReserveDetailScreenState();
}

class _ReserveDetailScreenState extends State<ReserveDetailScreen> {
  static const Color _pink = Color(0xFFFF5A8D);
  static const Color _border = Color(0xFFD2D2D2);
  static const Color _textMain = Color(0xFF1A1A1A);
  static const Color _textMuted = Color(0xFF898686);

  ReserveDetail? _detail;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final detail = await ReserveService.detail(widget.clinicId);
      if (!mounted) return;
      setState(() {
        _detail = detail;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  Future<void> _toggleFavorite() async {
    if (!await reserveEnsureLogin(context)) return;
    try {
      final favorited = await ReserveService.toggleFavorite(widget.clinicId);
      if (!mounted || _detail == null) return;
      setState(() {
        _detail = ReserveDetail(
          clinic: _detail!.clinic.copyWith(isFavorite: favorited),
          practitioners: _detail!.practitioners,
          prices: _detail!.prices,
          faqs: _detail!.faqs,
        );
      });
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString())),
      );
    }
  }

  Future<void> _openBook() async {
    if (!await reserveEnsureLogin(context)) return;
    if (!mounted) return;
    await Navigator.pushNamed(context, '/reserve/${widget.clinicId}/book');
  }

  TextStyle _text({
    required double size,
    required Color color,
    FontWeight weight = FontWeight.w500,
    double? height,
  }) {
    return TextStyle(
      fontFamily: 'Gmarket Sans TTF',
      fontSize: healthSp(context, size),
      color: color,
      fontWeight: weight,
      height: height,
    );
  }

  @override
  Widget build(BuildContext context) {
    final clinic = _detail?.clinic;
    return DefaultTextStyle.merge(
      style: const TextStyle(
        fontFamily: 'Gmarket Sans TTF',
        color: _textMain,
      ),
      child: MobileAppLayoutWrapper(
        backgroundColor: Colors.white,
        appBar: HealthAppBar(
          title: clinic?.name ?? '병원 상세',
          leadingIconSize: healthDp(context, 24),
          actions: [
            if (clinic != null)
              IconButton(
                onPressed: _toggleFavorite,
                icon: Icon(
                  clinic.isFavorite ? Icons.favorite : Icons.favorite_border,
                  color: clinic.isFavorite ? _pink : _textMain,
                ),
              ),
          ],
        ),
        bottomNavigationBar: clinic == null
            ? null
            : SafeArea(
                child: Padding(
                  padding: EdgeInsets.all(healthDp(context, 16)),
                  child: reservePrimaryButton(
                    context: context,
                    label: clinic.accepting ? '상담 신청하기' : '현재 예약을 받지 않습니다',
                    onPressed: clinic.accepting ? _openBook : null,
                  ),
                ),
              ),
        child: _loading
            ? const Center(child: CircularProgressIndicator(color: _pink))
            : _error != null
                ? CenteredEmptyState(
                    message: _error!,
                    trailing: [
                      TextButton(onPressed: _load, child: const Text('다시 시도')),
                    ],
                  )
                : _content(),
      ),
    );
  }

  Widget _content() {
    final detail = _detail!;
    final clinic = detail.clinic;
    return ListView(
      padding: EdgeInsets.fromLTRB(
        healthDp(context, 20),
        healthDp(context, 10),
        healthDp(context, 20),
        healthDp(context, 24),
      ),
      children: [
        if (clinic.coverImage.isNotEmpty)
          ClipRRect(
            borderRadius: BorderRadius.circular(healthDp(context, 7)),
            child: AppNetworkImage(
              url: clinic.coverImage,
              height: healthDp(context, 180),
              width: double.infinity,
              fit: BoxFit.cover,
            ),
          )
        else
          Container(
            height: healthDp(context, 140),
            alignment: Alignment.center,
            decoration: ShapeDecoration(
              color: const Color(0xFFF7F7F7),
              shape: RoundedRectangleBorder(
                side: BorderSide(width: healthDp(context, 1), color: _border),
                borderRadius: BorderRadius.circular(healthDp(context, 7)),
              ),
            ),
            child: Icon(
              Icons.local_hospital_outlined,
              size: healthDp(context, 36),
              color: _textMuted,
            ),
          ),
        SizedBox(height: healthDp(context, 12)),
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                clinic.name,
                style: _text(
                  size: 18,
                  color: _textMain,
                  weight: FontWeight.w700,
                ),
              ),
              SizedBox(height: healthDp(context, 6)),
              Text(
                clinic.fullAddress.isEmpty
                    ? clinic.regionLabel
                    : clinic.fullAddress,
                style: _text(size: 13, color: _textMuted),
              ),
              if (clinic.specialty.isNotEmpty) ...[
                SizedBox(height: healthDp(context, 6)),
                Text(
                  clinic.specialty.join(' · '),
                  style: _text(size: 13, color: _textMuted),
                ),
              ],
              if (clinic.todayStatusLabel.isNotEmpty) ...[
                SizedBox(height: healthDp(context, 6)),
                Text(
                  [
                    clinic.todayStatusLabel,
                    if (clinic.todayRange.isNotEmpty) clinic.todayRange,
                  ].join(' · '),
                  style: _text(
                    size: 13,
                    color: clinic.todayOpen ? _pink : _textMuted,
                  ),
                ),
              ],
              if (clinic.phone.isNotEmpty) ...[
                SizedBox(height: healthDp(context, 8)),
                GestureDetector(
                  onTap: () => launchUrl(Uri.parse('tel:${clinic.phone}')),
                  child: Text(
                    clinic.phone,
                    style: _text(
                      size: 13,
                      color: _pink,
                      weight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
              if (clinic.description.isNotEmpty) ...[
                SizedBox(height: healthDp(context, 10)),
                Text(
                  clinic.description,
                  style: _text(size: 13, color: _textMain, height: 1.4),
                ),
              ],
            ],
          ),
        ),
        SizedBox(height: healthDp(context, 10)),
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sectionTitle('진료시간'),
              ...kReserveDayLabels.entries.map(
                (entry) => Padding(
                  padding: EdgeInsets.only(bottom: healthDp(context, 4)),
                  child: Row(
                    children: [
                      SizedBox(
                        width: healthDp(context, 56),
                        child: Text(
                          entry.value,
                          style: _text(size: 13, color: _textMuted),
                        ),
                      ),
                      Text(
                        reserveHoursLine(clinic.hours, entry.key),
                        style: _text(size: 13, color: _textMain),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        if (detail.practitioners.isNotEmpty) ...[
          SizedBox(height: healthDp(context, 10)),
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sectionTitle('의료진'),
                ...detail.practitioners.map(
                  (item) => Padding(
                    padding: EdgeInsets.only(bottom: healthDp(context, 10)),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        CircleAvatar(
                          radius: healthDp(context, 20),
                          backgroundColor: const Color(0xFFF7F7F7),
                          child: Icon(
                            Icons.person_outline,
                            color: _textMuted,
                            size: healthDp(context, 20),
                          ),
                        ),
                        SizedBox(width: healthDp(context, 10)),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${item.name} ${item.title}'.trim(),
                                style: _text(
                                  size: 14,
                                  color: _textMain,
                                  weight: FontWeight.w700,
                                ),
                              ),
                              if (item.specialtyNote.isNotEmpty)
                                Text(
                                  item.specialtyNote,
                                  style: _text(size: 12, color: _textMuted),
                                ),
                              if (item.bio.isNotEmpty)
                                Text(
                                  item.bio,
                                  style: _text(size: 12, color: _textMuted),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (detail.prices.isNotEmpty) ...[
          SizedBox(height: healthDp(context, 10)),
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sectionTitle('진료 항목'),
                ...detail.prices.map(
                  (item) => Padding(
                    padding: EdgeInsets.only(bottom: healthDp(context, 10)),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.itemName,
                                style: _text(
                                  size: 14,
                                  color: _textMain,
                                  weight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                [item.category, item.note]
                                    .where((v) => v.trim().isNotEmpty)
                                    .join(' · '),
                                style: _text(size: 12, color: _textMuted),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          item.priceText,
                          style: _text(size: 12, color: _pink),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        if (detail.faqs.isNotEmpty) ...[
          SizedBox(height: healthDp(context, 10)),
          _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _sectionTitle('자주 묻는 질문'),
                ...detail.faqs.map(
                  (item) => ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    childrenPadding: EdgeInsets.only(
                      bottom: healthDp(context, 8),
                    ),
                    title: Text(
                      item.question,
                      style: _text(size: 13, color: _textMain),
                    ),
                    children: [
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          item.answer,
                          style:
                              _text(size: 12, color: _textMuted, height: 1.4),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(healthDp(context, 15)),
      decoration: ShapeDecoration(
        color: Colors.white,
        shape: RoundedRectangleBorder(
          side: BorderSide(width: healthDp(context, 1), color: _border),
          borderRadius: BorderRadius.circular(healthDp(context, 7)),
        ),
      ),
      child: child,
    );
  }

  Widget _sectionTitle(String title) {
    return Padding(
      padding: EdgeInsets.only(bottom: healthDp(context, 8)),
      child: Text(
        title,
        style: _text(size: 15, color: _textMain, weight: FontWeight.w700),
      ),
    );
  }
}
