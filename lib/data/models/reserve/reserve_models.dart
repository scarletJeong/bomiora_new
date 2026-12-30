import '../../../core/utils/node_value_parser.dart';

class ReserveClinic {
  const ReserveClinic({
    required this.id,
    required this.name,
    required this.regionSido,
    required this.regionSigungu,
    required this.address,
    required this.addressDetail,
    required this.lat,
    required this.lng,
    required this.specialty,
    required this.keywords,
    required this.description,
    required this.hours,
    required this.phone,
    required this.website,
    required this.mapPlaceUrl,
    required this.coverImage,
    required this.photos,
    required this.accepting,
    required this.isFavorite,
    required this.todayOpen,
    required this.todayStatusLabel,
    required this.todayRange,
    this.distanceKm,
  });

  final int id;
  final String name;
  final String regionSido;
  final String regionSigungu;
  final String address;
  final String addressDetail;
  final double lat;
  final double lng;
  final List<String> specialty;
  final List<String> keywords;
  final String description;
  final Map<String, dynamic> hours;
  final String phone;
  final String website;
  final String mapPlaceUrl;
  final String coverImage;
  final List<String> photos;
  final bool accepting;
  final bool isFavorite;
  final bool todayOpen;
  final String todayStatusLabel;
  final String todayRange;
  final double? distanceKm;

  String get regionLabel =>
      [regionSido, regionSigungu].where((v) => v.trim().isNotEmpty).join(' ');

  String get fullAddress =>
      [address, addressDetail].where((v) => v.trim().isNotEmpty).join(' ');

  bool get hasPoint => lat != 0 && lng != 0;

  ReserveClinic copyWith({bool? isFavorite}) {
    return ReserveClinic(
      id: id,
      name: name,
      regionSido: regionSido,
      regionSigungu: regionSigungu,
      address: address,
      addressDetail: addressDetail,
      lat: lat,
      lng: lng,
      specialty: specialty,
      keywords: keywords,
      description: description,
      hours: hours,
      phone: phone,
      website: website,
      mapPlaceUrl: mapPlaceUrl,
      coverImage: coverImage,
      photos: photos,
      accepting: accepting,
      isFavorite: isFavorite ?? this.isFavorite,
      todayOpen: todayOpen,
      todayStatusLabel: todayStatusLabel,
      todayRange: todayRange,
      distanceKm: distanceKm,
    );
  }

  factory ReserveClinic.fromJson(Map<String, dynamic> json) {
    final normalized = NodeValueParser.normalizeMap(json);
    final today = normalized['today_status'];
    final todayMap = today is Map
        ? NodeValueParser.normalizeMap(Map<String, dynamic>.from(today))
        : const <String, dynamic>{};
    return ReserveClinic(
      id: NodeValueParser.asInt(normalized['id']) ?? 0,
      name: NodeValueParser.asString(normalized['name']) ?? '',
      regionSido: NodeValueParser.asString(normalized['region_sido']) ?? '',
      regionSigungu:
          NodeValueParser.asString(normalized['region_sigungu']) ?? '',
      address: NodeValueParser.asString(normalized['address']) ?? '',
      addressDetail:
          NodeValueParser.asString(normalized['address_detail']) ?? '',
      lat: NodeValueParser.asDouble(normalized['lat']) ?? 0,
      lng: NodeValueParser.asDouble(normalized['lng']) ?? 0,
      specialty: _stringList(normalized['specialty']),
      keywords: _stringList(normalized['keywords']),
      description: NodeValueParser.asString(normalized['description']) ?? '',
      hours: normalized['hours'] is Map
          ? Map<String, dynamic>.from(normalized['hours'] as Map)
          : const {},
      phone: NodeValueParser.asString(normalized['phone']) ?? '',
      website: NodeValueParser.asString(normalized['website']) ?? '',
      mapPlaceUrl: NodeValueParser.asString(normalized['map_place_url']) ?? '',
      coverImage: NodeValueParser.asString(normalized['cover_image']) ?? '',
      photos: _stringList(normalized['photos']),
      accepting: normalized['accepting'] != false,
      isFavorite: normalized['is_favorite'] == true,
      todayOpen: normalized['today_open'] == true,
      todayStatusLabel:
          NodeValueParser.asString(todayMap['status_label']) ?? '',
      todayRange: NodeValueParser.asString(todayMap['range']) ?? '',
      distanceKm: NodeValueParser.asDouble(normalized['distance_km']),
    );
  }
}

