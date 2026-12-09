import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../auth/providers/auth_provider.dart';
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

  void _openGearSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const GearManagementSheet(),
    );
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
        backgroundColor: const Color(0xFF0B191E),
        appBar: AppBar(
          leading: Padding(
            padding: const EdgeInsets.all(8.0),
            child: InkWell(
              onTap: () => context.go('/home'),
              borderRadius: BorderRadius.circular(20),
              child: Container(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.08),
                  border: Border.all(
                    color: const Color(0xFF4DD0E1).withValues(alpha: 0.35),
                  ),
                ),
                child: const Icon(
                  Icons.arrow_back_rounded,
                  color: Colors.white,
                  size: 20,
                ),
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
          backgroundColor: const Color(0xFF0D2127),
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          actions: [
            if (authUser?.isAdmin == true)
              Container(
                margin: const EdgeInsets.only(right: 6),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFDCE775).withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFDCE775)),
                ),
                child: const Text(
                  'ADMIN',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFFE6EE9C),
                  ),
                ),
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
            error: (_, _) => Center(
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF26C6DA),
                  foregroundColor: const Color(0xFF061619),
                ),
                onPressed: () => ref.read(mypageProvider.notifier).load(),
                child: const Text(
                  '다시 시도',
                  style: TextStyle(fontWeight: FontWeight.w800),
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
                  _buildPersonalRecordsSection(context, data),
                  const SizedBox(height: 20),
                  _buildRaidRecordsSection(data),
                  const SizedBox(height: 22),
                  _buildGearSection(context),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHudHeader(WidgetRef ref, MyPageSummary data) {
    ImageProvider? avatarImg;
    if (data.profileImageUrl != null) {
      avatarImg = data.profileImageUrl!.startsWith('http')
          ? NetworkImage(data.profileImageUrl!)
          : FileImage(File(data.profileImageUrl!)) as ImageProvider;
    }

    final displayTier = data.tier.isEmpty ? kInitialStarterTier : data.tier;

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xFF16323B).withValues(alpha: 0.92),
            const Color(0xFF1A2A36).withValues(alpha: 0.92),
          ],
        ),
        border: Border.all(
          color: const Color(0xFF4DD0E1).withValues(alpha: 0.4),
        ),
      ),
      child: Column(
        children: [
          GestureDetector(
            onTap: () => _pickImage(ref),
            child: Stack(
              alignment: Alignment.bottomRight,
              children: [
                Container(
                  padding: const EdgeInsets.all(2.5),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: const Color(0xFF4DD0E1).withValues(alpha: 0.85),
                      width: 2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF26C6DA).withValues(alpha: 0.28),
                        blurRadius: 16,
                      ),
                    ],
                  ),
                  child: CircleAvatar(
                    radius: 38,
                    backgroundColor: const Color(0xFF1A333A),
                    backgroundImage: avatarImg,
                    child: avatarImg == null
                        ? const Icon(
                            Icons.person_rounded,
                            size: 42,
                            color: Color(0xFFB2EBF2),
                          )
                        : null,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.all(5),
                  decoration: BoxDecoration(
                    color: const Color(0xFF102226),
                    shape: BoxShape.circle,
                    border: Border.all(color: const Color(0xFF4DD0E1)),
                  ),
                  child: const Icon(
                    Icons.camera_alt_rounded,
                    size: 14,
                    color: Color(0xFF80DEEA),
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
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
            decoration: BoxDecoration(
              color: const Color(0xFF455A64).withValues(alpha: 0.55),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: const Color(0xFFB0BEC5).withValues(alpha: 0.6),
              ),
            ),
            child: Text(
              'TIER · $displayTier',
              style: const TextStyle(
                color: Color(0xFFECEFF1),
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTotalDistanceHero(MyPageSummary data) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          colors: [
            const Color(0xFF142E35).withValues(alpha: 0.92),
            const Color(0xFF193B32).withValues(alpha: 0.92),
          ],
        ),
        border: Border.all(
          color: const Color(0xFF4DD0E1).withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        children: [
          Text(
            'Total Distance',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF80DEEA).withValues(alpha: 0.85),
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '${data.totalDistanceKm.toStringAsFixed(3)}km',
            style: const TextStyle(
              fontSize: 29,
              fontWeight: FontWeight.w900,
              color: Colors.white,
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
                    const Icon(
                      Icons.local_fire_department_rounded,
                      color: Color(0xFFFF7043),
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
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: (data.attendanceStreak / 7).clamp(0.0, 1.0),
                    minHeight: 7,
                    backgroundColor: Colors.white.withValues(alpha: 0.12),
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      Color(0xFFFFB74D),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  height: 30,
                  child: FilledButton(
                    onPressed: data.isCheckedInToday
                        ? null
                        : () => ref.read(mypageProvider.notifier).checkIn(),
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFFFB74D),
                      disabledBackgroundColor: Colors.white.withValues(
                        alpha: 0.1,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: Text(
                      data.isCheckedInToday ? '출석 완료' : '출석 체크',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: data.isCheckedInToday
                            ? Colors.white60
                            : const Color(0xFF1A1408),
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
                          borderRadius: BorderRadius.circular(4),
                          color: hasRun
                              ? null
                              : Colors.white.withValues(alpha: 0.12),
                          gradient: hasRun
                              ? LinearGradient(
                                  begin: Alignment.bottomCenter,
                                  end: Alignment.topCenter,
                                  colors: idx == barValues.length - 1
                                      ? const [
                                          Color(0xFF26C6DA),
                                          Color(0xFFFFD54F),
                                        ]
                                      : const [
                                          Color(0xFF1E88E5),
                                          Color(0xFF4DD0E1),
                                        ],
                                )
                              : null,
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
    MyPageSummary data,
  ) {
    final paceDisplay = data.recentRuns.isEmpty ? "--'--\"" : data.avgPace;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeader(title: '개인 러닝 기록', accentColor: Color(0xFF4DD0E1)),
        const SizedBox(height: 8),
        _HudPanelCard(
          child: Column(
            children: [
              _metricLine(
                '누적 거리',
                '${data.soloDistanceKm.toStringAsFixed(2)} km',
              ),
              _metricLine('평균 페이스', paceDisplay),
              if (data.recentRuns.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Divider(
                    height: 1,
                    color: Colors.white.withValues(alpha: 0.1),
                  ),
                ),
                _metricLine('최근 기록', data.recentRuns.first.date),
                _metricLine(
                  '거리',
                  '${data.recentRuns.first.distanceKm.toStringAsFixed(2)} km',
                ),
                _metricLine('페이스', data.recentRuns.first.avgPace),
              ] else ...[
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    '아직 등록된 개인 러닝 기록이 없어요.',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.white.withValues(alpha: 0.55),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),
        ...data.recentRuns.map((run) => _buildHudRunCard(context, run)),
      ],
    );
  }

  Widget _buildRaidRecordsSection(MyPageSummary data) {
    final raidPaceDisplay = data.totalRaidCount > 0 ? data.avgPace : "--'--\"";

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const _SectionHeader(
          title: '레이드 러닝 기록',
          accentColor: Color(0xFFFFB74D),
        ),
        const SizedBox(height: 8),
        _HudPanelCard(
          borderColor: const Color(0xFFFFB74D).withValues(alpha: 0.35),
          child: Column(
            children: [
              _metricLine('총 참여 횟수', '${data.totalRaidCount} 회'),
              _metricLine(
                '누적 레이드 거리',
                '${data.raidDistanceKm.toStringAsFixed(2)} km',
              ),
              _metricLine('레이드 평균 페이스', raidPaceDisplay),
              if (data.totalRaidCount == 0)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    '아직 참여한 레이드 러닝 기록이 없어요.',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.white.withValues(alpha: 0.55),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildGearSection(BuildContext context) {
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
            InkWell(
              onTap: () => _openGearSheet(context),
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF16363D),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: const Color(0xFF4DD0E1).withValues(alpha: 0.65),
                  ),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add_rounded, size: 16, color: Color(0xFF80DEEA)),
                    SizedBox(width: 4),
                    Text(
                      '장비 등록',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF80DEEA),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        InkWell(
          onTap: () => _openGearSheet(context),
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF12252B).withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: const Color(0xFFFFB74D).withValues(alpha: 0.55),
                width: 1.3,
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    color: const Color(0xFFFFB74D).withValues(alpha: 0.14),
                    border: Border.all(
                      color: const Color(0xFFFFB74D).withValues(alpha: 0.6),
                    ),
                  ),
                  child: const Icon(
                    Icons.directions_run_rounded,
                    color: Color(0xFFFFB74D),
                    size: 26,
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
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFB74D)
                                  .withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: const Color(0xFFFFB74D)
                                    .withValues(alpha: 0.7),
                              ),
                            ),
                            child: const Text(
                              'GEAR',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w900,
                                color: Color(0xFFFFB74D),
                              ),
                            ),
                          ),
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
                const Icon(
                  Icons.chevron_right_rounded,
                  color: Color(0xFFFFB74D),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              backgroundColor: const Color(0xFF142E35),
              side: BorderSide(
                color: const Color(0xFF4DD0E1).withValues(alpha: 0.7),
                width: 1.5,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            onPressed: () => _openGearSheet(context),
            icon: const Icon(
              Icons.inventory_2_outlined,
              color: Color(0xFF80DEEA),
              size: 19,
            ),
            label: const Text(
              '장비 현황',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: Colors.white,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _metricLine(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              color: Colors.white.withValues(alpha: 0.68),
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHudRunCard(BuildContext context, RunRecordItem run) {
    return GestureDetector(
      onTap: () => context.push('/mypage/run-detail', extra: run),
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFF142A30).withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: const Color(0xFF81C784).withValues(alpha: 0.38),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${run.distanceKm.toStringAsFixed(2)} km · ${run.avgPace}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 14.5,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  run.date,
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.white.withValues(alpha: 0.6),
                  ),
                ),
              ],
            ),
            const Icon(Icons.chevron_right_rounded, color: Color(0xFF80DEEA)),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  final Color accentColor;

  const _SectionHeader({required this.title, required this.accentColor});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 4,
          height: 16,
          decoration: BoxDecoration(
            color: accentColor,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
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
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: const Color(0xFF112329).withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: borderColor ?? const Color(0xFF4DD0E1).withValues(alpha: 0.28),
        ),
      ),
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
          decoration: BoxDecoration(
            color: const Color(0xFF142A30),
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
    );
  }
}
