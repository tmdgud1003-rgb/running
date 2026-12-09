import 'package:flutter_test/flutter_test.dart';
import 'package:running_raid_frontend/features/mypage/models/mypage_summary.dart';

void main() {
  test('maps the backend my-page response into the app model', () {
    final todayKst = DateTime.now()
        .toUtc()
        .add(const Duration(hours: 9))
        .toIso8601String();
    final summary = MyPageSummary.fromJson({
      'user': {'nickname': '러너', 'profileImageUrl': null, 'tier': 'BRONZE'},
      'stats': {
        'personalDistanceKm': '12.5',
        'raidDistanceKm': '3.25',
        'streakDays': 4,
        'lastAttendedDate': todayKst.substring(0, 10),
        'raidParticipationCount': 2,
      },
      'runLogs': [
        {
          'id': '18',
          'run_mode': 'TIER_TEST',
          'distance_km': '5.000',
          'duration_sec': 1800,
          'avg_pace': '360.00',
          'created_at': todayKst.substring(0, 10),
        },
      ],
    });

    expect(summary.nickname, '러너');
    expect(summary.tier, 'BRONZE');
    expect(summary.soloDistanceKm, 12.5);
    expect(summary.raidDistanceKm, 3.25);
    expect(summary.attendanceStreak, 4);
    expect(summary.isCheckedInToday, isTrue);
    expect(summary.totalRaidCount, 2);
    expect(summary.recentRuns.single.runId, 18);
    expect(summary.recentRuns.single.mode, 'TIER');
    expect(summary.recentRuns.single.avgPace, "6'00\"");
  });
}
