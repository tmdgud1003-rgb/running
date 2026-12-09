import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../core/constants/api_constants.dart';
import '../../../core/network/dio_client.dart';
import '../../mypage/providers/mypage_provider.dart';
import '../services/running_tracker_service.dart';

enum _RunPhase { idle, running, paused, finished }

enum _CharacterMotion { runningInPlace, standingStill, sittingResting }

class RunningScreen extends ConsumerStatefulWidget {
  const RunningScreen({super.key});

  @override
  ConsumerState<RunningScreen> createState() => _RunningScreenState();
}

class _RunningScreenState extends ConsumerState<RunningScreen>
    with SingleTickerProviderStateMixin {
  static const bool _enableTestSimControls = true;
  static const double _checkpointIntervalKm = 1.0;

  // 실제 러닝앱 기준 GPS 필터 상수
  static const double _maxAcceptedAccuracyMeters = 25.0;
  static const double _minStepMeters = 2.5;
  static const double _maxJumpMeters = 40.0;
  static const double _maxReasonableSpeedKmh = 28.0;
  static const double _liveCameraZoom = 15.4;
  static const double _idleCameraZoom = 15.6;

  bool _isAutoSimulating = false;
  bool _isActivelyMoving = false;
  int _simRouteIndex = 0;
  Timer? _motionIdleTimer;
  String? _gpsStatusMessage;
  DateTime? _lastAcceptedPointTime;
  DateTime? _lastCameraMoveTime;
  LatLng? _lastCameraTarget;

  static const List<LatLng> _simTrackPoints = [
    LatLng(35.1578, 129.0591),
    LatLng(35.1589, 129.0601),
    LatLng(35.1602, 129.0612),
    LatLng(35.1616, 129.0604),
    LatLng(35.1625, 129.0588),
    LatLng(35.1620, 129.0570),
    LatLng(35.1608, 129.0558),
    LatLng(35.1593, 129.0555),
    LatLng(35.1581, 129.0569),
    LatLng(35.1578, 129.0591),
  ];

  static const String _pokemonGoMapStyle = '''
[
  {"featureType": "all", "elementType": "labels.icon", "stylers": [{"visibility": "off"}]},
  {"featureType": "administrative", "elementType": "labels.text.fill", "stylers": [{"color": "#2e5a27"}]},
  {"featureType": "administrative", "elementType": "labels.text.stroke", "stylers": [{"color": "#ffffff"}, {"weight": 3}]},
  {"featureType": "landscape.man_made", "elementType": "geometry.fill", "stylers": [{"color": "#8be063"}]},
  {"featureType": "landscape.natural", "elementType": "geometry.fill", "stylers": [{"color": "#78d654"}]},
  {"featureType": "landscape.natural.terrain", "elementType": "geometry.fill", "stylers": [{"color": "#64c443"}]},
  {"featureType": "poi", "elementType": "labels", "stylers": [{"visibility": "off"}]},
  {"featureType": "poi.park", "elementType": "geometry.fill", "stylers": [{"color": "#4eb849"}]},
  {"featureType": "poi.park", "elementType": "labels.text", "stylers": [{"visibility": "on"}]},
  {"featureType": "poi.park", "elementType": "labels.text.fill", "stylers": [{"color": "#1b5e20"}]},
  {"featureType": "road", "elementType": "geometry.fill", "stylers": [{"color": "#fff5cc"}]},
  {"featureType": "road", "elementType": "geometry.stroke", "stylers": [{"color": "#d6a85a"}, {"weight": 2}]},
  {"featureType": "road", "elementType": "labels.text.fill", "stylers": [{"color": "#5d4037"}]},
  {"featureType": "road", "elementType": "labels.text.stroke", "stylers": [{"color": "#ffffff"}, {"weight": 2}]},
  {"featureType": "road.highway", "elementType": "geometry.fill", "stylers": [{"color": "#ffe082"}]},
  {"featureType": "road.highway", "elementType": "geometry.stroke", "stylers": [{"color": "#c88719"}, {"weight": 2}]},
  {"featureType": "transit", "stylers": [{"visibility": "off"}]},
  {"featureType": "water", "elementType": "geometry.fill", "stylers": [{"color": "#4fc3f7"}]},
  {"featureType": "water", "elementType": "labels.text.fill", "stylers": [{"color": "#01579b"}]}
]
''';

  static const String _darkTerrainMapStyle = '''
[
  {"elementType": "geometry", "stylers": [{"color": "#141c1a"}]},
  {"elementType": "labels.icon", "stylers": [{"visibility": "off"}]},
  {"elementType": "labels.text.fill", "stylers": [{"color": "#a89878"}]},
  {"elementType": "labels.text.stroke", "stylers": [{"color": "#0d1311"}]},
  {"featureType": "landscape.natural", "stylers": [{"color": "#16261d"}]},
  {"featureType": "landscape.natural.terrain", "stylers": [{"color": "#1b3024"}]},
  {"featureType": "poi.park", "stylers": [{"color": "#183324"}]},
  {"featureType": "poi.business", "stylers": [{"visibility": "off"}]},
  {"featureType": "road", "stylers": [{"color": "#242e2b"}]},
  {"featureType": "road", "elementType": "geometry.stroke", "stylers": [{"color": "#121816"}]},
  {"featureType": "road.arterial", "stylers": [{"color": "#2e3b36"}]},
  {"featureType": "road.highway", "stylers": [{"color": "#3d4a42"}]},
  {"featureType": "road.highway", "stylers": [{"color": "#18211d"}]},
  {"featureType": "transit", "stylers": [{"visibility": "off"}]},
  {"featureType": "transit.station", "stylers": [{"visibility": "off"}]},
  {"featureType": "water", "stylers": [{"color": "#0b141c"}]},
  {"featureType": "water", "stylers": [{"color": "#526a7a"}]}
]
''';

  Completer<GoogleMapController> _idleMapController = Completer();
  GoogleMapController? _liveMapController;
  GoogleMapController? _finishedMapController;
  late final AnimationController _runnerAnimController;
  final RunningTrackerService _trackerService = RunningTrackerService();

  _RunPhase _phase = _RunPhase.idle;
  Timer? _clockTimer;
  StreamSubscription<Position>? _positionSub;
  StreamSubscription<Position>? _idlePositionSub;
  StreamSubscription<TrackingSnapshot>? _trackerSub;

  BitmapDescriptor? _standingRunnerMarkerIcon;

  int _elapsedSeconds = 0;
  double _distanceMeters = 0.0;
  double _elevationGainMeters = 0.0;
  LatLng? _lastPosition;
  LatLng? _myCurrentLocation;
  double _currentBearing = 12.0;

  int _bpm = 0;
  int _cadence = 0;
  String _runTitle = '파크웨이 트레일 대시';
  bool _isSubmittingRun = false;

  final List<LatLng> _recordedRoute = [];
  static const LatLng _initialCenter = LatLng(35.1615, 129.0610);

  @override
  void initState() {
    super.initState();
    _runnerAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    );
    _initStandingRunnerMarker();
    _startIdleLocationPreview();
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _motionIdleTimer?.cancel();
    _positionSub?.cancel();
    _idlePositionSub?.cancel();
    _trackerSub?.cancel();
    _trackerService.dispose();
    _liveMapController?.dispose();
    _finishedMapController?.dispose();
    _runnerAnimController.dispose();
    super.dispose();
  }

  Future<void> _moveIdleCameraTo(LatLng target) async {
    if (!_idleMapController.isCompleted) return;
    try {
      final controller = await _idleMapController.future;
      await controller.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: target,
            zoom: _idleCameraZoom,
            tilt: 38.0,
            bearing: 12.0,
          ),
        ),
      );
    } catch (_) {}
  }

  Future<void> _moveLiveCameraTo(
    LatLng target, {
    double? bearing,
    bool force = false,
  }) async {
    final controller = _liveMapController;
    if (controller == null) return;

    final now = DateTime.now();
    if (!force && _lastCameraMoveTime != null) {
      final elapsedMs = now.difference(_lastCameraMoveTime!).inMilliseconds;
      if (elapsedMs < 1500) return;
    }

    if (!force && _lastCameraTarget != null) {
      final movedFromCam = Geolocator.distanceBetween(
        _lastCameraTarget!.latitude,
        _lastCameraTarget!.longitude,
        target.latitude,
        target.longitude,
      );
      if (movedFromCam < 12.0) return;
    }

    _lastCameraMoveTime = now;
    _lastCameraTarget = target;

    try {
      await controller.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: target,
            zoom: _liveCameraZoom,
            tilt: 35.0,
            bearing: bearing ?? _currentBearing,
          ),
        ),
      );
    } catch (_) {}
  }

  double _tryAppendGpsPoint(LatLng point, {double? bearing}) {
    if (bearing != null && bearing >= 0) {
      _currentBearing = bearing;
    }
    _myCurrentLocation = point;

    if (_recordedRoute.isEmpty) {
      _recordedRoute.add(point);
      _lastAcceptedPointTime = DateTime.now();
      _moveLiveCameraTo(point, bearing: _currentBearing, force: true);
      return 0.0;
    }

    final last = _recordedRoute.last;
    final distMeters = Geolocator.distanceBetween(
      last.latitude,
      last.longitude,
      point.latitude,
      point.longitude,
    );

    if (distMeters < _minStepMeters || distMeters > _maxJumpMeters) {
      return 0.0;
    }

    final now = DateTime.now();
    final dtSec = _lastAcceptedPointTime != null
        ? (now.difference(_lastAcceptedPointTime!).inMilliseconds / 1000.0)
              .clamp(0.5, 60.0)
        : 1.0;
    final speedKmh = (distMeters / 1000.0) / (dtSec / 3600.0);

    if (speedKmh > _maxReasonableSpeedKmh) {
      return 0.0;
    }

    _recordedRoute.add(point);
    _lastAcceptedPointTime = now;
    _moveLiveCameraTo(point, bearing: _currentBearing);
    return distMeters;
  }

  void _appendSimulatedPoint(LatLng point) {
    _myCurrentLocation = point;
    if (_recordedRoute.isEmpty) {
      _recordedRoute.add(point);
      _moveLiveCameraTo(point, force: true);
      return;
    }

    final last = _recordedRoute.last;
    final distMeters = Geolocator.distanceBetween(
      last.latitude,
      last.longitude,
      point.latitude,
      point.longitude,
    );

    if (distMeters >= 1.5) {
      _recordedRoute.add(point);
      _moveLiveCameraTo(point);
    }
  }

  Future<void> _startIdleLocationPreview() async {
    await _idlePositionSub?.cancel();

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) return;

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return;
      }

      try {
        final currentPos = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.bestForNavigation,
            timeLimit: Duration(seconds: 5),
          ),
        );
        if (!mounted || _phase != _RunPhase.idle) return;
        if (currentPos.accuracy <= 30.0) {
          final posLatLng = LatLng(currentPos.latitude, currentPos.longitude);
          setState(() {
            _myCurrentLocation = posLatLng;
            _lastPosition = posLatLng;
          });
          await _moveIdleCameraTo(posLatLng);
        }
      } catch (_) {}

      _idlePositionSub =
          Geolocator.getPositionStream(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.bestForNavigation,
              distanceFilter: 4,
            ),
          ).listen((Position pos) {
            if (!mounted || _phase != _RunPhase.idle) return;
            if (pos.accuracy > _maxAcceptedAccuracyMeters) return;
            final posLatLng = LatLng(pos.latitude, pos.longitude);
            setState(() {
              _myCurrentLocation = posLatLng;
              _lastPosition = posLatLng;
            });
            _moveIdleCameraTo(posLatLng);
          });
    } catch (_) {}
  }

  _CharacterMotion get _currentCharacterMotion {
    if (_phase == _RunPhase.paused) {
      return _CharacterMotion.sittingResting;
    }
    if (_phase == _RunPhase.finished) {
      return _CharacterMotion.standingStill;
    }
    if (_phase == _RunPhase.running &&
        (_isActivelyMoving || (_enableTestSimControls && _isAutoSimulating))) {
      return _CharacterMotion.runningInPlace;
    }
    return _CharacterMotion.standingStill;
  }

  void _markMovingNow() {
    _isActivelyMoving = true;
    _motionIdleTimer?.cancel();
    _motionIdleTimer = Timer(const Duration(seconds: 2), () {
      if (!mounted) return;
      setState(() {
        _isActivelyMoving = false;
      });
      _syncCharacterAnimation();
    });
  }

  void _syncCharacterAnimation() {
    final motion = _currentCharacterMotion;
    if (motion == _CharacterMotion.runningInPlace) {
      if (!_runnerAnimController.isAnimating) {
        _runnerAnimController.repeat();
      }
    } else {
      _runnerAnimController.stop();
      _runnerAnimController.value = 0.0;
    }
  }

  Future<void> _initStandingRunnerMarker() async {
    try {
      const double w = 128;
      const double h = 144;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);

      final painter = _CharacterStagePainter(
        motion: _CharacterMotion.standingStill,
        phaseT: 0.0,
        yRatio: 0.56,
        scale: 1.05,
      );
      painter.paint(canvas, const Size(w, h));

      final picture = recorder.endRecording();
      final img = await picture.toImage(w.toInt(), h.toInt());
      final byteData = await img.toByteData(format: ui.ImageByteFormat.png);
      if (byteData != null && mounted) {
        setState(() {
          _standingRunnerMarkerIcon = BitmapDescriptor.bytes(
            byteData.buffer.asUint8List(),
          );
        });
      }
    } catch (_) {}
  }

  Set<Marker> _buildIdleMapMarkers() {
    final runnerPos = _myCurrentLocation ?? _lastPosition ?? _initialCenter;
    final runnerIcon =
        _standingRunnerMarkerIcon ??
        BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange);
    return {
      Marker(
        markerId: const MarkerId('idle_player_character'),
        position: runnerPos,
        anchor: const Offset(0.5, 0.72),
        icon: runnerIcon,
        infoWindow: const InfoWindow(title: '내 현재 위치'),
        zIndexInt: 10,
      ),
    };
  }

  Set<Marker> _buildLiveMapMarkers() {
    final runnerPos = _myCurrentLocation ?? _lastPosition ?? _initialCenter;
    return {
      Marker(
        markerId: const MarkerId('live_runner_location'),
        position: runnerPos,
        anchor: const Offset(0.5, 0.5),
        rotation: _currentBearing,
        flat: true,
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
        infoWindow: InfoWindow(
          title: '실시간 위치 (${_distanceKm.toStringAsFixed(2)} km)',
        ),
        zIndexInt: 10,
      ),
    };
  }

  Set<Polyline> _buildLiveRunPolylines() {
    if (_recordedRoute.length < 2) return const <Polyline>{};
    return {
      Polyline(
        polylineId: const PolylineId('live_run_path_border'),
        points: List<LatLng>.from(_recordedRoute),
        color: const Color(0xFF1E262C),
        width: 10,
        jointType: JointType.round,
        startCap: Cap.roundCap,
        endCap: Cap.roundCap,
      ),
      Polyline(
        polylineId: const PolylineId('live_run_path_core'),
        points: List<LatLng>.from(_recordedRoute),
        color: const Color(0xFFFF6D3B),
        width: 6,
        jointType: JointType.round,
        startCap: Cap.roundCap,
        endCap: Cap.roundCap,
      ),
    };
  }

  List<LatLng> get _finishedMapPoints {
    if (_recordedRoute.length >= 2) {
      return List<LatLng>.from(_recordedRoute);
    }
    if (_recordedRoute.length == 1) {
      final base = _recordedRoute.first;
      final offsetMeters = _distanceMeters.clamp(40.0, 2500.0);
      final dLat = (offsetMeters * 0.7) / 111320.0;
      final dLng =
          (offsetMeters * 0.7) /
          (111320.0 * math.cos(base.latitude * math.pi / 180.0));
      return [
        base,
        LatLng(base.latitude + dLat * 0.5, base.longitude + dLng * 0.3),
        LatLng(base.latitude + dLat, base.longitude + dLng),
      ];
    }

    final targetMeters = _distanceMeters.clamp(50.0, 3500.0);
    final result = <LatLng>[_simTrackPoints.first];
    double accumulated = 0.0;

    for (int i = 1; i < _simTrackPoints.length; i++) {
      final prev = _simTrackPoints[i - 1];
      final curr = _simTrackPoints[i];
      final segDist = Geolocator.distanceBetween(
        prev.latitude,
        prev.longitude,
        curr.latitude,
        curr.longitude,
      );
      if (accumulated + segDist >= targetMeters && segDist > 0) {
        final ratio = ((targetMeters - accumulated) / segDist).clamp(0.0, 1.0);
        result.add(
          LatLng(
            prev.latitude + (curr.latitude - prev.latitude) * ratio,
            prev.longitude + (curr.longitude - prev.longitude) * ratio,
          ),
        );
        accumulated = targetMeters;
        break;
      } else {
        result.add(curr);
        accumulated += segDist;
      }
    }

    if (result.length < 2) {
      result.add(const LatLng(35.1586, 129.0598));
    }
    return result;
  }

  Set<Polyline> _buildFinishedPolylines() {
    final pts = _finishedMapPoints;
    return {
      Polyline(
        polylineId: const PolylineId('finished_run_glow'),
        points: pts,
        color: const Color(0xFFFFB300).withValues(alpha: 0.34),
        width: 11,
        jointType: JointType.round,
        startCap: Cap.roundCap,
        endCap: Cap.roundCap,
      ),
      Polyline(
        polylineId: const PolylineId('finished_run_path'),
        points: pts,
        color: const Color(0xFFFFD54F),
        width: 5,
        jointType: JointType.round,
        startCap: Cap.roundCap,
        endCap: Cap.roundCap,
      ),
    };
  }

  Set<Marker> _buildFinishedMarkers() {
    final pts = _finishedMapPoints;
    final start = pts.first;
    final end = pts.last;
    final arrivalIcon =
        _standingRunnerMarkerIcon ??
        BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueOrange);

    return {
      Marker(
        markerId: const MarkerId('finished_start'),
        position: start,
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueGreen),
        infoWindow: const InfoWindow(title: '출발 지점'),
      ),
      Marker(
        markerId: const MarkerId('finished_arrival_runner'),
        position: end,
        anchor: const Offset(0.5, 0.72),
        icon: arrivalIcon,
        infoWindow: InfoWindow(
          title: '도착 지점 (${_distanceKm.toStringAsFixed(2)} km · $_cadence spm)',
        ),
      ),
    };
  }

  Future<void> _focusFinishedMapCamera() async {
    final controller = _finishedMapController;
    if (controller == null) return;
    final pts = _finishedMapPoints;
    if (pts.isEmpty) return;

    try {
      if (pts.length == 1) {
        await controller.animateCamera(
          CameraUpdate.newLatLngZoom(pts.first, 15.5),
        );
        return;
      }

      double minLat = pts.first.latitude;
      double maxLat = pts.first.latitude;
      double minLng = pts.first.longitude;
      double maxLng = pts.first.longitude;

      for (final p in pts) {
        if (p.latitude < minLat) minLat = p.latitude;
        if (p.latitude > maxLat) maxLat = p.latitude;
        if (p.longitude < minLng) minLng = p.longitude;
        if (p.longitude > maxLng) maxLng = p.longitude;
      }

      if ((maxLat - minLat).abs() < 0.0005 &&
          (maxLng - minLng).abs() < 0.0005) {
        await controller.animateCamera(
          CameraUpdate.newLatLngZoom(pts.last, 15.5),
        );
        return;
      }

      await controller.animateCamera(
        CameraUpdate.newLatLngBounds(
          LatLngBounds(
            southwest: LatLng(minLat, minLng),
            northeast: LatLng(maxLat, maxLng),
          ),
          36,
        ),
      );
    } catch (_) {}
  }

  Future<void> _startGpsTracking() async {
    if (!mounted || _phase != _RunPhase.running) return;
    await _positionSub?.cancel();
    await _trackerSub?.cancel();

    try {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!mounted || _phase != _RunPhase.running) return;
      if (!serviceEnabled) {
        if (mounted) {
          setState(() {
            _gpsStatusMessage = '위치(GPS)가 꺼져 있어요. 자동/테스트 버튼으로 확인 가능';
          });
        }
        return;
      }

      var permission = await Geolocator.checkPermission();
      if (!mounted || _phase != _RunPhase.running) return;
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (!mounted || _phase != _RunPhase.running) return;
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (mounted) {
          setState(() {
            _gpsStatusMessage = '위치 권한이 필요해요. 설정에서 위치 권한을 허용해 주세요';
          });
        }
        return;
      }

      if (mounted) {
        setState(() {
          _gpsStatusMessage = 'GPS 실시간 추적 중';
        });
      }

      _trackerSub = _trackerService.snapshotStream.listen((snap) {
        if (!mounted || _phase != _RunPhase.running) return;
        if (snap.latitude == null || snap.longitude == null) return;

        final nextPt = LatLng(snap.latitude!, snap.longitude!);
        setState(() {
          final addedMeters = _tryAppendGpsPoint(nextPt);
          if (addedMeters > 0) {
            _distanceMeters += addedMeters;
            _markMovingNow();
          }
          if (snap.spm > 0) {
            _cadence = snap.spm;
          }
        });
        _syncCharacterAnimation();
      });

      await _trackerService.startTracking(mockMode: false);

      final initialPos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.bestForNavigation,
          timeLimit: Duration(seconds: 6),
        ),
      );
      if (mounted &&
          _phase == _RunPhase.running &&
          initialPos.accuracy <= 30.0) {
        final startLatLng = LatLng(initialPos.latitude, initialPos.longitude);
        setState(() {
          _lastPosition = startLatLng;
          _recordedRoute
            ..clear()
            ..add(startLatLng);
          _myCurrentLocation = startLatLng;
          _lastAcceptedPointTime = DateTime.now();
        });
        _moveLiveCameraTo(
          startLatLng,
          bearing: initialPos.heading >= 0 ? initialPos.heading : null,
          force: true,
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _gpsStatusMessage = 'GPS 연결을 사용할 수 없는 환경입니다';
        });
      }
    }
  }

  void _startNewRun() {
    _clockTimer?.cancel();
    _motionIdleTimer?.cancel();
    _positionSub?.cancel();
    _idlePositionSub?.cancel();
    _trackerSub?.cancel();
    _liveMapController = null;
    _lastCameraMoveTime = null;
    _lastCameraTarget = null;

    final startPos = _myCurrentLocation ?? _lastPosition ?? _initialCenter;
    setState(() {
      _phase = _RunPhase.running;
      _elapsedSeconds = 0;
      _distanceMeters = 0.0;
      _elevationGainMeters = 0.0;
      _lastPosition = startPos;
      _myCurrentLocation = startPos;
      _lastAcceptedPointTime = DateTime.now();
      _bpm = 0;
      _cadence = 0;
      _isAutoSimulating = false;
      _isActivelyMoving = false;
      _simRouteIndex = 0;
      _gpsStatusMessage = null;
      _runTitle = '파크웨이 트레일 대시';
      _recordedRoute
        ..clear()
        ..add(startPos);
    });

    _syncCharacterAnimation();
    _resumeTimersAndTracking();
  }

  void _resumeTimersAndTracking() {
    _clockTimer?.cancel();
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _phase != _RunPhase.running) return;
      setState(() {
        _elapsedSeconds += 1;

        if (_enableTestSimControls && _isAutoSimulating) {
          _distanceMeters += 3.3;
          _elevationGainMeters += 3.3 * 0.0048;
          _bpm = 148 + (_elapsedSeconds % 9);
          _cadence = 170 + (_elapsedSeconds % 5);
          _markMovingNow();

          final base = _recordedRoute.isNotEmpty
              ? _recordedRoute.last
              : (_myCurrentLocation ?? _simTrackPoints.first);
          _simRouteIndex = (_simRouteIndex + 1) % _simTrackPoints.length;
          final waypoint = _simTrackPoints[_simRouteIndex];
          final nextLat =
              base.latitude + (waypoint.latitude - base.latitude) * 0.14;
          final nextLng =
              base.longitude + (waypoint.longitude - base.longitude) * 0.14;
          _appendSimulatedPoint(LatLng(nextLat, nextLng));
        }
      });
      _syncCharacterAnimation();
    });

    _startGpsTracking();
  }

  void _pauseRun() {
    _clockTimer?.cancel();
    _motionIdleTimer?.cancel();
    _positionSub?.cancel();
    _trackerSub?.cancel();
    unawaited(_trackerService.stopTracking());
    setState(() {
      _isActivelyMoving = false;
      _phase = _RunPhase.paused;
    });
    _syncCharacterAnimation();
  }

  void _resumeRun() {
    setState(() => _phase = _RunPhase.running);
    _syncCharacterAnimation();
    _resumeTimersAndTracking();
  }

  void _finishRun() {
    final distanceKm = _distanceMeters / 1000.0;
    final durationSeconds = _elapsedSeconds;
    final averagePace = distanceKm > 0 && durationSeconds > 0
        ? (durationSeconds / distanceKm).round()
        : 0;
    final routeJson = _recordedRoute
        .map(
          (point) => {'latitude': point.latitude, 'longitude': point.longitude},
        )
        .toList();

    _clockTimer?.cancel();
    _motionIdleTimer?.cancel();
    _positionSub?.cancel();
    _trackerSub?.cancel();
    unawaited(_trackerService.stopTracking());
    setState(() {
      _isAutoSimulating = false;
      _isActivelyMoving = false;
      _phase = _RunPhase.finished;
    });
    _syncCharacterAnimation();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusFinishedMapCamera();
    });

    if (distanceKm > 0 && durationSeconds > 0 && averagePace > 0) {
      unawaited(
        _submitRun(
          distanceKm: distanceKm,
          durationSeconds: durationSeconds,
          averagePace: averagePace,
          averageSpm: _cadence,
          routeJson: routeJson,
        ),
      );
    }
  }

  Future<void> _submitRun({
    required double distanceKm,
    required int durationSeconds,
    required int averagePace,
    required int averageSpm,
    required List<Map<String, double>> routeJson,
  }) async {
    setState(() => _isSubmittingRun = true);
    try {
      await ref
          .read(dioProvider)
          .post(
            ApiConstants.runs,
            data: {
              'runMode': 'FREE',
              'targetPace': null,
              'distanceKm': double.parse(distanceKm.toStringAsFixed(3)),
              'durationSec': durationSeconds,
              'avgPace': averagePace,
              'avgSpm': averageSpm,
              'routeJson': routeJson,
            },
          );
      await ref.read(mypageProvider.notifier).load();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('러닝 기록을 서버에 저장했습니다.')));
      }
    } on DioException catch (error) {
      final response = error.response?.data;
      final message = response is Map
          ? response['error']?.toString() ?? '러닝 기록 저장에 실패했습니다.'
          : '백엔드에 연결할 수 없습니다. 네트워크 주소와 서버 상태를 확인해주세요.';
      debugPrint('Run submission failed: $error');
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    } catch (error) {
      debugPrint('Run submission failed: $error');
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('러닝 기록 저장에 실패했습니다: $error')));
      }
    } finally {
      if (mounted) setState(() => _isSubmittingRun = false);
    }
  }

  void _resetToIdleMap() {
    _clockTimer?.cancel();
    _motionIdleTimer?.cancel();
    _positionSub?.cancel();
    _trackerSub?.cancel();
    _liveMapController = null;
    _finishedMapController = null;
    _idleMapController = Completer();
    _lastCameraMoveTime = null;
    _lastCameraTarget = null;
    setState(() {
      _phase = _RunPhase.idle;
      _elapsedSeconds = 0;
      _distanceMeters = 0.0;
      _elevationGainMeters = 0.0;
      _isAutoSimulating = false;
      _isActivelyMoving = false;
      _gpsStatusMessage = null;
      _recordedRoute.clear();
    });
    _syncCharacterAnimation();
    _startIdleLocationPreview();
  }

  void _simulateRunStep({required double metersToAdd, int secondsToAdd = 0}) {
    setState(() {
      _distanceMeters += metersToAdd;
      _elapsedSeconds += secondsToAdd;
      _elevationGainMeters += metersToAdd * 0.0048;
      _bpm = 148 + (_elapsedSeconds % 9);
      _cadence = 170 + (_elapsedSeconds % 5);
      _markMovingNow();

      final stepsToAdd = ((metersToAdd / 1000.0) * 16).round().clamp(1, 24);
      for (int i = 0; i < stepsToAdd; i++) {
        _simRouteIndex = (_simRouteIndex + 1) % _simTrackPoints.length;
        final base = _recordedRoute.isNotEmpty
            ? _recordedRoute.last
            : (_myCurrentLocation ?? _simTrackPoints.first);
        final target = _simTrackPoints[_simRouteIndex];
        final nextPt = LatLng(
          base.latitude + (target.latitude - base.latitude) * 0.14,
          base.longitude + (target.longitude - base.longitude) * 0.14,
        );
        _appendSimulatedPoint(nextPt);
      }
    });
    _syncCharacterAnimation();
  }

  Widget _buildLiveMapBackground() {
    final centerTarget =
        _myCurrentLocation ??
        (_recordedRoute.isNotEmpty ? _recordedRoute.last : _initialCenter);
    return Stack(
      fit: StackFit.expand,
      children: [
        GoogleMap(
          initialCameraPosition: CameraPosition(
            target: centerTarget,
            zoom: _liveCameraZoom,
            tilt: 35.0,
            bearing: _currentBearing,
          ),
          style: _pokemonGoMapStyle,
          buildingsEnabled: true,
          myLocationEnabled: false,
          myLocationButtonEnabled: false,
          zoomControlsEnabled: false,
          compassEnabled: false,
          mapToolbarEnabled: false,
          markers: _buildLiveMapMarkers(),
          polylines: _buildLiveRunPolylines(),
          onMapCreated: (controller) {
            _liveMapController = controller;
            _moveLiveCameraTo(
              centerTarget,
              bearing: _currentBearing,
              force: true,
            );
          },
        ),
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.black.withValues(alpha: 0.28),
                  Colors.black.withValues(alpha: 0.08),
                  Colors.black.withValues(alpha: 0.34),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  double get _distanceKm => _distanceMeters / 1000.0;

  /// 1km 단위 체크포인트 기준 계산
  double get _checkpointProgress {
    final rem = _distanceKm % _checkpointIntervalKm;
    return (rem / _checkpointIntervalKm).clamp(0.0, 1.0);
  }

  int get _checkpointsCleared => (_distanceKm / _checkpointIntervalKm).floor();

  int get _currentCheckpointNumber => _checkpointsCleared + 1;

  double get _nextCheckpointTargetKm =>
      _currentCheckpointNumber * _checkpointIntervalKm;

  double get _remainingToCheckpointKm =>
      (_nextCheckpointTargetKm - _distanceKm).clamp(0.0, _checkpointIntervalKm);

  String get _formattedDuration {
    final hours = _elapsedSeconds ~/ 3600;
    final mins = (_elapsedSeconds % 3600) ~/ 60;
    final secs = _elapsedSeconds % 60;
    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
    }
    return '${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }

  String get _formattedPace {
    if (_distanceKm < 0.01 || _elapsedSeconds < 2) return '5\'18\'\'';
    final secPerKm = (_elapsedSeconds / _distanceKm).round();
    final min = secPerKm ~/ 60;
    final sec = secPerKm % 60;
    return '$min\'${sec.toString().padLeft(2, '0')}\'\'';
  }

  int get _calories => (_distanceKm * 65).round();

  @override
  Widget build(BuildContext context) {
    switch (_phase) {
      case _RunPhase.idle:
        return _buildIdleMapView(context);
      case _RunPhase.running:
        return _buildRunningGameView(context);
      case _RunPhase.paused:
        return _buildPausedGameView(context);
      case _RunPhase.finished:
        return _buildFinishedSummaryView(context);
    }
  }

  Widget _buildIdleMapView(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);
    final startCameraTarget =
        _myCurrentLocation ?? _lastPosition ?? _initialCenter;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: const Color(0xFF6EC94B),
        body: SizedBox(
          width: screenSize.width,
          height: screenSize.height,
          child: Stack(
            fit: StackFit.expand,
            children: [
              GoogleMap(
                initialCameraPosition: CameraPosition(
                  target: startCameraTarget,
                  zoom: _idleCameraZoom,
                  tilt: 38.0,
                  bearing: 12.0,
                ),
                style: _pokemonGoMapStyle,
                buildingsEnabled: true,
                myLocationEnabled: false,
                myLocationButtonEnabled: false,
                zoomControlsEnabled: false,
                compassEnabled: false,
                mapToolbarEnabled: false,
                markers: _buildIdleMapMarkers(),
                onMapCreated: (controller) {
                  if (!_idleMapController.isCompleted) {
                    _idleMapController.complete(controller);
                  }
                  if (_myCurrentLocation != null) {
                    _moveIdleCameraTo(_myCurrentLocation!);
                  }
                },
              ),
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                height: 110,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.35),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 140,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.bottomCenter,
                        end: Alignment.topCenter,
                        colors: [
                          Colors.black.withValues(alpha: 0.45),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 0,
                left: 0,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 16, top: 14),
                    child: Material(
                      color: const Color(0xFF1E2623).withValues(alpha: 0.88),
                      shape: CircleBorder(
                        side: BorderSide(
                          color: const Color(0xFFFFCA28)
                              .withValues(alpha: 0.35),
                          width: 1,
                        ),
                      ),
                      elevation: 4,
                      shadowColor: Colors.black54,
                      child: InkWell(
                        onTap: () {
                          if (context.canPop()) {
                            context.pop();
                          } else {
                            context.go('/home');
                          }
                        },
                        customBorder: const CircleBorder(),
                        child: const SizedBox(
                          width: 44,
                          height: 44,
                          child: Icon(
                            Icons.arrow_back_rounded,
                            size: 22,
                            color: Color(0xFFFFE082),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 36),
                    child: Center(
                      child: GestureDetector(
                        onTap: _startNewRun,
                        child: Container(
                          width: 84,
                          height: 84,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: const LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [Color(0xFFFFB74D), Color(0xFFE85D2A)],
                            ),
                            border: Border.all(
                              color: const Color(0xFFFFE082)
                                  .withValues(alpha: 0.65),
                              width: 2,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFFFFA000)
                                    .withValues(alpha: 0.45),
                                blurRadius: 20,
                                spreadRadius: 2,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: const Center(
                            child: Padding(
                              padding: EdgeInsets.only(left: 5),
                              child: Icon(
                                Icons.play_arrow_rounded,
                                color: Colors.white,
                                size: 46,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRunningGameView(BuildContext context) {
    final pct = (_checkpointProgress * 100).round();
    final motion = _currentCharacterMotion;
    final targetLabel = _nextCheckpointTargetKm.toStringAsFixed(0);
    final remainLabel = _remainingToCheckpointKm.toStringAsFixed(2);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: const Color(0xFF476A46),
        body: Stack(
          fit: StackFit.expand,
          children: [
            _buildLiveMapBackground(),
            AnimatedBuilder(
              animation: _runnerAnimController,
              builder: (context, child) {
                return IgnorePointer(
                  child: CustomPaint(
                    painter: _CharacterStagePainter(
                      motion: motion,
                      phaseT: _runnerAnimController.value,
                      yRatio: 0.56,
                    ),
                  ),
                );
              },
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 10,
                ),
                child: Column(
                  children: [
                    _OutlinedTitleText(_runTitle, fontSize: 18),
                    if (_gpsStatusMessage != null) ...[
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          _gpsStatusMessage!,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFFFFE082),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    _OutlinedStatText(
                      _distanceKm.toStringAsFixed(2),
                      fontSize: 62,
                    ),
                    const _OutlinedStatText('km', fontSize: 24),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _OutlinedStatText('페이스 $_formattedPace', fontSize: 22),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: Colors.black.withValues(alpha: 0.35),
                            border: Border.all(
                              color: const Color(0xFFFFCA28),
                              width: 1.5,
                            ),
                          ),
                          child: const Icon(
                            Icons.timer_outlined,
                            size: 16,
                            color: Color(0xFFFFCA28),
                          ),
                        ),
                      ],
                    ),
                    const Spacer(),
                    if (_enableTestSimControls) _buildCompactSimBar(),
                    const SizedBox(height: 10),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Icon(
                                    Icons.flag_rounded,
                                    color: Color(0xFFFF5A4E),
                                    size: 20,
                                  ),
                                  const SizedBox(width: 6),
                                  _OutlinedStatText(
                                    '$_currentCheckpointNumber차 체크포인트 (${targetLabel}km · ${remainLabel}km 남음)',
                                    fontSize: 14,
                                  ),
                                  const Spacer(),
                                  const Icon(
                                    Icons.star_rounded,
                                    color: Color(0xFFFFCA28),
                                    size: 22,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              _CheckpointProgressBar(
                                progress: _checkpointProgress,
                                label: '$pct%',
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        GestureDetector(
                          onTap: _pauseRun,
                          child: Container(
                            width: 78,
                            height: 78,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(20),
                              gradient: const LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [Color(0xFF9EA7A2), Color(0xFF6B7570)],
                              ),
                              border: Border.all(
                                color: const Color(0xFFE8EFEA),
                                width: 2.5,
                              ),
                              boxShadow: const [
                                BoxShadow(
                                  color: Colors.black45,
                                  blurRadius: 10,
                                  offset: Offset(0, 4),
                                ),
                              ],
                            ),
                            child: const Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.pause_rounded,
                                  color: Colors.white,
                                  size: 32,
                                ),
                                _OutlinedStatText('일시정지', fontSize: 12),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPausedGameView(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: const Color(0xFF476A46),
        body: Stack(
          fit: StackFit.expand,
          children: [
            _buildLiveMapBackground(),
            IgnorePointer(
              child: CustomPaint(
                painter: _CharacterStagePainter(
                  motion: _CharacterMotion.sittingResting,
                  phaseT: 0.0,
                  yRatio: 0.68,
                ),
              ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 10,
                ),
                child: Column(
                  children: [
                    _OutlinedTitleText(_runTitle, fontSize: 17),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(24),
                        gradient: const LinearGradient(
                          colors: [Color(0xFFD5A97E), Color(0xFF9F714A)],
                        ),
                        border: Border.all(
                          color: const Color(0xFFF6DEB8),
                          width: 2,
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Colors.black45,
                            blurRadius: 8,
                            offset: Offset(0, 3),
                          ),
                        ],
                      ),
                      child: const _OutlinedTitleText('운동 일시정지', fontSize: 22),
                    ),
                    const SizedBox(height: 10),
                    _FrostedTrailCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 18,
                        vertical: 10,
                      ),
                      child: Column(
                        children: [
                          const Text(
                            '이동 거리',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFFF7E4B5),
                              letterSpacing: 0.8,
                            ),
                          ),
                          _OutlinedStatText(
                            _distanceKm.toStringAsFixed(2),
                            fontSize: 44,
                          ),
                          const _OutlinedStatText('km', fontSize: 18),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _FrostedTrailCard(
                            child: Column(
                              children: [
                                const Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      '페이스',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w900,
                                        color: Color(0xFFF7E4B5),
                                      ),
                                    ),
                                    SizedBox(width: 4),
                                    Icon(
                                      Icons.directions_run_rounded,
                                      size: 16,
                                      color: Color(0xFF64FFDA),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                _OutlinedStatText(_formattedPace, fontSize: 24),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 84),
                        Expanded(
                          child: _FrostedTrailCard(
                            child: Column(
                              children: [
                                const Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      '시간',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w900,
                                        color: Color(0xFFF7E4B5),
                                      ),
                                    ),
                                    SizedBox(width: 4),
                                    Icon(
                                      Icons.timer_outlined,
                                      size: 16,
                                      color: Color(0xFFFFCA28),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                _OutlinedStatText(
                                  _formattedDuration,
                                  fontSize: 24,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _FrostedTrailCard(
                            child: Column(
                              children: [
                                const Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      '칼로리',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w900,
                                        color: Color(0xFFF7E4B5),
                                      ),
                                    ),
                                    SizedBox(width: 4),
                                    Icon(
                                      Icons.local_fire_department_rounded,
                                      size: 16,
                                      color: Color(0xFFFF7043),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                _OutlinedStatText(
                                  '$_calories kcal',
                                  fontSize: 22,
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 72),
                        Expanded(
                          child: _FrostedTrailCard(
                            child: Column(
                              children: [
                                const Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Text(
                                      '고도 상승',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w900,
                                        color: Color(0xFFF7E4B5),
                                      ),
                                    ),
                                    SizedBox(width: 4),
                                    Icon(
                                      Icons.terrain_rounded,
                                      size: 16,
                                      color: Color(0xFF81D4FA),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                _OutlinedStatText(
                                  '+${_elevationGainMeters.round()} m',
                                  fontSize: 22,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    SizedBox(
                      width: 215,
                      child: _FrostedTrailCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        child: Column(
                          children: [
                            const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  '심박수',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFFF7E4B5),
                                  ),
                                ),
                                SizedBox(width: 4),
                                Icon(
                                  Icons.favorite_rounded,
                                  size: 15,
                                  color: Color(0xFFFF5252),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            _OutlinedStatText(
                              _bpm > 0 ? '$_bpm BPM' : '148 BPM',
                              fontSize: 22,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const Spacer(),
                    Row(
                      children: [
                        Expanded(
                          flex: 4,
                          child: GestureDetector(
                            onTap: _finishRun,
                            child: Container(
                              height: 66,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(18),
                                gradient: const LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Color(0xFF6B7772),
                                    Color(0xFF3E4844),
                                  ],
                                ),
                                border: Border.all(
                                  color: const Color(0xFF90A4AE),
                                  width: 2,
                                ),
                              ),
                              child: const Center(
                                child: _OutlinedStatText('종료', fontSize: 22),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 6,
                          child: GestureDetector(
                            onTap: _resumeRun,
                            child: Container(
                              height: 66,
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(18),
                                gradient: const LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Color(0xFFFFE066),
                                    Color(0xFFFFA000),
                                  ],
                                ),
                                border: Border.all(
                                  color: const Color(0xFFFFF59D),
                                  width: 2.5,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFFFFB300)
                                        .withValues(alpha: 0.45),
                                    blurRadius: 12,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: const Center(
                                child: _OutlinedStatText('재개', fontSize: 24),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFinishedSummaryView(BuildContext context) {
    final mapCenter = _finishedMapPoints.last;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: const Color(0xFF2B4733),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const _OutlinedTitleText('운동 완료', fontSize: 19),
                _OutlinedTitleText(_runTitle, fontSize: 14),
                if (_isSubmittingRun) ...[
                  const SizedBox(height: 8),
                  const LinearProgressIndicator(),
                  const SizedBox(height: 8),
                  const Text(
                    '러닝 기록 저장 중',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white),
                  ),
                ],
                const SizedBox(height: 8),
                Container(
                  height: 265,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: const Color(0xFFE7D39A).withValues(alpha: 0.8),
                      width: 2,
                    ),
                    boxShadow: const [
                      BoxShadow(
                        color: Colors.black45,
                        blurRadius: 10,
                        offset: Offset(0, 4),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        GoogleMap(
                          initialCameraPosition: CameraPosition(
                            target: mapCenter,
                            zoom: 15.5,
                          ),
                          style: _darkTerrainMapStyle,
                          myLocationEnabled: false,
                          myLocationButtonEnabled: false,
                          zoomControlsEnabled: false,
                          compassEnabled: false,
                          mapToolbarEnabled: false,
                          scrollGesturesEnabled: false,
                          zoomGesturesEnabled: false,
                          rotateGesturesEnabled: false,
                          tiltGesturesEnabled: false,
                          polylines: _buildFinishedPolylines(),
                          markers: _buildFinishedMarkers(),
                          onMapCreated: (controller) {
                            _finishedMapController = controller;
                            _focusFinishedMapCamera();
                          },
                        ),
                        Positioned(
                          top: 10,
                          left: 12,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF142018)
                                  .withValues(alpha: 0.84),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: const Color(0xFFFFCA28)
                                    .withValues(alpha: 0.5),
                              ),
                            ),
                            child: Text(
                              '도착 거리 ${_distanceKm.toStringAsFixed(2)} km',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFFFFE082),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                _FrostedTrailCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      const Text(
                        '도착 거리',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFFF7E4B5),
                        ),
                      ),
                      const SizedBox(width: 10),
                      _OutlinedStatText(
                        _distanceKm.toStringAsFixed(2),
                        fontSize: 28,
                      ),
                      const SizedBox(width: 4),
                      const _OutlinedStatText('km', fontSize: 15),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _FrostedTrailCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        child: Column(
                          children: [
                            const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  '페이스',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFFF7E4B5),
                                  ),
                                ),
                                SizedBox(width: 4),
                                Icon(
                                  Icons.directions_run_rounded,
                                  size: 15,
                                  color: Color(0xFF64FFDA),
                                ),
                              ],
                            ),
                            const SizedBox(height: 1),
                            _OutlinedStatText(_formattedPace, fontSize: 20),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _FrostedTrailCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        child: Column(
                          children: [
                            const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  '시간',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFFF7E4B5),
                                  ),
                                ),
                                SizedBox(width: 4),
                                Icon(
                                  Icons.timer_outlined,
                                  size: 15,
                                  color: Color(0xFFFFCA28),
                                ),
                              ],
                            ),
                            const SizedBox(height: 1),
                            _OutlinedStatText(_formattedDuration, fontSize: 20),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _FrostedTrailCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        child: Column(
                          children: [
                            const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  '칼로리',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFFF7E4B5),
                                  ),
                                ),
                                SizedBox(width: 4),
                                Icon(
                                  Icons.local_fire_department_rounded,
                                  size: 15,
                                  color: Color(0xFFFF7043),
                                ),
                              ],
                            ),
                            const SizedBox(height: 1),
                            _OutlinedStatText('$_calories kcal', fontSize: 20),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _FrostedTrailCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        child: Column(
                          children: [
                            const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  '고도 상승',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w900,
                                    color: Color(0xFFF7E4B5),
                                  ),
                                ),
                                SizedBox(width: 4),
                                Icon(
                                  Icons.terrain_rounded,
                                  size: 15,
                                  color: Color(0xFF81D4FA),
                                ),
                              ],
                            ),
                            const SizedBox(height: 1),
                            _OutlinedStatText(
                              '+${_elevationGainMeters.round()} m',
                              fontSize: 20,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                _FrostedTrailCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  child: Column(
                    children: [
                      const Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            '통과 체크포인트 (1km 단위)',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFFF7E4B5),
                            ),
                          ),
                          SizedBox(width: 4),
                          Icon(
                            Icons.flag_rounded,
                            size: 15,
                            color: Color(0xFFFF5252),
                          ),
                        ],
                      ),
                      const SizedBox(height: 1),
                      _OutlinedStatText(
                        '$_checkpointsCleared / $_currentCheckpointNumber',
                        fontSize: 20,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 56,
                  child: GestureDetector(
                    onTap: _resetToIdleMap,
                    child: Container(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        gradient: const LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Color(0xFFFFE066), Color(0xFFFFA000)],
                        ),
                        border: Border.all(
                          color: const Color(0xFFFFF59D),
                          width: 2.5,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFFFFB300)
                                .withValues(alpha: 0.45),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: const Center(
                        child: _OutlinedStatText('완료', fontSize: 22),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCompactSimBar() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: const Color(0xFF14241A).withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFFFFCA28).withValues(alpha: 0.4),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            '자동',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: Color(0xFFFFE082),
            ),
          ),
          SizedBox(
            height: 22,
            child: Switch.adaptive(
              value: _isAutoSimulating,
              activeTrackColor: const Color(0xFFFFB300),
              onChanged: (v) {
                setState(() {
                  _isAutoSimulating = v;
                  if (v) {
                    _markMovingNow();
                  } else {
                    _isActivelyMoving = false;
                  }
                });
                _syncCharacterAnimation();
              },
            ),
          ),
          const SizedBox(width: 4),
          _TempSimChip(
            label: '+0.25km',
            onTap: () => _simulateRunStep(metersToAdd: 250, secondsToAdd: 80),
          ),
          const SizedBox(width: 6),
          _TempSimChip(
            label: '+1.00km',
            onTap: () => _simulateRunStep(metersToAdd: 1000, secondsToAdd: 315),
          ),
        ],
      ),
    );
  }
}

class _CharacterStagePainter extends CustomPainter {
  final _CharacterMotion motion;
  final double phaseT;
  final double yRatio;
  final double scale;

  _CharacterStagePainter({
    required this.motion,
    required this.phaseT,
    required this.yRatio,
    this.scale = 1.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * yRatio);
    final isRunning = motion == _CharacterMotion.runningInPlace;
    final isSitting = motion == _CharacterMotion.sittingResting;

    if (isSitting) {
      _drawBench(canvas, center + Offset(0, 26 * scale));
    }

    final angle = phaseT * math.pi * 2;
    final strideSin = isRunning ? math.sin(angle) : 0.0;
    final strideCos = isRunning ? math.cos(angle) : 0.0;

    final runBounceY = isRunning ? -(strideSin * strideSin) * 3.2 * scale : 0.0;
    final forwardLeanAngle = isRunning ? 0.11 + strideCos * 0.025 : 0.0;

    canvas.drawOval(
      Rect.fromCenter(
        center: center + Offset(strideSin * 2.5 * scale, 38 * scale),
        width: (isRunning ? 64 + strideSin.abs() * 8 : 74) * scale,
        height: 15 * scale,
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.28),
    );

    if (isRunning) {
      _drawRunningDust(
        canvas,
        center + Offset(0, 36 * scale),
        strideSin,
        strideCos,
      );
    }

    final outline = Paint()
      ..color = const Color(0xFF2B1C10)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.8 * scale;
    final fur = Paint()..color = const Color(0xFFF5A43B);
    final furDark = Paint()..color = const Color(0xFFD97C22);
    final cream = Paint()..color = const Color(0xFFFFF8E7);
    final scarf = Paint()..color = const Color(0xFFD6453D);
    final hat = Paint()..color = const Color(0xFFD4A36A);

    canvas.save();
    canvas.translate(center.dx, center.dy + runBounceY);
    canvas.scale(scale);
    canvas.rotate(forwardLeanAngle);

    final tailOffset = isRunning
        ? Offset(28 + strideCos * 2.2, 6 + strideSin * 4.5)
        : const Offset(28, 6);
    canvas.drawCircle(tailOffset, 15, furDark);
    canvas.drawCircle(tailOffset, 15, outline);
    canvas.drawCircle(tailOffset + const Offset(7, -2), 7, cream);

    final legPaint = Paint()
      ..color = const Color(0xFFD97C22)
      ..strokeWidth = 9
      ..strokeCap = StrokeCap.round;

    if (isRunning) {
      final leftFoot = Offset(
        -8 + strideSin * 15.0,
        34 - math.max(0.0, strideCos) * 5.0,
      );
      final rightFoot = Offset(
        8 - strideSin * 15.0,
        34 - math.max(0.0, -strideCos) * 5.0,
      );
      canvas.drawLine(const Offset(-7, 20), leftFoot, legPaint);
      canvas.drawLine(const Offset(7, 20), rightFoot, legPaint);
    } else {
      canvas.drawLine(const Offset(-9, 20), const Offset(-13, 34), legPaint);
      canvas.drawLine(const Offset(9, 20), const Offset(13, 34), legPaint);
    }

    final armPaint = Paint()
      ..color = const Color(0xFFF5A43B)
      ..strokeWidth = 7.5
      ..strokeCap = StrokeCap.round;

    if (isRunning) {
      final leftHand = Offset(-18 - strideSin * 11.0, 12 - strideCos * 5.5);
      final rightHand = Offset(18 + strideSin * 11.0, 12 + strideCos * 5.5);
      canvas.drawLine(const Offset(-15, 5), leftHand, armPaint);
      canvas.drawLine(const Offset(15, 5), rightHand, armPaint);
    } else {
      canvas.drawLine(const Offset(-16, 5), const Offset(-21, 14), armPaint);
      canvas.drawLine(const Offset(16, 5), const Offset(21, 14), armPaint);
    }

    final bodyRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: const Offset(0, 9), width: 40, height: 30),
      const Radius.circular(15),
    );
    canvas.drawRRect(bodyRect, fur);
    canvas.drawRRect(bodyRect, outline);

    final scarfRect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: const Offset(0, -4), width: 42, height: 12),
      const Radius.circular(6),
    );
    canvas.drawRRect(scarfRect, scarf);
    canvas.drawRRect(scarfRect, outline);

    if (isRunning) {
      final ribbonPath = Path()
        ..moveTo(16, -5)
        ..quadraticBezierTo(27, -6 + strideSin * 4.5, 35, -1 + strideCos * 5.5)
        ..lineTo(31, 6 + strideCos * 5.5)
        ..quadraticBezierTo(23, 1 + strideSin * 4.5, 15, 1)
        ..close();
      canvas.drawPath(ribbonPath, scarf);
      canvas.drawPath(ribbonPath, outline);
    }

    canvas.drawCircle(const Offset(0, -21), 21, fur);
    canvas.drawCircle(const Offset(0, -21), 21, outline);

    canvas.drawCircle(const Offset(-15, -36), 8, furDark);
    canvas.drawCircle(const Offset(-15, -36), 8, outline);
    canvas.drawCircle(const Offset(15, -36), 8, furDark);
    canvas.drawCircle(const Offset(15, -36), 8, outline);

    canvas.drawOval(
      Rect.fromCenter(center: const Offset(0, -34), width: 48, height: 12),
      hat,
    );
    canvas.drawOval(
      Rect.fromCenter(center: const Offset(0, -34), width: 48, height: 12),
      outline,
    );
    final dome = RRect.fromRectAndRadius(
      Rect.fromCenter(center: const Offset(0, -41), width: 28, height: 14),
      const Radius.circular(7),
    );
    canvas.drawRRect(dome, hat);
    canvas.drawRRect(dome, outline);

    final eyePaint = Paint()..color = const Color(0xFF222222);
    if (isSitting) {
      canvas.drawArc(
        Rect.fromCenter(center: const Offset(-7, -21), width: 9, height: 5),
        0,
        math.pi,
        false,
        eyePaint
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4,
      );
      canvas.drawArc(
        Rect.fromCenter(center: const Offset(7, -21), width: 9, height: 5),
        0,
        math.pi,
        false,
        eyePaint
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: const Offset(-14, 9), width: 13, height: 18),
          const Radius.circular(4),
        ),
        cream,
      );
    } else {
      canvas.drawCircle(const Offset(-7, -21), 2.6, eyePaint);
      canvas.drawCircle(const Offset(7, -21), 2.6, eyePaint);
    }

    canvas.restore();
  }

  void _drawRunningDust(
    Canvas canvas,
    Offset footBase,
    double strideSin,
    double strideCos,
  ) {
    final puffAlpha = (0.20 + strideCos.abs() * 0.28).clamp(0.15, 0.48);
    final dustPaint = Paint()
      ..color = const Color(0xFFF3E5AB).withValues(alpha: puffAlpha);

    canvas.drawCircle(
      footBase +
          Offset(
            (-16 - strideSin * 6) * scale,
            (-2 - strideCos.abs() * 4) * scale,
          ),
      4.2 * scale,
      dustPaint,
    );
    canvas.drawCircle(
      footBase +
          Offset(
            (-24 - strideSin * 8) * scale,
            (2 - strideSin.abs() * 3) * scale,
          ),
      3.0 * scale,
      dustPaint,
    );
  }

  void _drawBench(Canvas canvas, Offset pos) {
    final wood = Paint()..color = const Color(0xFF9C663B);
    final darkWood = Paint()..color = const Color(0xFF6D4323);
    final outline = Paint()
      ..color = const Color(0xFF2B1C10)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.6 * scale;

    final seat = RRect.fromRectAndRadius(
      Rect.fromCenter(center: pos, width: 98 * scale, height: 20 * scale),
      Radius.circular(6 * scale),
    );
    canvas.drawRRect(seat, wood);
    canvas.drawRRect(seat, outline);

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: pos + Offset(-36 * scale, 16 * scale),
          width: 11 * scale,
          height: 18 * scale,
        ),
        Radius.circular(3 * scale),
      ),
      darkWood,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: pos + Offset(36 * scale, 16 * scale),
          width: 11 * scale,
          height: 18 * scale,
        ),
        Radius.circular(3 * scale),
      ),
      darkWood,
    );
  }

  @override
  bool shouldRepaint(covariant _CharacterStagePainter oldDelegate) {
    return oldDelegate.motion != motion ||
        oldDelegate.phaseT != phaseT ||
        oldDelegate.yRatio != yRatio ||
        oldDelegate.scale != scale;
  }
}

class _FrostedTrailCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const _FrostedTrailCard({
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: const Color(0xFF8A9A5B).withValues(alpha: 0.56),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: const Color(0xFFE7D39A).withValues(alpha: 0.72),
          width: 2,
        ),
        boxShadow: const [
          BoxShadow(color: Colors.black38, blurRadius: 8, offset: Offset(0, 3)),
        ],
      ),
      child: child,
    );
  }
}

