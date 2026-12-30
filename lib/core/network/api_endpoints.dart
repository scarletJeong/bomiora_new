class ApiEndpoints {
  // 인증 관련 (Spring Boot 서버)
  static const String login = '/api/auth/login';
  static const String register = '/api/auth/register';
  static const String checkEmail = '/api/auth/check-email';

  /// 본인인증 `mb_dupinfo`(또는 DI) 기준 기가입 여부
  static const String checkDupInfo = '/api/auth/check-dup-info';
  static const String logout = '/api/auth/logout';
  static const String findId = '/api/auth/find-id';
  static const String resetPassword = '/api/auth/reset-password';
  static const String withdraw = '/api/auth/withdraw';
  static const String withdrawPending = '/api/auth/withdraw-pending';
  static const String forgotPassword = '/api/auth/forgot-password';
  static const String verifyToken = '/api/auth/verify';
  static const String otpSend = '/api/auth/otp/send';
  static const String otpVerify = '/api/auth/otp/verify';
  static const String kakaoLogin = '/api/auth/kakao/login';
  static const String naverLogin = '/api/auth/naver/login';
  static const String appleLogin = '/api/auth/apple/login';
  static String naverOAuthAuthorize(String returnTo) =>
      '/api/auth/naver/authorize?returnTo=${Uri.encodeComponent(returnTo)}';
  static String naverOAuthResult(String token) =>
      '/api/auth/naver/result/$token';
  static String kakaoOAuthAuthorize(String returnTo) =>
      '/api/auth/kakao/authorize?returnTo=${Uri.encodeComponent(returnTo)}';
  static String kakaoOAuthResult(String token) =>
      '/api/auth/kakao/result/$token';
  static const String socialLogin = '/api/auth/social/login';
  static const String socialRegister = '/api/auth/social/register';
  static const String socialLinkNaver = '/api/auth/social/link-naver';
  static const String authSession = '/api/auth/session';
  static const String adminLoginToken = '/api/auth/admin-login-token';
  static const String influencerLoginToken = '/api/auth/influencer-login-token';
  static const String profileUploadImage = '/api/user/profile/image';

  // 상품 관련 (기존 Cafe24 서버)
  static const String popularProducts = '/api/products/popular';
  static const String newProducts = '/api/products/new';
  static const String mdPickProducts = '/api/products/md-pick';
  static String categoriesWithProducts(String productKind) =>
      '/api/products/categories-with-products?it_kind=${Uri.encodeComponent(productKind)}';
  static const String productDetail = '/api/products/detail';

  /// 재입고 SMS 신청
  static const String productStockSms = '/api/products/stock-sms';
  static String productListByCategory(String categoryId,
      {String? productKind}) {
    String endpoint = '/api/products/list?ca_id=$categoryId';
    if (productKind != null && productKind.isNotEmpty) {
      endpoint += '&it_kind=$productKind';
    }
    return endpoint;
  }

  // 장바구니 관련 (기존 Cafe24 서버)
  static const String addToCart = '/api/cart/add';
  static const String getCart = '/api/cart';
  static const String getCartShippingCost = '/api/cart/shipping-cost';
  static const String updateCartSendCost = '/api/cart/send-cost';
  static const String cartCheckoutValidate = '/api/cart/checkout-validate';
  static const String cartPurchasePermission = '/api/cart/purchase-permission';
  static const String getCartRecommend = '/api/cart/recommend';
  static const String updateCartItem = '/api/cart/update';
  static const String syncCartSelection = '/api/cart/select';
  static const String removeCartItem = '/api/cart/remove';
  static const String removeCartItems = '/api/cart/remove-many';
  static const String generateOrderId = '/api/cart/generate-order-id';
  static const String kcpPayRequest = '/api/kcp-pay/request';
  static String kcpPayResult(String token) =>
      '/api/kcp-pay/result/${Uri.encodeComponent(token)}';

  // 찜 관련 (기존 Cafe24 서버)
  static const String getWishList = '/api/wish/list';
  static const String checkWish = '/api/wish/check';
  static const String addToWish = '/api/wish/toggle';
  static const String removeFromWish = '/api/wish/remove';

  // 최근 본 상품
  static const String recentViewRecord = '/api/recent-view/record';
  static const String recentViewSync = '/api/recent-view/sync';
  static const String recentViewList = '/api/recent-view/list';
  static const String recentViewRemove = '/api/recent-view/remove';
  static const String recentViewClear = '/api/recent-view/clear';

  /// 홈·상품목록 슬라이드 배너 (`bm_banner`)
  /// Query: platform=mobile|pc, placement=main|list, target_kind=general|prescription (list만)
  static const String mainBanners = '/api/main/banners';

  // 리뷰 관련 — 메인 홈 베스트 리뷰는 Node `bomiora_main_review` (쿼리: ?size=8)
  static const String mainHomeReviews = '/api/user/reviews/main';

  /// 베스트 리뷰 목록 페이지 (?page=0&size=5&mrNo=)
  static const String mainHomeReviewsBest = '/api/user/reviews/main/best';

  static const String productReviews = '/api/reviews/product';
  static const String addReview = '/api/reviews/add';
  static String productReviewsByKind(String productId, {String? reviewKind}) {
    String endpoint = '/api/reviews/product?it_id=$productId';
    if (reviewKind != null && reviewKind.isNotEmpty) {
      endpoint += '&is_rvkind=$reviewKind';
    }
    return endpoint;
  }

  // 체험단 관련 (기존 Cafe24 서버)
  static const String testerItems = '/api/tester/items';
  static const String applyTester = '/api/tester/apply';

  // 사용자 관련 (Spring Boot 서버)
  static const String userProfile = '/api/user/profile';
  static const String userRefundAccount = '/api/user/refund-account';
  static const String userOrders = '/api/user/orders';
  static const String userFcmToken = '/api/user/fcm-token';
  static const String userNotificationSettings =
      '/api/user/notification-settings';
  static const String userNotifications = '/api/user/notifications';
  static const String userNotificationRead = '/api/user/notifications/read';
  static String userNotificationDelete(String notificationId) =>
      '/api/user/notifications/${Uri.encodeComponent(notificationId)}';

  // 건강 관리 관련 (향후 확장용)
  static const String bloodSugarRecords = '/api/health/blood-sugar';
  static const String bloodPressureRecords = '/api/health/blood-pressure';
  static const String heartRateRecords = '/api/health/heart-rate';
  static const String weightRecords = '/api/health/weight';
  static const String menstrualCycleRecords = '/api/health/menstrual-cycle';

  /// 건강앱(애플 건강 / Health Connect) 오늘 기록 저장
  static const String healthSync = '/api/health/sync';

  /// 건강 대시보드 일괄 조회 (체중·혈압·혈당·심박·생리·걸음·목표)
  static String healthDashboard({
    required String mbId,
    required String dateYyyyMmDd,
  }) =>
      '/api/health/dashboard?mb_id=${Uri.encodeComponent(mbId)}&date=${Uri.encodeComponent(dateYyyyMmDd)}';

  /// 목표설정 (현재/목표 체중, 일일 목표 걸음) — Node: POST/GET latest
  static const String healthGoal = '/api/health/health-goal';
  static String healthGoalLatest(String mbId) =>
      '/api/health/health-goal/latest?mb_id=${Uri.encodeComponent(mbId)}';
  static const String stepsRecords = '/api/health/steps';

  /// Node 걸음 API — 일별 총 걸음 (`bomiora_back`: GET /api/steps/daily-total)
  static String stepsDailyTotal(
          {required String mbId, required String dateYyyyMmDd}) =>
      '/api/steps/daily-total?mb_id=${Uri.encodeComponent(mbId)}&date=${Uri.encodeComponent(dateYyyyMmDd)}';

  static String stepsDailyRange({
    required String mbId,
    required String startYyyyMmDd,
    required String endYyyyMmDd,
  }) =>
      '/api/steps/daily-range?mb_id=${Uri.encodeComponent(mbId)}&start=${Uri.encodeComponent(startYyyyMmDd)}&end=${Uri.encodeComponent(endYyyyMmDd)}';

  static String stepsMonthlyTotals({required String mbId, required int year}) =>
      '/api/steps/monthly-totals?mb_id=${Uri.encodeComponent(mbId)}&year=$year';

  /// 주간/월간/통계 등 기존 경로 (userId = 숫자 회원 ID)
  static String stepsStatistics(int userId) => '/api/steps/statistics/$userId';
  static const String healthStats = '/api/health/stats';
  static String foodSearch(String q, {int limit = 20, int offset = 0}) =>
      '/api/health/food/search?q=${Uri.encodeComponent(q)}&limit=$limit&offset=$offset';
  static String foodRecords(String recordDate) =>
      '/api/health/food/records?record_date=$recordDate';
  static const String foodRecordCreate = '/api/health/food/records';
  static String foodRecordItems(String foodRecordId) =>
      '/api/health/food/records/$foodRecordId/items';
  static String foodRecordItemDelete(String foodRecordId, String itemId) =>
      '/api/health/food/records/$foodRecordId/items/$itemId';
  static const String foodUploadImage = '/api/health/food/upload-image';
  static const String reviewUploadImage = '/api/user/reviews/upload-image';
  static String foodRecordUpdate(String foodRecordId) =>
      '/api/health/food/records/$foodRecordId';

  // 포인트 관련
  static String userPoint(String userId) => '/api/user/point?mb_id=$userId';
  static String pointHistory(
    String userId, {
    int size = 50,
    int offset = 0,
  }) =>
      '/api/user/point/history?mb_id=$userId&size=$size&offset=$offset';
  static const String config = '/api/config';
  static const String companyInfo = '/api/shop/company-info';

  // 쿠폰 관련
  static String userCoupons(String userId) => '/api/user/coupons?mb_id=$userId';
  static String couponTabs(String userId) =>
      '/api/user/coupons/tabs?mb_id=$userId';
  static String availableCoupons(String userId) =>
      '/api/user/coupons/available?mb_id=$userId';
  static String usedCoupons(String userId) =>
      '/api/user/coupons/used?mb_id=$userId';
  static String expiredCoupons(String userId) =>
      '/api/user/coupons/expired?mb_id=$userId';
  static const String registerCoupon = '/api/user/coupons/register';
  static const String downloadHelpCoupon = '/api/user/coupons/help-coupon';

  // 상품 옵션 관련
  static String productOptions(String productId, {int? ioType}) {
    var endpoint = '/api/products/$productId/options';
    if (ioType != null) {
      endpoint += '?io_type=$ioType';
    }
    return endpoint;
  }

  static String productSupplyProducts(String productId) =>
      '/api/products/$productId/supply-products';

  // 문의 관련
  // 1:1 문의 (QA)
  static const String qaList = '/api/qa/list';
  static const String qaByOrder = '/api/qa/by-order';
  static const String qaDetail = '/api/qa';
  static const String qaCreate = '/api/qa/create';
  static const String qaUploadImage = '/api/qa/upload-image';
  static String qaUpdate(int wrId) => '/api/qa/$wrId';
  static String qaDelete(int wrId) => '/api/qa/$wrId';
  static String qaImage(String filename) => '/api/qa/images/$filename';

  // 이벤트 관련
  static const String getActiveEvents = '/api/event/active';
  static const String getEndedEvents = '/api/event/ended';
  static const String getEventDetail = '/api/event';

  // 공지사항 관련
  static const String getAnnouncementList = '/api/announcement/list';
  static const String getAnnouncementDetail = '/api/announcement';

  // 콘텐츠 관련
  static const String getContentList = '/api/content/list';
  static const String getContentDetail = '/api/content';
  static String contentRecommend(int id) => '/api/content/$id/recommend';

  // 병원예약
  static const String reserveSearch = '/api/reserve/search';
  static const String reserveFilters = '/api/reserve/filters';
  static const String reserveConsent = '/api/reserve/consent';
  static const String reserveQualifyOptions = '/api/reserve/qualify/options';
  static const String reserveQualify = '/api/reserve/qualify';
  static const String reserveProfileReady = '/api/reserve/profile-ready';
  static const String reserveFavorites = '/api/reserve/favorites';
  static const String reserveBookings = '/api/reserve/bookings';
  static const String reserveBookingCount = '/api/reserve/bookings/count';
  static String reserveDetail(int id) => '/api/reserve/$id';
  static String reserveSlots(int id) => '/api/reserve/$id/slots';
  static String reserveConsultOptions(int id) =>
      '/api/reserve/$id/consult-options';
  static String reserveFavorite(int id) => '/api/reserve/$id/favorite';
  static String reserveBookingDetail(int id) => '/api/reserve/bookings/$id';
  static String reserveBookingCancel(int id) =>
      '/api/reserve/bookings/$id/cancel';

  // 통합 검색
  static const String search = '/api/search';

  // 공통 카테고리 관련
  static const String getCategoryList = '/api/get-category/list';
}
