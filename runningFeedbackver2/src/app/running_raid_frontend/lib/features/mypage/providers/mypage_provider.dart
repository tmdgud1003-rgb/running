import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../auth/providers/auth_provider.dart';
import '../models/mypage_summary.dart';
import '../repositories/mypage_repository.dart';

const String kInitialStarterTier = 'IRON';

MyPageSummary createInitialMyPageSummary(String nickname) {
  return MyPageSummary(
    nickname: nickname,
    profileImageUrl: null,
    soloDistanceKm: 0.0,
    raidDistanceKm: 0.0,
    attendanceStreak: 0,
    isCheckedInToday: false,
    totalRaidCount: 0,
    tier: kInitialStarterTier,
    avgPace: "--'--\"",
    recentRuns: const <RunRecordItem>[],
  );
}

final mypageProvider =
    StateNotifierProvider<MyPageNotifier, AsyncValue<MyPageSummary>>((ref) {
      final nickname = ref.watch(
        authProvider.select((state) => state.user?.nickname ?? '러너'),
      );
      return MyPageNotifier(ref.watch(mypageRepositoryProvider), nickname);
    });

class MyPageNotifier extends StateNotifier<AsyncValue<MyPageSummary>> {
  final MyPageRepository _repo;
  final String _nickname;

  MyPageNotifier(this._repo, this._nickname)
    : super(const AsyncValue.loading()) {
    load();
  }

  Future<void> load() async {
    if (state.value == null) {
      state = const AsyncValue.loading();
    }
    try {
      state = AsyncValue.data(await _repo.fetchSummary());
    } catch (error, stackTrace) {
      debugPrint('Failed to load my-page summary: $error');
      state = AsyncValue.error(error, stackTrace);
    }
  }

  void resetToStarterState() {
    state = AsyncValue.data(createInitialMyPageSummary(_nickname));
  }

  Future<bool> checkIn() async {
    final current = state.value;
    if (current == null) return false;
    if (current.isCheckedInToday) return true;

    try {
      try {
        await _repo.checkInAttendance();
      } on DioException catch (error) {
        if (error.response?.statusCode != 400) rethrow;
      }
      await load();
      return state.value?.isCheckedInToday == true;
    } catch (error, stackTrace) {
      debugPrint('Attendance check-in failed: $error');
      state = AsyncValue.error(error, stackTrace);
      return false;
    }
  }

  Future<void> updateProfileImage(String path) async {
    final current = state.value ?? createInitialMyPageSummary(_nickname);
    state = AsyncValue.data(current.copyWith(profileImageUrl: path));
  }
}
