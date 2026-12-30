import '../models/reserve/reserve_models.dart';

/// 병원·예약 실데이터가 없을 때 화면 확인용 임시 데이터.
class ReserveMockData {
  ReserveMockData._();

  static const int clinicBomiora = 9001;
  static const int clinicGangnam = 9002;
  static const int clinicMapo = 9003;

  static bool isMockClinic(int id) =>
      id == clinicBomiora || id == clinicGangnam || id == clinicMapo;

  static bool isMockBooking(int id) => id >= 9101 && id <= 9199;

  static final Set<int> _favorites = <int>{clinicBomiora, clinicGangnam};
  static final List<ReserveBooking> _bookings = _seedBookings();
  static int _nextBookingId = 9106;

  static ({Map<String, List<String>> regions, List<String> specialties})
      filters() {
    return (
      regions: {
        '서울': ['강남구', '마포구', '중구'],
        '경기': ['성남시'],
      },
      specialties: ['내과', '산부인과', '피부과', '가정의학과'],
    );
  }

  static List<ReserveClinic> clinics({
    String q = '',
    String sido = '',
    String specialty = '',
  }) {
    final query = q.trim().toLowerCase();
    return _clinics().where((clinic) {
      if (sido.trim().isNotEmpty && clinic.regionSido != sido.trim()) {
        return false;
      }
      if (specialty.trim().isNotEmpty &&
          !clinic.specialty.contains(specialty.trim())) {
        return false;
      }
      if (query.isEmpty) return true;
      final hay = [
        clinic.name,
        clinic.regionLabel,
        clinic.fullAddress,
        ...clinic.specialty,
        ...clinic.keywords,
      ].join(' ').toLowerCase();
      return hay.contains(query);
    }).map((clinic) {
      return clinic.copyWith(isFavorite: _favorites.contains(clinic.id));
    }).toList();
  }

  static ReserveDetail? detail(int id) {
    final clinic = clinics().where((item) => item.id == id);
    if (clinic.isEmpty) return null;
    return ReserveDetail(
      clinic: clinic.first,
      practitioners: _practitioners[id] ?? const [],
      prices: _prices[id] ?? const [],
      faqs: _faqs[id] ?? const [],
    );
  }

  static List<ReserveConsultOption> consultOptions(int clinicId) {
    final prices = _prices[clinicId] ?? const <ReservePrice>[];
    if (prices.isEmpty) {
      return const [
        ReserveConsultOption(
          id: 'consult',
          title: '일반 상담',
          desc: '증상과 원하는 진료를 상담합니다.',
        ),
      ];
    }
    return prices
        .map(
          (item) => ReserveConsultOption(
            id: item.itemName,
            title: item.itemName,
            desc: item.note,
          ),
        )
        .toList();
  }

  static List<String> slots() =>
      const ['10:00', '10:30', '11:00', '14:00', '14:30', '15:00', '16:00'];

  static List<ReserveBooking> bookings() =>
      List<ReserveBooking>.from(_bookings);

  static int openBookingCount() => _bookings
      .where((item) =>
          item.statusKey == 'requested' || item.statusKey == 'confirmed')
      .length;

  static ReserveBooking? booking(int id) {
    for (final item in _bookings) {
      if (item.id == id) return item;
    }
    return null;
  }

  static List<ReserveClinic> favorites() {
    return clinics().where((clinic) => clinic.isFavorite).toList();
  }

  static bool toggleFavorite(int clinicId) {
    if (_favorites.contains(clinicId)) {
      _favorites.remove(clinicId);
      return false;
    }
    _favorites.add(clinicId);
    return true;
  }

  static ReserveBooking cancelBooking(int id, String reason) {
    final index = _bookings.indexWhere((item) => item.id == id);
    if (index < 0) {
      throw Exception('예약을 찾을 수 없습니다.');
    }
    final current = _bookings[index];
    if (!current.canCancel) {
      throw Exception('지금은 예약을 취소할 수 없습니다.');
    }
    final cancelled = current.copyWith(
      status: 'cancelled',
      statusKey: 'cancelled',
      statusLabel: '취소',
      statusTitle: '예약이 취소되었어요',
      statusDesc: '예약이 취소되었습니다. 새로운 희망 일정을 다시 신청해 주세요.',
      cancelReason: reason,
      canCancel: false,
    );
    _bookings[index] = cancelled;
    return cancelled;
  }

