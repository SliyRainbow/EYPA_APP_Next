import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/auth/session.dart';
import '../../core/paging/paged_list_view_model.dart';
import '../../core/utils/error_formatter.dart';
import '../../core/utils/formatters.dart';
import '../../design_system/components/paged_list.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/state_panel.dart';
import '../../domain/models/user_center.dart';
import '../../domain/repositories/commerce_repository.dart';
import '../../domain/repositories/profile_repository.dart';
import '../../domain/repositories/user_center_repository.dart';
import '../../platform/oauth/oauth_launcher.dart';
import 'wallet_recharge_sheet.dart';

/// Displays the signed-in user's points and account balance summary
/// alongside paginated transaction histories and wallet balance recharge.
class WalletScreen extends StatefulWidget {
  const WalletScreen({
    super.key,
    required this.repository,
    required this.session,
    required this.onLogin,
    this.commerce,
    this.profiles,
    this.oauth,
    this.initialTab = WalletRecordType.points,
    this.demo = false,
  });

  final UserCenterRepository repository;
  final Session session;
  final VoidCallback onLogin;
  final CommerceRepository? commerce;
  final ProfileRepository? profiles;
  final OAuthLauncher? oauth;
  final WalletRecordType initialTab;
  final bool demo;

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen>
    with WidgetsBindingObserver {
  late final PagedListViewModel<WalletRecord> _pointsList = PagedListViewModel(
    (page) =>
        widget.repository.walletRecords(page, type: WalletRecordType.points),
    (item) => item.id,
  );
  late final PagedListViewModel<WalletRecord> _balanceList = PagedListViewModel(
    (page) =>
        widget.repository.walletRecords(page, type: WalletRecordType.balance),
    (item) => item.id,
  );
  late int _generation = widget.session.generation;
  PendingWalletRecharge? _pendingRecharge;
  bool _syncingPending = false;
  bool _sheetOpen = false;
  StreamSubscription<Uri>? _paymentCallbackSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.session.addListener(_onSessionChanged);
    _paymentCallbackSub = widget.oauth?.paymentCallbacks.listen(
      _onPaymentCallback,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.session.removeListener(_onSessionChanged);
    unawaited(_paymentCallbackSub?.cancel());
    _pointsList.dispose();
    _balanceList.dispose();
    super.dispose();
  }

  void _onSessionChanged() {
    if (!mounted) return;
    if (_generation != widget.session.generation) {
      _generation = widget.session.generation;
      _pendingRecharge = null;
      _syncingPending = false;
      _pointsList.reset();
      _balanceList.reset();
    }
    setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        !_sheetOpen &&
        _pendingRecharge != null) {
      unawaited(_syncPendingRecharge(automatic: true));
    }
  }