class _CheckpointProgressBar extends StatelessWidget {
  final double progress;
  final String label;

  const _CheckpointProgressBar({required this.progress, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 28,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: const Color(0xFF233326).withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFF6DEB8), width: 2),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: progress.clamp(0.0, 1.0),
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  gradient: const LinearGradient(
                    colors: [Color(0xFFFFD54F), Color(0xFFFFA000)],
                  ),
                ),
              ),
            ),
          ),
          _OutlinedStatText(label, fontSize: 14),
        ],
      ),
    );
  }
}

class _OutlinedTitleText extends StatelessWidget {
  final String text;
  final double fontSize;

  const _OutlinedTitleText(this.text, {required this.fontSize});

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: fontSize,
        fontWeight: FontWeight.w900,
        color: const Color(0xFFFFE599),
        letterSpacing: 0.6,
        shadows: const [
          Shadow(color: Color(0xFF2B1C10), offset: Offset(0, 2), blurRadius: 2),
          Shadow(
            color: Color(0xFF2B1C10),
            offset: Offset(1.5, 0),
            blurRadius: 0,
          ),
          Shadow(
            color: Color(0xFF2B1C10),
            offset: Offset(-1.5, 0),
            blurRadius: 0,
          ),
        ],
      ),
    );
  }
}

class _OutlinedStatText extends StatelessWidget {
  final String text;
  final double fontSize;

  const _OutlinedStatText(this.text, {required this.fontSize});

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(
        fontSize: fontSize,
        fontWeight: FontWeight.w900,
        color: Colors.white,
        height: 1.08,
        shadows: const [
          Shadow(
            color: Color(0xFF24180E),
            offset: Offset(0, 2.5),
            blurRadius: 2,
          ),
          Shadow(
            color: Color(0xFF24180E),
            offset: Offset(1.8, 0),
            blurRadius: 0,
          ),
          Shadow(
            color: Color(0xFF24180E),
            offset: Offset(-1.8, 0),
            blurRadius: 0,
          ),
          Shadow(
            color: Color(0xFF24180E),
            offset: Offset(0, -1.5),
            blurRadius: 0,
          ),
        ],
      ),
    );
  }
}

class _TempSimChip extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _TempSimChip({required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: const Color(0xFF111111),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: const Color(0xFFFFCA28).withValues(alpha: 0.45),
          ),
        ),
        child: Text(
          label,
          style: const TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w800,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}
