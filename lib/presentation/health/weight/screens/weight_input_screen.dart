import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:image_picker/image_picker.dart';
import '../../../common/widgets/keyboard_aware_form_body.dart';
import '../../../common/widgets/mobile_layout_wrapper.dart';
import '../../../common/widgets/login_required_dialog.dart';
import '../../../common/widgets/app_toast_overlay.dart';
import '../../health_common/health_input_complete.dart';
import '../../health_common/health_responsive_scale.dart';
import '../../health_common/widgets/health_app_bar.dart';
import '../../health_common/widgets/health_delete_popup.dart';
import '../../health_common/widgets/health_date_selector.dart';
import '../../health_common/widgets/health_focus_outline_box.dart';
import '../../../../data/models/health/weight/weight_record_model.dart';
import '../../../../data/services/auth_service.dart';
import '../../../../data/repositories/health/weight/weight_repository.dart';
import '../../../../data/repositories/health/dashboard/health_dashboard_repository.dart';
import '../../../../core/utils/image_picker_utils.dart';
import '../../../../core/health/health_refresh_bus.dart';
import '../../../../core/utils/image_url_helper.dart';

class WeightInputScreen extends StatefulWidget {
  final WeightRecord? record; // null이면 새 기록, 있으면 수정
  final Map<String, String?>? initialImages; // 초기 이미지 경로
  /// 목록·대시보드에서 보고 있던 날짜(새 기록일 때 기본 측정일시에 반영)
  final DateTime? recordContextDate;

  const WeightInputScreen({
    super.key,
    this.record,
    this.initialImages,
    this.recordContextDate,
  });

  @override
  State<WeightInputScreen> createState() => _WeightInputScreenState();
}

class _WeightInputScreenState extends State<WeightInputScreen> {
  final _formKey = GlobalKey<FormState>();
  final _weightController = TextEditingController();
  final _heightController = TextEditingController();
  final _notesController = TextEditingController();
  final _heightFocus = FocusNode();
  final _weightFocus = FocusNode();

  DateTime _selectedDateTime = DateTime.now();
  double? _calculatedBMI;
  bool _isSaving = false;

  // 이미지 관련
  String? _frontImagePath;
  String? _sideImagePath;

  @override
  void initState() {
    super.initState();

    if (widget.record != null) {
      // 수정 모드
      _weightController.text = widget.record!.weight.toString();
      _heightController.text = widget.record!.height?.toString() ?? '';
      _notesController.text = widget.record!.notes ?? '';
      _selectedDateTime = widget.record!.measuredAt;
      _calculatedBMI = widget.record!.bmi;
      _frontImagePath = widget.record!.frontImagePath;
      _sideImagePath = widget.record!.sideImagePath;
    } else {
      // 새 기록 모드: 최신 기록에서 키 가져오기
      _loadLatestHeight();

      if (widget.recordContextDate != null) {
        _selectedDateTime =
            healthDefaultNewRecordDateTime(widget.recordContextDate!);
      }

      // 초기 이미지 설정
      if (widget.initialImages != null) {
        _frontImagePath = widget.initialImages!['front'];
        _sideImagePath = widget.initialImages!['side'];
      }
    }

    // 체중/키 변경 시 BMI 자동 계산
    _weightController.addListener(_updateBMI);
    _heightController.addListener(_updateBMI);
  }

  // 최신 기록에서 키 불러오기
  Future<void> _loadLatestHeight() async {
    try {
      final user = await AuthService.getUser();
      if (user == null) return;

      final latestRecord =
          await WeightRepository.getLatestWeightRecord(user.id);

      if (latestRecord != null && latestRecord.height != null) {
        setState(() {
          _heightController.text = latestRecord.height!.toStringAsFixed(0);
        });
      }
    } catch (e) {
      // 에러가 나도 계속 진행 (키는 선택 사항)
    }
  }

  void _updateBMI() {
    final weight = double.tryParse(_weightController.text);
    final height = double.tryParse(_heightController.text);
    _calculatedBMI = WeightRecord.calculateBMI(weight ?? 0, height);
  }