  static ReserveBooking createBooking({
    required int hsId,
    required String date,
    required String time,
    required String consultTitle,
    required String applicant,
    required String phone,
  }) {
    final clinic = detail(hsId)?.clinic;
    if (clinic == null) {
      throw Exception('병원을 찾을 수 없습니다.');
    }
    final id = _nextBookingId++;
    final booking = ReserveBooking(
      id: id,
      hsId: hsId,
      hospitalName: clinic.name,
      hospitalAddress: clinic.fullAddress,
      hospitalPhone: clinic.phone,
      coverImage: clinic.coverImage,
      status: 'requested',
      statusKey: 'requested',
      statusLabel: '예약 대기',
      statusTitle: '일정 확인을 기다리고 있어요',
      statusDesc: '선택한 병원에서 고객님의 진료 항목과 희망 일정을 확인하고 있습니다.',
      doctorName: (_practitioners[hsId]?.isNotEmpty ?? false)
          ? _practitioners[hsId]!.first.name
          : '',
      scheduleLabel: '$date $time',
      scheduleDot: '${date.replaceAll('-', '.')} $time',
      date: date,
      time: time,
      consultTitle: consultTitle,
      applicant: applicant,
      phone: phone,
      tmAreaLabel: '서울',
      tmSpecialLabel: '해당 없음',
      cancelReason: '',
      createdAt: DateTime.now().toIso8601String(),
      canCancel: true,
    );
    _bookings.insert(0, booking);
    return booking;
  }

  static List<ReserveClinic> _clinics() {
    return [
      _clinic(
        id: clinicBomiora,
        name: '봄이오라의원',
        sido: '서울',
        sigungu: '중구',
        address: '서울 중구 세종대로 110',
        lat: 37.5665,
        lng: 126.9780,
        specialty: const ['가정의학과', '내과'],
        keywords: const ['다이어트', '비대면'],
        description: '생활습관과 대사 건강을 중심으로 상담하는 테스트 병원입니다.',
        phone: '02-1234-9001',
      ),
      _clinic(
        id: clinicGangnam,
        name: '강남연세내과',
        sido: '서울',
        sigungu: '강남구',
        address: '서울 강남구 테헤란로 152',
        lat: 37.5007,
        lng: 127.0366,
        specialty: const ['내과'],
        keywords: const ['검진', '만성질환'],
        description: '내과 진료와 건강 상담을 함께 진행하는 테스트 병원입니다.',
        phone: '02-1234-9002',
      ),
      _clinic(
        id: clinicMapo,
        name: '마포여성의원',
        sido: '서울',
        sigungu: '마포구',
        address: '서울 마포구 양화로 45',
        lat: 37.5496,
        lng: 126.9137,
        specialty: const ['산부인과'],
        keywords: const ['여성건강', '상담'],
        description: '여성 건강 상담을 위한 테스트 병원입니다.',
        phone: '02-1234-9003',
      ),
    ];
  }

  static ReserveClinic _clinic({
    required int id,
    required String name,
    required String sido,
    required String sigungu,
    required String address,
    required double lat,
    required double lng,
    required List<String> specialty,
    required List<String> keywords,
    required String description,
    required String phone,
  }) {
    return ReserveClinic(
      id: id,
      name: name,
      regionSido: sido,
      regionSigungu: sigungu,
      address: address,
      addressDetail: '3층',
      lat: lat,
      lng: lng,
      specialty: specialty,
      keywords: keywords,
      description: description,
      hours: _hours,
      phone: phone,
      website: '',
      mapPlaceUrl: '',
      coverImage: '',
      photos: const [],
      accepting: true,
      isFavorite: _favorites.contains(id),
      todayOpen: true,
      todayStatusLabel: '진료중',
      todayRange: '09:00–18:00',
    );
  }

  static const Map<String, dynamic> _hours = {
    'mon': {'open': '09:00', 'close': '18:00'},
    'tue': {'open': '09:00', 'close': '18:00'},
    'wed': {'open': '09:00', 'close': '18:00'},
    'thu': {'open': '09:00', 'close': '18:00'},
    'fri': {'open': '09:00', 'close': '18:00'},
    'sat': {'open': '09:00', 'close': '13:00'},
    'sun': {'open': '', 'close': ''},
    'holiday': {'open': '', 'close': ''},
  };

  static const Map<int, List<ReservePractitioner>> _practitioners = {
    clinicBomiora: [
      ReservePractitioner(
        name: '김하늘',
        title: '원장',
        specialtyNote: '가정의학과',
        bio: '생활습관 상담과 대사 건강을 담당합니다.',
        photo: '',
        career: ['가정의학과 전문의'],
      ),
    ],
    clinicGangnam: [
      ReservePractitioner(
        name: '이준호',
        title: '원장',
        specialtyNote: '내과',
        bio: '만성질환과 건강검진 상담을 담당합니다.',
        photo: '',
        career: ['내과 전문의'],
      ),
    ],
    clinicMapo: [
      ReservePractitioner(
        name: '박서연',
        title: '원장',
        specialtyNote: '산부인과',
        bio: '여성 건강 상담을 담당합니다.',
        photo: '',
        career: ['산부인과 전문의'],
      ),
    ],
  };

