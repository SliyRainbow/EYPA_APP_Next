import 'dart:async';
import 'package:flutter/material.dart';
import '../../app/moderation_target_link.dart';
import '../../core/auth/session.dart';
import '../../core/auth/session_generation_listener_mixin.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/state_panel.dart';
import '../../domain/models/moderation.dart';
import '../../domain/repositories/profile_repository.dart';
import 'moderation_view_model.dart';

class ModerationScreen extends StatefulWidget {
  const ModerationScreen({
    super.key,
    required this.profiles,
    required this.session,
    required this.onLogin,
    this.onOpenTarget,
    this.initialTab = 0,
    this.demo = false,
  });

  final ProfileRepository profiles;
  final Session session;
  final VoidCallback onLogin;
  final ValueChanged<MyModerationReport>? onOpenTarget;
  final int initialTab;
  final bool demo;

  @override
  State<ModerationScreen> createState() => _ModerationScreenState();
}

class _ModerationScreenState extends State<ModerationScreen>
    with SingleTickerProviderStateMixin, SessionGenerationListenerMixin {
  static const List<({String label, ModerationReportStatus? status})>
  _reportFilters = [
    (label: '全部', status: null),
    (label: '待处理', status: ModerationReportStatus.open),
    (label: '已受理', status: ModerationReportStatus.resolved),
    (label: '已驳回', status: ModerationReportStatus.dismissed),
  ];

  late final ModerationViewModel _model;
  late final TabController _tabs;

  @override
  Session get watchedSession => widget.session;

  @override
  void initState() {
    // Register the SessionViewModel listener before the screen mixin listener
    // so identity invalidation runs prior to triggering a reload.
    _model = ModerationViewModel(widget.profiles, widget.session);
    super.initState();
    _tabs = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 1),
    )..addListener(_handleTabChanged);
    _loadActiveTab();
  }

  @override
  void dispose() {
    _tabs.removeListener(_handleTabChanged);
    _tabs.dispose();
    _model.dispose();
    super.dispose();
  }

  @override
  void onSessionGenerationChanged() {
    _loadActiveTab();
  }

  void _loadActiveTab() {
    if (!widget.session.isLoggedIn) return;
    unawaited(
      _tabs.index == 0
          ? _model.loadReports(refresh: true)
          : _model.loadSanctions(),
    );
  }

  void _handleTabChanged() {
    if (!widget.session.isLoggedIn) return;
    unawaited(
      _tabs.index == 0
          ? _model.ensureReportsLoaded()
          : _model.ensureSanctionsLoaded(),
    );
  }

  Future<void> _openAppealSheet(MySanction sanction) async {
    if (widget.demo) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('离线演示不提交申诉')));
      return;
    }
    final initialGeneration = widget.session.generation;
    final submitted = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _SanctionAppealSheet(
        sanction: sanction,
        currentIdentityGeneration: () => widget.session.generation,
        initialGeneration: initialGeneration,
        onSubmit: (reason) => _model.submitAppeal(sanction, reason),
      ),
    );
    if (mounted &&
        submitted == true &&
        initialGeneration == widget.session.generation) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('申诉已提交，请等待审核')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: widget.session,
      builder: (context, _) {
        if (!widget.session.isLoggedIn) {
          return Scaffold(
            appBar: AppBar(title: const Text('举报与处罚记录')),
            body: StatePanel(
              message: '登录后查看举报处理进度与处罚申诉记录',
              icon: Icons.gavel_outlined,
              actionLabel: '登录',
              action: widget.onLogin,
            ),
          );
        }
        return Scaffold(
          appBar: AppBar(
            title: const Text('举报与处罚记录'),
            bottom: TabBar(
              controller: _tabs,
              tabs: const [
                Tab(key: ValueKey('moderation-tab-reports'), text: '我的举报'),
                Tab(key: ValueKey('moderation-tab-sanctions'), text: '我的处罚'),
              ],
            ),
          ),
          body: TabBarView(
            controller: _tabs,
            children: [
              ListenableBuilder(
                listenable: _model.reportsListenable,
                builder: (context, _) => _buildReportsTab(scheme),
              ),
              ListenableBuilder(
                listenable: _model.sanctionsListenable,
                builder: (context, _) => _buildSanctionsTab(scheme),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildReportsTab(ColorScheme scheme) {
    Widget content;
    if (_model.reportsLoading && !_model.reportsLoaded) {
      content = ShimmerSweep(
        child: ListView.separated(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
          itemCount: 4,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (_, _) => const OrderCardSkeleton(bodyLines: 2),
        ),
      );
    } else if (_model.reportsError != null && _model.reports.isEmpty) {
      content = StatePanel(
        message: _model.reportsError!,
        action: () => _model.loadReports(refresh: true),
      );
    } else if (_model.reports.isEmpty) {
      content = RefreshIndicator(
        onRefresh: () => _model.loadReports(refresh: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(height: 64),
            StatePanel(message: '暂无举报记录', icon: Icons.outlined_flag_rounded),
          ],
        ),
      );
    } else {
      content = RefreshIndicator(
        onRefresh: () => _model.loadReports(refresh: true),
        child: ListView.separated(
          key: const ValueKey('moderation-reports-list'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 24),
          itemCount: _model.reports.length + (_model.reportsHasMore ? 1 : 0),
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            if (index >= _model.reports.length) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Center(
                  child: _model.reportsLoadingMore
                      ? const CircularProgressIndicator()
                      : OutlinedButton(
                          key: const ValueKey('moderation-reports-load-more'),
                          onPressed: _model.loadMoreReports,
                          child: const Text('加载更多'),
                        ),
                ),
              );
            }
            return _ReportCard(
              report: _model.reports[index],
              onOpenTarget: widget.onOpenTarget,
            );
          },
        ),
      );
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: Column(
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              child: Row(
                children: [
                  for (final item in _reportFilters)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        key: ValueKey(
                          'report-filter-${item.status?.name ?? 'all'}',
                        ),
                        label: Text(item.label),
                        selected: _model.reportFilter == item.status,
                        onSelected: (_) =>
                            _model.selectReportFilter(item.status),
                      ),
                    ),
                ],
              ),
            ),
            if (_model.reportsError != null && _model.reports.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 4,
                ),
                child: Text(
                  _model.reportsError!,
                  style: TextStyle(fontSize: 12.5, color: scheme.error),
                ),
              ),
            Expanded(child: content),
          ],
        ),
      ),
    );
  }

  Widget _buildSanctionsTab(ColorScheme scheme) {
    Widget content;
    if (_model.sanctionsLoading && !_model.sanctionsLoaded) {
      content = ShimmerSweep(
        child: ListView.separated(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
          itemCount: 4,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (_, _) => const OrderCardSkeleton(bodyLines: 2),
        ),
      );
    } else if (_model.sanctionsError != null && _model.sanctions.isEmpty) {
      content = StatePanel(
        message: _model.sanctionsError!,
        action: _model.loadSanctions,
      );
    } else if (_model.sanctions.isEmpty) {
      content = RefreshIndicator(
        onRefresh: _model.loadSanctions,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          children: const [
            SizedBox(height: 64),
            StatePanel(
              message: '暂无处罚记录，继续保持良好社区互动',
              icon: Icons.verified_user_outlined,
            ),
          ],
        ),
      );
    } else {
      content = RefreshIndicator(
        onRefresh: _model.loadSanctions,
        child: ListView.separated(
          key: const ValueKey('moderation-sanctions-list'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
          itemCount: _model.sanctions.length,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, index) {
            final sanction = _model.sanctions[index];
            return _SanctionCard(
              sanction: sanction,
              submitting: _model.isAppealing(sanction.id),
              onAppeal: () => _openAppealSheet(sanction),
            );
          },
        ),
      );
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: content,
      ),
    );
  }
}

