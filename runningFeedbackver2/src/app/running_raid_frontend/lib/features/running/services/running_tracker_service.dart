import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';
import 'package:pedometer/pedometer.dart';
import 'package:permission_handler/permission_handler.dart';

class GeoLatLng {
  final double latitude;
  final double longitude;

  const GeoLatLng({required this.latitude, required this.longitude});
}

/// 실시간 트래킹 상태 스냅샷 모델 (REQ-COM-02, REQ-RUN-03)
class TrackingSnapshot {
  final double deltaKm; // 직전 이벤트 대비 증가 거리 (km)
  final double totalKm; // 누적 이동 거리 (km)
  final double speedKmh; // 현재 속도 (km/h)
  final int stepCount; // 누적 걸음 수 (보)
  final int spm; // 분당 스텝 수 (Steps Per Minute)
  final double? latitude; // 현재 위도
  final double? longitude; // 현재 경도
  final List<GeoLatLng> routePoints; // 개인 러닝 이동 경로 좌표
  final bool isCheatDetected; // 1차 치팅 감지 여부 (REQ-RUN-03)
  final String? cheatReason; // 치팅 판정 사유
  final bool isForegroundActive;

  const TrackingSnapshot({
    this.deltaKm = 0.0,
    this.totalKm = 0.0,
    this.speedKmh = 0.0,
    this.stepCount = 0,
    this.spm = 0,
    this.latitude,
    this.longitude,
    this.routePoints = const [],
    this.isCheatDetected = false,
    this.cheatReason,
    this.isForegroundActive = false,
  });
}

/// 백그라운드 실행 및 실시간 GPS·만보기 통합 트래킹 모듈
/// (REQ-COM-01, REQ-COM-02, REQ-RUN-03)
class RunningTrackerService {
  StreamSubscription<Position>? _positionSub;
  StreamSubscription<StepCount>? _stepSub;

  final _snapshotController = StreamController<TrackingSnapshot>.broadcast();
  Stream<TrackingSnapshot> get snapshotStream => _snapshotController.stream;

  bool _isRunning = false;
  bool _isMockMode = false;

  Position? _lastPosition;
  DateTime? _lastTimestamp;
  int? _initialPedometerSteps;

  // 기본 기준 좌표 (부산 주례/동서대 인근 fallback)
  double? _currentLat = 35.1465;
  double? _currentLng = 129.0072;
  final List<GeoLatLng> _routePoints = [];

  double _totalKm = 0.0;
  int _totalSteps = 0;
  int _currentSpm = 0;
  double _currentSpeedKmh = 0.0;

  // REQ-RUN-03: 100m(0.10km) 단위 치팅 검증 버퍼
  double _segmentDistanceKm = 0.0;
  int _segmentSteps = 0;

  bool get isRunning => _isRunning;
  bool get isMockMode => _isMockMode;
  double? get currentLatitude => _currentLat;
  double? get currentLongitude => _currentLng;
  List<GeoLatLng> get routePoints => List.unmodifiable(_routePoints);

  void _appendRoutePoint(double? lat, double? lng) {
    if (lat == null || lng == null) return;
    final pt = GeoLatLng(latitude: lat, longitude: lng);
    if (_routePoints.isEmpty) {
      _routePoints.add(pt);
      return;
    }
    final last = _routePoints.last;
    if ((last.latitude - pt.latitude).abs() > 0.00001 ||
        (last.longitude - pt.longitude).abs() > 0.00001) {
      _routePoints.add(pt);
    }
  }

  /// 1. 포그라운드 서비스 및 위치/활동 감지 권한 요청 플로우 (REQ-COM-01)
  Future<bool> requestPermissions() async {
    if (kIsWeb) return true;

    bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      return false;
    }

    LocationPermission locPerm = await Geolocator.checkPermission();
    if (locPerm == LocationPermission.denied) {
      locPerm = await Geolocator.requestPermission();
    }
    if (locPerm == LocationPermission.denied ||
        locPerm == LocationPermission.deniedForever) {
      return false;
    }

    // Android 10+ 만보기(신체 활동 감지) 권한
    final activityStatus = await Permission.activityRecognition.request();
    if (activityStatus.isDenied || activityStatus.isPermanentlyDenied) {
      return false;
    }

