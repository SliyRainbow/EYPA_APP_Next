import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/auth/session.dart';
import '../../core/utils/error_formatter.dart';
import '../../core/utils/formatters.dart';
import '../../domain/models/purchase_rejected.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/state_panel.dart';
import '../../domain/models/user_center.dart';
import '../../domain/repositories/profile_repository.dart';
import '../../domain/repositories/user_center_repository.dart';

class AccessPassScreen extends StatefulWidget {
  const AccessPassScreen({
    super.key,
    required this.repository,
    required this.profiles,
    required this.session,
    required this.onLogin,
    this.onOpenGrowth,
    this.demo = false,
  });

  final UserCenterRepository repository;
  final ProfileRepository profiles;
  final Session session;
  final VoidCallback onLogin;
  final VoidCallback? onOpenGrowth;
  final bool demo;

  @override
  State<AccessPassScreen> createState() => _AccessPassScreenState();
}

class _AccessPassScreenState extends State<AccessPassScreen> {
  AccessPassOverview? _overview;
  bool _loading = true;
  String? _error;
  late int _generation;

  @override
  void initState() {
    super.initState();
    _generation = widget.session.generation;
    widget.session.addListener(_onSessionChanged);
    if (widget.session.isLoggedIn || widget.demo) {
      unawaited(_load());
    } else {
      _loading = false;
    }
  }

  @override
  void dispose() {
    widget.session.removeListener(_onSessionChanged);
    super.dispose();
  }

  void _onSessionChanged() {
    if (_generation == widget.session.generation) {
      if (mounted) setState(() {});
      return;
    }
    _generation = widget.session.generation;
    setState(() {
      _overview = null;
      _error = null;
    });
    if (widget.session.isLoggedIn) {
      unawaited(_load());
    } else {
      setState(() => _loading = false);
    }
  }

  Future<void> _refreshProfile(int owner) async {
    if (!widget.session.isLoggedIn || widget.demo) return;
    try {
      final refreshed = await widget.profiles.getMyProfile();
      if (mounted && owner == widget.session.generation) {
        widget.session.syncProfile(refreshed);
      }
    } catch (_) {
      /* Profile balance refresh is best-effort. */
    }
  }

