import 'dart:convert';

import '../models/review/review_model.dart';
import '../models/review/main_home_review_model.dart';
import '../../core/logging/failure_log.dart';
import '../../core/network/api_client.dart';
import '../../core/network/api_endpoints.dart';
import 'auth_service.dart';
import 'point_service.dart';

// 리뷰 서비스 내부 디버그 콘솔 출력 비활성화

List<ReviewModel> _reviewsFromCheck(dynamic raw) {
  if (raw is! List) return const [];
  final out = <ReviewModel>[];
  for (final item in raw) {
    if (item is Map) {
      out.add(ReviewModel.fromJson(Map<String, dynamic>.from(item)));
    }
  }
  return out;
}

/// 리뷰 서비스
class ReviewService {
  static const Duration _bestCacheTtl = Duration(minutes: 1);
  static final Map<String, Map<String, dynamic>> _bestCache = {};
  static final Map<String, DateTime> _bestCacheAt = {};
  static final Map<String, Future<Map<String, dynamic>>> _bestInFlight = {};

  static const Duration _memberListCacheTtl = Duration(minutes: 2);
  static final Map<String, Map<String, dynamic>> _memberListCache = {};
  static final Map<String, DateTime> _memberListCacheAt = {};
  static final Map<String, Future<Map<String, dynamic>>> _memberListInFlight =
      {};

  static void _invalidateMemberListCache([String? mbId]) {
    final id = mbId?.trim();
    if (id == null || id.isEmpty) {
      _memberListCache.clear();
      _memberListCacheAt.clear();
      return;
    }
    final prefix = '$id:';
    final keys =
        _memberListCache.keys.where((k) => k.startsWith(prefix)).toList();
    for (final key in keys) {
      _memberListCache.remove(key);
      _memberListCacheAt.remove(key);
    }
  }

  static const int maxReviewImages = 3;

  static String _shortReviewError(String raw, String fallback) {
    final text = raw.trim();
    if (text.isEmpty) return fallback;
    const marker = '오류가 발생했습니다';
    final index = text.indexOf(marker);
    if (index < 0) return text;
    final head = text.substring(0, index + marker.length);
    return head.endsWith('.') ? head : '$head.';
  }

  static Future<void> _logReviewFailure({
    required String code,
    required String mbId,
    required String reason,
    Map<String, Object?>? detail,
  }) {
    return FailureLog.record(
      code: code,
      mbId: mbId,
      reason: reason,
      detail: detail,
    );
  }

  /// 리뷰 첨부 사진 업로드 (웹·모바일 공통)
  static Future<String?> uploadReviewImage(dynamic imageFile) async {
    final mbId = AuthService.currentUser?.id ?? '';
    Future<String?> fail(String reason) async {
      await _logReviewFailure(
        code: 'review.image',
        mbId: mbId,
        reason: reason,
      );
      return null;
    }

    try {
      final response = await ApiClient.uploadFile(
        ApiEndpoints.reviewUploadImage,
        imageFile,
      );
      if (response.statusCode == 413) {
        return fail('사진 업로드에 실패했습니다. (413)');
      }
      if (response.statusCode != 200) {
        return fail('사진 업로드에 실패했습니다. (${response.statusCode})');
      }
      final data = json.decode(response.body) as Map<String, dynamic>;
      if (data['success'] != true || data['url'] == null) {
        return fail(data['message']?.toString() ?? '사진 업로드에 실패했습니다.');
      }
      final relativeUrl = data['url'].toString().trim();
      if (relativeUrl.isEmpty) return fail('사진 업로드에 실패했습니다.');
      if (relativeUrl.startsWith('http')) return relativeUrl;
      return relativeUrl.startsWith('/') ? relativeUrl : '/$relativeUrl';
    } catch (e) {
      return fail(e.toString());
    }
  }