    // Android 13+ 포그라운드 서비스 상단 알림 권한
    await Permission.notification.request();
    return true;
  }

  /// 2. [테스트 모드] 토글 전환: 활성화 시 실제 GPS/센서 스트림 일시 차단
  Future<void> setMockMode(bool enabled) async {
    _isMockMode = enabled;
    if (enabled) {
      await _pauseHardwareStreams();
    } else if (_isRunning) {
      await _startHardwareStreams();
    }
    _emitSnapshot(deltaKm: 0.0);
  }

  /// 3. 트래킹 시작 (포그라운드 서비스 활성화)
  Future<void> startTracking({bool mockMode = false}) async {
    _isRunning = true;
    _isMockMode = mockMode;
    _totalKm = 0.0;
    _totalSteps = 0;
    _currentSpm = 0;
    _currentSpeedKmh = 0.0;
    _segmentDistanceKm = 0.0;
    _segmentSteps = 0;
    _lastPosition = null;
    _lastTimestamp = DateTime.now();
    _initialPedometerSteps = null;
    _routePoints.clear();

    // 시작 시 현재 위치 한 번 조회해 지도 초기 중심/마커 반영
    if (!_isMockMode) {
      try {
        final currentPos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 5),
          ),
        );
        _currentLat = currentPos.latitude;
        _currentLng = currentPos.longitude;
        _lastPosition = currentPos;
      } catch (_) {}
    }

    _appendRoutePoint(_currentLat, _currentLng);
    _emitSnapshot(deltaKm: 0.0);

    if (!_isMockMode) {
      await _startHardwareStreams();
    }
  }

  /// 하드웨어 GPS + 만보기 스트림 구독 시작
  Future<void> _startHardwareStreams() async {
    await _pauseHardwareStreams();

    late LocationSettings locationSettings;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      locationSettings = AndroidSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 3,
        intervalDuration: const Duration(seconds: 2),
        foregroundNotificationConfig: const ForegroundNotificationConfig(
          notificationTitle: 'RUN RAID 트래킹 실행 중',
          notificationText: '실시간 GPS 거리와 걸음 수를 측정하고 있습니다.',
          enableWakeLock: true,
        ),
      );
    } else {
      locationSettings = const LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 3,
      );
    }

    _positionSub =
        Geolocator.getPositionStream(locationSettings: locationSettings)
            .listen((Position pos) {
              if (_isMockMode || !_isRunning) return;
              _handleHardwarePosition(pos);
            }, onError: (e) => debugPrint('GPS 스트림 오류: $e'));

    final supportsStepCount =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    if (supportsStepCount) {
      _stepSub = Pedometer.stepCountStream.listen((StepCount event) {
        if (_isMockMode || !_isRunning) return;
        _initialPedometerSteps ??= event.steps;
        final updatedTotalSteps = (event.steps - _initialPedometerSteps!).clamp(
          0,
          999999,
        );
        final deltaSteps = (updatedTotalSteps - _totalSteps).clamp(0, 10000);
        _totalSteps = updatedTotalSteps;
        _segmentSteps += deltaSteps;
      }, onError: (e) => debugPrint('만보기 센서 오류: $e'));
    }
  }

  Future<void> _pauseHardwareStreams() async {
    await _positionSub?.cancel();
    await _stepSub?.cancel();
    _positionSub = null;
    _stepSub = null;
  }

  /// 실제 GPS 위치 수신 시 거리(deltaKm), 속도(speedKmh), 분당 스텝(spm) 산출 (REQ-COM-02)
  void _handleHardwarePosition(Position pos) {
    final now = DateTime.now();
    _currentLat = pos.latitude;
    _currentLng = pos.longitude;
    _appendRoutePoint(_currentLat, _currentLng);

    if (_lastPosition == null) {
      _lastPosition = pos;
      _lastTimestamp = now;
      _emitSnapshot(deltaKm: 0.0);
      return;
    }

    final meters = Geolocator.distanceBetween(
      _lastPosition!.latitude,
      _lastPosition!.longitude,
      pos.latitude,
      pos.longitude,
    );
    final deltaKm = meters / 1000.0;
    final elapsedSec =
        now.difference(_lastTimestamp ?? now).inMilliseconds / 1000.0;

    if (deltaKm <= 0.0005 || elapsedSec <= 0) {
      _emitSnapshot(deltaKm: 0.0);
      return;
    }

    final speedKmh = (deltaKm / (elapsedSec / 3600.0)).clamp(0.0, 150.0);

    // GPS 좌표 점프(이상치) 방어: 한 번에 350m 이상 순간 이동하거나 60km/h 초과 시 무시
    if (deltaKm > 0.35 || speedKmh > 60.0) {
      debugPrint(
        '비정상 GPS 점프 필터링됨: delta=${deltaKm.toStringAsFixed(2)}km, speed=${speedKmh.toStringAsFixed(1)}km/h',
      );
      _lastPosition = pos;
      _lastTimestamp = now;
      _emitSnapshot(deltaKm: 0.0);
      return;
    }

    _lastPosition = pos;
    _lastTimestamp = now;

    final calculatedSpm = elapsedSec > 0
        ? ((_segmentSteps / elapsedSec) * 60).round()
        : 0;

    _evaluateAndEmit(
      deltaKm: deltaKm,
      speedKmh: speedKmh,
      deltaSteps: 0,
      spm: calculatedSpm,
    );
  }

  /// 4. [Mock 패널 전용] 수동 주행/치팅 트리거 데이터 주입
  void injectMockMovement({
    required double deltaKm,
    required int spm,
    double? speedKmh,
  }) {
    if (!_isRunning) return;
    final simulatedSteps = spm > 0 ? (deltaKm / 0.00085).round() : 0;
    final resolvedSpeed = speedKmh ?? (spm > 0 ? 10.2 : 54.0);

    // 테스트 이동 시에도 현재 좌표가 북동쪽 방향으로 조금씩 이동하도록 갱신
    final baseLat = _currentLat ?? 35.1465;
    final baseLng = _currentLng ?? 129.0072;
    _currentLat = baseLat + ((deltaKm * 0.7) / 111.0);
    _currentLng = baseLng + ((deltaKm * 0.7) / 88.0);
    _appendRoutePoint(_currentLat, _currentLng);

    _segmentSteps += simulatedSteps;
    _evaluateAndEmit(
      deltaKm: deltaKm,
      speedKmh: resolvedSpeed,
      deltaSteps: simulatedSteps,
      spm: spm,
    );
  }

  /// 5. 데이터 통합 및 1차 치팅 방어 필터링 (REQ-RUN-03)
  void _evaluateAndEmit({
    required double deltaKm,
    required double speedKmh,
    required int deltaSteps,
    required int spm,
  }) {
    _totalKm += deltaKm;
    _totalSteps += deltaSteps;
    _currentSpeedKmh = speedKmh;
    _currentSpm = spm;
    _segmentDistanceKm += deltaKm;

    bool cheatDetected = false;
    String? cheatReason;

    // 웹(kIsWeb)에서는 만보기 센서가 없으므로 GPS 점프 외 0보 오탐 방지
    if (!kIsWeb && _segmentDistanceKm >= 0.10) {
      if (_segmentSteps == 0 || _currentSpm < 60) {
        cheatDetected = true;
        cheatReason =
            '이동수단 탑승 감지: ${(_segmentDistanceKm * 1000).toInt()}m 이동 구간 내 보행 $_segmentSteps보 / $_currentSpm SPM (기준: 60 SPM 이상)';
      }
      _segmentDistanceKm = 0.0;
      _segmentSteps = 0;
    } else if (_segmentDistanceKm >= 0.10) {
      _segmentDistanceKm = 0.0;
      _segmentSteps = 0;
    }

    _emitSnapshot(
      deltaKm: deltaKm,
      isCheatDetected: cheatDetected,
      cheatReason: cheatReason,
    );
  }

  void _emitSnapshot({
    required double deltaKm,
    bool isCheatDetected = false,
    String? cheatReason,
  }) {
    if (!_snapshotController.isClosed) {
      _snapshotController.add(
        TrackingSnapshot(
          deltaKm: deltaKm,
          totalKm: _totalKm,
          speedKmh: _currentSpeedKmh,
          stepCount: _totalSteps,
          spm: _currentSpm,
          latitude: _currentLat,
          longitude: _currentLng,
          routePoints: List<GeoLatLng>.from(_routePoints),
          isCheatDetected: isCheatDetected,
          cheatReason: cheatReason,
          isForegroundActive: _isRunning && !_isMockMode,
        ),
      );
    }
  }

  Future<void> stopTracking() async {
    _isRunning = false;
    await _pauseHardwareStreams();
  }

  void dispose() {
    _isRunning = false;
    _pauseHardwareStreams();
    _snapshotController.close();
  }
}
