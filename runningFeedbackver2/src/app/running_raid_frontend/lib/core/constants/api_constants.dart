class ApiConstants {
  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://localhost:3000',
  );
  static const String socketUrl = String.fromEnvironment(
    'SOCKET_URL',
    defaultValue: baseUrl,
  );

  static const String health = '/health';

  static const String checkEmail = '/api/auth/check-email';
  static const String signup = '/api/auth/register';
  static const String login = '/api/auth/login';
  static const String mypageSummary = '/api/users/me';
  static const String attendance = '/api/users/attendance';
  static const String profileImage = '/api/users/profile-image';
  static const String runs = '/api/runs';
  static const String raids = '/api/raids';
  static const String createRaid = '/api/admin/raids';
}
