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
      final response = await _dio.post(
        ApiConstants.checkEmail,
        data: {'email': email.trim()},
      );
      final data = response.data;
      if (data is Map && data['available'] is bool) {
        return data['available'] as bool;
      }
      throw AuthException('이메일 확인 응답을 해석할 수 없습니다.');
    } on DioException catch (e) {
      throw _toAuthException(e, '이메일 확인에 실패했습니다.');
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
          'email': email.trim(),
          'password': password,
          'nickname': nickname.trim(),
        },
      );
    } on DioException catch (e) {
      throw _toAuthException(e, '회원가입에 실패했습니다.');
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
      if (res.data is! Map<String, dynamic>) {
        throw AuthException('로그인 응답 형식이 올바르지 않습니다.');
      }
      return res.data as JsonMap;
    } on DioException catch (e) {
      throw _toAuthException(e, '로그인에 실패했습니다.');
    }
  }

  AuthException _toAuthException(DioException error, String fallback) {
    final data = error.response?.data;
    final message = data is Map
        ? (data['error'] ?? data['message'])?.toString()
        : null;
    final attempts = data is Map ? data['failedAttempts'] : null;
    final failCount = attempts is num ? attempts.toInt() : null;
    return AuthException(
      message ?? fallback,
      failCount: failCount,
      isLocked: error.response?.statusCode == 403,
    );
  }
}
