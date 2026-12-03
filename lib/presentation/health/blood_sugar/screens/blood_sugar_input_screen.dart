import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../../health_common/health_input_complete.dart';
import '../../health_common/health_responsive_scale.dart';
import '../../health_common/widgets/health_app_bar.dart';
import '../../health_common/widgets/health_delete_popup.dart';
import '../../health_common/widgets/health_date_selector.dart';
import '../../health_common/widgets/health_focus_outline_box.dart';
import '../../../common/widgets/app_toast_overlay.dart';
import '../../../common/widgets/keyboard_aware_form_body.dart';
import '../../../common/widgets/mobile_layout_wrapper.dart';
import '../../../common/widgets/login_required_dialog.dart';
import '../../../../data/models/health/blood_sugar/blood_sugar_record_model.dart';
import '../../../../data/services/auth_service.dart';
import '../../../../data/repositories/health/blood_sugar/blood_sugar_repository.dart';
import '../../../../data/repositories/health/dashboard/health_dashboard_repository.dart';
import '../../../../core/health/health_refresh_bus.dart';

class BloodSugarInputScreen extends StatefulWidget {
  final BloodSugarRecord? record; // null이면 새 기록, 있으면 수정
  final DateTime? recordContextDate;
  /// 새 기록일 때 기본 측정 유형 (공복/식후 카드에서 진입)
  final String? initialMeasurementType;

  const BloodSugarInputScreen({
    super.key,
    this.record,
    this.recordContextDate,
    this.initialMeasurementType,
  });

  @override
  State<BloodSugarInputScreen> createState() => _BloodSugarInputScreenState();
}

class _BloodSugarInputScreenState extends State<BloodSugarInputScreen> {
  final _formKey = GlobalKey<FormState>();
  final _bloodSugarController = TextEditingController();
  final _bloodSugarFocus = FocusNode();

  DateTime _selectedDateTime = DateTime.now();
  String _selectedMeasurementType = '공복';
  bool _isSaving = false;
  int? _editingRecordId;
  bool _showFieldError = false;
  String? _bloodSugarError;

  final List<String> _measurementTypes = ['공복', '식전', '식후', '취침전', '평상시'];

  @override
  void initState() {
    super.initState();

    if (widget.record != null) {
      // 수정 모드
      _bloodSugarController.text = widget.record!.bloodSugar.toString();
      _selectedDateTime = widget.record!.measuredAt;
      _selectedMeasurementType = widget.record!.measurementType;
      _editingRecordId = widget.record!.id;
    } else {
      final initialType = widget.initialMeasurementType?.trim();
      if (initialType != null &&
          initialType.isNotEmpty &&
          _measurementTypes.contains(initialType)) {
        _selectedMeasurementType = initialType;
      }
      if (widget.recordContextDate != null) {
        _selectedDateTime =
            healthDefaultNewRecordDateTime(widget.recordContextDate!);
      }
    }
    _bloodSugarController.addListener(_onFieldsChanged);
  }

  void _onFieldsChanged() {
    if (!mounted) return;
    setState(() {
      if (_showFieldError) {
        _bloodSugarError = _bloodSugarMessage(_bloodSugarController.text);
      }
    });
  }

  String? _bloodSugarMessage(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return '혈당 수치를 입력해주세요';
    final bloodSugar = int.tryParse(value);
    if (bloodSugar == null || bloodSugar < 20 || bloodSugar > 600) {
      return '올바른 혈당 수치를 입력해주세요 (20~600mg/dL)';
    }
    return null;
  }

  bool get _isFormComplete =>
      int.tryParse(_bloodSugarController.text.trim()) != null &&
      _selectedMeasurementType.trim().isNotEmpty;

  Future<void> _selectDate() async {
    final latest = DateTime.now();
    final picked = await showHealthDateThenTimePickers(
      context,
      initialDateTime: _selectedDateTime,
      firstDate: DateTime(2020),
      lastDate: latest,
      latestAllowed: latest,
    );
    if (picked != null) {
      setState(() => _selectedDateTime = picked);
    }
  }

