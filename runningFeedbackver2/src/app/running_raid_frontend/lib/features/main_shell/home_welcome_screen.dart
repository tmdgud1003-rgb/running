import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:intl/intl.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';

import '../auth/providers/auth_provider.dart';
import '../mypage/providers/mypage_provider.dart';
import '../running/services/running_tracker_service.dart';

class HomeWelcomeScreen extends ConsumerStatefulWidget {
  const HomeWelcomeScreen({super.key});

  @override
  ConsumerState<HomeWelcomeScreen> createState() => _HomeWelcomeScreenState();
}

class _HomeWelcomeScreenState extends ConsumerState<HomeWelcomeScreen> {
  bool _autoCheckInAttempted = false;
  bool _isAutoCheckInRunning = false;
  late bool _showCalendarOverlay;
  bool _isMenuOpen = false;
  bool _hasCenteredOnce = false;

  late DateTime _now;
  Timer? _clockTimer;

  GoogleMapController? _mapController;
  StreamSubscription<Position>? _locationSub;
  StreamSubscription<TrackingSnapshot>? _trackerSub;
  final RunningTrackerService _trackerService = RunningTrackerService();

  double _currentBearing = 25.0;
  BitmapDescriptor? _raidBadgeIcon;
  BitmapDescriptor? _runnerArrowIcon;

  // 기본 중심 좌표 (초기 fallback, 실시간 위치 수신 시 갱신됨)
  static const LatLng _fallbackRunnerPosition = LatLng(35.1456, 129.0072);
  LatLng _runnerPosition = _fallbackRunnerPosition;

  // 인근 보스 레이드 타워 좌표
  static const LatLng _raidSpot = LatLng(35.1463, 129.0086);

  static const CameraPosition _initialCamera = CameraPosition(
    target: _fallbackRunnerPosition,
    zoom: 17.2,
    tilt: 45.0,
    bearing: 25.0,
  );

  bool get _supportsGoogleMaps =>
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  // 상점/대중교통 아이콘 숨김 + 주요 도로 화이트 + 샛길 오렌지 강조 (weight는 정수만 사용)
  static const String _forzaWorldMapStyle = '''
  [
    {"elementType": "labels.icon", "stylers": [{"visibility": "off"}]},
    {"elementType": "labels.text.fill", "stylers": [{"color": "#F5F7FA"}]},
    {"elementType": "labels.text.stroke", "stylers": [{"color": "#1B241E"}, {"weight": 3}]},
    {"featureType": "poi", "stylers": [{"visibility": "off"}]},
    {"featureType": "transit", "stylers": [{"visibility": "off"}]},
    {"featureType": "road.highway", "elementType": "geometry.fill", "stylers": [{"color": "#FFFFFF"}]},
    {"featureType": "road.highway", "elementType": "geometry.stroke", "stylers": [{"color": "#263238"}, {"weight": 2}]},
    {"featureType": "road.arterial", "elementType": "geometry.fill", "stylers": [{"color": "#F4F6F8"}]},
    {"featureType": "road.arterial", "elementType": "geometry.stroke", "stylers": [{"color": "#2B3630"}, {"weight": 2}]},
    {"featureType": "road.local", "elementType": "geometry.fill", "stylers": [{"color": "#E65C2E"}]},
    {"featureType": "road.local", "elementType": "geometry.stroke", "stylers": [{"color": "#261A14"}, {"weight": 1}]}
  ]
  ''';

  Set<Circle> _buildCircles() {
    return {
      Circle(
        circleId: const CircleId('runner_radar_outer'),
        center: _runnerPosition,
        radius: 48,
        fillColor: Colors.white.withValues(alpha: 0.10),
        strokeColor: Colors.white.withValues(alpha: 0.75),
        strokeWidth: 2,
      ),
      Circle(
        circleId: const CircleId('raid_boss_zone'),
        center: _raidSpot,
        radius: 42,
        fillColor: const Color(0xFFE53935).withValues(alpha: 0.18),
        strokeColor: const Color(0xFFFFB300),
        strokeWidth: 2,
      ),
    };
  }

