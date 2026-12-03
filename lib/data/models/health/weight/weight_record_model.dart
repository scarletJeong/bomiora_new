import '../../../../core/utils/api_date_time.dart';

class WeightRecord {
  final int? id;
  final String mbId;
  final DateTime measuredAt;
  final double weight; // kg
  final double? height; // cm
  final double? bmi;
  final String? notes;
  final String? frontImagePath; // 정면 이미지 경로
  final String? sideImagePath; // 측면 이미지 경로
  final DateTime? createdAt;
  final DateTime? updatedAt;

  WeightRecord({
    this.id,
    required this.mbId,
    required this.measuredAt,
    required this.weight,
    this.height,
    this.bmi,
    this.notes,
    this.frontImagePath,
    this.sideImagePath,
    this.createdAt,
    this.updatedAt,
  });

  // BMI 계산 (키가 있을 때만)
  static double? calculateBMI(double weight, double? height) {
    if (height == null || height <= 0 || weight <= 0) return null;
    final heightInMeters = height / 100; // cm → m
    final bmi = weight / (heightInMeters * heightInMeters);
    return double.parse(bmi.toStringAsFixed(1)); // 소수점 1자리
  }

  /// 화면 표시용 BMI. 지금 체중·키로 다시 계산하고, 키가 없을 때만 저장된 값을 쓴다.
  double? get resolvedBmi => calculateBMI(weight, height) ?? bmi;

  // BMI 상태 텍스트 (아시아 기준 구간, 표시명: 구 비만→과체중, 구 경도비만→비만, 구 고도비만→과체중)
  String get bmiStatus {
    final value = resolvedBmi;
    if (value == null) return '';
    if (value < 18.5) return '저체중';
    if (value < 23) return '정상';
    if (value < 25) return '과체중';
    if (value < 30) return '과체중';
    if (value < 35) return '비만';
    return '과체중';
  }

  // BMI 상태 색상
  static String getBmiStatusColor(double? bmi) {
    if (bmi == null) return 'gray';
    if (bmi < 18.5) return 'blue';
    if (bmi < 23) return 'green';
    if (bmi < 30) return 'orange';
    if (bmi < 35) return 'pink';
    return 'red';
  }

  factory WeightRecord.fromJson(Map<String, dynamic> json) {
    return WeightRecord(
      id: _toInt(json['recordId'] ?? json['record_id'] ?? json['id']),
      mbId: _parseString(json['mbId'] ?? json['mb_id']) ?? '',
      measuredAt: ApiDateTime.parseInstant(
            json['measuredAt'] ?? json['measured_at'],
          ) ??
          DateTime.now(),
      weight: _toDouble(json['weight']) ?? 0,
      height: _toDouble(json['height']),
      bmi: _toDouble(json['bmi']),
      notes: _parseString(json['notes']),
      frontImagePath: _parseString(
        json['frontImagePath'] ?? json['front_image_path'],
      ),
      sideImagePath: _parseString(
        json['sideImagePath'] ?? json['side_image_path'],
      ),
      createdAt: (json['createdAt'] ?? json['created_at']) != null
          ? ApiDateTime.parseInstant(json['createdAt'] ?? json['created_at'])
          : null,
      updatedAt: (json['updatedAt'] ?? json['updated_at']) != null
          ? ApiDateTime.parseInstant(json['updatedAt'] ?? json['updated_at'])
          : null,
    );
  }

  // String 필드에 객체가 내려와도 안전하게 파싱
  static String? _parseString(dynamic value) {
    if (value == null) return null;
    if (value is String) return value;

    if (value is Map) {
      // Node Buffer(JSON): {"type":"Buffer","data":[116,101,115,116]} -> "test"
      if (value['type'] == 'Buffer' && value['data'] is List) {
        final codes = (value['data'] as List)
            .whereType<num>()
            .map((e) => e.toInt())
            .toList();
        return String.fromCharCodes(codes);
      }

      final dynamic nested =
          value['url'] ?? value['path'] ?? value['value'] ?? value['src'];
      if (nested is String) return nested;
      return nested?.toString();
    }

    return value.toString();
  }

  static double? _toDouble(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    final parsed = double.tryParse(value.toString().trim());
    return parsed;
  }

  static int? _toInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString().trim());
  }

  Map<String, dynamic> toJson() {
    return {
      if (id != null) 'record_id': id,
      'mb_id': mbId,
      'measured_at': ApiDateTime.kstDateTimeText(measuredAt),
      'weight': weight,
      if (height != null) 'height': height,
      if (bmi != null) 'bmi': bmi,
      'notes': notes,
      'front_image_path': frontImagePath,
      'side_image_path': sideImagePath,
    };
  }

  WeightRecord copyWith({
    int? id,
    String? mbId,
    DateTime? measuredAt,
    double? weight,
    double? height,
    double? bmi,
    String? notes,
    String? frontImagePath,
    String? sideImagePath,
    DateTime? createdAt,
    DateTime? updatedAt,
    bool clearFrontImage = false,
    bool clearSideImage = false,
  }) {
    return WeightRecord(
      id: id ?? this.id,
      mbId: mbId ?? this.mbId,
      measuredAt: measuredAt ?? this.measuredAt,
      weight: weight ?? this.weight,
      height: height ?? this.height,
      bmi: bmi ?? this.bmi,
      notes: notes ?? this.notes,
      frontImagePath:
          clearFrontImage ? null : (frontImagePath ?? this.frontImagePath),
      sideImagePath:
          clearSideImage ? null : (sideImagePath ?? this.sideImagePath),
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
