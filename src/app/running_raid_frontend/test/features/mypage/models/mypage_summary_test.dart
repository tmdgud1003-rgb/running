import 'package:flutter_test/flutter_test.dart';
import 'package:running_raid_frontend/features/mypage/models/mypage_summary.dart';

void main() {
  group('MyPageSummary.fromJson', () {
    test('maps API run and raid logs into newest-first activity records', () {
      final summary = MyPageSummary.fromJson({
        'user': {'nickname': 'Runner', 'tier': 'BRONZE'},
        'stats': {
          'personalDistanceKm': 2.0,
          'raidDistanceKm': 0.5,
          'streakDays': 3,
          'raidClearCount': 1,
        },
        'runLogs': [
          {
            'id': '10',
            'run_mode': 'FREE',
            'distance_km': '2.0',
            'duration_sec': 780,
            'avg_pace': '6.5',
            'created_at': '2025-01-02T10:00:00.000Z',
          },
        ],
        'raidLogs': [
          {
            'id': '11',
            'boss_name': '화염 골렘',
            'contributed_km': '0.5',
            'status': 'CLEARED',
            'joined_at': '2025-01-03T10:00:00.000Z',
          },
        ],
      });

      expect(summary.nickname, 'Runner');
      expect(summary.totalRaidCount, 1);
      expect(summary.avgPace, "6'30\"");
      expect(summary.recentRuns, hasLength(2));
      expect(summary.recentRuns.first.isRaid, isTrue);
      expect(summary.recentRuns.first.bossName, '화염 골렘');
      expect(summary.recentRuns.last.isRaid, isFalse);
      expect(summary.recentRuns.last.distanceKm, 2.0);
    });

    test('keeps an empty activity list empty when there are no logs', () {
      final summary = MyPageSummary.fromJson({
        'user': {'nickname': 'Runner'},
        'stats': {'personalDistanceKm': 0, 'raidDistanceKm': 0},
        'runLogs': [],
        'raidLogs': [],
      });

      expect(summary.recentRuns, isEmpty);
      expect(summary.avgPace, "--'--\"");
    });

    test('formats the server average pace for tier progress', () {
      final summary = MyPageSummary.fromJson({
        'user': {'nickname': 'Runner'},
        'stats': {'avgPace': 6.25},
        'runLogs': [],
        'raidLogs': [],
      });

      expect(summary.avgPace, "6'15\"");
    });
  });
}
