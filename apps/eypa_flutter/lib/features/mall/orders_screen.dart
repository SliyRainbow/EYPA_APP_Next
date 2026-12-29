import 'package:flutter/material.dart';
import '../../core/auth/session.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/paging/paged_list_view_model.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/paged_list.dart';
import '../../design_system/components/state_panel.dart';
import '../../domain/models/commerce.dart';
import '../../domain/repositories/commerce_repository.dart';
import 'order_detail_view_model.dart';

class OrdersScreen extends StatefulWidget {
  const OrdersScreen({
    super.key,
    required this.repository,
    required this.session,
    required this.images,
    required this.onLogin,
    required this.onOpenOrder,
    this.onOpenAfterSales,
    this.demo = false,
  });

  final CommerceRepository repository;
  final Session session;
  final MediaImageCache images;
  final VoidCallback onLogin;
  final Future<void> Function(int) onOpenOrder;
  final Future<void> Function()? onOpenAfterSales;
  final bool demo;

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  OrderStatus? _statusFilter;
  late PagedListViewModel<ShopOrder> _listModel;

  @override
  void initState() {
    super.initState();
    _generation = widget.session.generation;
    widget.session.addListener(_identityChanged);
    _rebuildModel();
  }

  late int _generation;
  void _identityChanged() {
    if (_generation == widget.session.generation) return;
    _generation = widget.session.generation;
    _listModel.dispose();
    setState(() {
      _statusFilter = null;
      _rebuildModel();
    });
  }

  void _rebuildModel() {
    _listModel = PagedListViewModel<ShopOrder>(
      (page) => widget.repository.orders(page, status: _statusFilter),
      (item) => item.id,
    );
  }

  @override
  void dispose() {
    widget.session.removeListener(_identityChanged);
    _listModel.dispose();
    super.dispose();
  }