  /// 리뷰 작성
  ///
  /// [reviewData] 리뷰 데이터
  static Future<Map<String, dynamic>> createReview(
      ReviewModel reviewData) async {
    try {
      final response = await ApiClient.post(
        '/api/user/reviews',
        reviewData.toJson(),
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        ReviewModel? review;
        try {
          if (data['review'] != null) {
            review = ReviewModel.fromJson(
              Map<String, dynamic>.from(data['review'] as Map),
            );
          }
        } catch (_) {
          review = null;
        }

        _invalidateMemberListCache(reviewData.mbId);
        final success = data['success'] ?? true;
        final rawMessage = (data['message'] ?? '리뷰가 성공적으로 작성되었습니다.').toString();
        final message = success == true
            ? rawMessage
            : _shortReviewError(rawMessage, '리뷰 작성 중 오류가 발생했습니다.');
        if (success == true) {
          PointService.invalidate(reviewData.mbId);
        } else {
          await _logReviewFailure(
            code: 'review.create',
            mbId: reviewData.mbId,
            reason: rawMessage,
            detail: {'itId': reviewData.itId},
          );
        }
        return {
          'success': success,
          'message': message,
          'review': review,
        };
      } else {
        final errorData = json.decode(response.body);
        final rawMessage =
            (errorData['message'] ?? '리뷰 작성에 실패했습니다.').toString();
        await _logReviewFailure(
          code: 'review.create',
          mbId: reviewData.mbId,
          reason: rawMessage,
          detail: {'itId': reviewData.itId, 'status': response.statusCode},
        );
        return {
          'success': false,
          'message': _shortReviewError(rawMessage, '리뷰 작성 중 오류가 발생했습니다.'),
        };
      }
    } catch (e) {
      await _logReviewFailure(
        code: 'review.create',
        mbId: reviewData.mbId,
        reason: e.toString(),
        detail: {'itId': reviewData.itId},
      );
      return {
        'success': false,
        'message': '리뷰 작성 중 오류가 발생했습니다.',
      };
    }
  }

  /// 메인 홈 베스트 리뷰 (`bomiora_main_review`, 승인만)
  static Future<Map<String, dynamic>> getMainHomeReviews({int size = 8}) async {
    try {
      final response = await ApiClient.get(
        '${ApiEndpoints.mainHomeReviews}?size=$size',
      );
      if (response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        if (data['success'] != true) {
          return {
            'success': false,
            'message': data['message']?.toString() ?? '메인 리뷰를 불러올 수 없습니다.',
            'reviews': <MainHomeReviewModel>[],
          };
        }
        final raw = data['reviews'];
        final list = <MainHomeReviewModel>[];
        if (raw is List) {
          for (final e in raw) {
            if (e is Map) {
              list.add(
                  MainHomeReviewModel.fromJson(Map<String, dynamic>.from(e)));
            }
          }
        }
        return {'success': true, 'reviews': list};
      }
      return {
        'success': false,
        'message': '메인 리뷰를 불러올 수 없습니다. (HTTP ${response.statusCode})',
        'statusCode': response.statusCode,
        'reviews': <MainHomeReviewModel>[],
      };
    } catch (e) {
      return {
        'success': false,
        'message': '메인 리뷰 조회 중 오류: $e',
        'reviews': <MainHomeReviewModel>[],
      };
    }
  }

