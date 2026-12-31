import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/auth/session.dart';
import '../../core/utils/error_formatter.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/state_panel.dart';
import '../../domain/models/user_center.dart';
import '../../domain/repositories/profile_repository.dart';
import '../../domain/repositories/user_center_repository.dart';

class GrowthScreen extends StatefulWidget {
  const GrowthScreen({
    super.key,
    required this.repository,
    required this.profiles,
    required this.session,
    required this.onLogin,
    this.demo = false,
  });

  final UserCenterRepository repository;
  final ProfileRepository profiles;
  final Session session;
  final VoidCallback onLogin;
  final bool demo;

  @override
  State<GrowthScreen> createState() => _GrowthScreenState();
}

class _GrowthScreenState extends State<GrowthScreen> {
  UserGrowthSummary? _summary;
  bool _loading = false;
  bool _signingIn = false;
  String? _error;
  late int _generation;

  @override
  void initState() {
    super.initState();
    _generation = widget.session.generation;
    widget.session.addListener(_onSessionChanged);
    if (widget.session.isLoggedIn) {
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    widget.session.removeListener(_onSessionChanged);
    super.dispose();
  }

  void _onSessionChanged() {
    if (!mounted) return;
    if (_generation != widget.session.generation) {
      _generation = widget.session.generation;
      setState(() {
        _summary = null;
        _error = null;
        _loading = false;
        _signingIn = false;
      });
      if (widget.session.isLoggedIn) {
        unawaited(_load());
      }
      return;
    }
    if (!widget.session.isLoggedIn) {
      setState(() {
        _summary = null;
        _error = null;
        _loading = false;
        _signingIn = false;
      });
    } else if (_summary == null && !_loading) {
      unawaited(_load());
    }
  }

  Future<void> _load() async {
    if (!widget.session.isLoggedIn || _loading) return;
    final owner = widget.session.generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.repository.growthSummary();
      if (!mounted || owner != widget.session.generation) return;
      setState(() => _summary = result);
    } catch (exception) {
      if (!mounted || owner != widget.session.generation) return;
      setState(
        () => _error = formatUserError(exception, fallback: '加载成长信息失败，请稍后重试'),
      );
    } finally {
      if (mounted && owner == widget.session.generation) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _refreshProfile(int owner) async {
    if (widget.demo || !widget.session.isLoggedIn) return;
    try {
      final refreshed = await widget.profiles.getMyProfile();
      if (mounted && owner == widget.session.generation) {
        widget.session.syncProfile(refreshed);
      }
    } catch (_) {
      /* Profile balance refresh is best-effort. */
    }
  }

  Future<void> _signIn() async {
    if (_signingIn || !widget.session.isLoggedIn) return;
    final owner = widget.session.generation;
    setState(() => _signingIn = true);
    try {
      final reward = await widget.repository.signIn();
      if (!mounted || owner != widget.session.generation) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '签到成功！获得 +${reward.rewardPoints} 积分、+${reward.rewardExp} 经验',
          ),
        ),
      );
      await _load();
      if (!mounted || owner != widget.session.generation) return;
      await _refreshProfile(owner);
    } catch (exception) {
      if (mounted && owner == widget.session.generation) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(formatUserError(exception, fallback: '签到失败，请稍后重试')),
          ),
        );
      }
    } finally {
      if (mounted && owner == widget.session.generation) {
        setState(() => _signingIn = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('签到与等级任务')),
      body: !widget.session.isLoggedIn
          ? StatePanel(
              message: widget.demo ? '离线演示不记录账号签到' : '登录后即可每日签到领取积分并查看等级成长任务',
              icon: Icons.military_tech_outlined,
              actionLabel: '登录',
              action: widget.demo ? null : widget.onLogin,
            )
          : _loading && _summary == null
          ? const SingleChildScrollView(
              physics: NeverScrollableScrollPhysics(),
              padding: EdgeInsets.all(16),
              child: ShimmerSweep(
                child: Column(
                  children: [
                    SkeletonBlock(height: 120, radius: 18),
                    SizedBox(height: 16),
                    SkeletonBlock(height: 240, radius: 18),
                    SizedBox(height: 16),
                    SkeletonBlock(height: 140, radius: 18),
                  ],
                ),
              ),
            )
          : _summary == null
          ? StatePanel(message: _error ?? '暂时无法获取签到与成长信息', action: _load)
          : RefreshIndicator(
              onRefresh: _load,
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 840),
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      _buildLevelCard(theme, scheme, _summary!),
                      const SizedBox(height: 16),
                      _buildCalendarCard(theme, scheme, _summary!.calendar),
                      if (_summary!.dailyTasks.isNotEmpty) ...[
                        const SizedBox(height: 20),
                        Text('每日任务', style: theme.textTheme.titleMedium),
                        const SizedBox(height: 10),
                        for (final task in _summary!.dailyTasks)
                          _buildTaskCard(theme, scheme, task),
                      ],
                      if (_summary!.onceTasks.isNotEmpty) ...[
                        const SizedBox(height: 20),
                        Text('成长里程碑', style: theme.textTheme.titleMedium),
                        const SizedBox(height: 10),
                        for (final task in _summary!.onceTasks)
                          _buildTaskCard(theme, scheme, task),
                      ],
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildLevelCard(
    ThemeData theme,
    ColorScheme scheme,
    UserGrowthSummary summary,
  ) {
    final ratio = summary.nextLevelExp > 0
        ? (summary.currentExp / summary.nextLevelExp).clamp(0.0, 1.0)
        : 1.0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'Lv.${summary.currentLevel}',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '当前经验 ${summary.currentExp} / ${summary.nextLevelExp}',
                    style: theme.textTheme.titleSmall,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: ratio,
                minHeight: 8,
                backgroundColor: scheme.surfaceContainerHighest,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              summary.expToNextLevel > 0
                  ? '再获得 ${summary.expToNextLevel} 点经验即可升至下一等级'
                  : '已达到当前最高等级',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCalendarCard(
    ThemeData theme,
    ColorScheme scheme,
    SignInCalendar cal,
  ) {
    final signedSet = cal.signedDays.toSet();
    final leadingBlanks = (cal.firstDayOfWeekMonday - 1).clamp(0, 6);
    final totalCells = leadingBlanks + cal.daysInMonth;
    const weekdays = ['一', '二', '三', '四', '五', '六', '日'];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${cal.year} 年 ${cal.month} 月签到',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '已连续签到 ${cal.continueDays} 天 · 下次奖励 +${cal.nextRewardPoints} 积分 / +${cal.nextRewardExp} 经验',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: cal.signedToday || _signingIn ? null : _signIn,
                  icon: _signingIn
                      ? const SizedBox.square(
                          dimension: 15,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          cal.signedToday
                              ? Icons.check_circle_outline
                              : Icons.task_alt_rounded,
                          size: 18,
                        ),
                  label: Text(cal.signedToday ? '今日已签' : '立即签到'),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                for (final wd in weekdays)
                  Expanded(
                    child: Center(
                      child: Text(
                        wd,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                mainAxisSpacing: 6,
                crossAxisSpacing: 6,
                mainAxisExtent: 38,
              ),
              itemCount: totalCells,
              itemBuilder: (context, index) {
                if (index < leadingBlanks) return const SizedBox.shrink();
                final day = index - leadingBlanks + 1;
                final signed = signedSet.contains(day);
                final isToday = day == cal.todayDay;
                return DecoratedBox(
                  decoration: BoxDecoration(
                    color: signed
                        ? scheme.primaryContainer
                        : scheme.surfaceContainer,
                    borderRadius: BorderRadius.circular(10),
                    border: isToday
                        ? Border.all(color: scheme.primary, width: 1.5)
                        : null,
                  ),
                  child: Center(
                    child: Text(
                      '$day',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: signed || isToday
                            ? FontWeight.w700
                            : FontWeight.w400,
                        color: signed
                            ? scheme.onPrimaryContainer
                            : scheme.onSurface,
                      ),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTaskCard(ThemeData theme, ColorScheme scheme, GrowthTask task) {
    final progress = task.totalCount > 0
        ? (task.doneCount / task.totalCount).clamp(0.0, 1.0)
        : (task.finished ? 1.0 : 0.0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(task.name, style: theme.textTheme.titleSmall),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: task.finished
                          ? scheme.primaryContainer
                          : scheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      task.finished
                          ? '已完成'
                          : '${task.doneCount}/${task.totalCount}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: task.finished
                            ? scheme.onPrimaryContainer
                            : scheme.onSecondaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
              if (task.description.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  task.description,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 5,
                        backgroundColor: scheme.surfaceContainerHighest,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    [
                      if (task.rewardExp > 0) '+${task.rewardExp} 经验',
                      if (task.rewardPoints > 0) '+${task.rewardPoints} 积分',
                    ].join(' · '),
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: scheme.primary,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