  Future<void> _load() async {
    final owner = widget.session.generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.repository.passOverview();
      if (!mounted || owner != widget.session.generation) return;
      setState(() {
        _overview = result;
        _loading = false;
      });
    } catch (exception) {
      if (!mounted || owner != widget.session.generation) return;
      setState(() {
        _error = formatUserError(exception, fallback: '加载通行证信息失败，请稍后重试');
        _loading = false;
      });
    }
    if (!mounted || owner != widget.session.generation) return;
    await _refreshProfile(owner);
  }

  Future<void> _openPurchaseDialog(AccessPassPlan plan) async {
    if (widget.demo) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('离线演示不执行账号操作')));
      return;
    }
    if (!widget.session.isLoggedIn) {
      widget.onLogin();
      return;
    }
    final owner = widget.session.generation;
    final purchased = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _PassPurchaseSheet(
        plan: plan,
        repository: widget.repository,
        session: widget.session,
        onOpenGrowth: widget.onOpenGrowth,
      ),
    );
    if (!mounted || purchased != true || owner != widget.session.generation) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('已成功办理「${plan.name}」')));
    unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (!widget.session.isLoggedIn && !widget.demo) {
      return Scaffold(
        appBar: AppBar(title: const Text('内容通行证')),
        body: StatePanel(
          message: '登录后查看通行证',
          icon: Icons.verified_outlined,
          actionLabel: '登录',
          action: widget.onLogin,
        ),
      );
    }
    final overview = _overview;
    return Scaffold(
      appBar: AppBar(title: const Text('内容通行证')),
      body: _loading
          ? Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: ShimmerSweep(
                  child: ListView(
                    physics: const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(20),
                    children: const [
                      AvatarRowSkeleton(
                        avatarSize: 48,
                        lines: 2,
                        radius: 20,
                        padding: EdgeInsets.all(18),
                      ),
                      SizedBox(height: 24),
                      SkeletonBlock(width: 96, height: 18, radius: 6),
                      SizedBox(height: 12),
                      DetailSectionSkeleton(lineCount: 2, radius: 18),
                      SizedBox(height: 12),
                      DetailSectionSkeleton(lineCount: 2, radius: 18),
                    ],
                  ),
                ),
              ),
            )
          : _error != null
          ? StatePanel(message: _error!, action: _load)
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(20),
                    children: [
                      _buildPointsBalanceHeader(theme, scheme),
                      const SizedBox(height: 14),
                      _buildCurrentPassBanner(theme, scheme, overview?.pass),
                      const SizedBox(height: 24),
                      Text('可选套餐', style: theme.textTheme.titleLarge),
                      const SizedBox(height: 12),
                      if (overview == null || overview.plans.isEmpty)
                        const StatePanel(message: '当前暂无在售通行证套餐')
                      else
                        for (final plan in overview.plans)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _buildPlanCard(theme, scheme, plan),
                          ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildPointsBalanceHeader(ThemeData theme, ColorScheme scheme) {
    final rawPoints = (widget.session.profile?.points ?? '').trim();
    final pointsText = rawPoints.isEmpty ? '0' : rawPoints;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: AppTheme.cardShadowOf(scheme),
      ),
      child: Card(
        shape: AppTheme.cardShapeOf(scheme, radius: 20),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer,
                  shape: BoxShape.circle,
                ),
                child: SizedBox.square(
                  dimension: 44,
                  child: Icon(
                    Icons.stars_rounded,
                    color: scheme.onSecondaryContainer,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '当前可用积分',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '$pointsText 积分',
                      key: const ValueKey('pass-points-balance'),
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              if (widget.onOpenGrowth != null)
                FilledButton.tonalIcon(
                  key: const ValueKey('pass-earn-points-cta'),
                  onPressed: widget.onOpenGrowth,
                  icon: const Icon(Icons.event_available_outlined, size: 18),
                  label: const Text('去签到赚积分'),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCurrentPassBanner(
    ThemeData theme,
    ColorScheme scheme,
    MyAccessPass? pass,
  ) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: AppTheme.cardShadowOf(scheme),
      ),
      child: Card(
        shape: AppTheme.cardShapeOf(scheme, radius: 20),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: pass != null && pass.active
                      ? scheme.primaryContainer
                      : scheme.surfaceContainerHighest,
                  shape: BoxShape.circle,
                ),
                child: SizedBox.square(
                  dimension: 48,
                  child: Icon(
                    pass != null && pass.active
                        ? Icons.workspace_premium_rounded
                        : Icons.card_membership_outlined,
                    color: pass != null && pass.active
                        ? scheme.onPrimaryContainer
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      pass == null
                          ? '当前未持有通行证'
                          : '${pass.name.isNotEmpty ? pass.name : pass.rating.label}${pass.active ? '' : '（已到期）'}',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      pass == null
                          ? '仅支持积分兑换开通，积分可通过每日签到与任务获取'
                          : (pass.isPermanent
                                ? '永久有效 · ${pass.rating.label}'
                                : '有效期至 ${pass.expiresAt}'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPlanCard(
    ThemeData theme,
    ColorScheme scheme,
    AccessPassPlan plan,
  ) {
    final priceText = plan.pricePoints != null
        ? '${plan.pricePoints} 积分'
        : '暂未定价';
    final durationLabel = plan.durationDays == null
        ? '永久有效'
        : '${plan.durationDays} 天';
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        boxShadow: AppTheme.cardShadowOf(scheme),
      ),
      child: Card(
        shape: AppTheme.cardShapeOf(scheme, radius: 18),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    plan.name,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: plan.rating == PassRating.adult
                          ? scheme.tertiaryContainer
                          : scheme.secondaryContainer,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${plan.rating.label} · $durationLabel',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: plan.rating == PassRating.adult
                            ? scheme.onTertiaryContainer
                            : scheme.onSecondaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
              if (plan.description.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  plan.description,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    priceText,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (plan.available)
                    FilledButton.tonal(
                      onPressed: () => _openPurchaseDialog(plan),
                      child: Text(plan.change!.label),
                    )
                  else
                    Text(
                      plan.unavailableReason ?? '当前不可购买',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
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

class _PassPurchaseSheet extends StatefulWidget {
  const _PassPurchaseSheet({
    required this.plan,
    required this.repository,
    required this.session,
    this.onOpenGrowth,
  });

  final AccessPassPlan plan;
  final UserCenterRepository repository;
  final Session session;
  final VoidCallback? onOpenGrowth;

  @override
  State<_PassPurchaseSheet> createState() => _PassPurchaseSheetState();
}

class _PassPurchaseSheetState extends State<_PassPurchaseSheet> {
  late final int _owner;
  bool _ageAttested = false;
  bool _acceptShorter = false;
  bool _submitting = false;
  bool _uncertain = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _owner = widget.session.generation;
  }

  int? get _currentPoints => parsePointsBalance(widget.session.profile?.points);

  int get _pointsShortfall {
    final requiredPoints = widget.plan.pricePoints;
    final availablePoints = _currentPoints;
    if (requiredPoints == null || availablePoints == null) return 0;
    final diff = requiredPoints - availablePoints;
    return diff > 0 ? diff : 0;
  }

  bool get _insufficientPoints => _pointsShortfall > 0;

  String _confirmedPrice() => '${widget.plan.pricePoints ?? 0}';

  bool get _canSubmit {
    if (_submitting || _insufficientPoints) return false;
    if (widget.plan.ageAttestationRequired && !_ageAttested) return false;
    if (widget.plan.shortensCurrent && !_acceptShorter) return false;
    return true;
  }

  Future<void> _submit() async {
    if (_owner != widget.session.generation || !widget.session.isLoggedIn) {
      Navigator.pop(context, false);
      return;
    }
    if (!_canSubmit) return;
    final owner = widget.session.generation;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await widget.repository.purchasePass(
        planId: widget.plan.id,
        method: WalletPaymentMethod.points,
        confirmedPrice: _confirmedPrice(),
        acceptShorterPass: _acceptShorter,
        ageAttested: _ageAttested,
      );
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      Navigator.pop(context, owner == widget.session.generation);
    } catch (exception) {
      if (!mounted) return;
      setState(() {
        _uncertain = exception is! PurchaseRejected;
        _error = _uncertain
            ? '购买结果未确认，请先核对通行证状态。同一笔重试将沿用原信息。'
            : formatUserError(exception, fallback: '兑换通行证失败，请稍后重试');
        _submitting = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final availablePoints = _currentPoints;
    final shortfall = _pointsShortfall;
    return PopScope(
      canPop: !_submitting,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          MediaQuery.viewInsetsOf(context).bottom + 24,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '确认${plan.change?.label ?? '兑换'} · ${plan.name}',
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 14),
              Text(
                '应付：${plan.pricePoints != null ? '${plan.pricePoints} 积分' : '暂未定价'}',
                style: theme.textTheme.titleMedium?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (availablePoints != null) ...[
                const SizedBox(height: 4),
                Text(
                  '当前可用积分：$availablePoints 积分',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
              if (shortfall > 0) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: scheme.errorContainer.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '积分不足，还差 $shortfall 积分',
                        key: const ValueKey('pass-points-shortfall'),
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: scheme.onErrorContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '通行证仅支持积分兑换，可通过每日签到与任务赚取积分。',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onErrorContainer,
                        ),
                      ),
                      if (widget.onOpenGrowth != null) ...[
                        const SizedBox(height: 10),
                        FilledButton.tonalIcon(
                          key: const ValueKey('pass-sheet-earn-points-cta'),
                          onPressed: () {
                            Navigator.pop(context, false);
                            widget.onOpenGrowth!();
                          },
                          icon: const Icon(
                            Icons.event_available_outlined,
                            size: 18,
                          ),
                          label: const Text('去签到赚积分'),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
              if (plan.resultingExpiresAt != null) ...[
                const SizedBox(height: 12),
                Text(
                  '生效后到期时间：${plan.resultingExpiresAt}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
              if (plan.shortensCurrent) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: scheme.errorContainer.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '升级期限变更提醒',
                        style: theme.textTheme.labelLarge?.copyWith(
                          color: scheme.onErrorContainer,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '当前通行证到期日：${plan.currentExpiresAt ?? '长期'}\n'
                        '升级后新到期日：${plan.resultingExpiresAt ?? '长期'}\n'
                        '升级至更高分级后总剩余天数将缩短。',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onErrorContainer,
                        ),
                      ),
                      Material(
                        color: Colors.transparent,
                        child: CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          value: _acceptShorter,
                          onChanged: _submitting || _uncertain
                              ? null
                              : (v) =>
                                    setState(() => _acceptShorter = v == true),
                          title: Text(
                            '我已知晓升级后有效期缩短并确认继续',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: scheme.onErrorContainer,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (plan.ageAttestationRequired) ...[
                const SizedBox(height: 8),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _ageAttested,
                  onChanged: _submitting || _uncertain
                      ? null
                      : (v) => setState(() => _ageAttested = v == true),
                  title: const Text('我确认本人已年满 18 周岁，自愿查阅分级内容'),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: TextStyle(color: scheme.error)),
              ],
              const SizedBox(height: 16),
              FilledButton(
                key: const ValueKey('pass-confirm-purchase'),
                onPressed: _canSubmit ? _submit : null,
                child: _submitting
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('确认兑换'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