  Set<Polyline> _buildPolylines() {
    final midPoint = LatLng(
      (_runnerPosition.latitude + _raidSpot.latitude) / 2,
      (_runnerPosition.longitude + _raidSpot.longitude) / 2,
    );
    final routePoints = [_runnerPosition, midPoint, _raidSpot];

    return {
      Polyline(
        polylineId: const PolylineId('quest_route_border'),
        color: const Color(0xFF1E262C),
        width: 10,
        jointType: JointType.round,
        startCap: Cap.roundCap,
        endCap: Cap.roundCap,
        points: routePoints,
      ),
      Polyline(
        polylineId: const PolylineId('quest_route_core'),
        color: const Color(0xFFFF6D3B),
        width: 6,
        jointType: JointType.round,
        startCap: Cap.roundCap,
        endCap: Cap.roundCap,
        points: routePoints,
      ),
    };
  }

  Set<Marker> _buildMarkers() {
    final raidIcon =
        _raidBadgeIcon ??
        BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed);
    final arrowIcon =
        _runnerArrowIcon ??
        BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure);

    final distanceMeters = Geolocator.distanceBetween(
      _runnerPosition.latitude,
      _runnerPosition.longitude,
      _raidSpot.latitude,
      _raidSpot.longitude,
    ).round();

    return {
      Marker(
        markerId: const MarkerId('my_runner_marker'),
        position: _runnerPosition,
        anchor: const Offset(0.5, 0.5),
        rotation: _currentBearing,
        infoWindow: InfoWindow(
          title: '🏃 내 위치 (탐색 중)',
          snippet: '주변 보스 레이드 구역까지 ${distanceMeters}m',
        ),
        icon: arrowIcon,
      ),
      Marker(
        markerId: const MarkerId('raid_boss_tower'),
        position: _raidSpot,
        anchor: const Offset(0.5, 0.5),
        infoWindow: const InfoWindow(
          title: '🔥 보스 레이드 스팟!',
          snippet: '탭하여 협동 러닝 레이드 입장',
        ),
        icon: raidIcon,
      ),
    };
  }

  @override
  void initState() {
    super.initState();
    _now = DateTime.now();
    if (_supportsGoogleMaps) {
      _initCustomMapMarkers();
      _startLiveLocationTracking();
    }

    _showCalendarOverlay = false;

    _clockTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) {
        setState(() => _now = DateTime.now());
      }
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _runAutoCheckIn();
    });
  }

  Future<void> _startLiveLocationTracking() async {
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
            accuracy: LocationAccuracy.high,
            timeLimit: Duration(seconds: 5),
          ),
        );
        _updateRunnerCoordinate(
          LatLng(currentPos.latitude, currentPos.longitude),
          heading: currentPos.heading,
          moveCameraIfFirst: true,
        );
      } catch (_) {}

      _locationSub?.cancel();
      _locationSub =
          Geolocator.getPositionStream(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
              distanceFilter: 3,
            ),
          ).listen((Position pos) {
            _updateRunnerCoordinate(
              LatLng(pos.latitude, pos.longitude),
              heading: pos.heading,
              moveCameraIfFirst: true,
            );
          });

      _trackerSub?.cancel();
      _trackerSub = _trackerService.snapshotStream.listen((snap) {
        if (snap.latitude != null && snap.longitude != null) {
          _updateRunnerCoordinate(
            LatLng(snap.latitude!, snap.longitude!),
            moveCameraIfFirst: true,
          );
        }
      });
    } catch (_) {}
  }

  void _updateRunnerCoordinate(
    LatLng nextPos, {
    double? heading,
    bool moveCameraIfFirst = false,
  }) {
    if (!mounted) return;
    setState(() {
      _runnerPosition = nextPos;
      if (heading != null && heading >= 0) {
        _currentBearing = heading;
      }
    });

    if (moveCameraIfFirst && !_hasCenteredOnce && _mapController != null) {
      _hasCenteredOnce = true;
      _mapController!.animateCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: _runnerPosition,
            zoom: 17.2,
            tilt: 45.0,
            bearing: _currentBearing,
          ),
        ),
      );
    }
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _locationSub?.cancel();
    _trackerSub?.cancel();
    _trackerService.dispose();
    _mapController?.dispose();
    super.dispose();
  }

  Future<void> _initCustomMapMarkers() async {
    try {
      const double arrowSize = 72;
      final arrowRecorder = ui.PictureRecorder();
      final arrowCanvas = Canvas(arrowRecorder);
      const aCenter = Offset(arrowSize / 2, arrowSize / 2);

      final arrowPath = Path()
        ..moveTo(aCenter.dx, aCenter.dy - 22)
        ..lineTo(aCenter.dx + 17, aCenter.dy + 16)
        ..lineTo(aCenter.dx, aCenter.dy + 8)
        ..lineTo(aCenter.dx - 17, aCenter.dy + 16)
        ..close();

      arrowCanvas.drawShadow(arrowPath, Colors.black, 4.0, true);
      arrowCanvas.drawPath(
        arrowPath,
        Paint()
          ..color = const Color(0xFF1A2228)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.0,
      );
      arrowCanvas.drawPath(arrowPath, Paint()..color = Colors.white);

      final arrowImg = await arrowRecorder.endRecording().toImage(
        arrowSize.toInt(),
        arrowSize.toInt(),
      );
      final arrowBytes = await arrowImg.toByteData(
        format: ui.ImageByteFormat.png,
      );

      const double badgeSize = 104;
      final badgeRecorder = ui.PictureRecorder();
      final badgeCanvas = Canvas(badgeRecorder);
      const bCenter = Offset(badgeSize / 2, badgeSize / 2 - 6);

      final diamond = Path()
        ..moveTo(bCenter.dx, bCenter.dy - 24)
        ..lineTo(bCenter.dx + 24, bCenter.dy)
        ..lineTo(bCenter.dx, bCenter.dy + 24)
        ..lineTo(bCenter.dx - 24, bCenter.dy)
        ..close();

      badgeCanvas.drawShadow(diamond, Colors.black, 4.0, true);
      badgeCanvas.drawPath(diamond, Paint()..color = const Color(0xFFD32F2F));
      badgeCanvas.drawPath(
        diamond,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.8,
      );

      badgeCanvas.drawCircle(
        bCenter,
        7.5,
        Paint()..color = const Color(0xFFFFCA28),
      );

      final starPaint = Paint()..color = const Color(0xFFFFCA28);
      for (final dx in [-13.0, 0.0, 13.0]) {
        badgeCanvas.drawCircle(
          Offset(bCenter.dx + dx, bCenter.dy + 32),
          3.8,
          starPaint,
        );
      }

      final badgeImg = await badgeRecorder.endRecording().toImage(
        badgeSize.toInt(),
        badgeSize.toInt(),
      );
      final badgeBytes = await badgeImg.toByteData(
        format: ui.ImageByteFormat.png,
      );

      if (mounted) {
        setState(() {
          if (arrowBytes != null) {
            _runnerArrowIcon = BitmapDescriptor.bytes(
              arrowBytes.buffer.asUint8List(),
            );
          }
          if (badgeBytes != null) {
            _raidBadgeIcon = BitmapDescriptor.bytes(
              badgeBytes.buffer.asUint8List(),
            );
          }
        });
      }
    } catch (error, stackTrace) {
      debugPrint('Failed to create home map markers: $error\n$stackTrace');
    }
  }

  Future<void> _runAutoCheckIn() async {
    if (_autoCheckInAttempted || _isAutoCheckInRunning) return;
    final summary = ref.read(mypageProvider).value;
    if (summary == null) return;

    _autoCheckInAttempted = true;
    if (summary.isCheckedInToday) return;

    _isAutoCheckInRunning = true;
    try {
      final checkedIn = await ref.read(mypageProvider.notifier).checkIn();
      if (!mounted) return;
      if (checkedIn) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('오늘의 자동 출석이 완료되었습니다!'),
            duration: Duration(seconds: 2),
          ),
        );
      } else {
        debugPrint(
          'Automatic attendance failed: ${ref.read(mypageProvider).error}',
        );
        if (ref.read(authProvider).isAuthenticated) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('출석 확인에 실패했습니다. 마이페이지에서 다시 시도해 주세요.'),
              duration: Duration(seconds: 3),
            ),
          );
        }
      }
    } finally {
      _isAutoCheckInRunning = false;
    }
  }

  void _navigateTo(String route) {
    setState(() {
      _isMenuOpen = false;
      _showCalendarOverlay = false;
    });
    context.go(route);
  }

  void _rotateFieldCamera() {
    setState(() {
      _currentBearing = (_currentBearing + 45.0) % 360.0;
    });
    _mapController?.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(
          target: _runnerPosition,
          zoom: 17.2,
          tilt: 45.0,
          bearing: _currentBearing,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(mypageProvider, (previous, next) {
      final error = next.error;
      if (error is DioException && error.response?.statusCode == 401) {
        unawaited(ref.read(authProvider.notifier).logout());
      }
    });

    final asyncSummary = ref.watch(mypageProvider);
    final authUser = ref.watch(authProvider).user;

    asyncSummary.whenData((data) {
      if (!data.isCheckedInToday && !_autoCheckInAttempted) {
        Future.microtask(_runAutoCheckIn);
      }
    });

    final summary = asyncSummary.value;
    final tier = summary?.tier ?? 'IRON';
    final streak = summary?.attendanceStreak;
    final streakLabel = streak == null ? '--' : '$streak일';
    final attendanceMessage = summary == null
        ? asyncSummary.hasError
              ? '출석 상태를 불러오지 못했습니다.'
              : '출석 상태를 확인하는 중입니다.'
        : summary.isCheckedInToday
        ? '${authUser?.nickname ?? '러너'}님, 오늘 출석이 완료되었습니다!'
        : _isAutoCheckInRunning
        ? '오늘 출석을 처리하고 있습니다.'
        : '오늘 출석 상태를 확인해 주세요.';

    final dateText = DateFormat('yyyy/MM/dd').format(_now);
    final timeText = DateFormat('HH:mm:ss').format(_now);

    return Scaffold(
      backgroundColor: const Color(0xFF1B2B22),
      body: Stack(
        children: [
          if (_supportsGoogleMaps)
            Positioned.fill(
              child: GoogleMap(
                initialCameraPosition: _initialCamera,
                mapType: MapType.hybrid,
                style: _forzaWorldMapStyle,
                circles: _buildCircles(),
                markers: _buildMarkers(),
                polylines: _buildPolylines(),
                myLocationEnabled: false,
                myLocationButtonEnabled: false,
                zoomControlsEnabled: false,
                compassEnabled: false,
                mapToolbarEnabled: false,
                onMapCreated: (controller) {
                  _mapController = controller;
                  if (_runnerPosition != _fallbackRunnerPosition &&
                      !_hasCenteredOnce) {
                    _hasCenteredOnce = true;
                    controller.animateCamera(
                      CameraUpdate.newLatLng(_runnerPosition),
                    );
                  }
                },
              ),
            )
          else
            const Positioned.fill(child: ColoredBox(color: Color(0xFF1B2B22))),

          if (_isMenuOpen)
            Positioned.fill(
              child: PointerInterceptor(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => setState(() => _isMenuOpen = false),
                  child: Container(color: Colors.black.withValues(alpha: 0.42)),
                ),
              ),
            ),

          // [UI 레이어 1] 상단 위젯들 & 하단 메뉴 버튼들
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final bool isCompactHeight = constraints.maxHeight < 520;
                final double tierRingSize = constraints.maxWidth < 360
                    ? 96.0
                    : 120.0;

                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: PointerInterceptor(
                              child: _GamePillFrame(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 7,
                                ),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: _GameOutlineText(
                                    dateText,
                                    fontSize: 15,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: PointerInterceptor(
                              child: _GamePillFrame(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 7,
                                ),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: _GameOutlineText(
                                    timeText,
                                    fontSize: 15,
                                    tabularFigures: true,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Align(
                              alignment: Alignment.topLeft,
                              child: PointerInterceptor(
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () {
                                    setState(() {
                                      _isMenuOpen = false;
                                      _showCalendarOverlay = true;
                                    });
                                  },
                                  child: _GamePillFrame(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 9,
                                      vertical: 7,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        _MiniGreenCalendarIcon(
                                          streakText: streakLabel,
                                        ),
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: _GameOutlineText(
                                            streakLabel,
                                            fontSize: 15,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(
                            width: tierRingSize,
                            height: tierRingSize,
                            child: _isMenuOpen
                                ? const SizedBox.shrink()
                                : PointerInterceptor(
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: () => _navigateTo('/mypage'),
                                      child: _GameTierRing(
                                        size: tierRingSize,
                                        tier: tier,
                                        nickname: authUser?.nickname ?? '러너',
                                      ),
                                    ),
                                  ),
                          ),
                          Expanded(
                            child: Align(
                              alignment: Alignment.topRight,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (!_isMenuOpen)
                                    PointerInterceptor(
                                      child: _GamePillFrame(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 9,
                                          vertical: 7,
                                        ),
                                        child: const Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.wb_sunny_rounded,
                                              size: 20,
                                              color: Color(0xFFFFB300),
                                            ),
                                            SizedBox(width: 4),
                                            _GameOutlineText(
                                              '14°C',
                                              fontSize: 15,
                                            ),
                                          ],
                                        ),
                                      ),
                                    )
                                  else
                                    const SizedBox(width: 72, height: 40),
                                  const SizedBox(height: 10),
                                  PointerInterceptor(
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.opaque,
                                      onTap: _rotateFieldCamera,
                                      child: Container(
                                        width: 46,
                                        height: 46,
                                        padding: const EdgeInsets.all(4),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFC65D57),
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: Colors.white,
                                            width: 2,
                                          ),
                                          boxShadow: [
                                            BoxShadow(
                                              color: Colors.black.withValues(
                                                alpha: 0.22,
                                              ),
                                              blurRadius: 7,
                                              offset: const Offset(0, 3),
                                            ),
                                          ],
                                        ),
                                        child: Container(
                                          decoration: const BoxDecoration(
                                            color: Colors.white,
                                            shape: BoxShape.circle,
                                          ),
                                          child: Transform.rotate(
                                            angle:
                                                -_currentBearing *
                                                3.14159 /
                                                180,
                                            child: const Icon(
                                              Icons.explore,
                                              size: 24,
                                              color: Color(0xFFE53935),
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
                        ],
                      ),
                      if (!isCompactHeight)
                        const Spacer()
                      else
                        const SizedBox(height: 12),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: SizedBox(
                          width: 300,
                          height: _isMenuOpen ? 245 : 104,
                          child: Stack(
                            alignment: Alignment.bottomCenter,
                            children: [
                              if (_isMenuOpen) ...[
                                Positioned.fill(
                                  child: IgnorePointer(
                                    child: CustomPaint(
                                      painter: _MenuArcLinePainter(),
                                    ),
                                  ),
                                ),
                                Positioned(
                                  top: 22,
                                  child: PointerInterceptor(
                                    child: _CircleMenuAction(
                                      size: 68,
                                      gradientColors: const [
                                        Color(0xFF4B2B2B),
                                        Color(0xFF28181A),
                                      ],
                                      accentColor: const Color(0xFFFF6E5A),
                                      icon: Icons.local_fire_department,
                                      label: '레이드',
                                      onTap: () => _navigateTo('/raid'),
                                    ),
                                  ),
                                ),
                                Positioned(
                                  left: 26,
                                  top: 76,
                                  child: PointerInterceptor(
                                    child: _CircleMenuAction(
                                      size: 68,
                                      gradientColors: const [
                                        Color(0xFF4A4024),
                                        Color(0xFF262113),
                                      ],
                                      accentColor: const Color(0xFFFFCA4B),
                                      icon: Icons.person,
                                      label: 'MY',
                                      onTap: () => _navigateTo('/mypage'),
                                    ),
                                  ),
                                ),
                                Positioned(
                                  right: 26,
                                  top: 76,
                                  child: PointerInterceptor(
                                    child: _CircleMenuAction(
                                      size: 68,
                                      gradientColors: const [
                                        Color(0xFF1F4742),
                                        Color(0xFF102422),
                                      ],
                                      accentColor: const Color(0xFF2EE6C5),
                                      icon: Icons.directions_run,
                                      label: '러닝',
                                      onTap: () => _navigateTo('/running'),
                                    ),
                                  ),
                                ),
                              ],
                              PointerInterceptor(
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () {
                                    setState(() {
                                      _isMenuOpen = !_isMenuOpen;
                                    });
                                  },
                                  child: Container(
                                    width: 96,
                                    height: 96,
                                    decoration: BoxDecoration(
                                      gradient: const LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [
                                          Color(0xFF3A434A),
                                          Color(0xFF1B2024),
                                        ],
                                      ),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: const Color(0xFFFF8A3D),
                                        width: 2.6,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: const Color(0xFFFF7A2F)
                                              .withValues(alpha: 0.28),
                                          blurRadius: 14,
                                          spreadRadius: 1,
                                        ),
                                        BoxShadow(
                                          color: Colors.black.withValues(
                                            alpha: 0.45,
                                          ),
                                          blurRadius: 12,
                                          offset: const Offset(0, 4),
                                        ),
                                      ],
                                    ),
                                    child: Icon(
                                      _isMenuOpen ? Icons.close : Icons.menu,
                                      size: 34,
                                      color: _isMenuOpen
                                          ? Colors.white
                                          : const Color(0xFFFF9E44),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ),
                );
              },
            ),
          ),

          // [오버레이 레이어 2] 자동출석 달력 (다크/골드 테마 + 큼직한 원형 셀)
          if (_showCalendarOverlay)
            Positioned.fill(
              child: PointerInterceptor(
                child: Container(
                  color: Colors.black.withValues(alpha: 0.58),
                  child: SafeArea(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Container(
                                margin: const EdgeInsets.only(
                                  top: 10,
                                  right: 8,
                                ),
                                padding: const EdgeInsets.fromLTRB(
                                  10,
                                  10,
                                  10,
                                  10,
                                ),
                                decoration: BoxDecoration(
                                  gradient: const LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      Color(0xFF1A241E),
                                      Color(0xFF121815),
                                    ],
                                  ),
                                  borderRadius: BorderRadius.circular(22),
                                  border: Border.all(
                                    color: const Color(0xFFC99A42)
                                        .withValues(alpha: 0.78),
                                    width: 2,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.45,
                                      ),
                                      blurRadius: 18,
                                      offset: const Offset(0, 8),
                                    ),
                                  ],
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.only(right: 22),
                                      child: Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Flexible(
                                            child: Text(
                                              '${_now.year}년 ${_now.month}월 출석부',
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 16.5,
                                                fontWeight: FontWeight.w900,
                                                color: Color(0xFFF6E7C1),
                                                letterSpacing: 0.2,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 9,
                                              vertical: 3.5,
                                            ),
                                            decoration: BoxDecoration(
                                              gradient: const LinearGradient(
                                                colors: [
                                                  Color(0xFF3A2914),
                                                  Color(0xFF23190D),
                                                ],
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                              border: Border.all(
                                                color: const Color(0xFFFFB74D),
                                                width: 1.3,
                                              ),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                const Icon(
                                                  Icons
                                                      .local_fire_department_rounded,
                                                  size: 13.5,
                                                  color: Color(0xFFFF9E44),
                                                ),
                                                const SizedBox(width: 3),
                                                Text(
                                                  '연속 ${streak ?? '--'}일째',
                                                  style: const TextStyle(
                                                    color: Color(0xFFFFE082),
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w800,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    const Row(
                                      children: [
                                        _WeekdayLabel('일', isSunday: true),
                                        _WeekdayLabel('월'),
                                        _WeekdayLabel('화'),
                                        _WeekdayLabel('수'),
                                        _WeekdayLabel('목'),
                                        _WeekdayLabel('금'),
                                        _WeekdayLabel('토', isSaturday: true),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    _MiniAttendanceCalendar(
                                      year: _now.year,
                                      month: _now.month,
                                      today: _now.day,
                                      streak: streak ?? 0,
                                    ),
                                    const SizedBox(height: 8),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 7,
                                            ),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF1E2923),
                                              borderRadius:
                                                  BorderRadius.circular(14),
                                              border: Border.all(
                                                color: const Color(0xFFC99A42)
                                                    .withValues(alpha: 0.45),
                                              ),
                                            ),
                                            child: Text(
                                              attendanceMessage,
                                              textAlign: TextAlign.center,
                                              style: const TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w700,
                                                color: Color(0xFFF3E5AB),
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTap: () => _navigateTo('/running'),
                                          child: Container(
                                            width: 34,
                                            height: 34,
                                            decoration: BoxDecoration(
                                              color: const Color(0xFF233029),
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                color: const Color(0xFFFFCA28)
                                                    .withValues(alpha: 0.7),
                                                width: 1.5,
                                              ),
                                            ),
                                            child: const Icon(
                                              Icons.explore,
                                              size: 17,
                                              color: Color(0xFFFFE082),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              Positioned(
                                right: 0,
                                top: 0,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTap: () {
                                    setState(
                                      () => _showCalendarOverlay = false,
                                    );
                                  },
                                  child: Container(
                                    width: 34,
                                    height: 34,
                                    decoration: BoxDecoration(
                                      gradient: const LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: [
                                          Color(0xFF2C3832),
                                          Color(0xFF18201C),
                                        ],
                                      ),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: const Color(0xFFFFB74D),
                                        width: 1.8,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withValues(
                                            alpha: 0.35,
                                          ),
                                          blurRadius: 6,
                                          offset: const Offset(0, 3),
                                        ),
                                      ],
                                    ),
                                    child: const Icon(
                                      Icons.close,
                                      size: 18,
                                      color: Color(0xFFFFE082),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              setState(() {
                                _showCalendarOverlay = false;
                                _isMenuOpen = true;
                              });
                            },
                            child: Container(
                              width: 54,
                              height: 54,
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    Color(0xFF3A434A),
                                    Color(0xFF1B2024),
                                  ],
                                ),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: const Color(0xFFFF8A3D),
                                  width: 2.3,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFFFF7A2F)
                                        .withValues(alpha: 0.28),
                                    blurRadius: 12,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: const Icon(
                                Icons.menu,
                                size: 22,
                                color: Color(0xFFFF9E44),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MenuArcLinePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    const double arcCenterX = 150.0;
    const double arcCenterY = 122.0;
    const double radius = 66.0;

    final rect = Rect.fromCircle(
      center: const Offset(arcCenterX, arcCenterY),
      radius: radius,
    );

    final paint = Paint()
      ..color = const Color(0xFFD97B43).withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;

    canvas.drawArc(rect, math.pi * 1.12, math.pi * 0.76, false, paint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _GameOutlineText extends StatelessWidget {
  final String text;
  final double fontSize;
  final double strokeWidth;
  final bool tabularFigures;

  const _GameOutlineText(
    this.text, {
    required this.fontSize,
    this.strokeWidth = 3.2,
    this.tabularFigures = false,
  });

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: fontSize,
      fontWeight: FontWeight.w900,
      letterSpacing: 0.2,
      height: 1.1,
      fontFeatures: tabularFigures
          ? const [FontFeature.tabularFigures()]
          : null,
    );

    return Stack(
      children: [
        Text(
          text,
          style: style.copyWith(
            foreground: Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = strokeWidth
              ..strokeJoin = StrokeJoin.round
              ..color = const Color(0xFF283544),
            shadows: const [
              Shadow(
                color: Color(0x55000000),
                offset: Offset(0, 1.5),
                blurRadius: 2,
              ),
            ],
          ),
        ),
        Text(text, style: style.copyWith(color: Colors.white)),
      ],
    );
  }
}

class _GamePillFrame extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const _GamePillFrame({
    required this.child,
    this.padding = const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFFFFFFFF), Color(0xFFE7EFF6)],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF546E7A), width: 1.6),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.22),
            blurRadius: 7,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: child,
    );
  }
}

class _MiniGreenCalendarIcon extends StatelessWidget {
  final String streakText;
  const _MiniGreenCalendarIcon({required this.streakText});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFF2E7D32), width: 1.6),
      ),
      child: Column(
        children: [
          Container(
            height: 6,
            decoration: const BoxDecoration(
              color: Color(0xFF43A047),
              borderRadius: BorderRadius.vertical(top: Radius.circular(4)),
            ),
          ),
          Expanded(
            child: Center(
              child: Text(
                streakText,
                style: const TextStyle(
                  fontSize: 8,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFF1B5E20),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GameTierRing extends StatelessWidget {
  final double size;
  final String tier;
  final String nickname;

  const _GameTierRing({
    this.size = 120.0,
    required this.tier,
    required this.nickname,
  });

  @override
  Widget build(BuildContext context) {
    final bool compact = size < 110;

    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: const Color(0xFF2E7D32),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.25),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        decoration: BoxDecoration(
          color: Colors.white,
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFF43A047), width: 3),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.shield,
              size: compact ? 22 : 28,
              color: const Color(0xFF78909C),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: _GameOutlineText(
                tier,
                fontSize: compact ? 11 : 13,
                strokeWidth: 2.6,
              ),
            ),
            const SizedBox(height: 1),
            Text(
              nickname,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: compact ? 9 : 10,
                fontWeight: FontWeight.w700,
                color: Colors.black54,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CircleMenuAction extends StatelessWidget {
  final double size;
  final List<Color> gradientColors;
  final Color accentColor;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _CircleMenuAction({
    required this.size,
    required this.gradientColors,
    required this.accentColor,
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: gradientColors,
          ),
          shape: BoxShape.circle,
          border: Border.all(color: accentColor, width: 2.2),
          boxShadow: [
            BoxShadow(
              color: accentColor.withValues(alpha: 0.25),
              blurRadius: 10,
              spreadRadius: 1,
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.35),
              blurRadius: 8,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 22, color: accentColor),
            const SizedBox(height: 2),
            Text(
              label,
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WeekdayLabel extends StatelessWidget {
  final String label;
  final bool isSunday;
  final bool isSaturday;

  const _WeekdayLabel(
    this.label, {
    this.isSunday = false,
    this.isSaturday = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = isSunday
        ? const Color(0xFFE57373)
        : isSaturday
        ? const Color(0xFF64B5F6)
        : const Color(0xFFC7B994);

    return Expanded(
      child: Center(
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ),
    );
  }
}

class _MiniAttendanceCalendar extends StatelessWidget {
  final int year;
  final int month;
  final int today;
  final int streak;

  const _MiniAttendanceCalendar({
    required this.year,
    required this.month,
    required this.today,
    required this.streak,
  });

  @override
  Widget build(BuildContext context) {
    final daysInMonth = DateUtils.getDaysInMonth(year, month);
    final firstWeekdayOffset = DateTime(year, month, 1).weekday % 7;
    final startStreakDay = (today - streak + 1).clamp(1, today);
    final rowCount = ((firstWeekdayOffset + daysInMonth) / 7).ceil();

    return LayoutBuilder(
      builder: (context, constraints) {
        const double crossSpacing = 0.5;
        const double mainSpacing = 4.0;
        final double slotWidth = (constraints.maxWidth - crossSpacing * 6) / 7;
        final double circleSize = (slotWidth * 1.0).clamp(40.0, 68.0);

        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 7,
            mainAxisSpacing: mainSpacing,
            crossAxisSpacing: crossSpacing,
            childAspectRatio: 1.0,
          ),
          itemCount: rowCount * 7,
          itemBuilder: (context, index) {
            final day = index - firstWeekdayOffset + 1;
            if (day < 1 || day > daysInMonth) {
              return const SizedBox.shrink();
            }

            final isChecked = day >= startStreakDay && day <= today;
            final isToday = day == today;
            final isMissedPastDay = day < startStreakDay && day < today;

            Color fillColor;
            Color borderColor;
            double borderWidth;
            Color textColor;

            if (isChecked) {
              fillColor = const Color(0xFF1D472E);
              borderColor = isToday
                  ? const Color(0xFFFFA726)
                  : const Color(0xFFD4A44A);
              borderWidth = isToday ? 2.4 : 2.0;
              textColor = isToday
                  ? const Color(0xFFFFE082)
                  : const Color(0xFFF7FAF6);
            } else if (isMissedPastDay) {
              fillColor = const Color(0xFF2B1A1D);
              borderColor = const Color(0xFFB85450);
              borderWidth = 1.9;
              textColor = const Color(0xFFECA8A4);
            } else {
              fillColor = const Color(0xFF202A24);
              borderColor = const Color(0xFF3E4F45);
              borderWidth = 1.25;
              textColor = const Color(0xFFB2C2B8);
            }

            return Center(
              child: SizedBox(
                width: circleSize,
                height: circleSize,
                child: Stack(
                  clipBehavior: Clip.none,
                  alignment: Alignment.center,
                  children: [
                    Container(
                      width: circleSize,
                      height: circleSize,
                      decoration: BoxDecoration(
                        color: fillColor,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: borderColor,
                          width: borderWidth,
                        ),
                        boxShadow: isChecked
                            ? [
                                BoxShadow(
                                  color:
                                      (isToday
                                              ? const Color(0xFFFF9800)
                                              : const Color(0xFFD4A44A))
                                          .withValues(
                                            alpha: isToday ? 0.42 : 0.24,
                                          ),
                                  blurRadius: isToday ? 9 : 5,
                                  spreadRadius: isToday ? 1 : 0,
                                ),
                              ]
                            : null,
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          Text(
                            '$day',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: isChecked || isMissedPastDay
                                  ? FontWeight.w800
                                  : FontWeight.w700,
                              color: textColor,
                            ),
                          ),
                          if (isChecked)
                            Positioned(
                              bottom: 5,
                              child: Container(
                                width: 4.5,
                                height: 4.5,
                                decoration: const BoxDecoration(
                                  color: Color(0xFFFFD54F),
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (isToday)
                      Positioned(
                        right: -1,
                        top: -1,
                        child: Container(
                          width: 17,
                          height: 17,
                          decoration: BoxDecoration(
                            color: const Color(0xFF2C2111),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: const Color(0xFFFFCA28),
                              width: 1.2,
                            ),
                          ),
                          child: const Icon(
                            Icons.star_rounded,
                            size: 11,
                            color: Color(0xFFFFCA28),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}
