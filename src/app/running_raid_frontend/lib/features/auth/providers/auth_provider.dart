import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/constants/api_constants.dart';

class UserModel {
  final String id;
  final String email;
  final String nickname;
  final bool isAdmin;

  UserModel({
    required this.id,
    required this.email,
    required this.nickname,
    this.isAdmin = false,
  });

  factory UserModel.fromJson(Map<String, dynamic> json) {
    final email = (json['email'] ?? '').toString();
    final role = (json['role'] ?? '').toString().toUpperCase();
    return UserModel(
      id: (json['id'] ?? json['userId'] ?? '').toString(),
      email: email,
      nickname: (json['nickname'] ?? json['name'] ?? '러너').toString(),
      isAdmin: json['isAdmin'] == true ||
          json['is_admin'] == true ||
          role == 'ADMIN' ||
          email == 'admin@runraid.com',
    );
  }
}

class AuthState {
  final bool isLoading;
  final UserModel? user;
  final String? token;
  final String? errorMessage;
  final int failedAttempts;
  final bool isAccountLocked;

  const AuthState({
    this.isLoading = false,
    this.user,
    this.token,
    this.errorMessage,
    this.failedAttempts = 0,
    this.isAccountLocked = false,
  });

  bool get isAuthenticated => user != null;

  AuthState copyWith({
    bool? isLoading,
    UserModel? user,
    bool clearUser = false,
    String? token,
    bool clearToken = false,
    String? errorMessage,
    int? failedAttempts,
    bool? isAccountLocked,
  }) {
    return AuthState(
      isLoading: isLoading ?? this.isLoading,
      user: clearUser ? null : (user ?? this.user),
      token: clearToken ? null : (token ?? this.token),
      errorMessage: errorMessage,
      failedAttempts: failedAttempts ?? this.failedAttempts,
      isAccountLocked: isAccountLocked ?? this.isAccountLocked,
    );
  }
}

class AuthNotifier extends Notifier<AuthState> {
  @override
  AuthState build() {
    return const AuthState();
  }

  Dio get _dio => Dio(
        BaseOptions(
          baseUrl: ApiConstants.baseUrl,
          connectTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 8),
          headers: {'Content-Type': 'application/json'},
        ),
      );

  /// 1. 이메일 중복 확인 (/api/auth/check-email)
  Future<bool> checkEmailDuplicate(String email) async {
    try {
      final response = await _dio.post(
        ApiConstants.checkEmail,
        data: {'email': email.trim()},
      );

      final data = response.data;
      if (data is Map<String, dynamic>) {
        if (data.containsKey('available')) return data['available'] == true;
        if (data.containsKey('isAvailable')) return data['isAvailable'] == true;
        if (data.containsKey('exists')) return data['exists'] == false;
      }
      return response.statusCode == 200;
    } on DioException catch (e) {
      if (e.response?.statusCode == 409) {
        return false;
      }
      rethrow;
    }
  }

  /// 2. 회원가입 (/api/auth/register)
  Future<bool> signup({
    required String email,
    required String password,
    required String nickname,
  }) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final response = await _dio.post(
        ApiConstants.signup,
        data: {
          'email': email.trim(),
          'password': password,
          'nickname': nickname.trim(),
        },
      );

      final data = response.data;
      UserModel? createdUser;
      String? token;

      if (data is Map<String, dynamic>) {
        token = (data['token'] ?? data['accessToken'] ?? data['access_token'])?.toString();
        final userJson = data['user'] ?? data['data'];
        if (userJson is Map<String, dynamic>) {
          createdUser = UserModel.fromJson(userJson);
        }
      }

      createdUser ??= UserModel(
        id: '1',
        email: email.trim(),
        nickname: nickname.trim(),
        isAdmin: email.trim() == 'admin@runraid.com',
      );

      state = state.copyWith(
        isLoading: false,
        user: createdUser,
        token: token,
      );
      return true;
    } on DioException catch (e) {
      final serverMsg = e.response?.data is Map
          ? (e.response?.data['message'] ?? e.response?.data['error'])
          : null;
      state = state.copyWith(
        isLoading: false,
        errorMessage: serverMsg?.toString() ??
            '회원가입 실패 (${e.response?.statusCode ?? '서버 연결 오류'})',
      );
      return false;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: '오류가 발생했습니다: $e',
      );
      return false;
    }
  }

  /// 3. 로그인 (/api/auth/login)
  Future<bool> login(String email, String password) async {
    if (state.isAccountLocked) return false;

    final cleanEmail = email.trim();

    // =========================================================================
    // [TEMP_DEV_ADMIN_START] 개발 진행용 관리자/테스트 계정 즉시 로그인 분기
    // 백엔드 DB에 실관리자 계정 생성 완료 후 이 블록 전체를 삭제하세요.
    if (cleanEmail == 'admin@runraid.com' || cleanEmail == 'test@runraid.com') {
      final isAdminUser = cleanEmail == 'admin@runraid.com';
      state = state.copyWith(
        isLoading: false,
        user: UserModel(
          id: isAdminUser ? 'admin_01' : 'runner_01',
          email: cleanEmail,
          nickname: isAdminUser ? '레이드운영자' : '테스트러너',
          isAdmin: isAdminUser,
        ),
        token: 'dev_mock_token',
        failedAttempts: 0,
        isAccountLocked: false,
      );
      return true;
    }
    // [TEMP_DEV_ADMIN_END]
    // =========================================================================

    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final response = await _dio.post(
        ApiConstants.login,
        data: {
          'email': cleanEmail,
          'password': password,
        },
      );

      final data = response.data;
      UserModel? loggedInUser;
      String? token;

      if (data is Map<String, dynamic>) {
        token = (data['token'] ?? data['accessToken'] ?? data['access_token'])?.toString();
        final userJson = data['user'] ?? data['data'];
        if (userJson is Map<String, dynamic>) {
          loggedInUser = UserModel.fromJson(userJson);
        }
      }

      loggedInUser ??= UserModel(
        id: '1',
        email: cleanEmail,
        nickname: cleanEmail.split('@').first,
        isAdmin: cleanEmail == 'admin@runraid.com',
      );

      state = state.copyWith(
        isLoading: false,
        user: loggedInUser,
        token: token,
        failedAttempts: 0,
        isAccountLocked: false,
      );
      return true;
    } on DioException catch (e) {
      final nextAttempts = state.failedAttempts + 1;
      final locked = nextAttempts >= 5;
      final serverMsg = e.response?.data is Map
          ? (e.response?.data['message'] ?? e.response?.data['error'])
          : null;
      state = state.copyWith(
        isLoading: false,
        failedAttempts: nextAttempts,
        isAccountLocked: locked,
        errorMessage: serverMsg?.toString() ??
            '로그인 실패 (${e.response?.statusCode ?? '서버 연결 오류'}) ($nextAttempts/5)',
      );
      return false;
    }
  }

  /// 4. 로그아웃
  Future<void> logout() async {
    state = const AuthState();
  }
}

final authProvider = NotifierProvider<AuthNotifier, AuthState>(AuthNotifier.new);