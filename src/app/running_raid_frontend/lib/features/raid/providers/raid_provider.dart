import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/dio_client.dart';
import '../../auth/providers/auth_provider.dart';
import '../../mypage/providers/mypage_provider.dart';
import '../../running/services/running_tracker_service.dart';
import '../services/raid_socket_service.dart';

class RaidRoom {
  final String id;
  final String bossName;
  final DateTime startTime;
  final int durationMinutes;
  final double targetHpKm;
  final List<String> participantTiers;
  final bool hasFirstTimeRunner;

  const RaidRoom({
    required this.id,
    required this.bossName,
    required this.startTime,
    required this.durationMinutes,
    required this.targetHpKm,
    this.participantTiers = const ['SILVER II', 'GOLD III', 'SILVER I'],
    this.hasFirstTimeRunner = false,
  });

  String get calculatedDifficulty {
    if (hasFirstTimeRunner) {
      return '하급 (Tier 2 보정 적용 · 입문자 포함)';
    }
    if (targetHpKm >= 25.0) return '상급 (Tier 4 · 정예 토벌)';
    if (targetHpKm >= 15.0) return '중급 (Tier 3 · 표준 레이드)';
    return '하급 (Tier 2 · 협동 입문)';
  }

  String get remainingTimeBadgeText {
    final diff = startTime.difference(DateTime.now());
    if (diff.isNegative) return '입장 가능 · 진행중';
    final mins = diff.inMinutes;
    final secs = diff.inSeconds % 60;
    return '대기 ${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }
}

class RaidLobbyParticipant {
  final String userId;
  final String nickname;
  final String tier;
  final double totalDistanceKm;
  final int raidClearCount;
  final String mainShoe;

  const RaidLobbyParticipant({
    required this.userId,
    required this.nickname,
    required this.tier,
    required this.totalDistanceKm,
    required this.raidClearCount,
    required this.mainShoe,
  });
}

class RaidParticipantRank {
  final String nickname;
  final double distanceKm;
  final String pace;
  final bool isMe;

  const RaidParticipantRank({
    required this.nickname,
    required this.distanceKm,
    required this.pace,
    this.isMe = false,
  });
}

class RaidBattleState {
  final List<RaidRoom> rooms;
  final String activeLobbyRoomId;
  final RaidRoom? activeRoom;
  final bool isInBattle;
  final bool isSocketConnected;
  final double bossMaxHp;
  final double bossRemainingHp;
  final double myDistanceKm;
  final double mySpeedKmh;
  final int mySpm;
  final int elapsedSeconds;
  final List<RaidParticipantRank> rankings;
  final List<String> combatLogs;
  final String? cheatWarningMessage;
  final int cheatEventCount;
  final bool isCompleted;

  final List<RaidLobbyParticipant> lobbyParticipants;
  final List<RaidChatMessageEvent> chatMessages;
  final String? kickedReasonMessage;
  final String? toastNoticeMessage;

  final int penaltyRpDelta;
  final DateTime? matchingRestrictedUntil;
  final int abandonCount;

  const RaidBattleState({
    this.rooms = const [],
    this.activeLobbyRoomId = 'raid_01',
    this.activeRoom,
    this.isInBattle = false,
    this.isSocketConnected = false,
    this.bossMaxHp = 15.0,
    this.bossRemainingHp = 15.0,
    this.myDistanceKm = 0.0,
    this.mySpeedKmh = 0.0,
    this.mySpm = 0,
    this.elapsedSeconds = 0,
    this.rankings = const [],
    this.combatLogs = const [],
    this.cheatWarningMessage,
    this.cheatEventCount = 0,
    this.isCompleted = false,
    this.lobbyParticipants = const [],
    this.chatMessages = const [],
    this.kickedReasonMessage,
    this.toastNoticeMessage,
    this.penaltyRpDelta = 0,
    this.matchingRestrictedUntil,
    this.abandonCount = 0,
  });

  bool get isMatchingRestricted {
    if (matchingRestrictedUntil == null) return false;
    return DateTime.now().isBefore(matchingRestrictedUntil!);
  }