class _ReportCard extends StatelessWidget {
  const _ReportCard({required this.report, this.onOpenTarget});

  final MyModerationReport report;
  final ValueChanged<MyModerationReport>? onOpenTarget;

  (Color bg, Color fg) _statusColors(ColorScheme scheme) =>
      switch (report.status) {
        ModerationReportStatus.open => (
          scheme.secondaryContainer,
          scheme.onSecondaryContainer,
        ),
        ModerationReportStatus.resolved => (
          scheme.primaryContainer,
          scheme.onPrimaryContainer,
        ),
        ModerationReportStatus.dismissed => (
          scheme.surfaceContainerHighest,
          scheme.onSurfaceVariant,
        ),
        ModerationReportStatus.unknown => (
          scheme.surfaceContainerHighest,
          scheme.onSurfaceVariant,
        ),
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (badgeBg, badgeFg) = _statusColors(scheme);
    final excerpt = report.targetExcerpt.isNotEmpty
        ? report.targetExcerpt
        : (report.targetMissing ? '目标内容已删除或不可见' : '目标 #${report.targetId}');
    final canOpenTarget =
        onOpenTarget != null &&
        !report.targetMissing &&
        isValidModerationTargetLink(report.targetLink);

    final body = Padding(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _StatusBadge(
                label: report.status.label,
                background: badgeBg,
                foreground: badgeFg,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${report.targetTypeLabel} · ${report.reasonLabel}',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (canOpenTarget)
                Padding(
                  key: ValueKey('report-open-target-${report.id}'),
                  padding: const EdgeInsets.only(left: 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '查看目标',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 16,
                        color: scheme.primary,
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            excerpt,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: report.targetMissing && report.targetExcerpt.isEmpty
                  ? scheme.onSurfaceVariant
                  : scheme.onSurface,
            ),
          ),
          if (report.detail.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              '补充说明：${report.detail}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
          if (report.handleNote.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '处理说明',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    report.handleNote,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurface,
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              if (report.createdAt.isNotEmpty)
                Text(
                  '提交于 ${report.createdAt}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              if (report.handledAt.isNotEmpty)
                Text(
                  '处理于 ${report.handledAt}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ],
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: AppTheme.cardShadowOf(scheme),
      ),
      child: Card(
        key: ValueKey('report-card-${report.id}'),
        clipBehavior: Clip.antiAlias,
        shape: AppTheme.cardShapeOf(scheme, radius: 18),
        child: canOpenTarget
            ? InkWell(
                borderRadius: BorderRadius.circular(18),
                onTap: () => onOpenTarget!(report),
                child: body,
              )
            : body,
      ),
    );
  }
}

class _SanctionCard extends StatelessWidget {
  const _SanctionCard({
    required this.sanction,
    required this.submitting,
    required this.onAppeal,
  });

  final MySanction sanction;
  final bool submitting;
  final VoidCallback onAppeal;

  (Color bg, Color fg) _stateColors(ColorScheme scheme) {
    if (sanction.active) {
      return (scheme.errorContainer, scheme.onErrorContainer);
    }
    if (sanction.isRevoked) {
      return (scheme.primaryContainer, scheme.onPrimaryContainer);
    }
    return (scheme.surfaceContainerHighest, scheme.onSurfaceVariant);
  }

  (Color bg, Color fg) _appealColors(
    ColorScheme scheme,
    SanctionAppealStatus status,
  ) => switch (status) {
    SanctionAppealStatus.pending => (
      scheme.secondaryContainer,
      scheme.onSecondaryContainer,
    ),
    SanctionAppealStatus.approved => (
      scheme.primaryContainer,
      scheme.onPrimaryContainer,
    ),
    SanctionAppealStatus.rejected => (
      scheme.errorContainer,
      scheme.onErrorContainer,
    ),
    SanctionAppealStatus.unknown => (
      scheme.surfaceContainerHighest,
      scheme.onSurfaceVariant,
    ),
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (stateBg, stateFg) = _stateColors(scheme);
    final appeal = sanction.latestAppeal;
    final appealStatus = sanction.effectiveAppealStatus;

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: AppTheme.cardShadowOf(scheme),
      ),
      child: Card(
        key: ValueKey('sanction-card-${sanction.id}'),
        shape: AppTheme.cardShapeOf(scheme, radius: 18),
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _StatusBadge(
                    label: sanction.stateLabel,
                    background: stateBg,
                    foreground: stateFg,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      sanction.typeLabel,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              if (sanction.reason.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  '处罚原因：${sanction.reason}',
                  style: theme.textTheme.bodyMedium,
                ),
              ],
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  if (sanction.startsAt.isNotEmpty)
                    Text(
                      '生效时间：${sanction.startsAt}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  Text(
                    sanction.isPermanent
                        ? '有效期：永久'
                        : '截止时间：${sanction.expiresAt}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  if (sanction.isRevoked)
                    Text(
                      '解除时间：${sanction.revokedAt}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.primary,
                      ),
                    ),
                ],
              ),
              if (appealStatus != null || appeal != null) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            '最近申诉',
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                          if (appealStatus != null) ...[
                            const SizedBox(width: 8),
                            Builder(
                              builder: (context) {
                                final (bg, fg) = _appealColors(
                                  scheme,
                                  appealStatus,
                                );
                                return _StatusBadge(
                                  label: appealStatus.label,
                                  background: bg,
                                  foreground: fg,
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                      if (appeal != null && appeal.reason.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          '申诉理由：${appeal.reason}',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                      if (appeal != null && appeal.reviewNote.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          '审核回复：${appeal.reviewNote}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.primary,
                          ),
                        ),
                      ],
                      if (appeal != null &&
                          (appeal.createdAt.isNotEmpty ||
                              appeal.reviewedAt.isNotEmpty)) ...[
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 12,
                          runSpacing: 2,
                          children: [
                            if (appeal.createdAt.isNotEmpty)
                              Text(
                                '申诉于 ${appeal.createdAt}',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            if (appeal.reviewedAt.isNotEmpty)
                              Text(
                                '审核于 ${appeal.reviewedAt}',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.tonalIcon(
                  key: ValueKey('sanction-appeal-button-${sanction.id}'),
                  onPressed: sanction.hasPendingAppeal || submitting
                      ? null
                      : onAppeal,
                  icon: submitting
                      ? const SizedBox.square(
                          dimension: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          sanction.hasPendingAppeal
                              ? Icons.hourglass_top_rounded
                              : Icons.edit_note_rounded,
                          size: 18,
                        ),
                  label: Text(sanction.hasPendingAppeal ? '申诉审核中' : '提交申诉'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({
    required this.label,
    required this.background,
    required this.foreground,
  });

  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      label,
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
        color: foreground,
      ),
    ),
  );
}

class _SanctionAppealSheet extends StatefulWidget {
  const _SanctionAppealSheet({
    required this.sanction,
    required this.currentIdentityGeneration,
    required this.initialGeneration,
    required this.onSubmit,
  });

  final MySanction sanction;
  final int Function() currentIdentityGeneration;
  final int initialGeneration;
  final Future<String?> Function(String reason) onSubmit;

  @override
  State<_SanctionAppealSheet> createState() => _SanctionAppealSheetState();
}

class _SanctionAppealSheetState extends State<_SanctionAppealSheet> {
  final _controller = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    if (widget.currentIdentityGeneration() != widget.initialGeneration) {
      setState(() => _error = '登录状态已改变，请关闭后重试');
      return;
    }
    final text = _controller.text.trim();
    if (text.isEmpty) {
      setState(() => _error = '请填写申诉理由');
      return;
    }
    if (text.length > 500) {
      setState(() => _error = '申诉理由不能超过 500 字');
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    final error = await widget.onSubmit(text);
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _submitting = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    return PopScope(
      canPop: !_submitting,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 4, 20, bottomInset + 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '提交处罚申诉',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              widget.sanction.reason.isNotEmpty
                  ? '${widget.sanction.typeLabel} · ${widget.sanction.reason}'
                  : widget.sanction.typeLabel,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              key: const ValueKey('appeal-reason-input'),
              controller: _controller,
              enabled: !_submitting,
              maxLength: 500,
              minLines: 4,
              maxLines: 6,
              decoration: const InputDecoration(
                labelText: '申诉理由',
                hintText: '请客观说明情况与申诉依据（最多 500 字）',
                border: OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: TextStyle(fontSize: 12.5, color: scheme.error),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: _submitting
                      ? null
                      : () => Navigator.of(context).pop(false),
                  child: const Text('取消'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const ValueKey('appeal-submit-button'),
                  onPressed: _submitting ? null : _submit,
                  child: _submitting
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('确认提交'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