  /// 베스트 리뷰 목록 페이지 (`GET /api/user/reviews/main/best`)
  ///
  /// [page] 0부터. [locateOnly]면 `page` 없이 [mrNo]만 보내 그 리뷰의 페이지 번호를 받는다.
  /// [forceRefresh]면 1분 저장을 쓰지 않고 서버에 다시 요청한다.
  static Future<Map<String, dynamic>> getMainHomeReviewsBest({
    int page = 0,
    int size = 5,
    int? mrNo,
    bool locateOnly = false,
    bool forceRefresh = false,
  }) async {
    final key =
        locateOnly ? 'locate|$size|${mrNo ?? 0}' : '$page|$size|${mrNo ?? 0}';
    if (!forceRefresh) {
      final cachedAt = _bestCacheAt[key];
      if (cachedAt != null &&
          DateTime.now().difference(cachedAt) < _bestCacheTtl) {
        return Map<String, dynamic>.from(_bestCache[key]!);
      }
    }
    final pending = _bestInFlight[key];
    if (pending != null) return pending;

    final request = _fetchMainHomeReviewsBest(
      page: page,
      size: size,
      mrNo: mrNo,
      locateOnly: locateOnly,
    );
    _bestInFlight[key] = request;
    try {
      final result = await request;
      if (result['success'] == true) {
        _bestCache[key] = Map<String, dynamic>.from(result);
        _bestCacheAt[key] = DateTime.now();
      }
      return result;
    } finally {
      _bestInFlight.remove(key);
    }
  }

  static Future<Map<String, dynamic>> _fetchMainHomeReviewsBest({
    required int page,
    required int size,
    int? mrNo,
    bool locateOnly = false,
  }) async {
    try {
      final query = locateOnly
          ? 'size=$size${mrNo != null && mrNo > 0 ? '&mrNo=$mrNo' : ''}'
          : 'page=$page&size=$size${mrNo != null && mrNo > 0 ? '&mrNo=$mrNo' : ''}';
      final response = await ApiClient.get(
        '${ApiEndpoints.mainHomeReviewsBest}?$query',
      );
      if (response.statusCode == 200) {
        final data = json.decode(response.body) as Map<String, dynamic>;
        if (data['success'] != true) {
          return {
            'success': false,
            'message': data['message']?.toString() ?? '베스트 리뷰를 불러올 수 없습니다.',
            'reviews': <MainHomeReviewModel>[],
            'currentPage': 0,
            'totalPages': 0,
            'totalElements': 0,
            'hasNext': false,
            'focusPage': null,
            'stats': const MainReviewStats(),
          };
        }
        final raw = data['reviews'];
        final list = <MainHomeReviewModel>[];
        if (raw is List) {
          for (final e in raw) {
            if (e is Map) {
              list.add(
                MainHomeReviewModel.fromJson(Map<String, dynamic>.from(e)),
              );
            }
          }
        }
        final statsRaw = data['stats'];
        return {
          'success': true,
          'reviews': list,
          'currentPage': _parseInt(data['currentPage'], page),
          'totalPages': _parseInt(data['totalPages'], 0),
          'totalElements': _parseInt(data['totalElements'], 0),
          'hasNext': data['hasNext'] == true,
          'focusPage': data['focusPage'] == null
              ? null
              : _parseInt(data['focusPage'], page),
          'stats': MainReviewStats.fromJson(
            statsRaw is Map ? Map<String, dynamic>.from(statsRaw) : null,
          ),
        };
      }
      return {
        'success': false,
        'message': '베스트 리뷰를 불러올 수 없습니다.',
        'reviews': <MainHomeReviewModel>[],
        'currentPage': 0,
        'totalPages': 0,
        'totalElements': 0,
        'hasNext': false,
        'focusPage': null,
        'stats': const MainReviewStats(),
      };
    } catch (e) {
      return {
        'success': false,
        'message': '베스트 리뷰 조회 중 오류: $e',
        'reviews': <MainHomeReviewModel>[],
        'currentPage': 0,
        'totalPages': 0,
        'totalElements': 0,
        'hasNext': false,
        'focusPage': null,
        'stats': const MainReviewStats(),
      };
    }
  }

