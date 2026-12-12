import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/network/dio_client.dart';
import '../models/mypage_summary.dart';

final mypageRepositoryProvider = Provider<MyPageRepository>((ref) {
  return MyPageRepository(ref.watch(dioProvider));
});

class MyPageRepository {
  final Dio _dio;
  MyPageRepository(this._dio);

  Future<MyPageSummary> fetchSummary(String fallbackNickname) async {
    final res = await _dio.get(ApiConstants.mypageSummary);
    final payload = res.data;
    if (payload is! Map) {
      throw const FormatException('마이페이지 응답 형식이 올바르지 않습니다.');
    }
    return MyPageSummary.fromJson(
      Map<String, dynamic>.from(payload),
      fallbackNickname: fallbackNickname,
    );
  }

  Future<void> checkInAttendance() async {
    try {
      await _dio.post(ApiConstants.attendance);
    } on DioException {
      await Future.delayed(const Duration(milliseconds: 200));
    }
  }

  Future<String?> uploadProfileImage(String filePath) async {
    try {
      final formData = FormData.fromMap({
        'image': await MultipartFile.fromFile(filePath),
      });
      final res = await _dio.post(ApiConstants.profileImage, data: formData);
      return res.data['profileImageUrl'] as String?;
    } on DioException {
      return filePath;
    }
  }
}
