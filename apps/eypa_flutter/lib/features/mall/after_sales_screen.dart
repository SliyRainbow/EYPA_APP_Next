import 'package:flutter/material.dart';
import '../../core/auth/session.dart';
import '../../core/paging/paged_list_view_model.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/paged_list.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/state_panel.dart';
import '../../domain/models/commerce.dart';
import '../../domain/repositories/commerce_repository.dart';

class AfterSalesScreen extends StatefulWidget {
  const AfterSalesScreen({
    super.key,
    required this.repository,
    required this.session,
    required this.onLogin,
    required this.onOpenDetail,
    this.demo = false,
  });

  final CommerceRepository repository;
  final Session session;
  final VoidCallback onLogin;
  final Future<void> Function(int afterSaleId) onOpenDetail;
  final bool demo;

  @override
  State<AfterSalesScreen> createState() => _AfterSalesScreenState();
}

class _AfterSalesScreenState extends State<AfterSalesScreen> {
  late PagedListViewModel<AfterSaleClaim> _listModel;
  late int _generation;

  @override
  void initState() {
    super.initState();
    _generation = widget.session.generation;
    widget.session.addListener(_identityChanged);
    _rebuildModel();
  }

  void _rebuildModel() {
    _listModel = PagedListViewModel<AfterSaleClaim>(
      (page) => widget.repository.afterSales(page),
      (item) => item.id,
    );
  }

  void _identityChanged() {
    if (_generation == widget.session.generation) return;
    _generation = widget.session.generation;
    final previous = _listModel;
    setState(_rebuildModel);
    previous.dispose();
  }

  @override
  void dispose() {
    widget.session.removeListener(_identityChanged);
    _listModel.dispose();
    super.dispose();
  }

  Color _statusColor(AfterSaleStatus status, ColorScheme scheme) =>
      switch (status) {
        AfterSaleStatus.rejected => scheme.error,
        AfterSaleStatus.escalated => scheme.tertiary,
        AfterSaleStatus.refunded => Colors.green.shade700,
        AfterSaleStatus.withdrawn ||
        AfterSaleStatus.closed => scheme.onSurfaceVariant,
        _ => scheme.primary,
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (!widget.session.isLoggedIn && !widget.demo) {
      return Scaffold(
        appBar: AppBar(title: const Text('售后记录')),
        body: StatePanel(
          message: '登录后查看售后与退款进度',
          icon: Icons.support_agent_outlined,
          actionLabel: '登录',
          action: widget.onLogin,
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('售后记录')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 840),
          child: PagedList<AfterSaleClaim>(
            model: _listModel,
            emptyMessage: '暂时没有售后记录',
            skeletonBuilder: (_) => const OrderCardSkeleton(showChipRow: true),
            itemBuilder: (_, claim) {
              final statusColor = _statusColor(claim.status, scheme);
              return Card(
                shape: AppTheme.cardShapeOf(scheme, radius: 16),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () async {
                    final model = _listModel;
                    await widget.onOpenDetail(claim.id);
                    if (mounted && model == _listModel) {
                      await model.refresh();
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                claim.merchantName.isEmpty
                                    ? '售后单 #${claim.id}'
                                    : claim.merchantName,
                                style: theme.textTheme.titleSmall,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: statusColor.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                claim.status.label,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: statusColor,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Chip(
                              visualDensity: VisualDensity.compact,
                              label: Text(claim.type.label),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '订单号：${claim.orderNo}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (claim.reason.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            claim.reason,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                        const SizedBox(height: 10),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              claim.createdAt,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            Text(
                              '退款：${claim.refundSummary}',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