  String? get matchingRestrictionLabel {
    if (!isMatchingRestricted || matchingRestrictedUntil == null) return null;
    final diff = matchingRestrictedUntil!.difference(DateTime.now());
    final totalSeconds = diff.inSeconds < 0 ? 0 : diff.inSeconds;
    final mins = totalSeconds ~/ 60;
    final secs = totalSeconds % 60;
    return '남은 제한 ${mins.toString().padLeft(2, '0')}:${secs.toString().padLeft(2, '0')}';
  }

  String get myPaceFormatted {
    if (myDistanceKm < 0.01 || elapsedSeconds == 0) return "--'--\"";
    final secPerKm = (elapsedSeconds / myDistanceKm).round();
    final min = secPerKm ~/ 60;
    final sec = secPerKm % 60;
    return "$min'${sec.toString().padLeft(2, '0')}\"";
  }

  RaidBattleState copyWith({
    List<RaidRoom>? rooms,
    String? activeLobbyRoomId,
    RaidRoom? activeRoom,
    bool? isInBattle,
    bool? isSocketConnected,
    double? bossMaxHp,
    double? bossRemainingHp,
    double? myDistanceKm,
    double? mySpeedKmh,
    int? mySpm,
    int? elapsedSeconds,
    List<RaidParticipantRank>? rankings,
    List<String>? combatLogs,
    String? cheatWarningMessage,
    bool clearCheatWarning = false,
    int? cheatEventCount,
    bool? isCompleted,
    List<RaidLobbyParticipant>? lobbyParticipants,
    List<RaidChatMessageEvent>? chatMessages,
    String? kickedReasonMessage,
    bool clearKickedReason = false,
    String? toastNoticeMessage,
    bool clearToastNotice = false,
    int? penaltyRpDelta,
    DateTime? matchingRestrictedUntil,
    bool clearMatchingRestriction = false,
    int? abandonCount,
  }) {
    return RaidBattleState(
      rooms: rooms ?? this.rooms,
      activeLobbyRoomId: activeLobbyRoomId ?? this.activeLobbyRoomId,
      activeRoom: activeRoom ?? this.activeRoom,
      isInBattle: isInBattle ?? this.isInBattle,
      isSocketConnected: isSocketConnected ?? this.isSocketConnected,
      bossMaxHp: bossMaxHp ?? this.bossMaxHp,
      bossRemainingHp: bossRemainingHp ?? this.bossRemainingHp,
      myDistanceKm: myDistanceKm ?? this.myDistanceKm,
      mySpeedKmh: mySpeedKmh ?? this.mySpeedKmh,
      mySpm: mySpm ?? this.mySpm,
      elapsedSeconds: elapsedSeconds ?? this.elapsedSeconds,
      rankings: rankings ?? this.rankings,
      combatLogs: combatLogs ?? this.combatLogs,
      cheatWarningMessage: clearCheatWarning
          ? null
          : (cheatWarningMessage ?? this.cheatWarningMessage),
      cheatEventCount: cheatEventCount ?? this.cheatEventCount,
      isCompleted: isCompleted ?? this.isCompleted,
      lobbyParticipants: lobbyParticipants ?? this.lobbyParticipants,
      chatMessages: chatMessages ?? this.chatMessages,
      kickedReasonMessage: clearKickedReason
          ? null
          : (kickedReasonMessage ?? this.kickedReasonMessage),
      toastNoticeMessage: clearToastNotice
          ? null
          : (toastNoticeMessage ?? this.toastNoticeMessage),
      penaltyRpDelta: penaltyRpDelta ?? this.penaltyRpDelta,
      matchingRestrictedUntil: clearMatchingRestriction
          ? null
          : (matchingRestrictedUntil ?? this.matchingRestrictedUntil),
      abandonCount: abandonCount ?? this.abandonCount,
    );
  }
}

class RaidNotifier extends Notifier<RaidBattleState> {
  final RaidSocketService _socketService = RaidSocketService();
  late final RunningTrackerService _trackerService;

