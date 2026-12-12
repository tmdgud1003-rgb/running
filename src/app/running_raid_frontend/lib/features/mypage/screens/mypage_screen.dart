import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/theme/pixel_theme.dart';
import '../../../core/widgets/pixel_ui.dart';
import '../../auth/providers/auth_provider.dart';
import '../../main_shell/home_welcome_screen.dart';
import '../models/mypage_summary.dart';
import '../providers/mypage_provider.dart';
import '../widgets/gear_management_sheet.dart';

class MyPageScreen extends ConsumerWidget {
  const MyPageScreen({super.key});

  Future<void> _pickImage(WidgetRef ref) async {
    final picker = ImagePicker();
    final picked = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 80,
    );
    if (picked != null) {
      await ref.read(mypageProvider.notifier).updateProfileImage(picked.path);
    }
  }

  Future<void> _openGearSheet(BuildContext context, WidgetRef ref) async {
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: PixelTheme.deepForest,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      builder: (_) => const GearManagementSheet(),
    );
    if (context.mounted) ref.invalidate(gearStorageProvider);
  }

  Future<void> _confirmResetRecords(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF12262C),
        title: const Text(
          '기록 초기화',
          style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
        ),
        content: const Text(
          '티어를 BRONZE로 되돌리고 누적 거리 및 개인·레이드 기록을 모두 0으로 초기화할까요?',
          style: TextStyle(color: Colors.white70, fontSize: 13.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('취소', style: TextStyle(color: Colors.white60)),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFFFB74D),
              foregroundColor: const Color(0xFF1A1408),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(
              '초기화',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      ref.read(mypageProvider.notifier).resetToStarterState();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final asyncSummary = ref.watch(mypageProvider);
    final authUser = ref.watch(authProvider).user;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: PixelTheme.deepForest,
        appBar: AppBar(
          leading: Padding(
            padding: const EdgeInsets.all(8.0),
            child: PixelButton(
              onPressed: () => context.go('/home'),
              padding: const EdgeInsets.all(5),
              color: PixelTheme.darkSlate,
              borderColor: PixelTheme.mint,
              shadowColor: PixelTheme.deepForest,
              child: const PixelIcon(
                PixelIconKind.close,
                size: 18,
                color: PixelTheme.ivory,
              ),
            ),
          ),
          title: const Text(
            '마이페이지',
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 18,
              color: Colors.white,
              letterSpacing: 0.4,
            ),
          ),
          centerTitle: true,
          backgroundColor: PixelTheme.deepForest,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          actions: [
            if (authUser?.isAdmin == true)
              PixelBadge(
                label: 'ADMIN',
                color: PixelTheme.gold,
                icon: PixelIconKind.shield,
              ),
            IconButton(
              icon: const Icon(
                Icons.restart_alt_rounded,
                color: Colors.white70,
              ),
              tooltip: '기록 초기화',
              onPressed: () => _confirmResetRecords(context, ref),
            ),
            IconButton(
              icon: const Icon(Icons.logout_rounded, color: Colors.white70),
              tooltip: '로그아웃',
              onPressed: () async {
                ref.read(hasShownInitialAttendanceProvider.notifier).state =
                    false;
                await ref.read(authProvider.notifier).logout();
                if (context.mounted) context.go('/login');
              },
            ),
          ],
        ),
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF0D2127), Color(0xFF0A171C), Color(0xFF0E231D)],
            ),
          ),
          child: asyncSummary.when(
            loading: () => const _MyPageSkeleton(),
            error: (error, _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      '마이페이지 정보를 불러오지 못했습니다.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: PixelTheme.ivory),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      error is FormatException
                          ? error.message
                          : '네트워크 상태를 확인한 후 다시 시도해 주세요.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: PixelTheme.silver,
                        fontSize: 11,
                      ),
                    ),
                    const SizedBox(height: 16),
                    PixelButton(
                      onPressed: () => ref.read(mypageProvider.notifier).load(),
                      color: PixelTheme.aqua,
                      child: const Text(
                        '다시 시도',
                        style: TextStyle(
                          color: PixelTheme.deepForest,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            data: (data) => RefreshIndicator(
              color: const Color(0xFF4DD0E1),
              backgroundColor: const Color(0xFF112329),
              onRefresh: () => ref.read(mypageProvider.notifier).load(),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 40),
                children: [
                  _buildHudHeader(ref, data),
                  const SizedBox(height: 14),
                  _buildTotalDistanceHero(data),
                  const SizedBox(height: 14),
                  _buildStreakAndWeeklyRow(ref, data),
                  const SizedBox(height: 20),
                  _buildRaidRecordsSection(data),
                  const SizedBox(height: 20),
                  _buildPersonalRecordsSection(
                    context,
                    _validRuns(data.recentRuns),
                  ),
                  const SizedBox(height: 22),
                  _buildGearSection(context, ref),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<RunRecordItem> _validRuns(List<RunRecordItem> records) {
    final runs = records.where((run) => run.distanceKm > 0).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    return runs;
  }

  _TierProgress _tierProgress(String tier, int? paceSeconds) {
    final normalizedTier = tier.trim().toUpperCase().replaceAll('_', ' ');
    var currentIndex = _paceTierRanks.indexWhere(
      (rank) => rank.name == normalizedTier,
    );

    if (currentIndex < 0) {
      final baseTier = _paceTierRanks
          .map((rank) => rank.name.split(' ').first)
          .firstWhere(
            (name) =>
                normalizedTier == name || normalizedTier.startsWith('$name '),
            orElse: () => normalizedTier == 'CHALLENGER' ? 'DIAMOND' : 'BRONZE',
          );
      final matchingRanks = _paceTierRanks
          .asMap()
          .entries
          .where((entry) => entry.value.name.startsWith('$baseTier '))
          .toList();
      currentIndex = matchingRanks.first.key;
      if (paceSeconds != null) {
        for (final entry in matchingRanks.reversed) {
          if (paceSeconds <= entry.value.seconds) {
            currentIndex = entry.key;
            break;
          }
        }
      }
    }

    final current = _paceTierRanks[currentIndex];
    final next = currentIndex + 1 < _paceTierRanks.length
        ? _paceTierRanks[currentIndex + 1]
        : null;
    var progress = 0.0;
    if (paceSeconds != null) {
      if (next == null) {
        progress = 1;
      } else if (current.seconds == next.seconds) {
        progress = paceSeconds <= next.seconds ? 1 : 0;
      } else {
        progress =
            ((current.seconds - paceSeconds) / (current.seconds - next.seconds))
                .clamp(0.0, 1.0);
      }
    }
    return _TierProgress(current: current, next: next, value: progress);
  }

  String _formatPaceSeconds(int seconds) =>
      "${seconds ~/ 60}'${(seconds % 60).toString().padLeft(2, '0')}\"";

  String _formatPaceGap(int difference) {
    if (difference < 0) {
      return '-${_formatPaceSeconds(-difference)} 단축 필요';
    }
    if (difference == 0) return '목표 페이스 달성';
    return '${_formatPaceSeconds(difference)} 목표보다 빠름';
  }

  Widget _buildHudHeader(WidgetRef ref, MyPageSummary data) {
    ImageProvider? avatarImg;
    if (data.profileImageUrl != null) {
      avatarImg = data.profileImageUrl!.startsWith('http')
          ? NetworkImage(data.profileImageUrl!)
          : FileImage(File(data.profileImageUrl!)) as ImageProvider;
    }

    final paceSeconds = RunRecordItem.paceSeconds(data.avgPace);
    final tierProgress = _tierProgress(data.tier, paceSeconds);
    final displayTier = tierProgress.current.name;

    return PixelCard(
      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
      color: PixelTheme.darkSlate,
      borderColor: PixelTheme.mint,
      child: Column(
        children: [
          GestureDetector(
            onTap: () => _pickImage(ref),
            child: Stack(
              alignment: Alignment.bottomRight,
              children: [
                PixelPanel(
                  padding: const EdgeInsets.all(3),
                  color: PixelTheme.deepForest,
                  borderColor: PixelTheme.aqua,
                  child: SizedBox(
                    width: 76,
                    height: 76,
                    child: avatarImg == null
                        ? const Center(
                            child: PixelIcon(
                              PixelIconKind.user,
                              size: 42,
                              color: PixelTheme.ivory,
                            ),
                          )
                        : Image(image: avatarImg, fit: BoxFit.cover),
                  ),
                ),
                PixelPanel(
                  padding: const EdgeInsets.all(4),
                  color: PixelTheme.darkSlate,
                  borderColor: PixelTheme.gold,
                  child: const Icon(
                    Icons.camera_alt_rounded,
                    size: 14,
                    color: PixelTheme.gold,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            data.nickname,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 5),
          PixelBadge(
            label: 'TIER · $displayTier',
            color: PixelTheme.tierColor(displayTier),
            icon: PixelIconKind.shield,
          ),
          const SizedBox(height: 12),
          _buildTierProgress(tierProgress, paceSeconds),
        ],
      ),
    );
  }

  Widget _buildTierProgress(_TierProgress progress, int? paceSeconds) {
    final currentPace = paceSeconds == null
        ? '—'
        : _formatPaceSeconds(paceSeconds);
    final next = progress.next;
    final targetText = next == null
        ? '최고 티어 도달'
        : '다음 목표: ${next.name} (${_formatPaceSeconds(next.seconds)}/km)';
    final remainingText = next == null
        ? (paceSeconds == null ? '페이스 기록 후 진행도 표시' : '최고 등급 달성')
        : paceSeconds == null
        ? '페이스 기록 후 진행도 표시'
        : _formatPaceGap(next.seconds - paceSeconds);

    return PixelPanel(
      padding: const EdgeInsets.all(10),
      color: PixelTheme.deepForest,
      borderColor: PixelTheme.tierColor(progress.current.name),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  '승급 진행도',
                  style: TextStyle(
                    color: PixelTheme.ivory,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                '평균 페이스 $currentPace',
                style: const TextStyle(
                  color: PixelTheme.aqua,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          Text(
            targetText,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.78),
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 7),
          _PixelGauge(progress: progress.value, color: PixelTheme.gold),
          const SizedBox(height: 5),
          Text(
            remainingText,
            style: const TextStyle(
              color: PixelTheme.gold,
              fontSize: 11,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTotalDistanceHero(MyPageSummary data) {
    return PixelCard(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
      color: PixelTheme.darkSlate,
      borderColor: PixelTheme.aqua,
      child: Column(
        children: [
          const Text(
            'Total Distance',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: PixelTheme.aqua,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '${data.totalDistanceKm.toStringAsFixed(3)}km',
            style: PixelTheme.numericStyle.copyWith(
              fontSize: 29,
              fontWeight: FontWeight.w900,
              color: PixelTheme.ivory,
              letterSpacing: -0.3,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStreakAndWeeklyRow(WidgetRef ref, MyPageSummary data) {
    final barValues = List<double>.generate(7, (idx) {
      if (idx < data.recentRuns.length) {
        return (data.recentRuns[idx].distanceKm / 10.0).clamp(0.10, 1.0);
      }
      return 0.08;
    }).reversed.toList();

    return Row(
      children: [
        Expanded(
          child: _HudPanelCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const PixelIcon(
                      PixelIconKind.fire,
                      color: PixelTheme.fire,
                      size: 18,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        '연속 출석 ${data.attendanceStreak}일째',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _PixelGauge(
                  progress: (data.attendanceStreak / 7).clamp(0.0, 1.0),
                  color: PixelTheme.gold,
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  height: 34,
                  child: PixelButton(
                    onPressed: data.isCheckedInToday
                        ? null
                        : () => ref.read(mypageProvider.notifier).checkIn(),
                    color: PixelTheme.gold,
                    borderColor: PixelTheme.ivory,
                    shadowColor: const Color(0xFF6D3B08),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Text(
                      data.isCheckedInToday ? '출석 완료' : '출석 체크',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: data.isCheckedInToday
                            ? Colors.white60
                            : PixelTheme.deepForest,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _HudPanelCard(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      '주간 리포트',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      '${data.soloDistanceKm.toStringAsFixed(1)}km',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF80DEEA),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 56,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: List.generate(barValues.length, (idx) {
                      final ratio = barValues[idx];
                      final hasRun = idx < data.recentRuns.length;
                      return Container(
                        width: 12,
                        height: 52 * ratio,
                        decoration: BoxDecoration(
                          color: hasRun
                              ? (idx == barValues.length - 1
                                    ? PixelTheme.gold
                                    : PixelTheme.aqua)
                              : PixelTheme.deepForest,
                          border: Border.all(
                            color: hasRun
                                ? PixelTheme.ivory.withValues(alpha: 0.6)
                                : PixelTheme.silver.withValues(alpha: 0.3),
                          ),
                        ),
                      );
                    }),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPersonalRecordsSection(
    BuildContext context,
    List<RunRecordItem> runs,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: _SectionHeader(
                title: '활동 기록',
                accentColor: PixelTheme.mint,
              ),
            ),
            if (runs.length > 3)
              PixelButton(
                onPressed: () => _showAllRuns(context, runs),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
                color: PixelTheme.darkSlate,
                borderColor: PixelTheme.aqua,
                child: const Text(
                  '전체보기 >',
                  style: TextStyle(
                    color: PixelTheme.aqua,
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (runs.isEmpty)
          PixelPanel(
            padding: const EdgeInsets.all(18),
            color: PixelTheme.panel,
            borderColor: PixelTheme.mint,
            child: Column(
              children: [
                const PixelIcon(
                  PixelIconKind.runner,
                  color: PixelTheme.mint,
                  size: 28,
                ),
                const SizedBox(height: 10),
                const Text(
                  '아직 러닝 기록이 없습니다.\n첫 러닝을 시작해보세요!',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: PixelTheme.ivory,
                    fontSize: 13,
                    height: 1.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                PixelButton(
                  onPressed: () => context.go('/running'),
                  color: PixelTheme.mint,
                  borderColor: PixelTheme.ivory,
                  shadowColor: PixelTheme.deepForest,
                  child: const Text(
                    '러닝 시작하기',
                    style: TextStyle(
                      color: PixelTheme.deepForest,
                      fontSize: 13,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ],
            ),
          )
        else
          ...runs
              .take(3)
              .map(
                (run) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _buildHudRunCard(context, run),
                ),
              ),
      ],
    );
  }

  Widget _buildRaidRecordsSection(MyPageSummary data) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeader(title: '레이드 전적 요약', accentColor: PixelTheme.fire),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _RaidStatCard(
                label: '토벌 성공',
                value: '${data.totalRaidCount}회',
                color: PixelTheme.fire,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _RaidStatCard(
                label: '총 기여도',
                value: '${data.raidDistanceKm.toStringAsFixed(1)} km',
                color: PixelTheme.abyss,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            const Expanded(
              child: _RaidStatCard(
                label: '최고 순위 / MVP',
                value: '—',
                color: PixelTheme.gold,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(child: _ShoeMileageCard()),
          ],
        ),
      ],
    );
  }

  Widget _buildHudRunCard(
    BuildContext context,
    RunRecordItem run, {
    VoidCallback? onPressed,
  }) {
    final isRaid = run.isRaid;
    final runColor = isRaid ? PixelTheme.fire : PixelTheme.mint;
    final calories = (run.distanceKm * 62).round();

    return PixelButton(
      onPressed:
          onPressed ?? () => context.push('/mypage/run-detail', extra: run),
      padding: const EdgeInsets.all(12),
      color: PixelTheme.darkSlate,
      borderColor: runColor,
      shadowColor: PixelTheme.deepForest,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              PixelBadge(label: isRaid ? '레이드' : '개인', color: runColor),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  run.bossName ?? run.date,
                  textAlign: TextAlign.right,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.7),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _ActivityMetric(
                label: '거리',
                value: '${run.distanceKm.toStringAsFixed(2)} km',
              ),
              _ActivityMetric(
                label: '페이스',
                value: run.avgPace == "--'--\"" ? '—' : run.avgPace,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _ActivityMetric(label: '추정 열량', value: '$calories kcal'),
              _ActivityMetric(
                label: '획득 RP',
                value: run.earnedRp == null ? '—' : '${run.earnedRp} RP',
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showAllRuns(BuildContext context, List<RunRecordItem> runs) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => FractionallySizedBox(
        heightFactor: 0.85,
        child: PixelPanel(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
          color: PixelTheme.deepForest,
          borderColor: PixelTheme.aqua,
          child: Column(
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      '전체 활동 기록',
                      style: TextStyle(
                        color: PixelTheme.ivory,
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  PixelButton(
                    onPressed: () => Navigator.pop(sheetContext),
                    padding: const EdgeInsets.all(6),
                    color: PixelTheme.darkSlate,
                    borderColor: PixelTheme.aqua,
                    child: const PixelIcon(
                      PixelIconKind.close,
                      size: 16,
                      color: PixelTheme.ivory,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView.builder(
                  itemCount: runs.length,
                  itemBuilder: (listContext, index) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _buildHudRunCard(
                      listContext,
                      runs[index],
                      onPressed: () {
                        Navigator.pop(sheetContext);
                        context.push('/mypage/run-detail', extra: runs[index]);
                      },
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

  Widget _buildGearSection(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: _SectionHeader(
                title: '내 장비',
                accentColor: Color(0xFF4DD0E1),
              ),
            ),
            PixelButton(
              onPressed: () => _openGearSheet(context, ref),
              color: PixelTheme.darkSlate,
              borderColor: PixelTheme.aqua,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PixelIcon(
                    PixelIconKind.shoe,
                    size: 16,
                    color: PixelTheme.aqua,
                  ),
                  SizedBox(width: 4),
                  Text(
                    '장비 등록',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: PixelTheme.aqua,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        PixelButton(
          onPressed: () => _openGearSheet(context, ref),
          color: PixelTheme.darkSlate,
          borderColor: PixelTheme.gold,
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              PixelPanel(
                padding: const EdgeInsets.all(8),
                color: PixelTheme.deepForest,
                borderColor: PixelTheme.gold,
                child: const PixelIcon(
                  PixelIconKind.shoe,
                  color: PixelTheme.gold,
                  size: 30,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text(
                          '장착 러닝 장비',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            color: PixelTheme.ivory,
                          ),
                        ),
                        const SizedBox(width: 6),
                        const PixelBadge(label: 'GEAR', color: PixelTheme.gold),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '등록된 러닝화·웨어러블 관리 및 마모도 확인',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.white.withValues(alpha: 0.68),
                      ),
                    ),
                  ],
                ),
              ),
              const PixelIcon(
                PixelIconKind.flag,
                color: PixelTheme.gold,
                size: 20,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

const _paceTierRanks = <_PaceTierRank>[
  _PaceTierRank('IRON III', 480),
  _PaceTierRank('IRON II', 480),
  _PaceTierRank('IRON I', 450),
  _PaceTierRank('BRONZE III', 420),
  _PaceTierRank('BRONZE II', 400),
  _PaceTierRank('BRONZE I', 380),
  _PaceTierRank('SILVER III', 360),
  _PaceTierRank('SILVER II', 340),
  _PaceTierRank('SILVER I', 320),
  _PaceTierRank('GOLD III', 300),
  _PaceTierRank('GOLD II', 288),
  _PaceTierRank('GOLD I', 276),
  _PaceTierRank('PLATINUM III', 264),
  _PaceTierRank('PLATINUM II', 252),
  _PaceTierRank('PLATINUM I', 240),
  _PaceTierRank('DIAMOND III', 228),
  _PaceTierRank('DIAMOND II', 216),
  _PaceTierRank('DIAMOND I', 204),
];

class _PaceTierRank {
  final String name;
  final int seconds;

  const _PaceTierRank(this.name, this.seconds);
}

class _TierProgress {
  final _PaceTierRank current;
  final _PaceTierRank? next;
  final double value;

  const _TierProgress({
    required this.current,
    required this.next,
    required this.value,
  });
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final Color accentColor;

  const _SectionHeader({required this.title, required this.accentColor});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(width: 4, height: 16, color: accentColor),
        const SizedBox(width: 8),
        Text(
          title,
          style: const TextStyle(
            fontSize: 15.5,
            fontWeight: FontWeight.w800,
            color: Colors.white,
          ),
        ),
      ],
    );
  }
}

class _RaidStatCard extends StatelessWidget {
  final String label;
  final String value;
  final Color color;

  const _RaidStatCard({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return _HudPanelCard(
      padding: const EdgeInsets.all(11),
      borderColor: color,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: color,
              fontSize: 10,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: PixelTheme.ivory,
              fontSize: 15,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}

class _ShoeMileageCard extends ConsumerWidget {
  const _ShoeMileageCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FutureBuilder<GearSlotMap>(
      future: ref.watch(gearStorageProvider.future),
      builder: (context, snapshot) {
        final shoe = snapshot.data?['신발'];
        final mileage = shoe == null
            ? snapshot.hasData
                  ? const _ShoeMileage(
                      accumulatedKm: 0,
                      maxLifeKm: 600,
                      isRegistered: false,
                    )
                  : null
            : _ShoeMileage(
                accumulatedKm: shoe.accumulatedKm,
                maxLifeKm: shoe.maxLifeKm,
              );
        final mileageText = snapshot.hasError
            ? '불러오기 실패'
            : mileage != null
            ? '${mileage.accumulatedKm.toStringAsFixed(0)} / '
                  '${mileage.maxLifeKm.toStringAsFixed(0)} km'
            : '불러오는 중';
        final condition = snapshot.hasError
            ? '장비 정보를 확인해 주세요'
            : mileage != null
            ? mileage.condition
            : '';

        return _HudPanelCard(
          padding: const EdgeInsets.all(11),
          borderColor: PixelTheme.gold,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '러닝화 마일리지',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: PixelTheme.gold,
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                mileageText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: PixelTheme.ivory,
                  fontSize: 13,
                  fontWeight: FontWeight.w900,
                ),
              ),
              if (condition.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  condition,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: snapshot.hasError
                        ? PixelTheme.fire
                        : Colors.white.withValues(alpha: 0.65),
                    fontSize: 9,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _ShoeMileage {
  final double accumulatedKm;
  final double maxLifeKm;
  final bool isRegistered;

  const _ShoeMileage({
    required this.accumulatedKm,
    required this.maxLifeKm,
    this.isRegistered = true,
  });

  String get condition {
    if (!isRegistered) return '러닝화를 등록해 주세요';
    if (maxLifeKm <= 0) return '수명 기준을 확인해 주세요';
    if (accumulatedKm >= maxLifeKm) return '교체 권장';
    if (accumulatedKm >= maxLifeKm * 0.8) return '교체 시기 확인';
    return '정상';
  }
}

class _ActivityMetric extends StatelessWidget {
  final String label;
  final String value;

  const _ActivityMetric({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.6),
              fontSize: 10,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: PixelTheme.ivory,
              fontSize: 12,
              fontWeight: FontWeight.w900,
            ),
          ),
        ],
      ),
    );
  }
}

class _HudPanelCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? borderColor;

  const _HudPanelCard({
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    return PixelPanel(
      padding: padding,
      color: PixelTheme.panel,
      borderColor: borderColor ?? PixelTheme.aqua,
      shadowColor: PixelTheme.deepForest,
      child: child,
    );
  }
}

class _MyPageSkeleton extends StatelessWidget {
  const _MyPageSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: List.generate(
        4,
        (index) => Container(
          height: index == 0 ? 150 : 90,
          margin: const EdgeInsets.only(bottom: 14),
          color: PixelTheme.darkSlate,
        ),
      ),
    );
  }
}

class _PixelGauge extends StatelessWidget {
  final double progress;
  final Color color;

  const _PixelGauge({required this.progress, required this.color});

  @override
  Widget build(BuildContext context) {
    const segmentCount = 10;
    final filledSegments = (progress.clamp(0.0, 1.0) * segmentCount).round();

    return Row(
      children: List.generate(segmentCount, (index) {
        return Expanded(
          child: Container(
            height: 10,
            margin: EdgeInsets.only(right: index == segmentCount - 1 ? 0 : 2),
            decoration: BoxDecoration(
              color: index < filledSegments ? color : PixelTheme.deepForest,
              border: Border.all(
                color: index < filledSegments
                    ? PixelTheme.ivory.withValues(alpha: 0.65)
                    : PixelTheme.silver.withValues(alpha: 0.35),
              ),
            ),
          ),
        );
      }),
    );
  }
}
