import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/secure_storage.dart';
import '../repositories/auth_repository.dart';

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
      nickname: (json['nickname'] ?? json['name'] ?? email.split('@').first)
          .toString(),
      isAdmin:
          json['isAdmin'] == true ||
          json['is_admin'] == true ||
          role == 'ADMIN',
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

  AuthRepository get _repository => ref.read(authRepositoryProvider);
  SecureStorageService get _storage => ref.read(secureStorageProvider);

  Future<void> restoreSession() async {
    final session = await _storage.getAuthSession();
    final token = session['token'];
    final userId = session['userId'];
    final email = session['email'];
    final nickname = session['nickname'];
    final role = session['role'];

    if ([
      token,
      userId,
      email,
      nickname,
      role,
    ].any((value) => value == null || value.isEmpty)) {
      await _storage.clearAll();
      state = const AuthState();
      return;
    }

    state = AuthState(
      token: token,
      user: UserModel(
        id: userId!,
        email: email!,
        nickname: nickname!,
        isAdmin: role!.toUpperCase() == 'ADMIN',
      ),
    );
  }

  Future<bool> checkEmailDuplicate(String email) async {
    try {
      return await _repository.checkEmailDuplicate(email);
    } on AuthException catch (error) {
      state = state.copyWith(errorMessage: error.message);
      rethrow;
    }
  }

  Future<bool> signup({
    required String email,
    required String password,
    required String nickname,
  }) async {
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      await _repository.signup(
        email: email,
        password: password,
        nickname: nickname,
      );
      state = const AuthState();
      return true;
    } on AuthException catch (error) {
      state = state.copyWith(isLoading: false, errorMessage: error.message);
      return false;
    }
  }

  Future<bool> login(String email, String password) async {
    if (state.isAccountLocked) return false;

    final cleanEmail = email.trim();
    state = state.copyWith(isLoading: true, errorMessage: null);
    try {
      final response = await _repository.login(
        email: cleanEmail,
        password: password,
      );
      final token = response['token'];
      final userJson = response['user'];
      if (token is! String ||
          token.isEmpty ||
          userJson is! Map<String, dynamic>) {
        throw AuthException('로그인 응답에 토큰 또는 사용자 정보가 없습니다.');
      }

      final loggedInUser = UserModel.fromJson(userJson);
      if (loggedInUser.id.isEmpty || loggedInUser.email.isEmpty) {
        throw AuthException('로그인 응답의 사용자 정보가 올바르지 않습니다.');
      }
      await _storage.saveAuthSession(
        token: token,
        userId: loggedInUser.id,
        email: loggedInUser.email,
        nickname: loggedInUser.nickname,
        role: loggedInUser.isAdmin ? 'ADMIN' : 'USER',
      );

      state = state.copyWith(
        isLoading: false,
        user: loggedInUser,
        token: token,
        failedAttempts: 0,
        isAccountLocked: false,
      );
      return true;
    } on AuthException catch (error) {
      state = state.copyWith(
        isLoading: false,
        failedAttempts: error.failCount ?? state.failedAttempts,
        isAccountLocked: error.isLocked,
        errorMessage: error.message,
      );
      return false;
    }
  }

  Future<void> logout() async {
    await _storage.clearAll();
    state = const AuthState();
  }
}

final authProvider = NotifierProvider<AuthNotifier, AuthState>(
  AuthNotifier.new,
);
