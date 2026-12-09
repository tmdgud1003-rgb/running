import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/network/dio_client.dart';
import '../../mypage/providers/mypage_provider.dart';
import '../services/running_tracker_service.dart';

enum RunningModeType {
  free, // REQ-RUN-01: 개인 프리 러닝
  tierChallenge, // REQ-RUN-02: 티어 상승용 러닝
}

class RunningState {
  final RunningModeType mode;
  final bool isTracking;
  final bool isTestMode;
  final double distanceKm;
  final double speedKmh;
  final int stepCount;
  final int spm;
  final int elapsedSeconds;

  // 개인 러닝 본인 위치 및 경로 좌표
  final double? latitude;
  final double? longitude;
  final List<GeoLatLng> routePoints;

  // REQ-RUN-02: 티어 상승용 러닝 목표 스펙
  final double targetDistanceKm;
  final int targetPaceSecPerKm; // 예: 330초 = 5'30"/km
  final int timeLimitSeconds; // 예: 1200초 = 20분

  // REQ-RUN-03: 치팅 방어 상태
  final bool isInvalidatedByCheat;
  final String? cheatAlertMessage;

  // 서버 전송 상태
  final bool isSubmitting;
  final String? submitResultMessage;

  const RunningState({
    this.mode = RunningModeType.free,
    this.isTracking = false,
    this.isTestMode = false,
    this.distanceKm = 0.0,
    this.speedKmh = 0.0,
    this.stepCount = 0,
    this.spm = 0,
    this.elapsedSeconds = 0,
    this.latitude = 35.1465,
    this.longitude = 129.0072,
    this.routePoints = const [],
    this.targetDistanceKm = 5.0,
    this.targetPaceSecPerKm = 330,
    this.timeLimitSeconds = 1200,
    this.isInvalidatedByCheat = false,
    this.cheatAlertMessage,
    this.isSubmitting = false,
    this.submitResultMessage,
  });

  int get currentPaceSecPerKm {
    if (distanceKm < 0.01 || elapsedSeconds <= 0) return 0;
    return (elapsedSeconds / distanceKm).round();
  }

  String get formattedCurrentPace {
    final sec = currentPaceSecPerKm;
    if (sec <= 0 || sec > 3599) return "--'--\"";
    final m = sec ~/ 60;
    final s = (sec % 60).toString().padLeft(2, '0');
    return "$m'$s\"";
  }

  String get formattedTargetPace {
    final m = targetPaceSecPerKm ~/ 60;
    final s = (targetPaceSecPerKm % 60).toString().padLeft(2, '0');
    return "$m'$s\"/km";
  }

  int get remainingSeconds =>
      (timeLimitSeconds - elapsedSeconds).clamp(0, timeLimitSeconds);

  double get tierDistanceProgress => targetDistanceKm > 0
      ? (distanceKm / targetDistanceKm).clamp(0.0, 1.0)
      : 0.0;

  bool get isPaceOnTarget {
    if (distanceKm < 0.05) return true;
    return currentPaceSecPerKm <= targetPaceSecPerKm;
  }

  RunningState copyWith({
    RunningModeType? mode,
    bool? isTracking,
    bool? isTestMode,
    double? distanceKm,
    double? speedKmh,
    int? stepCount,
    int? spm,
    int? elapsedSeconds,
    double? latitude,
    double? longitude,
    List<GeoLatLng>? routePoints,
    double? targetDistanceKm,
    int? targetPaceSecPerKm,
    int? timeLimitSeconds,
    bool? isInvalidatedByCheat,
    String? cheatAlertMessage,
    bool clearCheatAlert = false,
    bool? isSubmitting,
    String? submitResultMessage,
  }) {
    return RunningState(
      mode: mode ?? this.mode,
      isTracking: isTracking ?? this.isTracking,
      isTestMode: isTestMode ?? this.isTestMode,
      distanceKm: distanceKm ?? this.distanceKm,
      speedKmh: speedKmh ?? this.speedKmh,
      stepCount: stepCount ?? this.stepCount,
      spm: spm ?? this.spm,
      elapsedSeconds: elapsedSeconds ?? this.elapsedSeconds,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      routePoints: routePoints ?? this.routePoints,
      targetDistanceKm: targetDistanceKm ?? this.targetDistanceKm,
      targetPaceSecPerKm: targetPaceSecPerKm ?? this.targetPaceSecPerKm,
      timeLimitSeconds: timeLimitSeconds ?? this.timeLimitSeconds,
      isInvalidatedByCheat: isInvalidatedByCheat ?? this.isInvalidatedByCheat,
      cheatAlertMessage: clearCheatAlert
          ? null
          : (cheatAlertMessage ?? this.cheatAlertMessage),
      isSubmitting: isSubmitting ?? this.isSubmitting,
      submitResultMessage: submitResultMessage,
    );
  }
}