class ReservePractitioner {
  const ReservePractitioner({
    required this.name,
    required this.title,
    required this.specialtyNote,
    required this.bio,
    required this.photo,
    required this.career,
  });

  final String name;
  final String title;
  final String specialtyNote;
  final String bio;
  final String photo;
  final List<String> career;

  factory ReservePractitioner.fromJson(Map<String, dynamic> json) {
    final normalized = NodeValueParser.normalizeMap(json);
    return ReservePractitioner(
      name: NodeValueParser.asString(normalized['name']) ?? '',
      title: NodeValueParser.asString(normalized['title']) ?? '',
      specialtyNote:
          NodeValueParser.asString(normalized['specialty_note']) ?? '',
      bio: NodeValueParser.asString(normalized['bio']) ?? '',
      photo: NodeValueParser.asString(normalized['photo']) ?? '',
      career: _stringList(normalized['career']),
    );
  }
}

class ReservePrice {
  const ReservePrice({
    required this.category,
    required this.itemName,
    required this.priceText,
    required this.note,
  });

  final String category;
  final String itemName;
  final String priceText;
  final String note;

  factory ReservePrice.fromJson(Map<String, dynamic> json) {
    final normalized = NodeValueParser.normalizeMap(json);
    return ReservePrice(
      category: NodeValueParser.asString(normalized['category']) ?? '',
      itemName: NodeValueParser.asString(normalized['item_name']) ?? '',
      priceText: NodeValueParser.asString(normalized['price_text']) ?? '',
      note: NodeValueParser.asString(normalized['note']) ?? '',
    );
  }
}

class ReserveFaq {
  const ReserveFaq({required this.question, required this.answer});

  final String question;
  final String answer;

  factory ReserveFaq.fromJson(Map<String, dynamic> json) {
    final normalized = NodeValueParser.normalizeMap(json);
    return ReserveFaq(
      question: NodeValueParser.asString(normalized['question']) ?? '',
      answer: NodeValueParser.asString(normalized['answer']) ?? '',
    );
  }
}

class ReserveDetail {
  const ReserveDetail({
    required this.clinic,
    required this.practitioners,
    required this.prices,
    required this.faqs,
  });

  final ReserveClinic clinic;
  final List<ReservePractitioner> practitioners;
  final List<ReservePrice> prices;
  final List<ReserveFaq> faqs;
}

class ReserveConsultOption {
  const ReserveConsultOption({
    required this.id,
    required this.title,
    required this.desc,
  });

  final String id;
  final String title;
  final String desc;

  factory ReserveConsultOption.fromJson(Map<String, dynamic> json) {
    final normalized = NodeValueParser.normalizeMap(json);
    return ReserveConsultOption(
      id: NodeValueParser.asString(normalized['id']) ?? '',
      title: NodeValueParser.asString(normalized['title']) ?? '',
      desc: NodeValueParser.asString(normalized['desc']) ?? '',
    );
  }
}

class ReserveSpecialOption {
  const ReserveSpecialOption({required this.code, required this.label});

  final String code;
  final String label;

  factory ReserveSpecialOption.fromJson(Map<String, dynamic> json) {
    final normalized = NodeValueParser.normalizeMap(json);
    return ReserveSpecialOption(
      code: NodeValueParser.asString(normalized['code']) ?? '',
      label: NodeValueParser.asString(normalized['label']) ?? '',
    );
  }
}

class ReserveBooking {
  const ReserveBooking({
    required this.id,
    required this.hsId,
    required this.hospitalName,
    required this.hospitalAddress,
    required this.hospitalPhone,
    required this.coverImage,
    required this.status,
    required this.statusKey,
    required this.statusLabel,
    required this.statusTitle,
    required this.statusDesc,
    required this.doctorName,
    required this.scheduleLabel,
    required this.scheduleDot,
    required this.date,
    required this.time,
    required this.consultTitle,
    required this.applicant,
    required this.phone,
    required this.tmAreaLabel,
    required this.tmSpecialLabel,
    required this.cancelReason,
    required this.createdAt,
    required this.canCancel,
  });

