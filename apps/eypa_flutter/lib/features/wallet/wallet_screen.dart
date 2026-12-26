import 'package:flutter/material.dart';
import '../../core/auth/session.dart';
import '../../core/paging/paged_list_view_model.dart';
import '../../design_system/components/paged_list.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/state_panel.dart';
import '../../domain/models/user_center.dart';
import '../../domain/repositories/user_center_repository.dart';

/// Displays the signed-in user's points and account balance summary
/// alongside paginated transaction histories.
class WalletScreen extends StatefulWidget {
  const WalletScreen({
    super.key,
    required this.repository,
    required this.session,
    required this.onLogin,
    this.initialTab = WalletRecordType.points,
    this.demo = false,
  });

  final UserCenterRepository repository;
  final Session session;
  final VoidCallback onLogin;
  final WalletRecordType initialTab;
  final bool demo;

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen> {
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

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_onSessionChanged);
  }

  @override
  void dispose() {
    widget.session.removeListener(_onSessionChanged);
    _pointsList.dispose();
    _balanceList.dispose();
    super.dispose();
  }

  void _onSessionChanged() {
    if (!mounted) return;
    if (_generation != widget.session.generation) {
      _generation = widget.session.generation;
      _pointsList.reset();
      _balanceList.reset();
    }
    setState(() {});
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
    final balanceText = _formatBalance(profile?.balance ?? '');
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 19;

    return DefaultTabController(
      length: 2,
      initialIndex: widget.initialTab == WalletRecordType.balance ? 1 : 0,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('我的资产'),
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
                              hint: '支持官网周边商城与付费内容结算',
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
                                hint: '站内订单与结算',
                                icon: Icons.account_balance_wallet_outlined,
                                accent: scheme.primary,
                              ),
                            ),
                          ],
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

  static String _formatBalance(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '0';
    final parsed = double.tryParse(trimmed);
    if (parsed == null || !parsed.isFinite) return '0';
    if (parsed == parsed.roundToDouble()) return '${parsed.round()}';
    return parsed.toStringAsFixed(2);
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