class RunningNotifier extends Notifier<RunningState> {
  late final RunningTrackerService _trackerService;
  StreamSubscription<TrackingSnapshot>? _snapshotSub;
  Timer? _timer;

  @override
  RunningState build() {
    _trackerService = RunningTrackerService();
    ref.onDispose(() {
      _timer?.cancel();
      _snapshotSub?.cancel();
      _trackerService.dispose();
    });
    return const RunningState();
  }

  Dio get _dio => ref.read(dioProvider);

  void selectMode(RunningModeType mode) {
    if (state.isTracking) return;
    state = state.copyWith(
      mode: mode,
      clearCheatAlert: true,
      isInvalidatedByCheat: false,
    );
  }

  Future<void> toggleTestMode(bool enabled) async {
    await _trackerService.setMockMode(enabled);
    state = state.copyWith(isTestMode: enabled);
  }

  Future<void> triggerMockNormalRun() async {
    if (!state.isTracking) {
      await startRun();
    }
    state = state.copyWith(elapsedSeconds: state.elapsedSeconds + 54);
    _trackerService.injectMockMovement(deltaKm: 0.15, spm: 160, speedKmh: 10.0);
  }

  Future<void> triggerMockVehicleCheat() async {
    if (!state.isTracking) {
      await startRun();
    }
    state = state.copyWith(elapsedSeconds: state.elapsedSeconds + 30);
    _trackerService.injectMockMovement(deltaKm: 0.50, spm: 0, speedKmh: 60.0);
  }

  Future<bool> startRun() async {
    if (!state.isTestMode) {
      final granted = await _trackerService.requestPermissions();
      if (!granted) {
        state = state.copyWith(
          cheatAlertMessage: '위치 및 신체활동 권한이 필요합니다. 테스트 모드를 켜면 실내 검증이 가능합니다.',
        );
        return false;
      }
    }

    await _snapshotSub?.cancel();
    _snapshotSub = _trackerService.snapshotStream.listen(_onTrackingSnapshot);

    state = state.copyWith(
      isTracking: true,
      distanceKm: 0.0,
      speedKmh: 0.0,
      stepCount: 0,
      spm: 0,
      elapsedSeconds: 0,
      latitude: _trackerService.currentLatitude ?? state.latitude,
      longitude: _trackerService.currentLongitude ?? state.longitude,
      routePoints: const [],
      isInvalidatedByCheat: false,
      clearCheatAlert: true,
      submitResultMessage: null,
    );

    await _trackerService.startTracking(mockMode: state.isTestMode);

    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!state.isTracking) return;
      final nextSec = state.elapsedSeconds + 1;
      state = state.copyWith(elapsedSeconds: nextSec);