  final int id;
  final int hsId;
  final String hospitalName;
  final String hospitalAddress;
  final String hospitalPhone;
  final String coverImage;
  final String status;
  final String statusKey;
  final String statusLabel;
  final String statusTitle;
  final String statusDesc;
  final String doctorName;
  final String scheduleLabel;
  final String scheduleDot;
  final String date;
  final String time;
  final String consultTitle;
  final String applicant;
  final String phone;
  final String tmAreaLabel;
  final String tmSpecialLabel;
  final String cancelReason;
  final String createdAt;
  final bool canCancel;

  bool get isCancelledGroup =>
      statusKey == 'cancelled' || statusKey == 'noshow';

  ReserveBooking copyWith({
    String? status,
    String? statusKey,
    String? statusLabel,
    String? statusTitle,
    String? statusDesc,
    String? cancelReason,
    bool? canCancel,
  }) {
    return ReserveBooking(
      id: id,
      hsId: hsId,
      hospitalName: hospitalName,
      hospitalAddress: hospitalAddress,
      hospitalPhone: hospitalPhone,
      coverImage: coverImage,
      status: status ?? this.status,
      statusKey: statusKey ?? this.statusKey,
      statusLabel: statusLabel ?? this.statusLabel,
      statusTitle: statusTitle ?? this.statusTitle,
      statusDesc: statusDesc ?? this.statusDesc,
      doctorName: doctorName,
      scheduleLabel: scheduleLabel,
      scheduleDot: scheduleDot,
      date: date,
      time: time,
      consultTitle: consultTitle,
      applicant: applicant,
      phone: phone,
      tmAreaLabel: tmAreaLabel,
      tmSpecialLabel: tmSpecialLabel,
      cancelReason: cancelReason ?? this.cancelReason,
      createdAt: createdAt,
      canCancel: canCancel ?? this.canCancel,
    );
  }

  factory ReserveBooking.fromJson(Map<String, dynamic> json) {
    final normalized = NodeValueParser.normalizeMap(json);
    return ReserveBooking(
      id: NodeValueParser.asInt(normalized['id']) ?? 0,
      hsId: NodeValueParser.asInt(normalized['hs_id']) ?? 0,
      hospitalName: NodeValueParser.asString(normalized['hospital_name']) ?? '',
      hospitalAddress:
          NodeValueParser.asString(normalized['hospital_address']) ?? '',
      hospitalPhone:
          NodeValueParser.asString(normalized['hospital_phone']) ?? '',
      coverImage: NodeValueParser.asString(normalized['cover_image']) ?? '',
      status: NodeValueParser.asString(normalized['status']) ?? '',
      statusKey: NodeValueParser.asString(normalized['status_key']) ?? '',
      statusLabel: NodeValueParser.asString(normalized['status_label']) ?? '',
      statusTitle: NodeValueParser.asString(normalized['status_title']) ?? '',
      statusDesc: NodeValueParser.asString(normalized['status_desc']) ?? '',
      doctorName: NodeValueParser.asString(normalized['doctor_name']) ?? '',
      scheduleLabel:
          NodeValueParser.asString(normalized['schedule_label']) ?? '',
      scheduleDot: NodeValueParser.asString(normalized['schedule_dot']) ?? '',
      date: NodeValueParser.asString(normalized['date']) ?? '',
      time: NodeValueParser.asString(normalized['time']) ?? '',
      consultTitle: NodeValueParser.asString(normalized['consult_title']) ??
          NodeValueParser.asString(normalized['interests']) ??
          '',
      applicant: NodeValueParser.asString(normalized['applicant']) ?? '',
      phone: NodeValueParser.asString(normalized['phone']) ?? '',
      tmAreaLabel: NodeValueParser.asString(normalized['tm_area_label']) ?? '',
      tmSpecialLabel:
          NodeValueParser.asString(normalized['tm_special_label']) ?? '',
      cancelReason: NodeValueParser.asString(normalized['cancel_reason']) ?? '',
      createdAt: NodeValueParser.asString(normalized['created_at']) ?? '',
      canCancel: normalized['can_cancel'] == true,
    );
  }
}

List<String> _stringList(dynamic raw) {
  if (raw is! List) return const [];
  return raw
      .map((item) => NodeValueParser.asString(item)?.trim() ?? '')
      .where((item) => item.isNotEmpty)
      .toList();
}
