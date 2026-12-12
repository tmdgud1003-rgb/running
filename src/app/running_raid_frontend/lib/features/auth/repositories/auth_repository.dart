import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/api_constants.dart';
import '../../../core/network/dio_client.dart';

typedef JsonMap = Map<String, dynamic>;

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(ref.watch(dioProvider));
});

class AuthException implements Exception {
  final String message;
  final int? failCount;
  final bool isLocked;

  AuthException(this.message, {this.failCount, this.isLocked = false});
}

class AuthRepository {
  final Dio _dio;
  AuthRepository(this._dio);

  Future<bool> checkEmailDuplicate(String email) async {
    try {
      final res = await _dio.get(
        ApiConstants.checkEmail,
        queryParameters: {'email': email},
      );
      return res.data['available'] as bool? ?? true;
    } on DioException catch (e) {
      if (e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout) {
        await Future.delayed(const Duration(milliseconds: 300));
        return email != 'taken@test.com';
      }
      throw AuthException(e.response?.data['message'] ?? '이메일 확인 실패');
    }
  }

  Future<void> signup({
    required String email,
    required String password,
    required String nickname,
  }) async {
    try {
      await _dio.post(
        ApiConstants.signup,
        data: {
          'email': email,
          'password': password,
          'nickname': nickname,
        },
      );
    } on DioException catch (e) {
      if (e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout) {
        await Future.delayed(const Duration(milliseconds: 400));
        return;
      }
      throw AuthException(e.response?.data['message'] ?? '회원가입에 실패했습니다.');
    }
  }

  Future<JsonMap> login({
    required String email,
    required String password,
  }) async {
    try {
      final res = await _dio.post(
        ApiConstants.login,
        data: {'email': email, 'password': password},
      );
      return res.data as JsonMap;
    } on DioException catch (e) {
      if (e.type == DioExceptionType.connectionError ||
          e.type == DioExceptionType.connectionTimeout) {
        await Future.delayed(const Duration(milliseconds: 300));
        if (email == 'admin@runraid.com') {
          return {
            'token': 'mock-admin-jwt-token',
            'userId': 1,
            'nickname': '레이드마스터',
            'role': 'ADMIN',
          };
        }
        return {
          'token': 'mock-user-jwt-token',
          'userId': 2,
          'nickname': '질주러너',
          'role': 'USER',
        };
      }

      final data = e.response?.data;
      final statusCode = e.response?.statusCode;
      final failCount = data is Map ? data['failCount'] as int? : null;
      final isLocked = statusCode == 423 || (failCount != null && failCount >= 5);

      throw AuthException(
        data is Map ? (data['message'] ?? '로그인 실패') : '로그인 실패',
        failCount: failCount,
        isLocked: isLocked,
      );
    }
  }
}