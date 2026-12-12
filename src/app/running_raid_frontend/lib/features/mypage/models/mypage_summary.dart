class RunRecordItem {
  final int runId;
  final String date;
  final double distanceKm;
  final String avgPace;
  final int durationSeconds;
  final String mode;
  final String? bossName;
  final int? earnedRp;

  const RunRecordItem({
    required this.runId,
    required this.date,
    required this.distanceKm,
    required this.avgPace,
    required this.durationSeconds,
    required this.mode,
    this.bossName,
    this.earnedRp,
  });

  bool get isRaid => mode.toUpperCase() == 'RAID';

  factory RunRecordItem.fromJson(Map<String, dynamic> json) {
    final mode = (json['mode'] ?? json['run_mode'])?.toString().toUpperCase();
    final isRaid = mode == 'RAID' || json.containsKey('contributed_km');
    final rawDistance =
        json['distanceKm'] ?? json['distance_km'] ?? json['contributed_km'];
    final rawDate = json['date'] ?? json['created_at'] ?? json['joined_at'];

    return RunRecordItem(
      runId: _toInt(json['runId'] ?? json['id']),
      date: _formatDate(rawDate),
      distanceKm: _toDouble(rawDistance),
      avgPace: _formatPace(json['avgPace'] ?? json['avg_pace']),
      durationSeconds: _toInt(json['durationSeconds'] ?? json['duration_sec']),
      mode: isRaid
          ? 'RAID'
          : mode == 'TIER' || mode == 'TIER_TEST'
          ? 'TIER'
          : 'FREE',
      bossName: (json['bossName'] ?? json['boss_name'])?.toString(),
      earnedRp: _toNullableInt(json['earnedRp'] ?? json['earned_rp']),
    );
  }

  static int? paceSeconds(String value) {
    final text = value.trim();
    final match = RegExp(r"^(\d+)\s*[:']\s*(\d{1,2})").firstMatch(text);
    if (match != null) {
      return int.parse(match.group(1)!) * 60 + int.parse(match.group(2)!);
    }

    final numeric = double.tryParse(text);
    if (numeric == null || numeric <= 0) return null;
    return numeric <= 30 ? (numeric * 60).round() : numeric.round();
  }

  static String _formatPace(dynamic value) {
    if (value == null) return "--'--\"";
    final text = value.toString().trim();
    if (text.isEmpty || text == '0') return "--'--\"";

    final seconds = paceSeconds(text);
    if (seconds == null) return text;
    return "${seconds ~/ 60}'${(seconds % 60).toString().padLeft(2, '0')}\"";
  }

  static String _formatDate(dynamic value) {
    final text = value?.toString() ?? '';
    final parsed = DateTime.tryParse(text);
    return parsed == null
        ? text
        : parsed.toLocal().toIso8601String().split('T').first;
  }

  static int _toInt(dynamic value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  static int? _toNullableInt(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toInt();
    return int.tryParse(value.toString());
  }

  static double _toDouble(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString() ?? '') ?? 0;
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

  factory MyPageSummary.fromJson(
    Map<String, dynamic> json, {
    String fallbackNickname = '러너',
  }) {
    final user = _asMap(json['user']);
    final stats = _asMap(json['stats']);
    final runsRaw = _asList(json['runLogs'] ?? json['recentRuns']);
    final raidRunsRaw = _asList(json['raidLogs']);
    final runs = [
      ...runsRaw.map((e) => RunRecordItem.fromJson(_asMap(e))),
      ...raidRunsRaw.map((e) => RunRecordItem.fromJson(_asMap(e))),
    ]..sort((a, b) => b.date.compareTo(a.date));
    final averagePace =
        json['avgPace'] ??
        stats['avgPace'] ??
        _weightedAveragePace(runs.where((run) => !run.isRaid));
    final lastAttendedDate = stats['lastAttendedDate']?.toString();

    return MyPageSummary(
      nickname:
          (json['nickname'] ?? user['nickname'])?.toString() ??
          fallbackNickname,
      profileImageUrl: (json['profileImageUrl'] ?? user['profileImageUrl'])
          ?.toString(),
      soloDistanceKm: _toDouble(
        json['soloDistanceKm'] ?? stats['personalDistanceKm'],
      ),
      raidDistanceKm: _toDouble(
        json['raidDistanceKm'] ?? stats['raidDistanceKm'],
      ),
      attendanceStreak: _toInt(json['attendanceStreak'] ?? stats['streakDays']),
      isCheckedInToday:
          json['isCheckedInToday'] as bool? ?? _isToday(lastAttendedDate),
      totalRaidCount: _toInt(json['totalRaidCount'] ?? stats['raidClearCount']),
      tier: (json['tier'] ?? user['tier'])?.toString() ?? 'BRONZE',
      avgPace: _formatPace(averagePace),
      recentRuns: runs,
    );
  }

  static String _weightedAveragePace(Iterable<RunRecordItem> runs) {
    var totalSeconds = 0.0;
    var totalDistance = 0.0;
    for (final run in runs) {
      final seconds = RunRecordItem.paceSeconds(run.avgPace);
      if (seconds == null || run.distanceKm <= 0) continue;
      totalSeconds += seconds * run.distanceKm;
      totalDistance += run.distanceKm;
    }
    if (totalDistance == 0) return "--'--\"";
    return _formatPace((totalSeconds / totalDistance).round());
  }

  static String _formatPace(dynamic value) {
    return RunRecordItem._formatPace(value);
  }

  static bool _isToday(String? date) {
    if (date == null || date.isEmpty) return false;
    final parsed = DateTime.tryParse(date);
    if (parsed == null) return false;
    final today = DateTime.now();
    return parsed.year == today.year &&
        parsed.month == today.month &&
        parsed.day == today.day;
  }
}

double _toDouble(dynamic value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0;
}

int _toInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '') ?? 0;
}

Map<String, dynamic> _asMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  return const <String, dynamic>{};
}

List<dynamic> _asList(dynamic value) =>
    value is List<dynamic> ? value : const <dynamic>[];