  Future<void> _selectTime() async {
    final now = DateTime.now();
    TimeOfDay? maxTime;
    if (_selectedDateTime.year == now.year &&
        _selectedDateTime.month == now.month &&
        _selectedDateTime.day == now.day) {
      maxTime = TimeOfDay(hour: now.hour, minute: now.minute);
    }
    final time = await showHealthTimePickerDialog(
      context,
      initialTime: TimeOfDay.fromDateTime(_selectedDateTime),
      maxTime: maxTime,
    );

    if (time != null) {
      setState(() {
        var next = DateTime(
          _selectedDateTime.year,
          _selectedDateTime.month,
          _selectedDateTime.day,
          time.hour,
          time.minute,
        );
        if (next.isAfter(now)) next = now;
        _selectedDateTime = next;
      });
    }
  }

  Future<void> _save() async {
    if (!_isFormComplete) {
      HealthInputComplete.showRequiredToast(context);
      return;
    }
    _showFieldError = true;
    final rangeOk = _bloodSugarMessage(_bloodSugarController.text) == null;
    setState(() {
      _bloodSugarError = _bloodSugarMessage(_bloodSugarController.text);
    });
    if (!rangeOk) return;

    final now = DateTime.now();
    if (_selectedDateTime.isAfter(now)) {
      return;
    }

    setState(() => _isSaving = true);

    try {
      final user = await AuthService.getUser();

      if (user == null) {
        await showLoginRequiredDialog(
          context,
          message: '건강 기록 입력은 로그인 후\n이용할 수 있습니다.',
        );
        return;
      }

      final bloodSugar = int.parse(_bloodSugarController.text);

      final record = BloodSugarRecord(
        id: _editingRecordId,
        mbId: user.id,
        measuredAt: _selectedDateTime,
        bloodSugar: bloodSugar,
        measurementType: _selectedMeasurementType,
      );

      // 측정 유형을 바꾸면 기존 공복 기록을 식후로 덮어쓰지 않고 새 기록으로 저장
      final saved = _editingRecordId == null
          ? await BloodSugarRepository.addBloodSugarRecord(record)
          : await BloodSugarRepository.updateBloodSugarRecord(record);

      if (!mounted) return;
      if (saved.success) {
        HealthDashboardRepository.invalidate(user.id);
        notifyHealthDataChanged(HealthRefreshDomain.bloodSugar);
        Navigator.pop(context, true);
        return;
      }
      HealthInputComplete.showSaveFailureToast(context, saved.message);
    } catch (e) {
      if (mounted) {
        HealthInputComplete.showSaveFailureToast(context, null);
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  bool get _isEditingExisting => _editingRecordId != null;

  void _onMeasurementTypeSelected(String type) {
    if (type == _selectedMeasurementType) return;
    setState(() {
      _selectedMeasurementType = type;
      final original = widget.record;
      if (original == null) return;
      if (type == original.measurementType) {
        _editingRecordId = original.id;
        _selectedDateTime = original.measuredAt;
        _bloodSugarController.text = original.bloodSugar.toString();
      } else {
        // 다른 유형은 별도 입력이므로 기존 기록(공복 등)을 유지한 채 신규 저장
        _editingRecordId = null;
        _selectedDateTime = healthDefaultNewRecordDateTime(original.measuredAt);
        _bloodSugarController.clear();
      }
    });
  }

  void _onDeletePressed() {
    if (_isSaving) return;
    if (!_isEditingExisting) {
      Navigator.pop(context);
      return;
    }
    _showDeleteConfirmDialog();
  }

  // 삭제 확인 다이얼로그
  Future<void> _showDeleteConfirmDialog() async {
    final shouldDelete = await showHealthDeletePopup(
      context: context,
      title: '혈당 기록 삭제',
      message: '해당 기록을\n삭제하시겠습니까?\n삭제된 데이터는 복구할 수\n없습니다.',
      cancelText: '취소',
      deleteText: '삭제',
    );

    if (shouldDelete == true) {
      _deleteRecord();
    }
  }

  // 혈당 기록 삭제
  Future<void> _deleteRecord() async {
    final recordId = _editingRecordId;
    if (recordId == null) return;

    setState(() => _isSaving = true);

    try {
      final success = await BloodSugarRepository.deleteBloodSugarRecord(
        recordId,
        mbId: widget.record?.mbId,
      );

      if (!mounted) return;
      if (success) {
        HealthDashboardRepository.invalidate(widget.record!.mbId);
        notifyHealthDataChanged(HealthRefreshDomain.bloodSugar);
        Navigator.pop(context, true);
        return;
      }
      AppToastOverlay.showAlert(context, '기록을 삭제하지 못했습니다.');
    } catch (e) {
      if (mounted) {
        AppToastOverlay.showAlert(context, '기록을 삭제하지 못했습니다.');
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  @override
  void dispose() {
    _bloodSugarController.dispose();
    _bloodSugarFocus.dispose();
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
    final textScale = healthTextScaleByWidth(MediaQuery.of(context).size.width);

    return Theme(
      data: gmarketTheme,
      child: MobileAppLayoutWrapper(
        appBar: HealthAppBar(
          title: '혈당',
          leadingIconSize: healthDp(context, 24),
        ),
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
          ),
          child: KeyboardAwareFormBody(
            pinBottom: true,
            formPadding: EdgeInsets.symmetric(
              horizontal: healthDp(context, 27),
            ),
            bottomPadding: EdgeInsets.fromLTRB(
              healthDp(context, 27),
              healthDp(context, 8),
              healthDp(context, 27),
              healthDp(context, 16),
            ),
            form: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(height: healthDp(context, 5)),
                  Text(
                    '오늘의 혈당을 등록해주세요.',
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      color: const Color(0xFF1A1A1A),
                      fontSize: healthSp(context, 14),
                      fontFamily: 'Gmarket Sans TTF',
                      fontWeight: FontWeight.w300,
                      height: 1,
                    ),
                  ),
                  SizedBox(height: healthDp(context, 20)),
                  _buildDateTimeCard(),
                  SizedBox(height: healthDp(context, 20)),
                  _buildMeasurementTypeCard(),
                  SizedBox(height: healthDp(context, 20)),
                  _buildBloodSugarInput(),
                ],
              ),
            ),
            bottom: _buildActionButtons(),
          ),
        ),
      ),
    );
  }

