/// 만 14세 미만 회원가입 차단용 생년월일 판정.
///
/// KCP 본인인증으로 받은 생년월일(`YYYYMMDD` 등 숫자 8자리)을 기준으로,
/// 오늘(기기 로컬 날짜) 시점에 만 14세가 되지 않았으면 가입 불가로 본다.
class AgeVerification {
  AgeVerification._();

  /// 생년월일 문자열을 날짜로 변환. 형식을 못 읽으면 null.
  static DateTime? parseBirthday(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.length < 8) return null;

    final year = int.tryParse(digits.substring(0, 4));
    final month = int.tryParse(digits.substring(4, 6));
    final day = int.tryParse(digits.substring(6, 8));
    if (year == null || month == null || day == null) return null;
    if (year < 1900 || year > 9999) return null;
    if (month < 1 || month > 12 || day < 1 || day > 31) return null;

    final date = DateTime(year, month, day);
    // DateTime은 2월 31일 등을 다음 달로 넘기므로 성분이 다르면 무효 날짜로 본다.
    if (date.year != year || date.month != month || date.day != day) {
      return null;
    }
    return date;
  }

  /// 만 14세 미만인지. 생년월일을 못 읽으면 false(차단하지 않음).
  static bool isUnder14(String? raw, {DateTime? now}) {
    final birth = parseBirthday(raw);
    if (birth == null) return false;

    final today = now ?? DateTime.now();
    final todayDate = DateTime(today.year, today.month, today.day);
    // 14번째 생일(만 14세 되는 날)보다 오늘을 이르면 아직 만 14세 미만.
    // 윤일(2/29)생은 14세 되는 해에 DateTime이 3/1로 넘어가므로 그날 만 14세가 된다.
    final fourteenthBirthday =
        DateTime(birth.year + 14, birth.month, birth.day);
    return todayDate.isBefore(fourteenthBirthday);
  }
}
