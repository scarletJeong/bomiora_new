import 'package:flutter/material.dart';

import '../../../data/models/reserve/reserve_models.dart';
import '../../../data/services/auth_service.dart';
import '../../../data/services/health_profile_service.dart';
import '../../../data/services/reserve_service.dart';
import '../../common/widgets/mobile_layout_wrapper.dart';
import '../../health/health_common/health_responsive_scale.dart';
import '../../health/health_common/widgets/health_app_bar.dart';
import '../../user/healthprofile/widgets/health_profile_form_flow.dart';
import '../reserve_common.dart';

class ReserveBookScreen extends StatefulWidget {
  const ReserveBookScreen({super.key, required this.clinicId});

  final int clinicId;

  @override
  State<ReserveBookScreen> createState() => _ReserveBookScreenState();
}

class _ReserveBookScreenState extends State<ReserveBookScreen> {
  int _step = 1;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  List<ReserveSpecialOption> _specials = [];
  String _area = '';
  String _special = '';
  bool _profileReady = false;

  List<ReserveConsultOption> _consults = [];
  String _consultTitle = '';
  DateTime _date = DateTime.now().add(const Duration(days: 1));
  List<String> _slots = [];
  String _time = '';

  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _memo = TextEditingController();
  String _consentVersion = '';
  String _consentBody = '';
  bool _agree = false;
  late final String _idempotencyKey;