  void _selectStatus(OrderStatus? status) {
    if (_statusFilter == status) return;
    final previous = _listModel;
    setState(() {
      _statusFilter = status;
      _rebuildModel();
    });
    previous.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (!widget.session.isLoggedIn && !widget.demo) {
      return Scaffold(
        appBar: AppBar(title: const Text('我的订单')),
        body: StatePanel(
          message: '登录后查看周边购买订单',
          icon: Icons.receipt_long_outlined,
          actionLabel: '登录',
          action: widget.onLogin,
        ),
      );
    }
    const filters = <OrderStatus?>[
      null,
      OrderStatus.pendingPayment,
      OrderStatus.paid,
      OrderStatus.shipped,
      OrderStatus.fulfilled,
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('我的订单'),
        actions: [
          if (widget.onOpenAfterSales != null)
            TextButton.icon(
              onPressed: widget.onOpenAfterSales,
              icon: const Icon(Icons.support_agent_outlined, size: 18),
              label: const Text('售后记录'),
            ),
        ],
      ),
      body: Column(
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Row(
              children: [
                for (final st in filters)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(st == null ? '全部' : st.label),
                      selected: _statusFilter == st,
                      onSelected: (_) => _selectStatus(st),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 840),
                child: PagedList<ShopOrder>(
                  key: ValueKey(_statusFilter),
                  model: _listModel,
                  emptyMessage: '暂时没有相关订单',
                  itemBuilder: (_, order) => Card(
                    shape: AppTheme.cardShapeOf(scheme, radius: 16),
                    child: InkWell(
                      onTap: () async {
                        final model = _listModel;
                        await widget.onOpenOrder(order.id);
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
                                    order.merchantName,
                                    style: theme.textTheme.titleSmall,
                                  ),
                                ),
                                Text(
                                  order.status.label,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: scheme.primary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            for (final line in order.lines.take(3))
                              Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Text(
                                  '${line.productTitle} (${line.skuName}) ×${line.quantity}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  order.createdAt,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                                Text(
                                  '合计 ¥${order.totalAmount}${order.totalPoints > 0 ? ' / ${order.totalPoints} 积分' : ''}',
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
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class OrderDetailScreen extends StatefulWidget {
  const OrderDetailScreen({
    super.key,
    required this.repository,
    required this.orderId,
    required this.session,
    this.onApplyAfterSale,
    this.onOpenAfterSale,
    this.demo = false,
  });

  final CommerceRepository repository;
  final int orderId;
  final Session session;
  final Future<AfterSaleClaim?> Function(ShopOrder order)? onApplyAfterSale;
  final Future<void> Function(int afterSaleId)? onOpenAfterSale;
  final bool demo;

  @override
  State<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

class _OrderDetailScreenState extends State<OrderDetailScreen> {
  late final OrderDetailViewModel model;
  @override
  void initState() {
    super.initState();
    model = OrderDetailViewModel(
      widget.repository,
      widget.orderId,
      widget.session,
      demo: widget.demo,
    )..addListener(_changed);
  }

  void _changed() => setState(() {});
  @override
  void dispose() {
    model.dispose();
    super.dispose();
  }

  Future<void> _perform(OrderAction action) async {
    final message = await model.perform(action);
    if (mounted && message != null) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final order = model.order;
    return Scaffold(
      appBar: AppBar(title: const Text('订单详情')),
      body: model.loading
          ? const Center(child: CircularProgressIndicator())
          : model.error != null || order == null
          ? StatePanel(
              message: model.error ?? '无法加载订单详情',
              action: model.invalid ? null : model.load,
            )
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    Card(
                      shape: AppTheme.cardShapeOf(scheme, radius: 18),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              order.status.label,
                              style: theme.textTheme.titleLarge?.copyWith(
                                color: scheme.primary,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text('订单号：${order.orderNo}'),
                            if (order.status == OrderStatus.unknown)
                              TextButton(
                                onPressed: model.load,
                                child: const Text('刷新状态'),
                              ),
                            if (order.createdAt.isNotEmpty)
                              Text('下单时间：${order.createdAt}'),
                          ],
                        ),
                      ),
                    ),
                    if (order.shipment != null) ...[
                      const SizedBox(height: 14),
                      Card(
                        shape: AppTheme.cardShapeOf(scheme, radius: 18),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${order.shipment!.receiverName} · ${order.shipment!.receiverPhone}',
                                style: theme.textTheme.titleSmall,
                              ),
                              const SizedBox(height: 4),
                              Text(order.shipment!.fullAddress),
                              if (order.shipment!.trackingNo.isNotEmpty) ...[
                                const Divider(height: 16),
                                Text(
                                  '物流：${order.shipment!.carrier} ${order.shipment!.trackingNo}',
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Card(
                      shape: AppTheme.cardShapeOf(scheme, radius: 18),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              order.merchantName,
                              style: theme.textTheme.titleMedium,
                            ),
                            const Divider(height: 18),
                            for (final line in order.lines)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '${line.productTitle}\n${line.skuName}',
                                      ),
                                    ),
                                    Text('×${line.quantity}'),
                                  ],
                                ),
                              ),
                            const Divider(height: 18),
                            Text(
                              '合计：¥${order.totalAmount}${order.totalPoints > 0 ? ' / ${order.totalPoints} 积分' : ''}',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (model.latestClaim != null) ...[
                      const SizedBox(height: 14),
                      _OrderAfterSaleCard(
                        claim: model.latestClaim!,
                        onOpen: widget.onOpenAfterSale == null
                            ? null
                            : () async {
                                await widget.onOpenAfterSale!(
                                  model.latestClaim!.id,
                                );
                                if (mounted) await model.load();
                              },
                      ),
                    ],
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      alignment: WrapAlignment.end,
                      children: [
                        if (order.canCancel)
                          OutlinedButton(
                            onPressed: model.busy
                                ? null
                                : () => _perform(OrderAction.cancel),
                            child: const Text('取消订单'),
                          ),
                        if (model.canApplyAfterSale &&
                            widget.onApplyAfterSale != null)
                          OutlinedButton(
                            onPressed: model.busy
                                ? null
                                : () async {
                                    final created =
                                        await widget.onApplyAfterSale!(order);
                                    if (!mounted) return;
                                    await model.load();
                                    if (created != null &&
                                        mounted &&
                                        widget.onOpenAfterSale != null) {
                                      await widget.onOpenAfterSale!(created.id);
                                      if (mounted) await model.load();
                                    }
                                  },
                            child: const Text('申请售后'),
                          ),
                        if (order.canPay && order.isPointsPayable)
                          FilledButton.tonal(
                            onPressed: model.busy
                                ? null
                                : () => _perform(OrderAction.payPoints),
                            child: const Text('积分支付'),
                          ),
                        if (order.canPay && order.isCashPayable)
                          FilledButton(
                            onPressed: model.busy
                                ? null
                                : () => _perform(OrderAction.payBalance),
                            child: const Text('余额支付'),
                          ),
                        if (order.canConfirmReceipt)
                          FilledButton(
                            onPressed: model.busy
                                ? null
                                : () => _perform(OrderAction.confirm),
                            child: const Text('确认收货'),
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

class CheckoutResultsScreen extends StatelessWidget {
  const CheckoutResultsScreen({
    super.key,
    required this.receipts,
    required this.session,
    required this.generation,
    required this.onOpen,
  });
  final List<CheckoutReceipt> receipts;
  final Session session;
  final int generation;
  final ValueChanged<int> onOpen;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('订单已提交')),
    body: ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        if (session.generation != generation || !session.isLoggedIn) {
          return const StatePanel(message: '登录状态已改变，请返回');
        }
        return ListView.builder(
          itemCount: receipts.length,
          itemBuilder: (_, i) {
            final row = receipts[i];
            return ListTile(
              title: Text('订单号：${row.orderNo}'),
              subtitle: Text(
                '¥${row.totalAmount}${row.totalPoints > 0 ? ' / ${row.totalPoints} 积分' : ''}',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                if (session.generation == generation) onOpen(row.id);
              },
            );
          },
        );
      },
    ),
  );
}

class _OrderAfterSaleCard extends StatelessWidget {
  const _OrderAfterSaleCard({required this.claim, this.onOpen});

  final AfterSaleClaim claim;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final statusColor = switch (claim.status) {
      AfterSaleStatus.rejected => scheme.error,
      AfterSaleStatus.escalated => scheme.tertiary,
      AfterSaleStatus.refunded => Colors.green.shade700,
      AfterSaleStatus.withdrawn ||
      AfterSaleStatus.closed => scheme.onSurfaceVariant,
      _ => scheme.primary,
    };

    return Card(
      shape: AppTheme.cardShapeOf(scheme, radius: 18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.support_agent_outlined,
                    size: 18,
                    color: statusColor,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '售后进度 · ${claim.type.label}',
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  Text(
                    claim.status.label,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: statusColor,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              if (claim.reason.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  claim.reason,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
              if (onOpen != null) ...[
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: onOpen,
                    child: const Text('查看售后详情'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