  Future<void> _selectDateThenTime() async {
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

  Future<void> _selectTimeOnly() async {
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

  bool get _isFormComplete {
    final height = double.tryParse(_heightController.text.trim());
    final weight = double.tryParse(_weightController.text.trim());
    // 정면·측면 사진은 선택이므로 저장 조건에 넣지 않는다.
    return height != null &&
        height > 0 &&
        height <= 250 &&
        weight != null &&
        weight > 0 &&
        weight <= 300;
  }

  Future<void> _save() async {
    if (!_isFormComplete) {
      HealthInputComplete.showRequiredToast(context);
      return;
    }
    if (!_formKey.currentState!.validate()) return;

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

      final weight = double.parse(_weightController.text);
      final height = _heightController.text.isNotEmpty
          ? double.parse(_heightController.text)
          : null;
      final bmi = WeightRecord.calculateBMI(weight, height);

      final record = WeightRecord(
        id: widget.record?.id,
        mbId: user.id,
        measuredAt: _selectedDateTime,
        weight: weight,
        height: height,
        bmi: bmi,
        notes: _notesController.text.isNotEmpty ? _notesController.text : null,
        frontImagePath: _frontImagePath,
        sideImagePath: _sideImagePath,
      );

      final saved = widget.record == null
          ? await WeightRepository.addWeightRecord(record)
          : await WeightRepository.updateWeightRecord(record);

      if (!mounted) return;
      if (saved.success) {
        final days = <DateTime>{
          DateTime(
            _selectedDateTime.year,
            _selectedDateTime.month,
            _selectedDateTime.day,
          ),
        };
        final previous = widget.record?.measuredAt;
        if (previous != null) {
          days.add(DateTime(previous.year, previous.month, previous.day));
        }
        for (final day in days) {
          await WeightRepository.refreshRecordsForDate(user.id, day);
        }
        if (!mounted) return;
        HealthDashboardRepository.invalidate(user.id);
        notifyHealthDataChanged(HealthRefreshDomain.weight);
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

  void _onDeletePressed() {
    if (_isSaving) return;
    if (widget.record == null) {
      Navigator.pop(context);
      return;
    }
    _showDeleteConfirmDialog();
  }

  // 삭제 확인 팝업 (공통 위젯)
  Future<void> _showDeleteConfirmDialog() async {
    final shouldDelete = await showHealthDeletePopup(
      context: context,
      title: '체중 기록 삭제',
      message: '해당 기록을\n삭제하시겠습니까?\n삭제된 데이터는 복구할 수\n없습니다.',
      cancelText: '취소',
      deleteText: '삭제',
    );

    if (shouldDelete == true) {
      _deleteRecord();
    }
  }

  // 체중 기록 삭제
  Future<void> _deleteRecord() async {
    if (widget.record?.id == null) return;
    final record = widget.record!;
    final previous = WeightRepository.optimisticallyRemove(
      record.mbId,
      record.id!,
    );
    notifyHealthDataChanged(HealthRefreshDomain.weight);
    if (mounted) Navigator.pop(context, true);
    unawaited(_persistDelete(record, previous));
  }

  Future<void> _persistDelete(
    WeightRecord record,
    List<WeightRecord> previous,
  ) async {
    final success = await WeightRepository.deleteWeightRecord(
      record.id!,
      mbId: record.mbId,
    );
    if (!success) {
      WeightRepository.restoreRecords(record.mbId, previous);
      AppToastOverlay.showAlertFromNavigator(
        '기록을 삭제하지 못했습니다.',
      );
    }
    HealthDashboardRepository.invalidate(record.mbId);
    notifyHealthDataChanged(HealthRefreshDomain.weight);
  }

  @override
  void dispose() {
    _weightController.dispose();
    _heightController.dispose();
    _notesController.dispose();
    _heightFocus.dispose();
    _weightFocus.dispose();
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
          title: '체중',
          leadingIconSize: healthDp(context, 24),
        ),
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
          ),
          child: KeyboardAwareFormBody(
            pinBottom: true,
            formPadding: EdgeInsets.fromLTRB(
              healthDp(context, 27),
              healthDp(context, 5),
              healthDp(context, 27),
              healthDp(context, 16),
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
                  Text(
                    '당신의 현재 체중을 입력해주세요.',
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                      color: const Color(0xFF1A1A1A),
                      fontSize: healthSp(context, 14),
                      fontFamily: 'Gmarket Sans TTF',
                      fontWeight: FontWeight.w300,
                    ),
                  ),
                  SizedBox(height: healthDp(context, 20)),
                  _buildDateTimeCard(),
                  SizedBox(height: healthDp(context, 20)),
                  _buildHeightInput(),
                  SizedBox(height: healthDp(context, 20)),
                  _buildWeightInput(),
                  SizedBox(height: healthDp(context, 20)),
                  _buildBodyImagesSection(),
                ],
              ),
            ),
            bottom: ListenableBuilder(
              listenable: Listenable.merge([
                _weightController,
                _heightController,
              ]),
              builder: (context, _) => _buildActionButtons(),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDateTimeCard() {
    final dateStr = DateFormat('yyyy.MM.dd').format(_selectedDateTime);
    final timeStr = DateFormat('HH:mm').format(_selectedDateTime);
    final isEditMode = widget.record != null;

    final Color fieldFill =
        isEditMode ? const Color(0xFFF2F2F2) : Colors.transparent;
    final Color fieldBorder =
        isEditMode ? const Color(0xFFDADADA) : const Color(0x7FD2D2D2);
    final Color fieldText =
        isEditMode ? const Color(0xFF9E9E9E) : const Color(0xFF1A1A1A);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionLabel('측정일시'),
        SizedBox(height: healthDp(context, 10)),
        Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: isEditMode ? null : _selectDateThenTime,
                borderRadius: BorderRadius.circular(healthDp(context, 7)),
                child: _buildFixedHeightFieldBox(
                  fillColor: fieldFill,
                  borderColor: fieldBorder,
                  child: Text(
                    dateStr,
                    style: TextStyle(
                      color: fieldText,
                      fontSize: 16,
                      height: 1.0,
                      fontFamily: 'Gmarket Sans TTF',
                      fontWeight: FontWeight.w300,
                    ),
                  ),
                ),
              ),
            ),
            SizedBox(width: healthDp(context, 10)),
            Expanded(
              child: InkWell(
                onTap: isEditMode ? null : _selectTimeOnly,
                borderRadius: BorderRadius.circular(healthDp(context, 7)),
                child: _buildFixedHeightFieldBox(
                  fillColor: fieldFill,
                  borderColor: fieldBorder,
                  child: Text(
                    timeStr,
                    style: TextStyle(
                      color: fieldText,
                      fontSize: 16,
                      height: 1.0,
                      fontFamily: 'Gmarket Sans TTF',
                      fontWeight: FontWeight.w300,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildHeightInput() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionLabel('키(cm)'),
        SizedBox(height: healthDp(context, 10)),
        _buildNumberInput(
          controller: _heightController,
          hintText: '예: 170',
          suffixText: 'cm',
          focusNode: _heightFocus,
          textInputAction: TextInputAction.next,
          onFieldSubmitted: (_) => _weightFocus.requestFocus(),
          validator: (value) {
            if (value == null || value.isEmpty) {
              return '키를 입력해주세요';
            }
            final height = double.tryParse(value);
            if (height == null || height <= 0 || height > 250) {
              return '올바른 키를 입력해주세요 (0~250cm)';
            }
            return null;
          },
        ),
      ],
    );
  }

  Widget _buildWeightInput() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionLabel('몸무게(kg)'),
        SizedBox(height: healthDp(context, 10)),
        _buildNumberInput(
          controller: _weightController,
          hintText: '예: 65.5',
          compactHint: true,
          suffixText: 'kg',
          focusNode: _weightFocus,
          textInputAction: TextInputAction.done,
          onFieldSubmitted: (_) => _weightFocus.unfocus(),
          validator: (value) {
            if (value == null || value.isEmpty) {
              return '체중을 입력해주세요';
            }
            final weight = double.tryParse(value);
            if (weight == null || weight <= 0 || weight > 300) {
              return '올바른 체중을 입력해주세요 (0~300kg)';
            }
            return null;
          },
        ),
      ],
    );
  }