  Timer? _lobbyCountdownTimer;
  Timer? _battleSecondTimer;
  Timer? _delta10SecTimer;
  StreamSubscription? _hpSub;
  StreamSubscription? _cheatSub;
  StreamSubscription? _chatSub;
  StreamSubscription? _kickedSub;
  StreamSubscription? _playerLeftSub;
  StreamSubscription? _connSub;
  StreamSubscription<TrackingSnapshot>? _trackerSub;

  double _pendingDeltaKm = 0.0;
  int _pendingStepCount = 0;
  double _lastTrackedKm = 0.0;
  int _lastTrackedSteps = 0;
  String _currentUserId = 'user_local';
  String _currentNickname = '러너';
  bool _lobbySocketInitialized = false;

  static const Set<String> _adminUserIds = {
    'admin',
    'admin_01',
    'user_admin',
  };

  static const List<String> _profanityWords = [
    '시발',
    '씨발',
    '병신',
    '새끼',
    '개새끼',
    '존나',
    '미친놈',
    '닥쳐',
    '꺼져',
    'fuck',
    'shit',
  ];

  Dio get _dio => ref.read(dioProvider);

  bool isAuthorizedAdmin({String? userId, bool? isAdminFlag}) {
    final normalizedId = userId?.trim();
    return isAdminFlag == true ||
        (normalizedId != null && _adminUserIds.contains(normalizedId));
  }

