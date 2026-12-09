class RunRecordItem {
  final int runId;
  final String date;
  final double distanceKm;
  final String avgPace;
  final int durationSeconds;
  final String mode;

  const RunRecordItem({
    required this.runId,
    required this.date,
    required this.distanceKm,
    required this.avgPace,
    required this.durationSeconds,
    required this.mode,
  });

  factory RunRecordItem.fromJson(Map<String, dynamic> json) {
    final id = json['id'] ?? json['runId'];
    final distance = json['distance_km'] ?? json['distanceKm'];
    final duration = json['duration_sec'] ?? json['durationSeconds'];
    final pace = json['avg_pace'] ?? json['avgPace'];
    final createdAt = json['created_at'] ?? json['date'];
    final runMode = (json['run_mode'] ?? json['mode'] ?? 'FREE').toString();

    return RunRecordItem(
      runId: _parseInt(id),
      date: _parseDate(createdAt),
      distanceKm: _parseDouble(distance),
      avgPace: _formatPace(pace),
      durationSeconds: _parseInt(duration),
      mode: runMode == 'TIER_TEST' || runMode == 'TIER' ? 'TIER' : 'FREE',
    );
  }
}

class MyPageSummary {
  final String nickname;
  final String? profileImageUrl;
  final double soloDistanceKm;
  final double raidDistanceKm;
  final int attendanceStreak;
  final bool isCheckedInToday;
  final int totalRaidCount;
  final String tier;
  final String avgPace;
  final List<RunRecordItem> recentRuns;

  const MyPageSummary({
    required this.nickname,
    this.profileImageUrl,
    required this.soloDistanceKm,
    required this.raidDistanceKm,
    required this.attendanceStreak,
    required this.isCheckedInToday,
    required this.totalRaidCount,
    required this.tier,
    required this.avgPace,
    required this.recentRuns,
  });

  double get totalDistanceKm => soloDistanceKm + raidDistanceKm;

  MyPageSummary copyWith({
    String? profileImageUrl,
    int? attendanceStreak,
    bool? isCheckedInToday,
  }) {
    return MyPageSummary(
      nickname: nickname,
      profileImageUrl: profileImageUrl ?? this.profileImageUrl,
      soloDistanceKm: soloDistanceKm,
      raidDistanceKm: raidDistanceKm,
      attendanceStreak: attendanceStreak ?? this.attendanceStreak,
      isCheckedInToday: isCheckedInToday ?? this.isCheckedInToday,
      totalRaidCount: totalRaidCount,
      tier: tier,
      avgPace: avgPace,
      recentRuns: recentRuns,
    );
  }

  factory MyPageSummary.fromJson(Map<String, dynamic> json) {
    final user = _asMap(json['user'], 'user');
    final stats = _asMap(json['stats'], 'stats');
    final runLogs = json['runLogs'];
    if (runLogs is! List) {
      throw const FormatException('runLogs must be a list.');
    }

    final runs = runLogs
        .map((run) => RunRecordItem.fromJson(_asMap(run, 'runLog')))
        .toList();
    final lastAttendedDate = stats['lastAttendedDate']?.toString();

    return MyPageSummary(
      nickname: user['nickname']?.toString() ?? '러너',
      profileImageUrl: user['profileImageUrl'] as String?,
      soloDistanceKm: _parseDouble(stats['personalDistanceKm']),
      raidDistanceKm: _parseDouble(stats['raidDistanceKm']),
      attendanceStreak: _parseInt(stats['streakDays']),
      isCheckedInToday: _isTodayInKorea(lastAttendedDate),
      totalRaidCount: _parseInt(stats['raidParticipationCount']),
      tier: user['tier']?.toString() ?? 'IRON',
      avgPace: runs.isEmpty ? "--'--\"" : runs.first.avgPace,
      recentRuns: runs,
    );
  }
}

Map<String, dynamic> _asMap(dynamic value, String field) {
  if (value is Map<String, dynamic>) return value;
  throw FormatException('$field must be an object.');
}

int _parseInt(dynamic value) {
  if (value is num) return value.toInt();
  final parsed = int.tryParse(value?.toString() ?? '');
  if (parsed == null) throw FormatException('Expected an integer, got $value.');
  return parsed;
}

double _parseDouble(dynamic value) {
  if (value is num) return value.toDouble();
  final parsed = double.tryParse(value?.toString() ?? '');
  if (parsed == null || !parsed.isFinite) {
    throw FormatException('Expected a number, got $value.');
  }
  return parsed;
}

String _parseDate(dynamic value) {
  if (value is DateTime) {
    return value.toLocal().toIso8601String().split('T').first;
  }
  if (value is String) {
    return DateTime.tryParse(value)
            ?.toLocal()
            .toIso8601String()
            .split('T')
            .first ??
        value;
  }
  throw FormatException('Expected a date, got $value.');
}

String _formatPace(dynamic value) {
  if (value is String && value.contains("'")) return value;
  final seconds = _parseDouble(value).round();
  if (seconds <= 0) return "--'--\"";
  final minutes = seconds ~/ 60;
  final remainder = (seconds % 60).toString().padLeft(2, '0');
  return "$minutes'$remainder\"";
}

bool _isTodayInKorea(String? date) {
  if (date == null || date.length < 10) return false;
  final todayKst = DateTime.now().toUtc().add(const Duration(hours: 9));
  return date.substring(0, 10) == todayKst.toIso8601String().substring(0, 10);
}
