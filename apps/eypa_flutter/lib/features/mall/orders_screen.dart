import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/auth/session.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/paging/paged_list_view_model.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/paged_list.dart';
import '../../design_system/components/state_panel.dart';
import '../../domain/models/commerce.dart';
import '../../domain/repositories/commerce_repository.dart';
import '../../domain/repositories/profile_repository.dart';
import '../../platform/oauth/oauth_launcher.dart';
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
    this.oauth,
    this.profiles,
    this.demo = false,
  });

  final CommerceRepository repository;
  final int orderId;
  final Session session;
  final Future<AfterSaleClaim?> Function(ShopOrder order)? onApplyAfterSale;
  final Future<void> Function(int afterSaleId)? onOpenAfterSale;
  final OAuthLauncher? oauth;
  final ProfileRepository? profiles;
  final bool demo;

  @override
  State<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

class _OrderDetailScreenState extends State<OrderDetailScreen>
    with WidgetsBindingObserver {
  late final OrderDetailViewModel model;
  StreamSubscription<Uri>? _paymentCallbackSub;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    model = OrderDetailViewModel(
      widget.repository,
      widget.orderId,
      widget.session,
      oauth: widget.oauth,
      profiles: widget.profiles,
      demo: widget.demo,
    )..addListener(_changed);
    _paymentCallbackSub = widget.oauth?.paymentCallbacks.listen(
      _onPaymentCallback,
    );
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_paymentCallbackSub?.cancel());
    model.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && model.awaitingOnlinePayment) {
      unawaited(_syncPayment(automatic: true));
    }
  }

  void _onPaymentCallback(Uri uri) {
    final targetOrderId = uri.queryParameters['orderId'];
    if (targetOrderId == '${widget.orderId}' ||
        (targetOrderId == null && model.awaitingOnlinePayment)) {
      unawaited(_syncPayment(automatic: true));
    }
  }

  void _showSnack(String? message) {
    if (!mounted || message == null || message.isEmpty) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _perform(OrderAction action) async {
    _showSnack(await model.perform(action));
  }

  Future<void> _payOnline() async {
    _showSnack(await model.payOnline());
  }

  Future<void> _syncPayment({bool automatic = false}) async {
    _showSnack(await model.syncPayment(automatic: automatic));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final order = model.order;
    final actionDisabled = model.busy || model.syncingPayment;
    final showOnlineSection =
        order != null &&
        order.canPay &&
        order.isCashPayable &&
        (model.channels.isNotEmpty || model.awaitingOnlinePayment);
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
                    if (showOnlineSection) ...[
                      const SizedBox(height: 14),
                      Card(
                        shape: AppTheme.cardShapeOf(scheme, radius: 18),
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '在线支付',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '将通过系统浏览器前往安全支付页面，支付完成后返回应用即可自动同步状态。',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              ),
                              if (model.channels.isNotEmpty) ...[
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    for (final channel in model.channels)
                                      ChoiceChip(
                                        label: Text(channel.label),
                                        selected:
                                            model.selectedChannel == channel,
                                        onSelected: actionDisabled
                                            ? null
                                            : (_) =>
                                                  model.selectChannel(channel),
                                      ),
                                  ],
                                ),
                              ],
                              if (model.awaitingOnlinePayment) ...[
                                const SizedBox(height: 10),
                                Container(
                                  width: double.infinity,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color: scheme.primaryContainer.withValues(
                                      alpha: 0.45,
                                    ),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    '等待支付结果确认中，如未自动返回可点击下方按钮刷新状态。',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: scheme.onPrimaryContainer,
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 10,
                                runSpacing: 10,
                                children: [
                                  if (model.selectedChannel != null)
                                    FilledButton.icon(
                                      onPressed: actionDisabled
                                          ? null
                                          : _payOnline,
                                      icon: const Icon(
                                        Icons.open_in_browser_outlined,
                                        size: 18,
                                      ),
                                      label: Text(
                                        '使用${model.selectedChannel!.label}支付',
                                      ),
                                    ),
                                  OutlinedButton.icon(
                                    onPressed: actionDisabled
                                        ? null
                                        : () => _syncPayment(),
                                    icon: model.syncingPayment
                                        ? const SizedBox(
                                            width: 16,
                                            height: 16,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(Icons.sync, size: 18),
                                    label: const Text('我已支付 / 刷新状态'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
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
                            onPressed: actionDisabled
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
                            onPressed: actionDisabled
                                ? null
                                : () => _perform(OrderAction.payPoints),
                            child: const Text('积分支付'),
                          ),
                        if (order.canPay && order.isCashPayable)
                          FilledButton(
                            onPressed: actionDisabled
                                ? null
                                : () => _perform(OrderAction.payBalance),
                            child: const Text('余额支付'),
                          ),
                        if (order.canConfirmReceipt)
                          FilledButton(
                            onPressed: actionDisabled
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

class CheckoutResultsScreen extends StatefulWidget {
  const CheckoutResultsScreen({
    super.key,
    required this.receipts,
    required this.session,
    required this.generation,
    required this.onOpen,
    this.repository,
    this.oauth,
    this.profiles,
    this.demo = false,
  });

  final List<CheckoutReceipt> receipts;
  final Session session;
  final int generation;
  final ValueChanged<int> onOpen;
  final CommerceRepository? repository;
  final OAuthLauncher? oauth;
  final ProfileRepository? profiles;
  final bool demo;

  @override
  State<CheckoutResultsScreen> createState() => _CheckoutResultsScreenState();
}

class _CheckoutResultsScreenState extends State<CheckoutResultsScreen>
    with WidgetsBindingObserver {
  late final Map<int, OrderStatus> _statuses = {
    for (final row in widget.receipts) row.id: row.status,
  };
  List<OnlinePaymentChannel> _channels = const [];
  OnlinePaymentChannel? _selectedChannel;
  int? _busyOrderId;
  int? _awaitingOrderId;
  StreamSubscription<Uri>? _paymentCallbackSub;

  bool get _sessionValid =>
      widget.session.generation == widget.generation &&
      widget.session.isLoggedIn;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _paymentCallbackSub = widget.oauth?.paymentCallbacks.listen(
      _onPaymentCallback,
    );
    unawaited(_loadChannels());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_paymentCallbackSub?.cancel());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final pendingId = _awaitingOrderId;
    if (state == AppLifecycleState.resumed && pendingId != null) {
      unawaited(_syncOrder(pendingId, automatic: true));
    }
  }

  void _onPaymentCallback(Uri uri) {
    if (!_sessionValid) return;
    final rawId = uri.queryParameters['orderId'];
    final parsedId = rawId == null ? _awaitingOrderId : int.tryParse(rawId);
    if (parsedId != null && _statuses.containsKey(parsedId)) {
      unawaited(_syncOrder(parsedId, automatic: true));
    }
  }

  Future<void> _loadChannels() async {
    final repo = widget.repository;
    if (repo == null || widget.demo || !_sessionValid) return;
    final hasCashPending = widget.receipts.any(
      (row) => row.cashPayable && row.status == OrderStatus.pendingPayment,
    );
    if (!hasCashPending) return;
    try {
      final loaded = await repo.paymentChannels();
      if (!mounted || !_sessionValid) return;
      setState(() {
        _channels = loaded;
        _selectedChannel = loaded.isEmpty ? null : loaded.first;
      });
    } catch (_) {
      /* Buyers can still open individual order details. */
    }
  }

  void _showSnack(String? message) {
    if (!mounted || message == null || message.isEmpty) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _payOnline(CheckoutReceipt receipt) async {
    if (!_sessionValid || _busyOrderId != null) return;
    if (widget.demo) {
      _showSnack('离线演示不支持在线支付');
      return;
    }
    final repo = widget.repository;
    final channel = _selectedChannel;
    final launcher = widget.oauth;
    if (repo == null || channel == null) return;
    if (launcher == null) {
      _showSnack('当前平台暂不支持打开系统浏览器完成在线支付');
      return;
    }
    setState(() => _busyOrderId = receipt.id);
    try {
      String? returnTarget;
      try {
        returnTarget = (await launcher.paymentReturnUri()).toString();
      } catch (_) {
        returnTarget = null;
      }
      if (!mounted || !_sessionValid) return;
      final initiation = await repo.payOrderOnline(
        receipt.id,
        channel: channel,
        returnTarget: returnTarget,
      );
      if (!mounted || !_sessionValid) return;
      setState(() => _statuses[receipt.id] = initiation.order.status);
      if (!initiation.order.canPay) {
        if (_awaitingOrderId == receipt.id) _awaitingOrderId = null;
        unawaited(_refreshProfile());
        _showSnack('订单支付状态已更新');
        return;
      }
      final launchUri = OAuthLauncher.parseValidHttpsLaunchUrl(
        initiation.launchUrl,
      );
      if (launchUri == null) {
        _showSnack('在线支付链接无效，请稍后重试');
        return;
      }
      await launcher.openBrowser(launchUri);
      if (!mounted || !_sessionValid) return;
      setState(() => _awaitingOrderId = receipt.id);
      _showSnack('已在系统浏览器中打开${channel.label}，完成支付后返回应用将自动同步');
    } catch (e) {
      _showSnack('$e');
    } finally {
      if (mounted) {
        setState(() => _busyOrderId = null);
      }
    }
  }

  Future<void> _syncOrder(int orderId, {bool automatic = false}) async {
    final repo = widget.repository;
    if (repo == null || !_sessionValid || _busyOrderId != null) return;
    if (_statuses[orderId] != OrderStatus.pendingPayment) return;
    if (widget.demo) {
      if (!automatic) _showSnack('离线演示不支持同步支付状态');
      return;
    }
    setState(() => _busyOrderId = orderId);
    try {
      final updated = await repo.syncOrderPayment(orderId);
      if (!mounted || !_sessionValid) return;
      setState(() {
        _statuses[orderId] = updated.status;
        if (!updated.canPay && _awaitingOrderId == orderId) {
          _awaitingOrderId = null;
        }
      });
      if (!updated.canPay) {
        unawaited(_refreshProfile());
        _showSnack(
          updated.status == OrderStatus.paid
              ? '支付成功，订单状态已更新'
              : '订单状态已更新为${updated.status.label}',
        );
      } else if (!automatic) {
        _showSnack('暂未查询到支付完成记录，请稍后再试');
      }
    } catch (e) {
      if (!automatic) _showSnack('同步支付状态失败：$e');
    } finally {
      if (mounted) {
        setState(() => _busyOrderId = null);
      }
    }
  }

  Future<void> _refreshProfile() async {
    final repo = widget.profiles;
    if (repo == null) return;
    try {
      final refreshed = await repo.getMyProfile();
      if (_sessionValid) {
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
    return Scaffold(
      appBar: AppBar(title: const Text('订单已提交')),
      body: ListenableBuilder(
        listenable: widget.session,
        builder: (context, _) {
          if (!_sessionValid) {
            return const StatePanel(message: '登录状态已改变，请返回');
          }
          final hasPendingCash = widget.receipts.any(
            (row) =>
                row.cashPayable &&
                _statuses[row.id] == OrderStatus.pendingPayment,
          );
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (hasPendingCash && _channels.isNotEmpty) ...[
                    Card(
                      shape: AppTheme.cardShapeOf(scheme, radius: 16),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '选择在线支付渠道',
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                for (final channel in _channels)
                                  ChoiceChip(
                                    label: Text(channel.label),
                                    selected: _selectedChannel == channel,
                                    onSelected: _busyOrderId != null
                                        ? null
                                        : (_) => setState(
                                            () => _selectedChannel = channel,
                                          ),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  for (final row in widget.receipts) ...[
                    Builder(
                      builder: (context) {
                        final status = _statuses[row.id] ?? row.status;
                        final canPayOnline =
                            widget.repository != null &&
                            row.cashPayable &&
                            status == OrderStatus.pendingPayment &&
                            (_channels.isNotEmpty ||
                                _awaitingOrderId == row.id);
                        final busy = _busyOrderId != null;
                        return Card(
                          shape: AppTheme.cardShapeOf(scheme, radius: 16),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () {
                              if (_sessionValid) widget.onOpen(row.id);
                            },
                            child: Padding(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '订单号：${row.orderNo}',
                                          style: theme.textTheme.titleSmall,
                                        ),
                                      ),
                                      Text(
                                        status.label,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: scheme.primary,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      const Icon(Icons.chevron_right, size: 18),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    '¥${row.totalAmount}${row.totalPoints > 0 ? ' / ${row.totalPoints} 积分' : ''}',
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                  if (canPayOnline) ...[
                                    const SizedBox(height: 10),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: [
                                        if (_selectedChannel != null)
                                          FilledButton.icon(
                                            onPressed: busy
                                                ? null
                                                : () => _payOnline(row),
                                            icon: const Icon(
                                              Icons.open_in_browser_outlined,
                                              size: 16,
                                            ),
                                            label: Text(
                                              '使用${_selectedChannel!.label}支付',
                                            ),
                                          ),
                                        OutlinedButton.icon(
                                          onPressed: busy
                                              ? null
                                              : () => _syncOrder(row.id),
                                          icon: const Icon(
                                            Icons.sync,
                                            size: 16,
                                          ),
                                          label: const Text('我已支付 / 刷新状态'),
                                        ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                    const SizedBox(height: 10),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }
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