      if (state.mode == RunningModeType.tierChallenge &&
          nextSec >= state.timeLimitSeconds) {
        finishAndSubmitRun();
      }
    });

    return true;
  }

  void _onTrackingSnapshot(TrackingSnapshot snap) {
    if (!state.isTracking) return;

    if (snap.isCheatDetected) {
      _timer?.cancel();
      _trackerService.stopTracking();
      state = state.copyWith(
        isTracking: false,
        distanceKm: snap.totalKm,
        speedKmh: snap.speedKmh,
        stepCount: snap.stepCount,
        spm: snap.spm,
        latitude: snap.latitude ?? state.latitude,
        longitude: snap.longitude ?? state.longitude,
        routePoints: snap.routePoints,
        isInvalidatedByCheat: true,
        cheatAlertMessage:
            snap.cheatReason ?? '비정상 이동(치팅)이 감지되어 러닝 기록이 무효화되었습니다.',
      );
      return;
    }

    state = state.copyWith(
      distanceKm: snap.totalKm,
      speedKmh: snap.speedKmh,
      stepCount: snap.stepCount,
      spm: snap.spm,
      latitude: snap.latitude ?? state.latitude,
      longitude: snap.longitude ?? state.longitude,
      routePoints: snap.routePoints,
    );
  }

  void clearCheatAlert() {
    state = state.copyWith(clearCheatAlert: true);
  }

  Future<void> finishAndSubmitRun() async {
    _timer?.cancel();
    await _trackerService.stopTracking();

    if (state.isInvalidatedByCheat) {
      state = state.copyWith(
        isTracking: false,
        submitResultMessage: '치팅 감지로 무효화된 기록은 서버에 저장되지 않습니다.',
      );
      return;
    }

    final finishedDistanceKm = state.distanceKm;
    final finishedDurationSec = state.elapsedSeconds;
    final finishedPace = state.currentPaceSecPerKm;
    final isTierChallenge = state.mode == RunningModeType.tierChallenge;

    if (finishedDistanceKm <= 0 ||
        finishedDurationSec <= 0 ||
        finishedPace <= 0) {
      state = state.copyWith(
        isTracking: false,
        submitResultMessage: '거리와 시간을 측정한 뒤 러닝을 종료해주세요.',
      );
      return;
    }

    state = state.copyWith(isTracking: false, isSubmitting: true);

    final payload = {
      'runMode': isTierChallenge ? 'TIER_TEST' : 'FREE',
      'targetPace': isTierChallenge ? state.targetPaceSecPerKm : null,
      'distanceKm': double.parse(finishedDistanceKm.toStringAsFixed(3)),
      'durationSec': finishedDurationSec,
      'avgPace': finishedPace,
      'avgSpm': state.spm,
      'routeJson': state.routePoints
          .map(
            (point) => {
              'latitude': point.latitude,
              'longitude': point.longitude,
            },
          )
          .toList(),
    };

    try {
      final response = await _dio.post(ApiConstants.runs, data: payload);
      final responseData = response.data;
      if (responseData is! Map || responseData['passed'] is! bool) {
        throw const FormatException('Run submission response is invalid.');
      }
      final serverPassed = responseData['passed'] as bool;
      await ref.read(mypageProvider.notifier).load();
      state = state.copyWith(
        isSubmitting: false,
        submitResultMessage: isTierChallenge
            ? (serverPassed
                  ? '티어 승급 챌린지 성공! 기록이 마이페이지와 서버에 저장되었습니다.'
                  : '목표 거리/페이스 미달성 — 일반 러닝 기록으로 저장되었습니다.')
            : '개인 프리 러닝 기록(${finishedDistanceKm.toStringAsFixed(2)}km)이 저장되었습니다!',
      );
    } catch (error) {
      debugPrint('Run submission failed: $error');
      final message = error is DioException
          ? error.response?.data is Map
                ? (error.response?.data['error']?.toString() ??
                      '러닝 기록 저장 중 서버 오류가 발생했습니다.')
                : '백엔드에 연결할 수 없습니다. 네트워크 주소와 서버 상태를 확인해주세요.'
          : '러닝 기록 저장에 실패했습니다: $error';
      state = state.copyWith(isSubmitting: false, submitResultMessage: message);
    }
  }
}

final runningProvider = NotifierProvider<RunningNotifier, RunningState>(
  RunningNotifier.new,
);