  @override
  RaidBattleState build() {
    _trackerService = RunningTrackerService();

    ref.onDispose(() {
      _lobbyCountdownTimer?.cancel();
      _battleSecondTimer?.cancel();
      _delta10SecTimer?.cancel();
      _hpSub?.cancel();
      _cheatSub?.cancel();
      _chatSub?.cancel();
      _kickedSub?.cancel();
      _playerLeftSub?.cancel();
      _connSub?.cancel();
      _trackerSub?.cancel();
      _socketService.dispose();
      _trackerService.dispose();
    });

    _lobbyCountdownTimer?.cancel();
    _lobbyCountdownTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!state.isInBattle) {
        final expired = state.matchingRestrictedUntil != null &&
            DateTime.now().isAfter(state.matchingRestrictedUntil!);
        state = state.copyWith(
          rooms: [...state.rooms],
          clearMatchingRestriction: expired,
        );
      }
    });

    return RaidBattleState(
      activeLobbyRoomId: 'raid_01',
      rooms: [
        RaidRoom(
          id: 'raid_01',
          bossName: '화염 골렘 이그니스',
          startTime:
              DateTime.now().add(const Duration(minutes: 14, seconds: 30)),
          durationMinutes: 45,
          targetHpKm: 15.0,
          participantTiers: const ['SILVER II', 'BRONZE I', 'SILVER I'],
          hasFirstTimeRunner: true,
        ),
        RaidRoom(
          id: 'raid_02',
          bossName: '서리 와이번 글라시아',
          startTime:
              DateTime.now().add(const Duration(minutes: 28, seconds: 10)),
          durationMinutes: 60,
          targetHpKm: 20.0,
          participantTiers: const ['GOLD III', 'SILVER I', 'GOLD II'],
          hasFirstTimeRunner: false,
        ),
        RaidRoom(
          id: 'raid_03',
          bossName: '심연의 히드라',
          startTime:
              DateTime.now().add(const Duration(minutes: 55, seconds: 0)),
          durationMinutes: 90,
          targetHpKm: 30.0,
          participantTiers: const ['PLATINUM IV', 'GOLD I', 'GOLD II'],
          hasFirstTimeRunner: false,
        ),
      ],
      lobbyParticipants: const [
        RaidLobbyParticipant(
          userId: 'user_minsu',
          nickname: '파티원_민수',
          tier: 'GOLD III',
          totalDistanceKm: 148.2,
          raidClearCount: 19,
          mainShoe: '아식스 노바블라스트 4',
        ),
        RaidLobbyParticipant(
          userId: 'user_jieun',
          nickname: '파티원_지은',
          tier: 'SILVER I',
          totalDistanceKm: 84.5,
          raidClearCount: 11,
          mainShoe: '나이키 페가수스 41',
        ),
        RaidLobbyParticipant(
          userId: 'user_junho',
          nickname: '파티원_준호',
          tier: 'BRONZE I',
          totalDistanceKm: 22.0,
          raidClearCount: 2,
          mainShoe: '뉴발란스 1080 v13',
        ),
      ],
      chatMessages: [
        RaidChatMessageEvent(
          id: 'sys_welcome',
          senderId: 'system',
          nickname: 'SYSTEM',
          text: '대기실 채팅에 입장했습니다. 서로 존중하는 러닝 매너를 지켜주세요!',
          timestamp: DateTime.now().subtract(const Duration(minutes: 2)),
          isSystem: true,
        ),
        RaidChatMessageEvent(
          id: 'msg_1',
          senderId: 'user_minsu',
          nickname: '파티원_민수',
          tier: 'GOLD III',
          text: '안녕하세요! 오늘 화염 골렘 5분 초반 페이스로 같이 깨보죠 🔥',
          timestamp: DateTime.now().subtract(const Duration(minutes: 1)),
        ),
        RaidChatMessageEvent(
          id: 'msg_2',
          senderId: 'user_jieun',
          nickname: '파티원_지은',
          tier: 'SILVER I',
          text: '좋습니다! 스트레칭 끝내고 출발 대기 중입니다~',
          timestamp: DateTime.now().subtract(const Duration(seconds: 30)),
        ),
      ],
    );
  }

  void _stopBattleTimersAndTracker() {
    _battleSecondTimer?.cancel();
    _delta10SecTimer?.cancel();
    _trackerSub?.cancel();
    unawaited(_trackerService.stopTracking());
  }

  void _syncRaidToMyPage({required bool isDefeated}) {
    final room = state.activeRoom;
    if (room == null) return;
    ref.read(mypageProvider.notifier).recordRaidResult(
          bossName: room.bossName,
          myDistanceKm: state.myDistanceKm,
          durationSec: state.elapsedSeconds,
          paceText: state.myPaceFormatted,
          isDefeated: isDefeated,
        );
  }

  void _triggerCheatWarning(String reason) {
    state = state.copyWith(
      cheatWarningMessage: reason,
      cheatEventCount: state.cheatEventCount + 1,
      combatLogs: [
        '🚫 [치팅 감지] $_currentNickname 공격 무효화 ($reason)',
        ...state.combatLogs,
      ].take(6).toList(),
    );
  }

  void connectLobbySocket({
    required String userId,
    required String nickname,
    String? roomId,
  }) {
    _currentUserId = userId;
    _currentNickname = nickname;
    final targetRoomId = roomId ??
        state.activeLobbyRoomId.ifEmptyOrFallback(
          state.rooms.isNotEmpty ? state.rooms.first.id : 'raid_01',
        );

    if (_lobbySocketInitialized &&
        _socketService.isConnected &&
        state.activeLobbyRoomId == targetRoomId) {
      return;
    }

    _lobbySocketInitialized = true;
    state = state.copyWith(activeLobbyRoomId: targetRoomId);
    _attachSocketListeners();
    _socketService.connectAndJoin(raidId: targetRoomId, nickname: nickname);
  }

  void _attachSocketListeners() {
    _connSub?.cancel();
    _connSub = _socketService.connectionStream.listen((connected) {
      state = state.copyWith(isSocketConnected: connected);
    });

    _hpSub?.cancel();
    _hpSub = _socketService.hpStream.listen((event) {
      final nextHp = event.remainingHp.clamp(0.0, state.bossMaxHp);
      final completed = nextHp <= 0.005;
      final updatedLogs = [
        '⚔️ ${event.lastAttacker}의 타격! -${event.damage.toStringAsFixed(2)}km',
        if (completed) '🎉 [${state.activeRoom?.bossName ?? "보스"}] 토벌 완료!',
        ...state.combatLogs,
      ].take(6).toList();

      if (completed) {
        _stopBattleTimersAndTracker();
      }

      state = state.copyWith(
        bossRemainingHp: completed ? 0.0 : nextHp,
        combatLogs: updatedLogs,
        isCompleted: completed,
      );
    });

    _cheatSub?.cancel();
    _cheatSub = _socketService.cheatWarningStream.listen((msg) {
      _triggerCheatWarning(msg);
    });

    _chatSub?.cancel();
    _chatSub = _socketService.chatStream.listen((msg) {
      if (msg.senderId == _currentUserId) return;
      final alreadyExists = state.chatMessages.any(
        (m) =>
            m.id == msg.id ||
            (m.senderId == msg.senderId &&
                m.text == msg.text &&
                msg.timestamp.difference(m.timestamp).inSeconds.abs() <= 2),
      );
      if (alreadyExists) return;

      state = state.copyWith(chatMessages: [...state.chatMessages, msg]);
    });

    _kickedSub?.cancel();
    _kickedSub = _socketService.kickedStream.listen((reason) {
      state = state.copyWith(kickedReasonMessage: reason);
    });

    _playerLeftSub?.cancel();
    _playerLeftSub = _socketService.playerLeftStream.listen((event) {
      _applyPlayerLeftScaleDown(event.nickname);
    });
  }

  Future<bool> createAdminRaid({
    required String bossName,
    required DateTime startTime,
    required int durationMinutes,
    required double targetHpKm,
    String? requesterId,
    bool? requesterIsAdmin,
  }) async {
    final authUser = ref.read(authProvider).user;
    final effectiveId = requesterId ?? authUser?.id;
    final effectiveIsAdmin = requesterIsAdmin ?? authUser?.isAdmin;

    if (!isAuthorizedAdmin(
      userId: effectiveId,
      isAdminFlag: effectiveIsAdmin,
    )) {
      state = state.copyWith(
        toastNoticeMessage: '⛔ 관리자 ID만 보스 레이드를 개설할 수 있습니다.',
      );
      return false;
    }

    try {
      await _dio.post(
        '/admin/raids',
        data: {
          'bossName': bossName,
          'startTime': startTime.toIso8601String(),
          'durationMinutes': durationMinutes,
          'targetDistanceKm': targetHpKm,
        },
      );
    } catch (_) {}

    final newRoom = RaidRoom(
      id: 'raid_${DateTime.now().millisecondsSinceEpoch}',
      bossName: bossName,
      startTime: startTime,
      durationMinutes: durationMinutes,
      targetHpKm: targetHpKm,
      participantTiers: const ['SILVER II'],
      hasFirstTimeRunner: true,
    );

    state = state.copyWith(
      rooms: [newRoom, ...state.rooms],
      activeLobbyRoomId: newRoom.id,
    );

    if (_lobbySocketInitialized) {
      _socketService.connectAndJoin(
        raidId: newRoom.id,
        nickname: _currentNickname,
      );
    }
    return true;
  }

  String? sendLobbyChat({
    required String userId,
    required String nickname,
    required String rawText,
  }) {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) return null;

    final lower = trimmed.toLowerCase();
    final hasProfanity = _profanityWords.any((word) => lower.contains(word));
    if (hasProfanity) {
      return '비속어 및 부적절한 표현이 감지되어 메시지 전송이 차단되었습니다.';
    }

    final roomId = state.activeRoom?.id ??
        (state.activeLobbyRoomId.isNotEmpty
            ? state.activeLobbyRoomId
            : (state.rooms.isNotEmpty ? state.rooms.first.id : 'raid_01'));

    _socketService.sendChatMessage(
      raidId: roomId,
      senderId: userId,
      nickname: nickname,
      tier: 'SILVER II',
      text: trimmed,
    );

    final newMsg = RaidChatMessageEvent(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      senderId: userId,
      nickname: nickname,
      tier: 'SILVER II',
      text: trimmed,
      timestamp: DateTime.now(),
    );

    state = state.copyWith(chatMessages: [...state.chatMessages, newMsg]);
    return null;
  }

  void reportAndKickParticipant({
    required RaidChatMessageEvent targetMessage,
    required String reason,
  }) {
    final roomId = state.activeRoom?.id ??
        (state.activeLobbyRoomId.isNotEmpty
            ? state.activeLobbyRoomId
            : (state.rooms.isNotEmpty ? state.rooms.first.id : 'raid_01'));

    _socketService.reportUser(
      raidId: roomId,
      targetUserId: targetMessage.senderId,
      targetNickname: targetMessage.nickname,
      reason: reason,
    );

    final updatedParticipants = state.lobbyParticipants
        .where((p) => p.userId != targetMessage.senderId)
        .toList();

    final systemMsg = RaidChatMessageEvent(
      id: 'kick_${DateTime.now().millisecondsSinceEpoch}',
      senderId: 'system',
      nickname: 'SYSTEM',
      text:
          '🚨 신고 접수로 [${targetMessage.nickname}] 님이 대기실에서 퇴장 처리되었습니다. (사유: $reason)',
      timestamp: DateTime.now(),
      isSystem: true,
    );

    state = state.copyWith(
      lobbyParticipants: updatedParticipants,
      chatMessages: [...state.chatMessages, systemMsg],
      toastNoticeMessage:
          '${targetMessage.nickname} 님에 대한 신고 및 퇴장 조치가 완료되었습니다.',
    );
  }

  Future<bool> enterRaidBattle({
    required RaidRoom room,
    required String userId,
    required String nickname,
  }) async {
    if (state.isMatchingRestricted) {
      state = state.copyWith(
        toastNoticeMessage:
            '🚫 무단 이탈 패널티로 매칭이 제한되어 있습니다. (${state.matchingRestrictionLabel ?? "30분 제한"})',
      );
      return false;
    }

    final granted = await _trackerService.requestPermissions();
    if (!granted) {
      state = state.copyWith(
        toastNoticeMessage: '위치 및 신체활동 권한을 허용해 주세요.',
      );
      return false;
    }

    _currentUserId = userId;
    _currentNickname = nickname;
    _pendingDeltaKm = 0.0;
    _pendingStepCount = 0;
    _lastTrackedKm = 0.0;
    _lastTrackedSteps = 0;

    _attachSocketListeners();
    _socketService.connectAndJoin(raidId: room.id, nickname: nickname);

    final initialRanks = [
      RaidParticipantRank(
          nickname: nickname, distanceKm: 0.0, pace: "--'--\"", isMe: true),
      const RaidParticipantRank(
          nickname: '파티원_민수', distanceKm: 1.42, pace: "5'15\""),
      const RaidParticipantRank(
          nickname: '파티원_지은', distanceKm: 1.18, pace: "5'28\""),
    ];

    final startHp = (room.targetHpKm - 2.60).clamp(1.0, room.targetHpKm);

    state = state.copyWith(
      activeLobbyRoomId: room.id,
      activeRoom: room,
      isInBattle: true,
      bossMaxHp: room.targetHpKm,
      bossRemainingHp: startHp,
      myDistanceKm: 0.0,
      mySpeedKmh: 0.0,
      mySpm: 0,
      elapsedSeconds: 0,
      rankings: initialRanks,
      combatLogs: ['🔥 [${room.bossName}] 레이드 전투에 입장했습니다!'],
      clearCheatWarning: true,
      clearToastNotice: true,
      isCompleted: false,
    );

    await _trackerSub?.cancel();
    _trackerSub =
        _trackerService.snapshotStream.listen(_onRaidTrackingSnapshot);
    await _trackerService.startTracking(mockMode: false);

    _battleSecondTimer?.cancel();
    _battleSecondTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (state.isInBattle && !state.isCompleted) {
        state = state.copyWith(elapsedSeconds: state.elapsedSeconds + 1);
      }
    });

    _delta10SecTimer?.cancel();
    _delta10SecTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (state.isInBattle &&
          !state.isCompleted &&
          state.activeRoom != null &&
          _socketService.isConnected) {
        _socketService.sendRunDelta(
          raidId: state.activeRoom!.id,
          userId: _currentUserId,
          deltaKm: _pendingDeltaKm,
          speedKmh: state.mySpeedKmh,
          stepCount: _pendingStepCount,
          spm: state.mySpm,
        );
        _pendingDeltaKm = 0.0;
        _pendingStepCount = 0;
      }
    });

    return true;
  }

  void _onRaidTrackingSnapshot(TrackingSnapshot snap) {
    if (!state.isInBattle || state.isCompleted) return;

    final rawDeltaKm = (snap.totalKm - _lastTrackedKm).clamp(0.0, 10.0);
    final isSpeedOrCadenceCheat =
        snap.speedKmh >= 28.0 || (rawDeltaKm > 0.05 && snap.spm == 0);

    if (snap.isCheatDetected || isSpeedOrCadenceCheat) {
      _lastTrackedKm = snap.totalKm;
      _lastTrackedSteps = snap.stepCount;

      if (state.activeRoom != null) {
        _socketService.sendRunDelta(
          raidId: state.activeRoom!.id,
          userId: _currentUserId,
          deltaKm: 0.0,
          speedKmh: snap.speedKmh,
          stepCount: 0,
          spm: 0,
        );
      }

      final reason = snap.cheatReason ??
          (snap.speedKmh >= 28.0
              ? '비정상 이동 속도(${snap.speedKmh.toStringAsFixed(1)} km/h)가 감지되어 보스 타격이 무효화되었습니다.'
              : '걸음 케이던스(SPM) 미감지 상태에서 거리가 급증하여 보스 타격이 무효화되었습니다.');

      _triggerCheatWarning(reason);
      return;
    }

    final deltaKm = rawDeltaKm;
    final deltaSteps = (snap.stepCount - _lastTrackedSteps).clamp(0, 100000);
    _lastTrackedKm = snap.totalKm;
    _lastTrackedSteps = snap.stepCount;

    _pendingDeltaKm += deltaKm;
    _pendingStepCount += deltaSteps;

    final rawNextHp =
        (state.bossRemainingHp - deltaKm).clamp(0.0, state.bossMaxHp);
    final defeated = rawNextHp <= 0.005;
    final nextHp = defeated ? 0.0 : rawNextHp;

    final updatedRanks = state.rankings.map((r) {
      if (r.isMe) {
        return RaidParticipantRank(
          nickname: _currentNickname,
          distanceKm: snap.totalKm,
          pace: state.myPaceFormatted,
          isMe: true,
        );
      }
      return r;
    }).toList()
      ..sort((a, b) => b.distanceKm.compareTo(a.distanceKm));

    final updatedLogs = [
      if (deltaKm > 0)
        '⚔️ $_currentNickname 타격! -${deltaKm.toStringAsFixed(2)}km (${snap.spm} SPM)',
      if (defeated) '🎉 [${state.activeRoom?.bossName ?? "보스"}] 토벌 성공!',
      ...state.combatLogs,
    ].take(6).toList();

    if (defeated) {
      _stopBattleTimersAndTracker();
    }

    state = state.copyWith(
      myDistanceKm: snap.totalKm,
      mySpeedKmh: snap.speedKmh,
      mySpm: snap.spm,
      bossRemainingHp: nextHp,
      rankings: updatedRanks,
      combatLogs: updatedLogs,
      isCompleted: defeated,
    );
  }

  void _applyPlayerLeftScaleDown(String leftNickname) {
    final beforeCount = state.rankings.length;
    if (beforeCount <= 1) return;

    final remainingRanks =
        state.rankings.where((r) => r.nickname != leftNickname).toList();
    final afterCount = remainingRanks.length;
    final ratio = afterCount / beforeCount;

    final adjustedMaxHp =
        double.parse((state.bossMaxHp * ratio).toStringAsFixed(2));
    final adjustedRemainingHp =
        double.parse((state.bossRemainingHp * ratio).toStringAsFixed(2));
    final alreadyDefeated = adjustedRemainingHp <= 0.005;

    if (alreadyDefeated) {
      _stopBattleTimersAndTracker();
    }

    state = state.copyWith(
      bossMaxHp: adjustedMaxHp,
      bossRemainingHp: alreadyDefeated ? 0.0 : adjustedRemainingHp,
      rankings: remainingRanks,
      isCompleted: alreadyDefeated,
      toastNoticeMessage:
          '⚠️ [$leftNickname] 중도 이탈! 남은 $afterCount인 기준으로 목표 거리가 ${adjustedMaxHp.toStringAsFixed(1)}km로 보정되었습니다.',
      combatLogs: [
        '⚠️ [$leftNickname] 중도 이탈 → 남은 인원($afterCount명) 기준 목표 HP 하향 보정 완료',
        ...state.combatLogs,
      ].take(6).toList(),
    );
  }

  void dismissCheatWarning() {
    state = state.copyWith(clearCheatWarning: true);
  }

  void dismissKickedReason() {
    state = state.copyWith(clearKickedReason: true);
  }

  void clearToastNotice() {
    state = state.copyWith(clearToastNotice: true);
  }

  void finishRaidAndShowResult() {
    _stopBattleTimersAndTracker();
    state = state.copyWith(
      bossRemainingHp: 0.0,
      isCompleted: true,
    );
  }

  Future<void> confirmBossDefeatedAndReturnToLobby() async {
    final defeatedBossName = state.activeRoom?.bossName ?? '레이드 보스';
    _syncRaidToMyPage(isDefeated: true);
    await exitRaidBattle(
      toastMessage: '🏆 [$defeatedBossName] 토벌 완료! 마이페이지와 목록에 반영되었습니다.',
    );
  }

  Future<void> abandonRaidWithPenalty() async {
    const rpPenalty = -15;
    final restrictedUntil = DateTime.now().add(const Duration(minutes: 30));

    _syncRaidToMyPage(isDefeated: false);

    if (state.activeRoom != null) {
      _socketService.emitAbandonPenalty(
        raidId: state.activeRoom!.id,
        userId: _currentUserId,
        nickname: _currentNickname,
      );
      try {
        await _dio.post(
          '/raids/${state.activeRoom!.id}/abandon-penalty',
          data: {
            'userId': _currentUserId,
            'rpDelta': rpPenalty,
            'matchingRestrictedUntil': restrictedUntil.toIso8601String(),
            'restrictionMinutes': 30,
          },
        );
      } catch (_) {}
    }

    final nextRpDelta = state.penaltyRpDelta + rpPenalty;
    final nextAbandonCount = state.abandonCount + 1;

    _stopBattleTimersAndTracker();

    state = state.copyWith(
      isInBattle: false,
      activeRoom: null,
      isCompleted: false,
      clearCheatWarning: true,
      penaltyRpDelta: nextRpDelta,
      matchingRestrictedUntil: restrictedUntil,
      abandonCount: nextAbandonCount,
      toastNoticeMessage:
          '🚫 무단 이탈 패널티 적용: 누적 $nextRpDelta RP · 30분 레이드 매칭 제한 (이탈 $nextAbandonCount회)',
    );

    if (_lobbySocketInitialized) {
      _socketService.connectAndJoin(
        raidId: state.activeLobbyRoomId,
        nickname: _currentNickname,
      );
    }
  }

  Future<void> exitRaidBattle({String? toastMessage}) async {
    _stopBattleTimersAndTracker();

    state = state.copyWith(
      isInBattle: false,
      activeRoom: null,
      isCompleted: false,
      clearCheatWarning: true,
      toastNoticeMessage: toastMessage,
    );

    if (_lobbySocketInitialized) {
      _socketService.connectAndJoin(
        raidId: state.activeLobbyRoomId,
        nickname: _currentNickname,
      );
    }
  }
}

extension _StringFallbackExt on String {
  String ifEmptyOrFallback(String fallback) => isEmpty ? fallback : this;
}

final raidProvider = NotifierProvider<RaidNotifier, RaidBattleState>(() {
  return RaidNotifier();
});