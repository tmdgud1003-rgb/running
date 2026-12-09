import 'dart:async';

import 'package:socket_io_client/socket_io_client.dart' as io;

import '../../../core/constants/api_constants.dart';

class BossHpUpdateEvent {
  final double remainingHp;
  final double totalHp;
  final String lastAttacker;
  final double damage;

  const BossHpUpdateEvent({
    required this.remainingHp,
    required this.totalHp,
    required this.lastAttacker,
    required this.damage,
  });
}

class RaidChatMessageEvent {
  final String id;
  final String senderId;
  final String nickname;
  final String tier;
  final String text;
  final DateTime timestamp;
  final bool isSystem;

  const RaidChatMessageEvent({
    required this.id,
    required this.senderId,
    required this.nickname,
    this.tier = 'SILVER II',
    required this.text,
    required this.timestamp,
    this.isSystem = false,
  });
}

class RaidPlayerLeftEvent {
  final String nickname;
  final int remainingPlayers;

  const RaidPlayerLeftEvent({
    required this.nickname,
    required this.remainingPlayers,
  });
}

class RaidSocketService {
  io.Socket? _socket;
  bool _isConnected = false;
  String? _lastRaidId;
  String? _lastUserId;
  String? _lastNickname;

  final _hpController = StreamController<BossHpUpdateEvent>.broadcast();
  final _cheatController = StreamController<String>.broadcast();
  final _chatController = StreamController<RaidChatMessageEvent>.broadcast();
  final _kickedController = StreamController<String>.broadcast();
  final _playerLeftController =
      StreamController<RaidPlayerLeftEvent>.broadcast();
  final _connectionController = StreamController<bool>.broadcast();
  final _errorController = StreamController<String>.broadcast();

  Stream<BossHpUpdateEvent> get hpStream => _hpController.stream;
  Stream<String> get cheatWarningStream => _cheatController.stream;
  Stream<RaidChatMessageEvent> get chatStream => _chatController.stream;
  Stream<String> get kickedStream => _kickedController.stream;
  Stream<RaidPlayerLeftEvent> get playerLeftStream =>
      _playerLeftController.stream;
  Stream<bool> get connectionStream => _connectionController.stream;
  Stream<String> get errorStream => _errorController.stream;
  bool get isConnected => _isConnected;

  void connectAndJoin({
    required String raidId,
    required String userId,
    required String nickname,
    String? accessToken,
  }) {
    disconnect();
    _lastRaidId = raidId;
    _lastUserId = userId;
    _lastNickname = nickname;

    _socket = io.io(
      ApiConstants.socketUrl,
      io.OptionBuilder()
          .setTransports(['websocket'])
          .enableReconnection()
          .setReconnectionAttempts(10)
          .setReconnectionDelay(2000)
          .setAuth(accessToken == null ? {} : {'token': accessToken})
          .disableAutoConnect()
          .build(),
    );

    _socket!.onConnect((_) {
      _isConnected = true;
      _connectionController.add(true);
      _emitJoinRaid();
    });

    // 네트워크 끊김 후 재연결 시 자동 복구
    _socket!.onReconnect((_) {
      _isConnected = true;
      _connectionController.add(true);
      _emitJoinRaid();
    });

    _socket!.on('boss_hp_update', (data) {
      if (data is Map) {
        _hpController.add(
          BossHpUpdateEvent(
            remainingHp: (data['remainingHp'] as num?)?.toDouble() ?? 0.0,
            totalHp: (data['totalHp'] as num?)?.toDouble() ?? 0.0,
            lastAttacker: data['lastAttacker']?.toString() ?? '파티원',
            damage: (data['damage'] as num?)?.toDouble() ?? 0.0,
          ),
        );
      }
    });

    _socket!.on('cheat_warning', (data) {
      final msg =
          (data is Map ? data['message']?.toString() : data?.toString()) ??
          '비정상적인 이동 속도 및 케이던스가 감지되어 공격이 무효화되었습니다.';
      _cheatController.add(msg);
    });
    _socket!.on('raid_error', (data) {
      final message = data is Map ? data['error']?.toString() : null;
      _errorController.add(message ?? '레이드 서버에서 요청을 처리하지 못했습니다.');
    });

    // REQ-RAID-07: 대기실 실시간 채팅 수신
    _socket!.on('raid_chat_message', (data) {
      if (data is Map) {
        _chatController.add(
          RaidChatMessageEvent(
            id:
                data['id']?.toString() ??
                DateTime.now().millisecondsSinceEpoch.toString(),
            senderId: data['senderId']?.toString() ?? 'unknown',
            nickname: data['nickname']?.toString() ?? '러너',
            tier: data['tier']?.toString() ?? 'SILVER II',
            text: data['text']?.toString() ?? '',
            timestamp: DateTime.now(),
          ),
        );
      }
    });

    // REQ-RAID-08: 신고 누적/관리자 강제 퇴장 이벤트 수신
    _socket!.on('user_kicked', (data) {
      final reason =
          (data is Map ? data['reason']?.toString() : data?.toString()) ??
          '비속어 사용 및 신고 누적으로 레이드 대기실에서 퇴장 처리되었습니다.';
      _kickedController.add(reason);
    });

    // REQ-RAID-09: 레이드 중도 이탈 발생 시 남은 인원 보정 수신
    _socket!.on('player_left', (data) {
      if (data is Map) {
        _playerLeftController.add(
          RaidPlayerLeftEvent(
            nickname: data['nickname']?.toString() ?? '파티원',
            remainingPlayers: (data['remainingPlayers'] as num?)?.toInt() ?? 2,
          ),
        );
      }
    });

    _socket!.onDisconnect((_) {
      _isConnected = false;
      _connectionController.add(false);
    });

    _socket!.connect();
  }

