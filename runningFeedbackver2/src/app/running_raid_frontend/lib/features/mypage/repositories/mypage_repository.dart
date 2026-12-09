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

  Future<MyPageSummary> fetchSummary() async {
    final response = await _dio.get(ApiConstants.mypageSummary);
    if (response.data is! Map<String, dynamic>) {
      throw const FormatException('My-page response must be an object.');
    }
    return MyPageSummary.fromJson(response.data as Map<String, dynamic>);
  }

  Future<void> checkInAttendance() async {
    await _dio.post(ApiConstants.attendance);
  }
}