  // 눈바디 이미지 섹션
  Widget _buildBodyImagesSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildSectionLabel('눈바디 (선택)'),
        SizedBox(height: healthDp(context, 10)),
        LayoutBuilder(
          builder: (context, constraints) {
            final gap = healthDp(context, 10);
            final side = (constraints.maxWidth - gap) / 2;
            // 폭 650에서는 정사각형이 약 277까지 커진다. 높이는 250에서 멈춘다.
            final boxHeight = side < 250 ? side : 250.0;
            return Row(
              children: [
                SizedBox(
                  width: side,
                  height: boxHeight,
                  child: PhotoSourceAnchor(
                    canOpen: _canAddBodyPhoto,
                    onImageSelected: (image) => _applyPickedImage('front', image),
                    child: _buildImageContainer('정면사진', _frontImagePath),
                  ),
                ),
                SizedBox(width: gap),
                SizedBox(
                  width: side,
                  height: boxHeight,
                  child: PhotoSourceAnchor(
                    canOpen: _canAddBodyPhoto,
                    onImageSelected: (image) => _applyPickedImage('side', image),
                    child: _buildImageContainer('측면사진', _sideImagePath),
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildSectionLabel(String title, [IconData? icon]) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        if (icon != null) ...[
          SizedBox(
            width: healthDp(context, 16),
            height: healthDp(context, 16),
            child: Icon(
              icon,
              size: healthDp(context, 16),
              color: const Color(0xFF1A1A1A),
            ),
          ),
          SizedBox(width: healthDp(context, 4)),
        ],
        Text(
          title,
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            color: const Color(0xFF1A1A1A),
            fontSize: healthSp(context, 16),
            height: 1.0,
            fontFamily: 'Gmarket Sans TTF',
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
    );
  }

  /// 375 기준 높이 40 — [healthDp] 고정 박스 (측정일시·키·몸무게 공통).
  Widget _buildFixedHeightFieldBox({
    required Widget child,
    Color fillColor = Colors.transparent,
    Color borderColor = const Color(0x7FD2D2D2),
  }) {
    return Container(
      height: healthDp(context, 40),
      padding: EdgeInsets.symmetric(horizontal: healthDp(context, 10)),
      alignment: Alignment.centerLeft,
      clipBehavior: Clip.antiAlias,
      decoration: ShapeDecoration(
        color: fillColor,
        shape: RoundedRectangleBorder(
          side: BorderSide(
            width: healthDp(context, 1),
            color: borderColor,
          ),
          borderRadius: BorderRadius.circular(healthDp(context, 7)),
        ),
      ),
      child: child,
    );
  }

  Widget _buildNumberInput({
    required TextEditingController controller,
    required String hintText,
    required String? Function(String?) validator,
    String? suffixText,
    bool compactHint = false,
    FocusNode? focusNode,
    TextInputAction textInputAction = TextInputAction.done,
    ValueChanged<String>? onFieldSubmitted,
  }) {
    final valueStyle = const TextStyle(
      color: Color(0xFF1A1A1A),
      fontSize: 16,
      //height: 1.0,
      fontFamily: 'Gmarket Sans TTF',
      fontWeight: FontWeight.w300,
    );
    return HealthFocusOutlineBox(
      focusNode: focusNode,
      builder: (node) {
        // 측정일시 Text와 같이, 한 줄만 두고 칸이 위아래 가운데 정렬한다.
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: TextFormField(
                controller: controller,
                focusNode: node,
                textInputAction: textInputAction,
                onFieldSubmitted: onFieldSubmitted,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'^\d+\.?\d{0,1}')),
                ],
                validator: validator,
                textAlignVertical: TextAlignVertical.center,
                style: valueStyle,
                decoration: InputDecoration(
                  hintText: hintText,
                  hintStyle: TextStyle(
                    color: compactHint
                        ? const Color(0xFFB7B7B7)
                        : const Color(0xFF1A1A1A),
                    fontSize: compactHint ? 12 : 16,
                    height: 1.0,
                    fontFamily: 'Gmarket Sans TTF',
                    fontWeight: compactHint ? FontWeight.w300 : FontWeight.w500,
                  ),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  errorBorder: InputBorder.none,
                  focusedErrorBorder: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                  isCollapsed: true,
                  errorStyle: const TextStyle(fontSize: 0, height: 0),
                ),
              ),
            ),
            if (suffixText != null)
              Text(
                suffixText,
                style: const TextStyle(
                  color: Color(0xFF7C7C7C),
                  fontSize: 14,
                  height: 1.0,
                  fontFamily: 'Gmarket Sans TTF',
                  fontWeight: FontWeight.w400,
                ),
              ),
          ],
        );
      },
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
                side: BorderSide(
                  width: healthDp(context, 0.5),
                  color: const Color(0xFF898383),
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(healthDp(context, 10)),
                ),
              ),
              child: Text(
                widget.record == null ? '취소' : '삭제',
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
                      widget.record == null ? '등록' : '수정',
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

  // 이미지 컨테이너 위젯
  Widget _buildImageContainer(String label, String? imagePath) {
    final raw = imagePath?.trim();
    final networkUrl = (raw != null &&
            raw.isNotEmpty &&
            (ImageUrlHelper.isRemoteImageUrl(raw) ||
                raw.startsWith('/api/') ||
                raw.contains('weight_images') ||
                raw.contains('data/weight')))
        ? ImageUrlHelper.getImageUrl(raw)
        : null;
    final localPath = (!kIsWeb &&
            raw != null &&
            raw.isNotEmpty &&
            networkUrl == null &&
            ImagePickerUtils.isImageFileExists(raw))
        ? raw
        : null;
    final blobUrl =
        kIsWeb && raw != null && raw.startsWith('blob:') ? raw : null;
    final hasImage = networkUrl != null || localPath != null || blobUrl != null;

    return Container(
          width: double.infinity,
          height: double.infinity,
          decoration: BoxDecoration(
            color: hasImage ? Colors.grey[100] : const Color(0xFFD9D9D9),
            borderRadius: BorderRadius.circular(healthDp(context, 12)),
            border: Border.all(
              color: hasImage ? Colors.grey[300]! : const Color(0xFFD9D9D9),
              width: healthDp(context, 1),
            ),
          ),
          child: hasImage
              ? Stack(
                  children: [
                    // 이미지 표시
                    ClipRRect(
                      borderRadius:
                          BorderRadius.circular(healthDp(context, 12)),
                      child: (networkUrl != null || blobUrl != null)
                          ? Image.network(
                              networkUrl ?? blobUrl!,
                              width: double.infinity,
                              height: double.infinity,
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) {
                                return _buildImagePlaceholder(label);
                              },
                            )
                          : Image.file(
                              File(localPath!),
                              width: double.infinity,
                              height: double.infinity,
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) {
                                return _buildImagePlaceholder(label);
                              },
                            ),
                    ),
                    // 삭제 버튼
                    Positioned(
                      top: healthDp(context, 4),
                      right: healthDp(context, 4),
                      child: GestureDetector(
                        onTap: () => _deleteImage(raw!),
                        child: Container(
                          padding: EdgeInsets.all(healthDp(context, 4)),
                          decoration: BoxDecoration(
                            color: Colors.black.withOpacity(0.6),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.close,
                            color: Colors.white,
                            size: healthDp(context, 16),
                          ),
                        ),
                      ),
                    ),
                  ],
                )
              : _buildImagePlaceholder(label),
    );
  }

  // 이미지 플레이스홀더
  Widget _buildImagePlaceholder(String label) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          Icons.add,
          size: healthDp(context, 24),
          color: Colors.white,
        ),
        SizedBox(height: healthDp(context, 4)),
        Text(
          label,
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            color: Colors.white,
            fontSize: healthSp(context, 16),
            fontFamily: 'Gmarket Sans TTF',
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }

  bool _canAddBodyPhoto() {
    if (_frontImagePath != null && _sideImagePath != null) {
      AppToastOverlay.showAlert(
        context,
        '하루에 최대 2장까지 등록할 수 있습니다.',
      );
      return false;
    }
    return true;
  }

  Future<void> _applyPickedImage(String type, XFile? image) async {
    if (image == null) return;
    try {
      String? imagePath;

      if (kIsWeb) {
        imagePath = await WeightRepository.uploadImage(image);
      } else {
        final File imageFile = File(image.path);
        imagePath = await WeightRepository.uploadImage(imageFile);
      }

      if (imagePath == null || imagePath.trim().isEmpty) {
        if (mounted) {
          AppToastOverlay.showAlert(context, '사진을 업로드하지 못했습니다.');
        }
        return;
      }
      if (type == 'front' && _frontImagePath != null) {
        await ImagePickerUtils.deleteImageFile(_frontImagePath);
      } else if (type == 'side' && _sideImagePath != null) {
        await ImagePickerUtils.deleteImageFile(_sideImagePath);
      }

      if (!mounted) return;
      setState(() {
        if (type == 'front') {
          _frontImagePath = imagePath;
        } else {
          _sideImagePath = imagePath;
        }
      });
    } catch (e) {
      if (mounted) {
        AppToastOverlay.showAlert(context, '사진을 업로드하지 못했습니다.');
      }
    }
  }

  // 이미지 삭제
  Future<void> _deleteImage(String imagePath) async {
    try {
      // 확인 다이얼로그
      final confirmed = await showHealthDeletePopup(
        context: context,
        title: '이미지 삭제',
        message: '이미지를 삭제하시겠습니까?',
      );

      if (confirmed == true) {
        // 파일 시스템에서 이미지 삭제
        await ImagePickerUtils.deleteImageFile(imagePath);

        setState(() {
          if (imagePath == _frontImagePath) {
            _frontImagePath = null;
          } else if (imagePath == _sideImagePath) {
            _sideImagePath = null;
          }
        });
      }
    } catch (e) {
      if (mounted) {
        AppToastOverlay.showAlert(context, '사진을 삭제하지 못했습니다.');
      }
    }
  }

  Color _getBmiColor(double? bmi) {
    if (bmi == null) return Colors.grey;
    if (bmi < 18.5) return Colors.blue;
    if (bmi < 23) return Colors.green;
    if (bmi < 25) return Colors.orange;
    return Colors.red;
  }
}