  void _emitJoinRaid() {
    final raidId = int.tryParse(_lastRaidId ?? '');
    final userId = _lastUserId;
    if (raidId == null || raidId <= 0 || userId == null) {
      _errorController.add('유효한 레이드 방을 선택하지 않았습니다.');
      return;
    }
    _socket?.emit('join_raid', {
      'raidId': raidId,
      'userId': userId,
      'nickname': _lastNickname,
    });
  }

  void sendRunDelta({
    required String raidId,
    required String userId,
    required double deltaKm,
    required double speedKmh,
    required int stepCount,
    required int spm,
  }) {
    final parsedRaidId = int.tryParse(raidId);
    if (_socket != null &&
        _isConnected &&
        parsedRaidId != null &&
        deltaKm > 0) {
      _socket!.emit('send_run_delta', {
        'raidId': parsedRaidId,
        'userId': userId,
        'deltaKm': double.parse(deltaKm.toStringAsFixed(4)),
        'speedKmh': double.parse(speedKmh.toStringAsFixed(1)),
        'stepCount': stepCount,
        'spm': spm,
      });
    }
  }

  void sendChatMessage({
    required String raidId,
    required String senderId,
    required String nickname,
    required String tier,
    required String text,
  }) {
    if (_socket != null && _isConnected) {
      _socket!.emit('send_raid_chat', {
        'raidId': raidId,
        'senderId': senderId,
        'nickname': nickname,
        'tier': tier,
        'text': text,
      });
    }
  }

  void reportUser({
    required String raidId,
    required String targetUserId,
    required String targetNickname,
    required String reason,
  }) {
    if (_socket != null && _isConnected) {
      _socket!.emit('report_chat_user', {
        'raidId': raidId,
        'targetUserId': targetUserId,
        'targetNickname': targetNickname,
        'reason': reason,
      });
    }
  }

  void emitAbandonPenalty({
    required String raidId,
    required String userId,
    required String nickname,
  }) {
    if (_socket != null && _isConnected) {
      _socket!.emit('abandon_raid', {
        'raidId': raidId,
        'userId': userId,
        'nickname': nickname,
      });
    }
  }

  void disconnect() {
    _socket?.dispose();
    _socket = null;
    _isConnected = false;
  }

  void dispose() {
    disconnect();
    _hpController.close();
    _cheatController.close();
    _chatController.close();
    _kickedController.close();
    _playerLeftController.close();
    _connectionController.close();
    _errorController.close();
  }
}