  Widget _buildDateTimeCard() {
    final dateText = DateFormat('yyyy.MM.dd').format(_selectedDateTime);
    final timeText = DateFormat('HH:mm').format(_selectedDateTime);
    final isEditMode = _isEditingExisting;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '측정 일시',
          style: TextStyle(
            color: Colors.black,
            fontSize: 16,
            fontFamily: 'Gmarket Sans TTF',
            fontWeight: FontWeight.w700,
          ),
        ),
        SizedBox(height: healthDp(context, 5)),
        Row(
          children: [
            Expanded(
              child: _buildDateTimeBox(
                text: dateText,
                onTap: isEditMode ? null : _selectDate,
                isDisabled: isEditMode,
              ),
            ),
            SizedBox(width: healthDp(context, 10)),
            Expanded(
              child: _buildDateTimeBox(
                text: timeText,
                onTap: isEditMode ? null : _selectTime,
                isDisabled: isEditMode,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildDateTimeBox({
    required String text,
    required VoidCallback? onTap,
    required bool isDisabled,
  }) {
    final fieldFill = isDisabled ? const Color(0xFFF2F2F2) : Colors.transparent;
    final fieldBorder =
        isDisabled ? const Color(0xFFDADADA) : const Color(0x7FD2D2D2);
    final fieldText =
        isDisabled ? const Color(0xFF9E9E9E) : const Color(0xFF1A1A1A);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(healthDp(context, 7)),
      child: Container(
        height: healthDp(context, 40),
        padding: EdgeInsets.symmetric(horizontal: healthDp(context, 10)),
        clipBehavior: Clip.antiAlias,
        decoration: ShapeDecoration(
          color: fieldFill,
          shape: RoundedRectangleBorder(
            side: BorderSide(
              width: healthDp(context, 1),
              color: fieldBorder,
            ),
            borderRadius: BorderRadius.circular(healthDp(context, 7)),
          ),
        ),
        alignment: Alignment.centerLeft,
        child: Text(
          text,
          style: TextStyle(
            color: fieldText,
            fontSize: 16,
            fontFamily: 'Gmarket Sans TTF',
            fontWeight: FontWeight.w300,
          ),
        ),
      ),
    );
  }

  Widget _buildMeasurementTypeCard() {
    return Row(
      children: _measurementTypes.map((type) {
        final isSelected = _selectedMeasurementType == type;
        return Expanded(
          child: GestureDetector(
            onTap: () => _onMeasurementTypeSelected(type),
            child: Container(
              height: healthDp(context, 35),
              margin: EdgeInsets.only(right: healthDp(context, 8)),
              decoration: ShapeDecoration(
                color: isSelected ? const Color(0xFFFF5A8D) : Colors.white,
                shape: RoundedRectangleBorder(
                  side: isSelected
                      ? BorderSide.none
                      : BorderSide(
                          width: healthDp(context, 1),
                          color: const Color(0xFFD2D2D2),
                        ),
                  borderRadius: BorderRadius.circular(healthDp(context, 10)),
                ),
              ),
              child: Center(
                child: Text(
                  type,
                  style: TextStyle(
                    color: isSelected ? Colors.white : const Color(0xFF898383),
                    fontSize: 16,
                    fontFamily: 'Gmarket Sans TTF',
                    fontWeight: FontWeight.w300,
                  ),
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildBloodSugarInput() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '혈당(mg/dL)',
          style: TextStyle(
            color: Colors.black,
            fontSize: 16,
            fontFamily: 'Gmarket Sans TTF',
            fontWeight: FontWeight.w700,
          ),
        ),
        SizedBox(height: healthDp(context, 10)),
        HealthFocusOutlineBox(
          focusNode: _bloodSugarFocus,
          builder: (node) {
            return TextField(
              controller: _bloodSugarController,
              focusNode: node,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _bloodSugarFocus.unfocus(),
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.digitsOnly],
              textAlignVertical: TextAlignVertical.center,
              style: const TextStyle(
                color: Color(0xFF1A1A1A),
                fontSize: 16,
                height: 1.0,
                fontFamily: 'Gmarket Sans TTF',
                fontWeight: FontWeight.w300,
              ),
              decoration: const InputDecoration(
                hintText: '수치를 입력하세요',
                hintStyle: TextStyle(
                  color: Color(0xFF1A1A1A),
                  fontSize: 16,
                  height: 1.0,
                  fontFamily: 'Gmarket Sans TTF',
                  fontWeight: FontWeight.w300,
                ),
                isCollapsed: true,
                isDense: true,
                contentPadding: EdgeInsets.zero,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                errorBorder: InputBorder.none,
                focusedErrorBorder: InputBorder.none,
                errorStyle: TextStyle(fontSize: 0, height: 0),
                counterText: '',
              ),
            );
          },
        ),
        if (_bloodSugarError != null)
          Padding(
            padding: EdgeInsets.only(top: healthDp(context, 4)),
            child: Text(
              _bloodSugarError!,
              textScaler: TextScaler.noScaling,
              style: TextStyle(
                color: const Color(0xFFB00020),
                fontSize: healthSp(context, 10),
                height: 1.2,
                fontFamily: 'Gmarket Sans TTF',
                fontWeight: FontWeight.w300,
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildActionButtons() {
    return Row(
      children: [
        Expanded(
          child: SizedBox(
            height: healthDp(context, 38),
            child: OutlinedButton(
              onPressed: _isSaving ? null : _onDeletePressed,
              style: OutlinedButton.styleFrom(
                backgroundColor: Colors.transparent,
                foregroundColor: const Color(0xFF898383),
                disabledBackgroundColor: Colors.transparent,
                disabledForegroundColor: const Color(0xFF898383),
                splashFactory: NoSplash.splashFactory,
                overlayColor: Colors.transparent,
                side: BorderSide(
                  width: healthDp(context, 0.5),
                  color: const Color(0xFF898383),
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(healthDp(context, 10)),
                ),
              ),
              child: Text(
                _isEditingExisting ? '삭제' : '취소',
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                  fontFamily: 'Gmarket Sans TTF',
                  color: const Color(0xFF898383),
                  fontSize: healthSp(context, 16),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
        SizedBox(width: healthDp(context, 10)),
        Expanded(
          child: SizedBox(
            height: healthDp(context, 38),
            child: ElevatedButton(
              onPressed: _isSaving ? null : _save,
              style: ElevatedButton.styleFrom(
                backgroundColor: _isFormComplete
                    ? HealthInputComplete.activeColor
                    : HealthInputComplete.inactiveColor,
                disabledBackgroundColor: HealthInputComplete.inactiveColor,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(healthDp(context, 10)),
                ),
                elevation: 0,
              ),
              child: _isSaving
                  ? SizedBox(
                      width: healthDp(context, 18),
                      height: healthDp(context, 18),
                      child: CircularProgressIndicator(
                        strokeWidth: healthDp(context, 2),
                        color: Colors.white,
                      ),
                    )
                  : Text(
                      _isEditingExisting ? '수정' : '등록',
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(
                        fontFamily: 'Gmarket Sans TTF',
                        color: Colors.white,
                        fontSize: healthSp(context, 16),
                        fontWeight: FontWeight.w500,
                      ),
                    ),
            ),
          ),
        ),
      ],
    );
  }
}