  static const Map<int, List<ReservePrice>> _prices = {
    clinicBomiora: [
      ReservePrice(
        category: '상담',
        itemName: '다이어트 상담',
        priceText: '상담 후 안내',
        note: '체중·식습관 상담',
      ),
      ReservePrice(
        category: '상담',
        itemName: '비대면 진료 상담',
        priceText: '상담 후 안내',
        note: '희망 일정 확인 후 안내',
      ),
    ],
    clinicGangnam: [
      ReservePrice(
        category: '진료',
        itemName: '내과 초진 상담',
        priceText: '상담 후 안내',
        note: '증상 확인 후 진료 안내',
      ),
    ],
    clinicMapo: [
      ReservePrice(
        category: '상담',
        itemName: '여성건강 상담',
        priceText: '상담 후 안내',
        note: '상담 항목 확인',
      ),
    ],
  };

  static const Map<int, List<ReserveFaq>> _faqs = {
    clinicBomiora: [
      ReserveFaq(
        question: '예약은 어떻게 확정되나요?',
        answer: '희망 일정을 신청하면 병원에서 확인한 뒤 확정 안내를 드립니다.',
      ),
    ],
    clinicGangnam: [
      ReserveFaq(
        question: '주차할 수 있나요?',
        answer: '건물 내 주차가 가능합니다. 방문 전 병원에 확인해 주세요.',
      ),
    ],
    clinicMapo: [
      ReserveFaq(
        question: '상담만 받아도 되나요?',
        answer: '네. 원하는 상담 항목을 선택한 뒤 희망 일정을 신청하면 됩니다.',
      ),
    ],
  };

  static List<ReserveBooking> _seedBookings() {
    return [
      _booking(
        id: 9101,
        hsId: clinicBomiora,
        status: 'requested',
        date: '2026-12-31',
        time: '14:00',
        consult: '다이어트 상담',
        canCancel: true,
      ),
      _booking(
        id: 9102,
        hsId: clinicGangnam,
        status: 'confirmed',
        date: '2027-01-03',
        time: '10:30',
        consult: '내과 초진 상담',
      ),
      _booking(
        id: 9103,
        hsId: clinicMapo,
        status: 'completed',
        date: '2026-12-20',
        time: '11:00',
        consult: '여성건강 상담',
      ),
      _booking(
        id: 9104,
        hsId: clinicBomiora,
        status: 'cancelled',
        date: '2026-12-18',
        time: '15:00',
        consult: '비대면 진료 상담',
        cancelReason: '일정이 맞지 않아요.',
      ),
      _booking(
        id: 9105,
        hsId: clinicGangnam,
        status: 'requested',
        date: '2027-01-06',
        time: '16:00',
        consult: '내과 초진 상담',
        canCancel: true,
      ),
    ];
  }

  static ReserveBooking _booking({
    required int id,
    required int hsId,
    required String status,
    required String date,
    required String time,
    required String consult,
    bool canCancel = false,
    String cancelReason = '',
  }) {
    final clinic = _clinics().firstWhere((item) => item.id == hsId);
    final meta = _statusMeta(status);
    return ReserveBooking(
      id: id,
      hsId: hsId,
      hospitalName: clinic.name,
      hospitalAddress: clinic.fullAddress,
      hospitalPhone: clinic.phone,
      coverImage: clinic.coverImage,
      status: status,
      statusKey: meta.key,
      statusLabel: meta.label,
      statusTitle: meta.title,
      statusDesc: meta.desc,
      doctorName: _practitioners[hsId]?.first.name ?? '',
      scheduleLabel: '$date $time',
      scheduleDot: '${date.replaceAll('-', '.')} $time',
      date: date,
      time: time,
      consultTitle: consult,
      applicant: '테스트회원',
      phone: '010-1234-5678',
      tmAreaLabel: '서울',
      tmSpecialLabel: '해당 없음',
      cancelReason: cancelReason,
      createdAt: '2026-12-15T10:00:00',
      canCancel: canCancel,
    );
  }

  static ({String key, String label, String title, String desc}) _statusMeta(
    String status,
  ) {
    switch (status) {
      case 'confirmed':
        return (
          key: 'confirmed',
          label: '예약 확정',
          title: '예약이 확정되었어요',
          desc: '안내된 일정에 맞춰 상담을 준비해 주세요.',
        );
      case 'completed':
        return (
          key: 'completed',
          label: '상담 완료',
          title: '상담이 완료되었어요',
          desc: '상담이 완료되었습니다. 필요하시면 다시 예약을 신청해 주세요.',
        );
      case 'cancelled':
      case 'noshow':
        return (
          key: 'cancelled',
          label: '취소',
          title: '예약이 취소되었어요',
          desc: '예약이 취소되었습니다. 새로운 희망 일정을 다시 신청해 주세요.',
        );
      default:
        return (
          key: 'requested',
          label: '예약 대기',
          title: '일정 확인을 기다리고 있어요',
          desc: '선택한 병원에서 고객님의 진료 항목과 희망 일정을 확인하고 있습니다.',
        );
    }
  }
}
