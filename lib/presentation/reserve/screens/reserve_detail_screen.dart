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

  @override
  Widget build(BuildContext context) {
    final clinic = _detail?.clinic;
    return MobileAppLayoutWrapper(
      appBar: HealthAppBar(
        title: clinic?.name ?? '병원 상세',
        actions: [
          if (clinic != null)
            IconButton(
              onPressed: _toggleFavorite,
              icon: Icon(
                clinic.isFavorite ? Icons.favorite : Icons.favorite_border,
                color: clinic.isFavorite ? kReservePink : kReserveText,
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
          ? const Center(child: CircularProgressIndicator(color: kReservePink))
          : _error != null
              ? CenteredEmptyState(
                  message: _error!,
                  trailing: [
                    TextButton(onPressed: _load, child: const Text('다시 시도')),
                  ],
                )
              : _content(),
    );
  }

  Widget _content() {
    final detail = _detail!;
    final clinic = detail.clinic;
    return ListView(
      padding: EdgeInsets.all(healthDp(context, 16)),
      children: [
        if (clinic.coverImage.isNotEmpty)
          ClipRRect(
            borderRadius: BorderRadius.circular(healthDp(context, 12)),
            child: AppNetworkImage(
              url: clinic.coverImage,
              height: healthDp(context, 180),
              width: double.infinity,
              fit: BoxFit.cover,
            ),
          ),
        SizedBox(height: healthDp(context, 14)),
        Text(
          clinic.name,
          style: TextStyle(
            fontSize: healthSp(context, 20),
            fontWeight: FontWeight.w700,
          ),
        ),
        SizedBox(height: healthDp(context, 6)),
        Text(
          clinic.fullAddress.isEmpty ? clinic.regionLabel : clinic.fullAddress,
          style:
              TextStyle(fontSize: healthSp(context, 13), color: kReserveMuted),
        ),
        if (clinic.todayStatusLabel.isNotEmpty) ...[
          SizedBox(height: healthDp(context, 6)),
          Text(
            [
              clinic.todayStatusLabel,
              if (clinic.todayRange.isNotEmpty) clinic.todayRange,
            ].join(' · '),
            style: TextStyle(
              fontSize: healthSp(context, 13),
              color: clinic.todayOpen ? kReservePink : kReserveMuted,
            ),
          ),
        ],
        if (clinic.phone.isNotEmpty) ...[
          SizedBox(height: healthDp(context, 8)),
          TextButton(
            onPressed: () => launchUrl(Uri.parse('tel:${clinic.phone}')),
            child: Text(clinic.phone),
          ),
        ],
        if (clinic.description.isNotEmpty) ...[
          SizedBox(height: healthDp(context, 12)),
          Text(clinic.description),
        ],
        SizedBox(height: healthDp(context, 18)),
        _sectionTitle('진료시간'),
        ...kReserveDayLabels.entries.map(
          (entry) => Padding(
            padding: EdgeInsets.only(bottom: healthDp(context, 4)),
            child: Row(
              children: [
                SizedBox(
                  width: healthDp(context, 56),
                  child: Text(entry.value),
                ),
                Text(reserveHoursLine(clinic.hours, entry.key)),
              ],
            ),
          ),
        ),
        if (detail.practitioners.isNotEmpty) ...[
          SizedBox(height: healthDp(context, 18)),
          _sectionTitle('의료진'),
          ...detail.practitioners.map(
            (item) => ListTile(
              contentPadding: EdgeInsets.zero,
              leading: item.photo.isEmpty
                  ? const CircleAvatar(child: Icon(Icons.person_outline))
                  : CircleAvatar(
                      backgroundImage: NetworkImage(item.photo),
                    ),
              title: Text('${item.name} ${item.title}'.trim()),
              subtitle: Text(
                [
                  if (item.specialtyNote.isNotEmpty) item.specialtyNote,
                  if (item.bio.isNotEmpty) item.bio,
                ].join('\n'),
              ),
            ),
          ),
        ],
        if (detail.prices.isNotEmpty) ...[
          SizedBox(height: healthDp(context, 18)),
          _sectionTitle('진료 항목'),
          ...detail.prices.map(
            (item) => ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(item.itemName),
              subtitle: Text(
                [item.category, item.note]
                    .where((v) => v.trim().isNotEmpty)
                    .join(' · '),
              ),
              trailing: Text(item.priceText),
            ),
          ),
        ],
        if (detail.faqs.isNotEmpty) ...[
          SizedBox(height: healthDp(context, 18)),
          _sectionTitle('자주 묻는 질문'),
          ...detail.faqs.map(
            (item) => ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(item.question),
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: EdgeInsets.only(bottom: healthDp(context, 8)),
                    child: Text(item.answer),
                  ),
                ),
              ],
            ),
          ),
        ],
        SizedBox(height: healthDp(context, 24)),
      ],
    );
  }

  Widget _sectionTitle(String title) {
    return Padding(
      padding: EdgeInsets.only(bottom: healthDp(context, 8)),
      child: Text(
        title,
        style: TextStyle(
          fontSize: healthSp(context, 16),
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