  /// 전체 승인 리뷰 목록 (`GET /api/user/reviews`)
  ///
  /// [rvkind] `'general'` | `'supporter'` | null(전체)
  /// [page] 0부터
  static Future<Map<String, dynamic>> getAllReviews({
    String? rvkind,
    int page = 0,
    int size = 6,
  }) async {
    try {
      var query = 'page=$page&size=$size';
      if (rvkind != null && rvkind.isNotEmpty) {
        query = '$query&rvkind=$rvkind';
      }
      final response = await ApiClient.get('/api/user/reviews?$query');

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        List<ReviewModel> reviews = [];
        if (data['reviews'] != null) {
          reviews = (data['reviews'] as List)
              .map((review) => ReviewModel.fromJson(review))
              .toList();
        }
        return {
          'success': true,
          'reviews': reviews,
          'currentPage': _parseInt(data['currentPage'], page),
          'totalPages': _parseInt(data['totalPages'], 0),
          'totalElements': _parseInt(data['totalElements'], 0),
          'hasNext': data['hasNext'] == true,
        };
      }
      final errorData = json.decode(response.body);
      return {
        'success': false,
        'message': errorData['message'] ?? '리뷰 목록을 불러올 수 없습니다.',
        'reviews': <ReviewModel>[],
        'currentPage': 0,
        'totalPages': 0,
        'totalElements': 0,
        'hasNext': false,
      };
    } catch (e) {
      return {
        'success': false,
        'message': '리뷰 목록 조회 중 오류가 발생했습니다: $e',
        'reviews': <ReviewModel>[],
        'currentPage': 0,
        'totalPages': 0,
        'totalElements': 0,
        'hasNext': false,
      };
    }
  }

  static int _parseInt(dynamic v, [int fallback = 0]) {
    if (v == null) return fallback;
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v.toString()) ?? fallback;
  }

  /// 특정 상품의 리뷰 목록 조회
  ///
  /// [itId] 상품 ID
  /// [rvkind] 리뷰 종류 ('general', 'supporter', null=전체)
  /// [page] 페이지 번호 (0부터 시작)
  /// [size] 페이지 크기 ([fetchAll]이 true면 무시)
  /// [fetchAll] true면 Node API `all=1` — 승인 리뷰를 한 번에 최대한 로드 (서버 상한 내)
  static Future<Map<String, dynamic>> getProductReviews({
    required String itId,
    String? rvkind,
    int page = 0,
    int size = 20,
    bool fetchAll = false,
  }) async {
    try {
      // 쿼리 파라미터 구성 (rvkind만 사용)
      final String queryString;
      if (fetchAll) {
        // all=1: 최신 Node API. 구버전은 all 무시될 수 있어 size도 크게 넣음.
        queryString = 'page=0&all=1&size=100000';
      } else {
        queryString = 'page=$page&size=$size';
      }
      final String withRvkind = (rvkind != null && rvkind.isNotEmpty)
          ? '$queryString&rvkind=$rvkind'
          : queryString;
      final user = AuthService.currentUser ?? await AuthService.getUser();
      final mbId = user?.id.trim() ?? '';
      final withMember = mbId.isEmpty
          ? withRvkind
          : '$withRvkind&mbId=${Uri.encodeQueryComponent(mbId)}';

      final response = await ApiClient.get(
        '/api/user/reviews/product/$itId?$withMember',
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data is Map && data['success'] == false) {
          return {
            'success': false,
            'message':
                (data['message'] ?? data['error'] ?? '리뷰 목록을 불러올 수 없습니다.')
                    .toString(),
            'reviews': <ReviewModel>[],
          };
        }

        // 리뷰 목록 파싱
        List<ReviewModel> reviews = [];
        if (data['reviews'] != null) {
          reviews = (data['reviews'] as List)
              .map((review) => ReviewModel.fromJson(review))
              .toList();
        }

        return {
          'success': true,
          'reviews': reviews,
          'currentPage': data['currentPage'] ?? 0,
          'totalPages': data['totalPages'] ?? 0,
          'totalElements': data['totalElements'] ?? 0,
          'hasNext': data['hasNext'] ?? false,
        };
      } else {
        final errorData = json.decode(response.body);
        return {
          'success': false,
          'message': errorData['message'] ?? '리뷰 목록을 불러올 수 없습니다.',
          'reviews': <ReviewModel>[],
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': '리뷰 목록 조회 중 오류가 발생했습니다: $e',
        'reviews': <ReviewModel>[],
      };
    }
  }

  /// 특정 회원의 리뷰 목록 조회
  ///
  /// [mbId] 회원 ID
  /// [page] 페이지 번호 (0부터 시작)
  /// [size] 페이지 크기
  static Future<Map<String, dynamic>> getMemberReviews({
    required String mbId,
    int page = 0,
    int size = 20,
    String? itName,
    bool forceRefresh = false,
  }) async {
    final name = itName?.trim() ?? '';
    final cacheKey = '${mbId.trim()}:$page:$size:$name';
    final cachedAt = _memberListCacheAt[cacheKey];
    if (!forceRefresh &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < _memberListCacheTtl) {
      return Map<String, dynamic>.from(_memberListCache[cacheKey]!);
    }
    if (!forceRefresh) {
      final pending = _memberListInFlight[cacheKey];
      if (pending != null) return pending;
    }

    final request =
        _fetchMemberReviews(mbId: mbId, page: page, size: size, itName: name);
    _memberListInFlight[cacheKey] = request;
    try {
      final result = await request;
      if (result['success'] == true) {
        _memberListCache[cacheKey] = Map<String, dynamic>.from(result);
        _memberListCacheAt[cacheKey] = DateTime.now();
      }
      return result;
    } finally {
      if (identical(_memberListInFlight[cacheKey], request)) {
        _memberListInFlight.remove(cacheKey);
      }
    }
  }

  static Future<Map<String, dynamic>> _fetchMemberReviews({
    required String mbId,
    required int page,
    required int size,
    String itName = '',
  }) async {
    try {
      final params = <String>['page=$page', 'size=$size'];
      final name = itName.trim();
      if (name.isNotEmpty) {
        params.add('itName=${Uri.encodeQueryComponent(name)}');
      }
      final queryString = params.join('&');

      final response = await ApiClient.get(
        '/api/user/reviews/member/$mbId?$queryString',
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data is! Map || data['success'] == false) {
          return {
            'success': false,
            'message': data is Map
                ? (data['message'] ?? '리뷰 목록을 불러올 수 없습니다.')
                : '리뷰 목록을 불러올 수 없습니다.',
            'reviews': <ReviewModel>[],
          };
        }

        List<ReviewModel> reviews = [];
        if (data['reviews'] != null) {
          reviews = (data['reviews'] as List)
              .map((review) => ReviewModel.fromJson(review))
              .toList();
        }

        return {
          'success': true,
          'reviews': reviews,
          'currentPage': data['currentPage'] ?? 0,
          'totalPages': data['totalPages'] ?? 0,
          'totalElements': _parseInt(data['totalElements']),
          'hasNext': data['hasNext'] ?? false,
        };
      } else {
        final errorData = json.decode(response.body);
        return {
          'success': false,
          'message': errorData['message'] ?? '리뷰 목록을 불러올 수 없습니다.',
          'reviews': <ReviewModel>[],
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': '리뷰 목록 조회 중 오류가 발생했습니다: $e',
        'reviews': <ReviewModel>[],
      };
    }
  }

  /// 상품 리뷰 통계 조회
  ///
  /// [itId] 상품 ID
  static Future<Map<String, dynamic>> getProductReviewStats({
    required String itId,
  }) async {
    try {
      final response = await ApiClient.get(
        '/api/user/reviews/product/$itId/stats',
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);

        return {
          'success': true,
          'stats': data['stats'] != null
              ? ReviewStatsModel.fromJson(data['stats'])
              : null,
        };
      } else {
        final errorData = json.decode(response.body);
        return {
          'success': false,
          'message': errorData['message'] ?? '리뷰 통계를 불러올 수 없습니다.',
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': '리뷰 통계 조회 중 오류가 발생했습니다: $e',
      };
    }
  }

  /// 리뷰 상세 조회
  ///
  /// [isId] 리뷰 ID
  static Future<Map<String, dynamic>> getReviewById(int isId) async {
    try {
      final response = await ApiClient.get(
        '/api/user/reviews/$isId',
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);

        return {
          'success': true,
          'review': data['review'] != null
              ? ReviewModel.fromJson(data['review'])
              : null,
        };
      } else {
        final errorData = json.decode(response.body);
        return {
          'success': false,
          'message': errorData['message'] ?? '리뷰를 불러올 수 없습니다.',
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': '리뷰 조회 중 오류가 발생했습니다: $e',
      };
    }
  }

  /// 리뷰 수정
  ///
  /// [isId] 리뷰 ID
  /// [reviewData] 수정할 리뷰 데이터
  static Future<Map<String, dynamic>> updateReview(
      int isId, ReviewModel reviewData) async {
    try {
      final response = await ApiClient.put(
        '/api/user/reviews/$isId',
        reviewData.toJson(),
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        ReviewModel? saved;
        if (data['review'] != null) {
          saved = ReviewModel.fromJson(data['review']);
        }
        _invalidateMemberListCache(reviewData.mbId);
        final success = data['success'] ?? true;
        final rawMessage = (data['message'] ?? '리뷰가 성공적으로 수정되었습니다.').toString();
        final message = success == true
            ? rawMessage
            : _shortReviewError(rawMessage, '리뷰 수정 중 오류가 발생했습니다.');
        if (success != true) {
          await _logReviewFailure(
            code: 'review.update',
            mbId: reviewData.mbId,
            reason: rawMessage,
            detail: {'isId': isId, 'itId': reviewData.itId},
          );
        }
        return {
          'success': success,
          'message': message,
          'review': saved,
        };
      } else {
        final errorData = json.decode(response.body);
        final rawMessage =
            (errorData['message'] ?? '리뷰 수정에 실패했습니다.').toString();
        await _logReviewFailure(
          code: 'review.update',
          mbId: reviewData.mbId,
          reason: rawMessage,
          detail: {'isId': isId, 'status': response.statusCode},
        );
        return {
          'success': false,
          'message': _shortReviewError(rawMessage, '리뷰 수정 중 오류가 발생했습니다.'),
        };
      }
    } catch (e) {
      await _logReviewFailure(
        code: 'review.update',
        mbId: reviewData.mbId,
        reason: e.toString(),
        detail: {'isId': isId},
      );
      return {
        'success': false,
        'message': '리뷰 수정 중 오류가 발생했습니다.',
      };
    }
  }

  /// 리뷰 삭제
  ///
  /// [isId] 리뷰 ID
  /// [mbId] 회원 ID (권한 확인용)
  static Future<Map<String, dynamic>> deleteReview(
    int isId,
    String mbId, {
    String? itId,
  }) async {
    try {
      final itQ = (itId != null && itId.trim().isNotEmpty)
          ? '&itId=${Uri.encodeQueryComponent(itId.trim())}'
          : '';
      final response = await ApiClient.delete(
        '/api/user/reviews/$isId?mbId=$mbId$itQ',
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        _invalidateMemberListCache(mbId);
        final success = data['success'] ?? true;
        final message = data['message'] ?? '리뷰가 성공적으로 삭제되었습니다.';
        if (success != true) {
          await _logReviewFailure(
            code: 'review.delete',
            mbId: mbId,
            reason: message.toString(),
            detail: {'isId': isId, 'itId': itId},
          );
        }
        return {
          'success': success,
          'message': message,
        };
      } else {
        final errorData = json.decode(response.body);
        final message = errorData['message'] ?? '리뷰 삭제에 실패했습니다.';
        await _logReviewFailure(
          code: 'review.delete',
          mbId: mbId,
          reason: message.toString(),
          detail: {'isId': isId, 'status': response.statusCode},
        );
        return {
          'success': false,
          'message': message,
        };
      }
    } catch (e) {
      await _logReviewFailure(
        code: 'review.delete',
        mbId: mbId,
        reason: e.toString(),
        detail: {'isId': isId},
      );
      return {
        'success': false,
        'message': '리뷰 삭제 중 오류가 발생했습니다: $e',
      };
    }
  }

  /// 이 주문에 이미 작성된 리뷰 본문. 배지에서 기존 리뷰를 보여줄 때 사용한다.
  static List<ReviewModel> reviewsOf(Map<String, dynamic> check) {
    final raw = check['reviews'];
    if (raw is List<ReviewModel>) return raw;
    return _reviewsFromCheck(raw);
  }

  static Future<List<ReviewModel>> reviewsForOrder({
    required String mbId,
    required String odId,
  }) async {
    final id = odId.trim();
    if (mbId.trim().isEmpty || id.isEmpty) return const [];
    final result = await getMemberReviews(
      mbId: mbId,
      page: 0,
      size: 200,
      forceRefresh: true,
    );
    final raw = result['reviews'];
    if (raw is! List) return const [];
    return raw.whereType<ReviewModel>().where((review) {
      return (review.odId ?? '').trim() == id;
    }).toList();
  }

  /// 주문에 대한 리뷰 작성 여부 확인 (+ 작성 완료 itId 목록)
  ///
  /// [mbId] 회원 ID
  /// [odId] 주문 ID (String - 큰 숫자 정밀도 손실 방지)
  static Future<Map<String, dynamic>> checkReviewExists({
    required String mbId,
    required String odId,
  }) async {
    try {
      final queryString = 'mbId=$mbId&odId=$odId';

      final response = await ApiClient.get(
        '/api/user/reviews/check?$queryString',
      );

      if (response.statusCode == 200) {
        final data = json.decode(response.body);
        final rawIds = data['reviewedItIds'];
        final reviewedItIds = <String>[];
        if (rawIds is List) {
          for (final id in rawIds) {
            final s = id?.toString().trim() ?? '';
            if (s.isNotEmpty) reviewedItIds.add(s);
          }
        }

        return {
          'success': true,
          'exists': data['exists'] ?? reviewedItIds.isNotEmpty,
          'reviewedItIds': reviewedItIds,
          'reviews': _reviewsFromCheck(data['reviews']),
        };
      } else {
        final errorData = json.decode(response.body);
        return {
          'success': false,
          'message': errorData['message'] ?? '확인에 실패했습니다.',
          'exists': false,
          'reviewedItIds': <String>[],
        };
      }
    } catch (e) {
      return {
        'success': false,
        'message': '확인 중 오류가 발생했습니다: $e',
        'exists': false,
        'reviewedItIds': <String>[],
      };
    }
  }

  /// 여러 주문의 리뷰 작성 완료 itId 맵 `{ odId: [itId, ...] }`
  static Future<Map<String, List<String>>> getReviewedItIdsByOrders({
    required String mbId,
    required List<String> odIds,
  }) async {
    final unique =
        odIds.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet().toList();
    if (unique.isEmpty) return {};
    try {
      final qs =
          'mbId=${Uri.encodeQueryComponent(mbId)}&odIds=${Uri.encodeQueryComponent(unique.join(','))}';
      final response =
          await ApiClient.get('/api/user/reviews/reviewed-by-orders?$qs');
      if (response.statusCode != 200) return {};
      final data = json.decode(response.body) as Map<String, dynamic>;
      if (data['success'] != true) return {};
      final byOrder = data['byOrder'];
      if (byOrder is! Map) return {};
      final out = <String, List<String>>{};
      byOrder.forEach((key, value) {
        final odId = key.toString();
        final list = <String>[];
        if (value is List) {
          for (final id in value) {
            final s = id?.toString().trim() ?? '';
            if (s.isNotEmpty) list.add(s);
          }
        }
        out[odId] = list;
      });
      return out;
    } catch (_) {
      return {};
    }
  }
}