  void _onPaymentCallback(Uri uri) {
    if (_sheetOpen) return;
    final pending = _pendingRecharge;
    if (pending == null || !widget.session.isLoggedIn) return;
    final payNo = uri.queryParameters['payNo'];
    if (payNo == null || payNo == pending.payNo) {
      unawaited(_syncPendingRecharge(automatic: true));
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openRechargeSheet() async {
    if (widget.demo) {
      _showSnack('离线演示不支持在线充值');
      return;
    }
    final commerce = widget.commerce;
    if (commerce == null) {
      _showSnack('当前暂不支持在线充值');
      return;
    }
    final owner = widget.session.generation;
    _sheetOpen = true;
    final outcome = await showModalBottomSheet<WalletRechargeSheetOutcome>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => WalletRechargeSheet(
        commerce: commerce,
        session: widget.session,
        profiles: widget.profiles,
        oauth: widget.oauth,
        demo: widget.demo,
        initialPending: _pendingRecharge,
      ),
    );
    _sheetOpen = false;
    if (!mounted || owner != widget.session.generation) return;
    if (outcome?.completedResult != null) {
      final result = outcome!.completedResult!;
      setState(() => _pendingRecharge = null);
      unawaited(_balanceList.refresh());
      _showSnack('充值成功，¥${result.amount} 已到账');
    } else if (outcome != null) {
      setState(() => _pendingRecharge = outcome.pendingRecharge);
    }
  }

  Future<void> _syncPendingRecharge({bool automatic = false}) async {
    final pending = _pendingRecharge;
    final commerce = widget.commerce;
    if (pending == null ||
        commerce == null ||
        _syncingPending ||
        !widget.session.isLoggedIn) {
      return;
    }
    if (widget.demo) {
      if (!automatic) _showSnack('离线演示不支持同步充值状态');
      return;
    }
    final owner = widget.session.generation;
    setState(() => _syncingPending = true);
    try {
      final result = await commerce.syncWalletRecharge(pending.payNo);
      if (!mounted || owner != widget.session.generation) return;
      if (result.status.isPaid) {
        await _refreshProfile(owner);
        if (!mounted || owner != widget.session.generation) return;
        setState(() => _pendingRecharge = null);
        unawaited(_balanceList.refresh());
        _showSnack('充值成功，¥${result.amount} 已到账');
      } else if (result.status.isTerminal) {
        setState(() => _pendingRecharge = null);
        _showSnack('充值单状态已更新为${result.status.label}');
      } else if (!automatic) {
        _showSnack('暂未查询到充值到账记录，请稍后再试');
      }
    } catch (e) {
      if (!automatic) {
        _showSnack('同步充值状态失败：${formatUserError(e, fallback: '请稍后重试')}');
      }
    } finally {
      if (mounted) {
        setState(() => _syncingPending = false);
      }
    }
  }

  Future<void> _refreshProfile(int owner) async {
    final profiles = widget.profiles;
    if (profiles == null) return;
    try {
      final refreshed = await profiles.getMyProfile();
      if (owner == widget.session.generation) {
        widget.session.syncProfile(refreshed);
      }
    } catch (_) {
      /* Profile balance refresh is best-effort. */
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (!widget.session.isLoggedIn) {
      return Scaffold(
        appBar: AppBar(title: const Text('我的资产')),
        body: StatePanel(
          message: widget.demo ? '离线演示不读取实时资产流水' : '登录后查看积分与账户余额收支流水',
          icon: Icons.account_balance_wallet_outlined,
          actionLabel: '登录',
          action: widget.demo ? null : widget.onLogin,
        ),
      );
    }

    final profile = widget.session.profile;
    final pointsText = (profile?.points ?? '').trim().isEmpty
        ? '0'
        : profile!.points.trim();
    final balanceText = formatBalance(profile?.balance ?? '');
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 19;

    return DefaultTabController(
      length: 2,
      initialIndex: widget.initialTab == WalletRecordType.balance ? 1 : 0,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('我的资产'),
          actions: [
            if (widget.commerce != null || widget.demo)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilledButton.tonalIcon(
                  onPressed: _syncingPending ? null : _openRechargeSheet,
                  icon: const Icon(Icons.add_card_outlined, size: 18),
                  label: const Text('余额充值'),
                ),
              ),
          ],
          bottom: const TabBar(
            tabs: [
              Tab(text: '积分记录'),
              Tab(text: '余额记录'),
            ],
          ),
        ),
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: largeText
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            _SummaryMetricTile(
                              label: '积分',
                              value: pointsText,
                              hint: '做任务赚积分',
                              icon: Icons.monetization_on_rounded,
                              accent: const Color(0xFFF59E0B),
                            ),
                            const SizedBox(height: 8),
                            _SummaryMetricTile(
                              label: '余额',
                              value: '¥$balanceText',
                              hint: '支持周边商城与余额充值结算',
                              icon: Icons.account_balance_wallet_outlined,
                              accent: scheme.primary,
                            ),
                          ],
                        )
                      : Row(
                          children: [
                            Expanded(
                              child: _SummaryMetricTile(
                                label: '积分',
                                value: pointsText,
                                hint: '做任务赚积分',
                                icon: Icons.monetization_on_rounded,
                                accent: const Color(0xFFF59E0B),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: _SummaryMetricTile(
                                label: '余额',
                                value: '¥$balanceText',
                                hint: '站内订单与余额充值',
                                icon: Icons.account_balance_wallet_outlined,
                                accent: scheme.primary,
                              ),
                            ),
                          ],
                        ),
                ),
                if (_pendingRecharge != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
                    child: Card(
                      color: scheme.primaryContainer.withValues(alpha: 0.45),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        child: Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              '待确认充值：¥${_pendingRecharge!.amount}（${_pendingRecharge!.payNo}）',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onPrimaryContainer,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            OutlinedButton.icon(
                              onPressed: _syncingPending
                                  ? null
                                  : () => _syncPendingRecharge(),
                              icon: _syncingPending
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.sync, size: 16),
                              label: const Text('我已充值 / 刷新状态'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                Expanded(
                  child: TabBarView(
                    children: [
                      PagedList<WalletRecord>(
                        model: _pointsList,
                        emptyMessage: '暂无积分记录',
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        skeletonBuilder: (_) => const _WalletRecordSkeleton(),
                        itemBuilder: (context, item) =>
                            _buildRecordCard(theme, scheme, item),
                      ),
                      PagedList<WalletRecord>(
                        model: _balanceList,
                        emptyMessage: '暂无余额记录',
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        skeletonBuilder: (_) => const _WalletRecordSkeleton(),
                        itemBuilder: (context, item) =>
                            _buildRecordCard(theme, scheme, item),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildRecordCard(
    ThemeData theme,
    ColorScheme scheme,
    WalletRecord item,
  ) {
    final isDark = scheme.brightness == Brightness.dark;
    final amountColor = item.isPending
        ? scheme.onSurfaceVariant
        : item.isPositive
        ? (isDark ? const Color(0xFF6EE7B7) : const Color(0xFF059669))
        : scheme.error;
    final iconBg = item.isPending
        ? scheme.surfaceContainerHighest
        : item.isPositive
        ? scheme.primaryContainer.withValues(alpha: 0.72)
        : scheme.errorContainer.withValues(alpha: 0.65);
    final iconFg = item.isPending
        ? scheme.onSurfaceVariant
        : item.isPositive
        ? scheme.onPrimaryContainer
        : scheme.onErrorContainer;

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: iconBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: SizedBox.square(
                dimension: 38,
                child: Icon(
                  item.type == WalletRecordType.balance
                      ? Icons.account_balance_wallet_outlined
                      : Icons.monetization_on_outlined,
                  size: 19,
                  color: iconFg,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (item.subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      item.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  if (item.createdAt.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      item.createdAt,
                      style: TextStyle(
                        fontSize: 11.5,
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.75),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 10),
            Text(
              item.amountText,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: amountColor,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryMetricTile extends StatelessWidget {
  const _SummaryMetricTile({
    required this.label,
    required this.value,
    required this.hint,
    required this.icon,
    required this.accent,
  });

  final String label;
  final String value;
  final String hint;
  final IconData icon;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 15, color: accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: scheme.onSurface,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 2),
            Text(
              hint,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                color: scheme.onSurfaceVariant.withValues(alpha: 0.78),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _WalletRecordSkeleton extends StatelessWidget {
  const _WalletRecordSkeleton();

  @override
  Widget build(BuildContext context) {
    return const Card(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        child: Row(
          children: [
            SkeletonBlock(width: 38, height: 38, radius: 12),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SkeletonBlock(width: 140, height: 14, radius: 6),
                  SizedBox(height: 6),
                  SkeletonBlock(width: 96, height: 11, radius: 5),
                ],
              ),
            ),
            SizedBox(width: 12),
            SkeletonBlock(width: 48, height: 16, radius: 6),
          ],
        ),
      ),
    );
  }
}