  @override
  void initState() {
    super.initState();
    _idempotencyKey =
        'app_${widget.clinicId}_${DateTime.now().millisecondsSinceEpoch}';
    final user = AuthService.currentUser;
    _name.text = user?.name ?? '';
    _phone.text = user?.phone ?? '';
    WidgetsBinding.instance.addPostFrameCallback((_) => _boot());
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _memo.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    if (!await reserveEnsureLogin(context)) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '로그인이 필요합니다.';
      });
      return;
    }
    try {
      final specials = await ReserveService.qualifyOptions();
      final saved = await ReserveService.qualify();
      final ready = await ReserveService.profileReady();
      final consults = await ReserveService.consultOptions(widget.clinicId);
      final consent = await ReserveService.consent();
      if (!mounted) return;
      setState(() {
        _specials = specials;
        _area = saved.area;
        _special = saved.special;
        _profileReady = ready;
        _consults = consults;
        _consentVersion = consent.version;
        _consentBody = consent.body;
        _loading = false;
      });
      await _loadSlots();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
  }

  String get _dateYmd {
    final y = _date.year.toString().padLeft(4, '0');
    final m = _date.month.toString().padLeft(2, '0');
    final d = _date.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  Future<void> _loadSlots() async {
    try {
      final slots = await ReserveService.slots(widget.clinicId, _dateYmd);
      if (!mounted) return;
      setState(() {
        _slots = slots;
        if (!_slots.contains(_time)) _time = '';
      });
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.toString())),
      );
    }
  }

  Future<void> _next() async {
    if (_step == 1) {
      if (_area.isEmpty || _special.isEmpty) {
        _toast('거주 지역과 해당 사항을 선택해 주세요.');
        return;
      }
      setState(() => _saving = true);
      try {
        await ReserveService.saveQualify(area: _area, special: _special);
        if (!mounted) return;
        setState(() {
          _saving = false;
          _step = 2;
        });
      } catch (error) {
        if (!mounted) return;
        setState(() => _saving = false);
        _toast(error.toString());
      }
      return;
    }
    if (_step == 2) {
      if (!_profileReady) {
        await _openProfile();
        return;
      }
      setState(() => _step = 3);
      return;
    }
    if (_step == 3) {
      if (_consultTitle.isEmpty || _time.isEmpty) {
        _toast('진료 항목과 희망 시간을 선택해 주세요.');
        return;
      }
      setState(() => _step = 4);
      return;
    }
    await _submit();
  }

  Future<void> _openProfile() async {
    final userId = AuthService.currentUser?.id ?? '';
    final existing = await HealthProfileService.getHealthProfile(userId);
    if (!mounted) return;
    await HealthProfileFormFlow.open(context, existingProfile: existing);
    final ready = await ReserveService.profileReady();
    if (!mounted) return;
    setState(() => _profileReady = ready);
  }

  Future<void> _submit() async {
    final name = _name.text.trim();
    final phone = _phone.text.trim();
    if (name.isEmpty || phone.isEmpty || !_agree) {
      _toast('이름·전화번호 입력과 필수 약관 동의를 완료해주세요.');
      return;
    }
    final memoParts = <String>[];
    if (_memo.text.trim().isNotEmpty) {
      memoParts.add('상담내용:${_memo.text.trim()}');
    }
    if (_consultTitle.isNotEmpty) memoParts.add('관심진료:$_consultTitle');
    memoParts.add('연락처:$phone');
    memoParts.add('성함:$name');
    setState(() => _saving = true);
    try {
      final booking = await ReserveService.createBooking(
        hsId: widget.clinicId,
        date: _dateYmd,
        time: _time,
        memo: memoParts.join(' / '),
        consentVersion: _consentVersion,
        idempotencyKey: _idempotencyKey,
      );
      if (!mounted) return;
      Navigator.pushReplacementNamed(
        context,
        '/my-bookings/${booking.id}',
      );
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      _toast(error.toString());
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return MobileAppLayoutWrapper(
      appBar: HealthAppBar(title: '희망 일정 신청 $_step/4'),
      child: _loading
          ? const Center(child: CircularProgressIndicator(color: kReservePink))
          : _error != null
              ? Center(child: Text(_error!))
              : ListView(
                  padding: EdgeInsets.all(healthDp(context, 16)),
                  children: [
                    if (_step == 1) _qualifyStep(),
                    if (_step == 2) _profileStep(),
                    if (_step == 3) _scheduleStep(),
                    if (_step == 4) _contactStep(),
                    SizedBox(height: healthDp(context, 20)),
                    Row(
                      children: [
                        if (_step > 1)
                          TextButton(
                            onPressed: _saving
                                ? null
                                : () => setState(() => _step -= 1),
                            child: const Text('이전'),
                          ),
                        Expanded(
                          child: reservePrimaryButton(
                            context: context,
                            label: _step == 4 ? '신청하기' : '다음',
                            onPressed: _saving ? null : _next,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
    );
  }

  Widget _qualifyStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '비대면진료를 위한 기본적인 정보',
          style: TextStyle(
            fontSize: healthSp(context, 18),
            fontWeight: FontWeight.w700,
          ),
        ),
        SizedBox(height: healthDp(context, 8)),
        const Text('아래 정보를 바탕으로 신청 가능 여부를 확인합니다.'),
        SizedBox(height: healthDp(context, 16)),
        const Text('현재 거주 지역이 어디인가요?'),
        RadioListTile<String>(
          value: 'seoul',
          groupValue: _area,
          title: const Text('서울'),
          onChanged: (value) => setState(() => _area = value ?? ''),
        ),
        RadioListTile<String>(
          value: 'other',
          groupValue: _area,
          title: const Text('서울 외 지역'),
          onChanged: (value) => setState(() => _area = value ?? ''),
        ),
        SizedBox(height: healthDp(context, 8)),
        const Text('해당되는 사항이 있으신가요?'),
        DropdownButton<String>(
          isExpanded: true,
          value: _special.isEmpty ? null : _special,
          hint: const Text('해당 사항을 선택해 주세요'),
          items: _specials
              .map(
                (item) => DropdownMenuItem(
                  value: item.code,
                  child: Text(item.label),
                ),
              )
              .toList(),
          onChanged: (value) => setState(() => _special = value ?? ''),
        ),
        SizedBox(height: healthDp(context, 12)),
        const Text(
          '신청을 위한 사전 확인이며 최종 비대면진료 가능 여부 및 방법은 병원에서 확인 후 고객님께 안내됩니다.',
        ),
      ],
    );
  }

  Widget _profileStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '건강 프로필',
          style: TextStyle(
            fontSize: healthSp(context, 18),
            fontWeight: FontWeight.w700,
          ),
        ),
        SizedBox(height: healthDp(context, 8)),
        Text(
          _profileReady
              ? '건강 프로필이 준비되어 있습니다. 필요하면 다시 작성할 수 있습니다.'
              : '예약 신청 전에 건강 프로필을 작성해 주세요.',
        ),
        SizedBox(height: healthDp(context, 12)),
        OutlinedButton(
          onPressed: _openProfile,
          child: Text(_profileReady ? '건강 프로필 확인·수정' : '건강 프로필 작성'),
        ),
      ],
    );
  }

  Widget _scheduleStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '진료 항목과 희망 일정',
          style: TextStyle(
            fontSize: healthSp(context, 18),
            fontWeight: FontWeight.w700,
          ),
        ),
        SizedBox(height: healthDp(context, 12)),
        ..._consults.map(
          (item) => RadioListTile<String>(
            value: item.title,
            groupValue: _consultTitle,
            title: Text(item.title),
            subtitle: item.desc.isEmpty ? null : Text(item.desc),
            onChanged: (value) => setState(() => _consultTitle = value ?? ''),
          ),
        ),
        SizedBox(height: healthDp(context, 8)),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('희망 날짜'),
          subtitle: Text(_dateYmd),
          trailing: const Icon(Icons.calendar_today_outlined),
          onTap: () async {
            final picked = await showDatePicker(
              context: context,
              initialDate: _date,
              firstDate: DateTime.now(),
              lastDate: DateTime.now().add(const Duration(days: 60)),
            );
            if (picked == null) return;
            setState(() => _date = picked);
            await _loadSlots();
          },
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _slots
              .map(
                (slot) => ChoiceChip(
                  label: Text(slot),
                  selected: _time == slot,
                  onSelected: (_) => setState(() => _time = slot),
                ),
              )
              .toList(),
        ),
        if (_slots.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('선택한 날짜에 신청 가능한 시간이 없습니다.'),
          ),
      ],
    );
  }

  Widget _contactStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '연락처와 동의',
          style: TextStyle(
            fontSize: healthSp(context, 18),
            fontWeight: FontWeight.w700,
          ),
        ),
        SizedBox(height: healthDp(context, 12)),
        TextField(
          controller: _name,
          decoration: const InputDecoration(labelText: '성함'),
        ),
        TextField(
          controller: _phone,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(labelText: '연락처'),
        ),
        TextField(
          controller: _memo,
          maxLines: 3,
          decoration: const InputDecoration(labelText: '상담내용'),
        ),
        SizedBox(height: healthDp(context, 12)),
        Text(
          _consentBody.isEmpty ? '예약 신청 안내에 동의해 주세요.' : _consentBody,
        ),
        CheckboxListTile(
          contentPadding: EdgeInsets.zero,
          value: _agree,
          onChanged: (value) => setState(() => _agree = value == true),
          title: const Text('안내 사항에 동의합니다.'),
        ),
      ],
    );
  }
}
