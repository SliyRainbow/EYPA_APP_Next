import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../core/auth/session.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/paging/paged_list_view_model.dart';
import '../../core/utils/clipboard_utils.dart';
import '../../core/utils/error_formatter.dart';
import '../../core/utils/formatters.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/discard_changes_dialog.dart';
import '../../design_system/components/media_image.dart';
import '../../design_system/components/paged_list.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/state_panel.dart';
import '../../domain/models/commerce.dart';
import '../../domain/repositories/commerce_repository.dart';
import '../../domain/repositories/profile_repository.dart';
import '../../platform/images/image_picker_service.dart';
import '../../platform/oauth/oauth_launcher.dart';
import 'order_detail_view_model.dart';

const int _orderSearchMaxLength = 80;

Future<({int added, int skipped})> _reorderOrderLines(
  CommerceRepository repository,
  ShopOrder order,
) async {
  var added = 0;
  var skipped = 0;
  for (final line in order.lines) {
    final skuId = line.skuId;
    if (skuId == null || skuId <= 0) {
      skipped++;
      continue;
    }
    final quantity = line.quantity > 0 ? line.quantity : 1;
    try {
      await repository.addToCart(skuId: skuId, quantity: quantity);
      added++;
    } catch (_) {
      skipped++;
    }
  }
  return (added: added, skipped: skipped);
}

void _showReorderSnackBar(
  BuildContext context, {
  required int added,
  required int skipped,
  FutureOr<void> Function()? onOpenCart,
}) {
  final String message;
  if (added == 0 && skipped == 0) {
    message = '该订单暂无可再次购买的商品';
  } else if (added > 0 && skipped == 0) {
    message = '已将 $added 件商品加入购物车';
  } else if (added > 0) {
    message = '已将 $added 件商品加入购物车，$skipped 件商品暂不可购买已跳过';
  } else {
    message = '订单中的 $skipped 件商品均暂不可购买';
  }
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        action: added > 0 && onOpenCart != null
            ? SnackBarAction(
                label: '去购物车',
                onPressed: () {
                  unawaited(Future<void>.sync(onOpenCart));
                },
              )
            : null,
      ),
    );
}

class OrdersScreen extends StatefulWidget {
  const OrdersScreen({
    super.key,
    required this.repository,
    required this.session,
    required this.images,
    required this.onLogin,
    required this.onOpenOrder,
    this.onOpenAfterSales,
    this.onOpenCart,
    this.demo = false,
  });

  final CommerceRepository repository;
  final Session session;
  final MediaImageCache images;
  final VoidCallback onLogin;
  final Future<void> Function(int) onOpenOrder;
  final Future<void> Function()? onOpenAfterSales;
  final FutureOr<void> Function()? onOpenCart;
  final bool demo;

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> {
  final TextEditingController _searchController = TextEditingController();
  final Set<int> _reorderingOrderIds = <int>{};
  OrderStatus? _statusFilter;
  String _keyword = '';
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
    _searchController.clear();
    setState(() {
      _statusFilter = null;
      _keyword = '';
      _reorderingOrderIds.clear();
      _rebuildModel();
    });
  }

  void _rebuildModel() {
    final activeKeyword = _keyword.isEmpty ? null : _keyword;
    _listModel = PagedListViewModel<ShopOrder>(
      (page) => widget.repository.orders(
        page,
        status: _statusFilter,
        keyword: activeKeyword,
      ),
      (item) => item.id,
    );
  }

  @override
  void dispose() {
    widget.session.removeListener(_identityChanged);
    _searchController.dispose();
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

  void _applySearch() {
    final trimmed = _searchController.text.trim();
    final next = trimmed.length > _orderSearchMaxLength
        ? trimmed.substring(0, _orderSearchMaxLength)
        : trimmed;
    if (_keyword == next) return;
    final previous = _listModel;
    setState(() {
      _keyword = next;
      _rebuildModel();
    });
    previous.dispose();
  }

  void _clearSearch() {
    _searchController.clear();
    if (_keyword.isEmpty) {
      setState(() {});
      return;
    }
    final previous = _listModel;
    setState(() {
      _keyword = '';
      _rebuildModel();
    });
    previous.dispose();
  }

  Future<void> _buyAgain(ShopOrder order) async {
    if (_reorderingOrderIds.contains(order.id)) return;
    if (widget.demo) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('离线演示不执行账号操作')));
      return;
    }
    if (!widget.session.isLoggedIn) {
      widget.onLogin();
      return;
    }
    final owner = widget.session.generation;
    setState(() => _reorderingOrderIds.add(order.id));
    try {
      final result = await _reorderOrderLines(widget.repository, order);
      if (!mounted || owner != widget.session.generation) return;
      _showReorderSnackBar(
        context,
        added: result.added,
        skipped: result.skipped,
        onOpenCart: widget.onOpenCart,
      );
    } finally {
      if (mounted) {
        setState(() => _reorderingOrderIds.remove(order.id));
      }
    }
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
      OrderStatus.cancelled,
      OrderStatus.refunded,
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
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 840),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const ValueKey('orders-search-input'),
                        controller: _searchController,
                        maxLength: _orderSearchMaxLength,
                        textInputAction: TextInputAction.search,
                        onSubmitted: (_) => _applySearch(),
                        onChanged: (_) => setState(() {}),
                        buildCounter:
                            (
                              _, {
                              required currentLength,
                              required isFocused,
                              required maxLength,
                            }) => null,
                        decoration: InputDecoration(
                          hintText: '搜索订单号、商品名称、规格或店铺',
                          prefixIcon: const Icon(Icons.search, size: 20),
                          suffixIcon: _searchController.text.isNotEmpty
                              ? IconButton(
                                  key: const ValueKey('orders-search-clear'),
                                  tooltip: '清空搜索',
                                  onPressed: _clearSearch,
                                  icon: const Icon(Icons.close, size: 18),
                                )
                              : null,
                          isDense: true,
                          filled: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.tonal(
                      key: const ValueKey('orders-search-submit'),
                      onPressed: _applySearch,
                      child: const Text('搜索'),
                    ),
                  ],
                ),
              ),
            ),
          ),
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
                  key: ValueKey(
                    'orders-${_statusFilter?.name ?? 'all'}-$_keyword',
                  ),
                  model: _listModel,
                  emptyMessage: _keyword.isNotEmpty
                      ? '未找到与“$_keyword”相关的订单'
                      : '暂时没有相关订单',
                  skeletonBuilder: (_) => const OrderCardSkeleton(),
                  itemBuilder: (_, order) {
                    final reordering = _reorderingOrderIds.contains(order.id);
                    return Card(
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
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    order.createdAt,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                  Text(
                                    '合计 ${formatDualCurrency(amount: order.totalAmount, points: order.totalPoints)}',
                                    style: theme.textTheme.titleSmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              Align(
                                alignment: Alignment.centerRight,
                                child: OutlinedButton(
                                  key: ValueKey('order-buy-again-${order.id}'),
                                  onPressed: reordering
                                      ? null
                                      : () => _buyAgain(order),
                                  child: reordering
                                      ? const Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            SizedBox.square(
                                              dimension: 16,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                              ),
                                            ),
                                            SizedBox(width: 8),
                                            Text('再次购买'),
                                          ],
                                        )
                                      : const Text('再次购买'),
                                ),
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
    this.onOpenProduct,
    this.onOpenShop,
    this.onContactShop,
    this.onOpenCart,
    this.oauth,
    this.profiles,
    this.imagePicker,
    this.images,
    this.demo = false,
  });

  final CommerceRepository repository;
  final int orderId;
  final Session session;
  final Future<AfterSaleClaim?> Function(ShopOrder order)? onApplyAfterSale;
  final Future<void> Function(int afterSaleId)? onOpenAfterSale;
  final void Function(StorefrontProduct summary)? onOpenProduct;
  final void Function(int merchantId)? onOpenShop;
  final FutureOr<void> Function(ShopContactTarget target)? onContactShop;
  final FutureOr<void> Function()? onOpenCart;
  final OAuthLauncher? oauth;
  final ProfileRepository? profiles;
  final ImagePickerService? imagePicker;
  final MediaImageCache? images;
  final bool demo;

  @override
  State<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

class _OrderDetailScreenState extends State<OrderDetailScreen>
    with WidgetsBindingObserver {
  late final OrderDetailViewModel model;
  StreamSubscription<Uri>? _paymentCallbackSub;
  bool _reordering = false;
  bool _contactingShop = false;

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

  Future<void> _contactShop(ShopOrder order) async {
    final callback = widget.onContactShop;
    if (callback == null || _contactingShop || order.merchantId <= 0) return;
    if (widget.demo) {
      _showSnack('离线演示不执行账号操作');
      return;
    }
    if (!widget.session.isLoggedIn) {
      _showSnack('请先登录');
      return;
    }
    final generation = widget.session.generation;
    setState(() => _contactingShop = true);
    try {
      final target = await widget.repository.shopContact(
        order.merchantId,
        orderId: order.id,
      );
      if (!mounted || generation != widget.session.generation) return;
      if (target == null) {
        _showSnack('暂无法联系该店铺');
        return;
      }
      if (widget.session.profile?.id == target.userId) {
        _showSnack('不能联系自己的店铺');
        return;
      }
      await callback(target);
    } catch (exception) {
      if (!mounted || generation != widget.session.generation) return;
      _showSnack(formatUserError(exception, fallback: '联系店铺失败，请稍后重试'));
    } finally {
      if (mounted) setState(() => _contactingShop = false);
    }
  }

  Future<void> _perform(OrderAction action) async {
    _showSnack(await model.perform(action));
  }

  Future<void> _confirmAndPerform(OrderAction action) async {
    final order = model.order;
    if (order == null || model.busy || model.syncingPayment) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => ListenableBuilder(
        listenable: model,
        builder: (context, _) {
          final theme = Theme.of(context);
          final scheme = theme.colorScheme;
          final balanceText = model.walletBalanceText;
          final pointsText = model.walletPointsText;

          final (
            String title,
            Widget content,
            String cancelLabel,
            String confirmLabel,
          ) = switch (action) {
            OrderAction.cancel => (
              '确认取消订单',
              Text('取消后订单将关闭，确定要取消订单 ${order.orderNo} 吗？'),
              '暂不取消',
              '确认取消',
            ),
            OrderAction.payBalance => (
              '确认余额支付',
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '应付金额：¥${order.totalAmount}',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '当前钱包余额：${balanceText.isNotEmpty ? '¥$balanceText' : '暂未获取'}',
                  ),
                  if (model.hasInsufficientBalance) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.errorContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '当前余额不足，可能无法完成支付',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onErrorContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Text(
                    '确认后将从您的账户余额中直接扣除应付金额。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              '取消',
              '确认支付',
            ),
            OrderAction.payPoints => (
              '确认积分支付',
              Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '应付积分：${order.totalPoints} 积分',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '当前可用积分：${pointsText.isNotEmpty ? '$pointsText 积分' : '暂未获取'}',
                  ),
                  if (model.hasInsufficientPoints) ...[
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.errorContainer,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '当前积分不足，可能无法完成支付',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onErrorContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  Text(
                    '确认后将从您的账户积分中直接扣除应付积分。',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              '取消',
              '确认支付',
            ),
            OrderAction.confirm => (
              '确认收货',
              const Text('请确认您已收到订单商品且状态完好，确认收货后订单将标记为已完成。'),
              '取消',
              '确认收货',
            ),
          };

          return AlertDialog(
            title: Text(title),
            content: content,
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(cancelLabel),
              ),
              FilledButton(
                onPressed: model.busy
                    ? null
                    : () => Navigator.pop(dialogContext, true),
                child: Text(confirmLabel),
              ),
            ],
          );
        },
      ),
    );
    if (confirmed == true && mounted) {
      await _perform(action);
    }
  }

  Widget _actionButtonChild(
    OrderAction action,
    String label, {
    Color? spinnerColor,
  }) {
    if (model.activeAction != action) {
      return Text(label);
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox.square(
          dimension: 18,
          child: CircularProgressIndicator(strokeWidth: 2, color: spinnerColor),
        ),
        const SizedBox(width: 8),
        Text(label),
      ],
    );
  }

  Future<void> _payOnline() async {
    _showSnack(await model.payOnline());
  }

  Future<void> _syncPayment({bool automatic = false}) async {
    _showSnack(await model.syncPayment(automatic: automatic));
  }

  Future<void> _copyTrackingNo(String rawTrackingNo) async {
    final trackingNo = rawTrackingNo.trim();
    if (trackingNo.isEmpty) return;
    await copyToClipboard(
      trackingNo,
      context: context,
      feedbackMessage: '已复制快递单号',
    );
  }

  Future<void> _openTrackingLookup(String rawTrackingNo) async {
    final launcher = widget.oauth;
    final trackingNo = rawTrackingNo.trim();
    if (launcher == null || trackingNo.isEmpty) return;
    final target = Uri.https('www.kuaidi100.com', '/chaxun', {
      'nu': trackingNo,
    });
    final launchUri = OAuthLauncher.parseValidHttpsLaunchUrl(target.toString());
    if (launchUri == null) {
      _showSnack('物流查询链接无效');
      return;
    }
    try {
      await launcher.openBrowser(launchUri);
    } catch (e) {
      _showSnack(formatUserError(e, fallback: '无法打开物流查询页面，请稍后重试'));
    }
  }

  void _openProduct(ShopOrder order, ShopOrderLine line) {
    final productId = line.productId;
    final callback = widget.onOpenProduct;
    if (productId == null || productId <= 0 || callback == null) return;
    callback(
      StorefrontProduct(
        id: productId,
        title: line.productTitle,
        coverUrl: line.imageUrl,
        merchantId: order.merchantId,
        merchantName: order.merchantName,
        minPriceAmount: line.unitPriceAmount,
        minPricePoints: line.unitPricePoints,
      ),
    );
  }

  Future<void> _buyAgain(ShopOrder order) async {
    if (_reordering || model.busy || model.syncingPayment) return;
    if (widget.demo) {
      _showSnack('离线演示不执行账号操作');
      return;
    }
    if (!widget.session.isLoggedIn) {
      _showSnack('请先登录账号');
      return;
    }
    final owner = widget.session.generation;
    setState(() => _reordering = true);
    try {
      final result = await _reorderOrderLines(widget.repository, order);
      if (!mounted || owner != widget.session.generation) return;
      _showReorderSnackBar(
        context,
        added: result.added,
        skipped: result.skipped,
        onOpenCart: widget.onOpenCart,
      );
    } finally {
      if (mounted) {
        setState(() => _reordering = false);
      }
    }
  }

  Future<void> _openEvaluationSheet(ShopOrderLine line) async {
    final submitted = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _OrderEvaluationSheet(
        line: line,
        model: model,
        imagePicker: widget.imagePicker,
        images: widget.images,
      ),
    );
    if (submitted == true) {
      _showSnack('评价已提交');
    }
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
          ? Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: ShimmerSweep(
                  child: ListView(
                    physics: const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(20),
                    children: const [
                      DetailSectionSkeleton(lineCount: 2),
                      SizedBox(height: 14),
                      DetailSectionSkeleton(lineCount: 2),
                      SizedBox(height: 14),
                      DetailSectionSkeleton(lineCount: 4, showDivider: true),
                    ],
                  ),
                ),
              ),
            )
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
                              if (order.shipment!.trackingNo
                                  .trim()
                                  .isNotEmpty) ...[
                                const Divider(height: 16),
                                Text(
                                  order.shipment!.carrier.trim().isNotEmpty
                                      ? '物流：${order.shipment!.carrier.trim()} ${order.shipment!.trackingNo.trim()}'
                                      : '物流：${order.shipment!.trackingNo.trim()}',
                                ),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    OutlinedButton.icon(
                                      key: const ValueKey(
                                        'order-tracking-copy',
                                      ),
                                      onPressed: () => _copyTrackingNo(
                                        order.shipment!.trackingNo,
                                      ),
                                      icon: const Icon(
                                        Icons.copy_outlined,
                                        size: 16,
                                      ),
                                      label: const Text('复制单号'),
                                    ),
                                    if (widget.oauth != null)
                                      OutlinedButton.icon(
                                        key: const ValueKey(
                                          'order-tracking-lookup',
                                        ),
                                        onPressed: () => _openTrackingLookup(
                                          order.shipment!.trackingNo,
                                        ),
                                        icon: const Icon(
                                          Icons.open_in_new_outlined,
                                          size: 16,
                                        ),
                                        label: const Text('查询物流'),
                                      ),
                                  ],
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
                            if (order.merchantId > 0 &&
                                widget.onOpenShop != null)
                              InkWell(
                                key: const ValueKey('order-merchant-header'),
                                borderRadius: BorderRadius.circular(8),
                                onTap: () =>
                                    widget.onOpenShop!(order.merchantId),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 2,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          order.merchantName,
                                          style: theme.textTheme.titleMedium,
                                        ),
                                      ),
                                      Icon(
                                        Icons.chevron_right,
                                        size: 20,
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ],
                                  ),
                                ),
                              )
                            else
                              Text(
                                order.merchantName,
                                style: theme.textTheme.titleMedium,
                              ),
                            const Divider(height: 18),
                            for (final line in order.lines)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    InkWell(
                                      key: ValueKey('order-line-${line.id}'),
                                      borderRadius: BorderRadius.circular(10),
                                      onTap:
                                          line.productId != null &&
                                              line.productId! > 0 &&
                                              widget.onOpenProduct != null
                                          ? () => _openProduct(order, line)
                                          : null,
                                      child: Row(
                                        children: [
                                          ClipRRect(
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                            child: SizedBox.square(
                                              dimension: 44,
                                              child:
                                                  widget.images != null &&
                                                      line.imageUrl
                                                          .trim()
                                                          .isNotEmpty
                                                  ? MediaImage(
                                                      source: line.imageUrl,
                                                      cache: widget.images!,
                                                    )
                                                  : ColoredBox(
                                                      color: scheme
                                                          .surfaceContainerHighest,
                                                      child: Center(
                                                        child: Icon(
                                                          Icons
                                                              .inventory_2_outlined,
                                                          size: 20,
                                                          color: scheme
                                                              .onSurfaceVariant,
                                                        ),
                                                      ),
                                                    ),
                                            ),
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Text(
                                              '${line.productTitle}\n${line.skuName}',
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text('×${line.quantity}'),
                                        ],
                                      ),
                                    ),
                                    if (model.evaluationForLine(line.id)
                                        case final evaluation?) ...[
                                      const SizedBox(height: 8),
                                      _OrderLineEvaluationSummary(
                                        evaluation: evaluation,
                                        images: widget.images,
                                      ),
                                    ] else if (model.canEvaluateLine(line)) ...[
                                      const SizedBox(height: 8),
                                      Align(
                                        alignment: Alignment.centerRight,
                                        child: OutlinedButton.icon(
                                          key: ValueKey(
                                            'order-line-evaluate-${line.id}',
                                          ),
                                          onPressed: actionDisabled
                                              ? null
                                              : () =>
                                                    _openEvaluationSheet(line),
                                          icon: const Icon(
                                            Icons.rate_review_outlined,
                                            size: 18,
                                          ),
                                          label: const Text('评价'),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            const Divider(height: 18),
                            Text(
                              '合计：${formatDualCurrency(amount: order.totalAmount, points: order.totalPoints)}',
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
                        if (widget.onContactShop != null &&
                            order.merchantId > 0)
                          OutlinedButton.icon(
                            key: ValueKey(
                              'order-detail-contact-shop-${order.id}',
                            ),
                            onPressed: actionDisabled || _contactingShop
                                ? null
                                : () => _contactShop(order),
                            icon: _contactingShop
                                ? const SizedBox.square(
                                    dimension: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(
                                    Icons.chat_bubble_outline,
                                    size: 18,
                                  ),
                            label: const Text('联系店铺'),
                          ),
                        OutlinedButton(
                          key: ValueKey('order-detail-buy-again-${order.id}'),
                          onPressed: actionDisabled || _reordering
                              ? null
                              : () => _buyAgain(order),
                          child: _reordering
                              ? const Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SizedBox.square(
                                      dimension: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    ),
                                    SizedBox(width: 8),
                                    Text('再次购买'),
                                  ],
                                )
                              : const Text('再次购买'),
                        ),
                        if (order.canCancel)
                          OutlinedButton(
                            onPressed: actionDisabled
                                ? null
                                : () => _confirmAndPerform(OrderAction.cancel),
                            child: _actionButtonChild(
                              OrderAction.cancel,
                              '取消订单',
                            ),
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
                                : () =>
                                      _confirmAndPerform(OrderAction.payPoints),
                            child: _actionButtonChild(
                              OrderAction.payPoints,
                              '积分支付',
                            ),
                          ),
                        if (order.canPay && order.isCashPayable)
                          FilledButton(
                            onPressed: actionDisabled
                                ? null
                                : () => _confirmAndPerform(
                                    OrderAction.payBalance,
                                  ),
                            child: _actionButtonChild(
                              OrderAction.payBalance,
                              '余额支付',
                              spinnerColor: scheme.onPrimary,
                            ),
                          ),
                        if (order.canConfirmReceipt)
                          FilledButton(
                            onPressed: actionDisabled
                                ? null
                                : () => _confirmAndPerform(OrderAction.confirm),
                            child: _actionButtonChild(
                              OrderAction.confirm,
                              '确认收货',
                              spinnerColor: scheme.onPrimary,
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
  bool _busyBatch = false;
  int? _awaitingOrderId;
  int? _awaitingGroupId;
  Set<int> _awaitingGroupOrderIds = const {};
  StreamSubscription<Uri>? _paymentCallbackSub;

  bool get _sessionValid =>
      widget.session.generation == widget.generation &&
      widget.session.isLoggedIn;

  bool get _busy => _busyOrderId != null || _busyBatch;

  List<CheckoutReceipt> get _pendingCashReceipts => [
    for (final row in widget.receipts)
      if (row.cashPayable && _statuses[row.id] == OrderStatus.pendingPayment)
        row,
  ];

  bool get _hasPendingAwaitingGroupOrders {
    if (_awaitingGroupId == null) return false;
    if (_awaitingGroupOrderIds.isEmpty) {
      return _pendingCashReceipts.isNotEmpty;
    }
    return _awaitingGroupOrderIds.any(
      (id) => _statuses[id] == OrderStatus.pendingPayment,
    );
  }

  static String _sumMoneyAmounts(Iterable<String> amounts) {
    var totalCents = 0;
    for (final raw in amounts) {
      final cleaned = raw.trim().replaceFirst('¥', '');
      if (cleaned.isEmpty) continue;
      final parts = cleaned.split('.');
      final yuan = int.tryParse(parts.first) ?? 0;
      var cents = 0;
      if (parts.length > 1) {
        final frac = parts[1].padRight(2, '0').substring(0, 2);
        cents = int.tryParse(frac) ?? 0;
      }
      totalCents += yuan * 100 + (yuan < 0 ? -cents : cents);
    }
    final sign = totalCents < 0 ? '-' : '';
    final abs = totalCents.abs();
    return '$sign${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
  }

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
    if (state != AppLifecycleState.resumed) return;
    final pendingGroupId = _awaitingGroupId;
    if (pendingGroupId != null && _hasPendingAwaitingGroupOrders) {
      unawaited(_syncPaymentGroup(pendingGroupId, automatic: true));
      return;
    }
    final pendingId = _awaitingOrderId;
    if (pendingId != null) {
      unawaited(_syncOrder(pendingId, automatic: true));
    }
  }

  void _onPaymentCallback(Uri uri) {
    if (!_sessionValid) return;
    final rawGroupId = uri.queryParameters['groupId'];
    final parsedGroupId = rawGroupId == null ? null : int.tryParse(rawGroupId);
    if (parsedGroupId != null &&
        parsedGroupId > 0 &&
        (_awaitingGroupId == null || _awaitingGroupId == parsedGroupId)) {
      unawaited(_syncPaymentGroup(parsedGroupId, automatic: true));
      return;
    }
    final rawId = uri.queryParameters['orderId'];
    final parsedId = rawId == null ? _awaitingOrderId : int.tryParse(rawId);
    if (parsedId != null && _statuses.containsKey(parsedId)) {
      unawaited(_syncOrder(parsedId, automatic: true));
      return;
    }
    final pendingGroupId = _awaitingGroupId;
    if (rawGroupId == null && rawId == null && pendingGroupId != null) {
      unawaited(_syncPaymentGroup(pendingGroupId, automatic: true));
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

  Future<void> _payBatchOnline() async {
    if (!_sessionValid || _busy) return;
    if (widget.demo) {
      _showSnack('离线演示不支持在线支付');
      return;
    }
    final repo = widget.repository;
    final channel = _selectedChannel;
    final launcher = widget.oauth;
    final pending = _pendingCashReceipts;
    if (repo == null || channel == null || pending.length < 2) return;
    if (launcher == null) {
      _showSnack('当前平台暂不支持打开系统浏览器完成在线支付');
      return;
    }
    final orderIds = pending.map((row) => row.id).toList(growable: false);
    setState(() => _busyBatch = true);
    try {
      String? returnTarget;
      try {
        returnTarget = (await launcher.paymentReturnUri()).toString();
      } catch (_) {
        returnTarget = null;
      }
      if (!mounted || !_sessionValid) return;
      final initiation = await repo.payOrdersBatch(
        orderIds,
        channel: channel,
        returnTarget: returnTarget,
      );
      if (!mounted || !_sessionValid) return;
      final trackedIds = initiation.orderIds.isNotEmpty
          ? initiation.orderIds.toSet()
          : orderIds.toSet();
      setState(() {
        for (final order in initiation.orders) {
          if (_statuses.containsKey(order.id)) {
            _statuses[order.id] = order.status;
          }
        }
      });
      final hasRemainingPending = trackedIds.any(
        (id) => _statuses[id] == OrderStatus.pendingPayment,
      );
      if (!hasRemainingPending) {
        setState(() {
          _awaitingGroupId = null;
          _awaitingGroupOrderIds = const {};
        });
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
      setState(() {
        _awaitingGroupId = initiation.groupId;
        _awaitingGroupOrderIds = trackedIds;
        _awaitingOrderId = null;
      });
      _showSnack('已在系统浏览器中打开${channel.label}合并支付，完成支付后返回应用将自动同步');
    } catch (e) {
      _showSnack(formatUserError(e, fallback: '发起合并支付失败，请稍后重试'));
    } finally {
      if (mounted) {
        setState(() => _busyBatch = false);
      }
    }
  }

  Future<void> _syncPaymentGroup(int groupId, {bool automatic = false}) async {
    final repo = widget.repository;
    if (repo == null || !_sessionValid || _busy) return;
    if (automatic &&
        _awaitingGroupOrderIds.isNotEmpty &&
        !_hasPendingAwaitingGroupOrders) {
      return;
    }
    if (widget.demo) {
      if (!automatic) _showSnack('离线演示不支持同步支付状态');
      return;
    }
    setState(() => _busyBatch = true);
    try {
      final synced = await repo.syncPaymentGroup(groupId);
      if (!mounted || !_sessionValid) return;
      var updatedCount = 0;
      setState(() {
        for (final order in synced.orders) {
          if (_statuses.containsKey(order.id)) {
            _statuses[order.id] = order.status;
            updatedCount++;
          }
        }
        if (synced.status.isTerminal && _awaitingGroupId == groupId) {
          _awaitingGroupId = null;
          _awaitingGroupOrderIds = const {};
        }
      });
      if (synced.status.isPaid) {
        unawaited(_refreshProfile());
        _showSnack(
          updatedCount > 0 ? '合并支付成功，$updatedCount 笔订单状态已更新' : '合并支付成功，订单状态已更新',
        );
      } else if (synced.status == PaymentGroupStatus.cancelled) {
        _showSnack('该合并支付单已失效，请重新发起支付');
      } else if (synced.status == PaymentGroupStatus.unapplied) {
        unawaited(_refreshProfile());
        _showSnack('合并支付状态异常，款项将进入退款处理，请查看订单详情');
      } else if (!automatic) {
        _showSnack('暂未查询到支付完成记录，请稍后再试');
      }
    } catch (e) {
      if (!automatic) {
        _showSnack(formatUserError(e, fallback: '同步支付状态失败，请稍后重试'));
      }
    } finally {
      if (mounted) {
        setState(() => _busyBatch = false);
      }
    }
  }

  Future<void> _payOnline(CheckoutReceipt receipt) async {
    if (!_sessionValid || _busy) return;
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
      _showSnack(formatUserError(e, fallback: '发起在线支付失败，请稍后重试'));
    } finally {
      if (mounted) {
        setState(() => _busyOrderId = null);
      }
    }
  }

  Future<void> _syncOrder(int orderId, {bool automatic = false}) async {
    final repo = widget.repository;
    if (repo == null || !_sessionValid || _busy) return;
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
      if (!automatic) {
        _showSnack(formatUserError(e, fallback: '同步支付状态失败，请稍后重试'));
      }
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
          final pendingCashReceipts = _pendingCashReceipts;
          final hasPendingCash = pendingCashReceipts.isNotEmpty;
          final canPayBatch =
              widget.repository != null && pendingCashReceipts.length > 1;
          final combinedCashTotal = canPayBatch
              ? _sumMoneyAmounts(pendingCashReceipts.map((r) => r.totalAmount))
              : '';
          final showBatchSync =
              widget.repository != null &&
              _awaitingGroupId != null &&
              _hasPendingAwaitingGroupOrders;
          final showOnlinePaymentCard =
              (hasPendingCash && _channels.isNotEmpty) || showBatchSync;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (showOnlinePaymentCard) ...[
                    Card(
                      shape: AppTheme.cardShapeOf(scheme, radius: 16),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (_channels.isNotEmpty) ...[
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
                                      onSelected: _busy
                                          ? null
                                          : (_) => setState(
                                              () => _selectedChannel = channel,
                                            ),
                                    ),
                                ],
                              ),
                            ],
                            if (canPayBatch) ...[
                              if (_channels.isNotEmpty)
                                const SizedBox(height: 12),
                              Text(
                                '共 ${pendingCashReceipts.length} 笔待支付现金订单，合计 ¥$combinedCashTotal',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  if (_selectedChannel != null)
                                    FilledButton.icon(
                                      onPressed: _busy ? null : _payBatchOnline,
                                      icon: const Icon(
                                        Icons.open_in_browser_outlined,
                                        size: 16,
                                      ),
                                      label: Text(
                                        '合并在线支付（¥$combinedCashTotal）',
                                      ),
                                    ),
                                  if (showBatchSync)
                                    OutlinedButton.icon(
                                      onPressed: _busy
                                          ? null
                                          : () => _syncPaymentGroup(
                                              _awaitingGroupId!,
                                            ),
                                      icon: const Icon(Icons.sync, size: 16),
                                      label: const Text('我已完成支付 / 刷新状态'),
                                    ),
                                ],
                              ),
                            ] else if (showBatchSync) ...[
                              if (_channels.isNotEmpty)
                                const SizedBox(height: 12),
                              OutlinedButton.icon(
                                onPressed: _busy
                                    ? null
                                    : () =>
                                          _syncPaymentGroup(_awaitingGroupId!),
                                icon: const Icon(Icons.sync, size: 16),
                                label: const Text('我已完成支付 / 刷新状态'),
                              ),
                            ],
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
                            !canPayBatch &&
                            widget.repository != null &&
                            row.cashPayable &&
                            status == OrderStatus.pendingPayment &&
                            (_channels.isNotEmpty ||
                                _awaitingOrderId == row.id);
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
                                    formatDualCurrency(
                                      amount: row.totalAmount,
                                      points: row.totalPoints,
                                      cashPayable: row.cashPayable,
                                      pointsPayable: row.pointsPayable,
                                    ),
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
                                            onPressed: _busy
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
                                          onPressed: _busy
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

class _OrderLineEvaluationSummary extends StatelessWidget {
  const _OrderLineEvaluationSummary({required this.evaluation, this.images});

  final MyOrderEvaluation evaluation;
  final MediaImageCache? images;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      key: ValueKey('order-line-evaluation-${evaluation.orderLineId}'),
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var star = 1; star <= 5; star++)
                    Icon(
                      star <= evaluation.score
                          ? Icons.star_rounded
                          : Icons.star_outline_rounded,
                      size: 16,
                      color: star <= evaluation.score
                          ? Colors.amber.shade700
                          : scheme.outlineVariant,
                    ),
                ],
              ),
              Text(
                evaluation.systemDefault ? '系统默认好评' : '已评价',
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface,
                ),
              ),
              if (evaluation.createdAt.isNotEmpty)
                Text(
                  evaluation.createdAt,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              if (evaluation.anonymous)
                Text(
                  '· 匿名',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          if (evaluation.content.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(evaluation.content, style: theme.textTheme.bodyMedium),
          ],
          if (evaluation.imageUrls.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final url in evaluation.imageUrls)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: SizedBox(
                      width: 56,
                      height: 56,
                      child: images != null
                          ? MediaImage(
                              source: url,
                              cache: images!,
                              fit: BoxFit.cover,
                              decodeWidth: 160,
                            )
                          : ColoredBox(
                              color: scheme.surfaceContainerHighest,
                              child: Icon(
                                Icons.image_outlined,
                                color: scheme.onSurfaceVariant,
                                size: 20,
                              ),
                            ),
                    ),
                  ),
              ],
            ),
          ],
          if (evaluation.hidden) ...[
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(
                    Icons.visibility_off_outlined,
                    size: 15,
                    color: scheme.error,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    evaluation.hiddenReason.isNotEmpty
                        ? '该评价已被平台隐藏（原因：${evaluation.hiddenReason}）'
                        : '该评价已被平台隐藏',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.error,
                    ),
                  ),
                ),
              ],
            ),
          ],
          if (evaluation.replyContent.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text.rich(
              TextSpan(
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
                children: [
                  TextSpan(
                    text: '商家回复：',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                  TextSpan(text: evaluation.replyContent),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _OrderEvaluationSheet extends StatefulWidget {
  const _OrderEvaluationSheet({
    required this.line,
    required this.model,
    this.imagePicker,
    this.images,
  });

  final ShopOrderLine line;
  final OrderDetailViewModel model;
  final ImagePickerService? imagePicker;
  final MediaImageCache? images;

  @override
  State<_OrderEvaluationSheet> createState() => _OrderEvaluationSheetState();
}

class _OrderEvaluationSheetState extends State<_OrderEvaluationSheet> {
  static const _scoreLabels = ['', '非常差', '较差', '一般', '满意', '非常满意'];

  final TextEditingController _contentController = TextEditingController();
  final List<({String url, Uint8List? previewBytes})> _photos = [];
  int _score = 0;
  bool _anonymous = false;
  bool _uploading = false;
  bool _submitting = false;
  bool _dirty = false;
  bool _allowPop = false;
  bool _confirmingDiscard = false;
  String? _error;

  bool get _canSubmit => _score >= 1 && !_submitting && !_uploading;

  bool get _isDirty =>
      _score != 0 ||
      _contentController.text.trim().isNotEmpty ||
      _photos.isNotEmpty ||
      _anonymous;

  void _syncDirty() {
    final next = _isDirty;
    if (next != _dirty && mounted) {
      setState(() => _dirty = next);
    }
  }

  Future<void> _confirmDiscard() async {
    if (_confirmingDiscard || !mounted) return;
    _confirmingDiscard = true;
    try {
      final discard = await showDiscardChangesDialog(context);
      if (discard && mounted) {
        setState(() => _allowPop = true);
        Navigator.of(context).pop();
      }
    } finally {
      _confirmingDiscard = false;
    }
  }

  @override
  void initState() {
    super.initState();
    _contentController.addListener(_syncDirty);
  }

  @override
  void dispose() {
    _contentController.removeListener(_syncDirty);
    _contentController.dispose();
    super.dispose();
  }

  Future<void> _pickAndUploadImage() async {
    final picker = widget.imagePicker;
    if (picker == null || _uploading || _submitting) return;
    if (_photos.length >= MyOrderEvaluation.maxImages) return;
    setState(() {
      _uploading = true;
      _error = null;
    });
    try {
      final picked = await picker.pickEvidenceImage();
      if (!mounted || picked == null) return;
      final url = await widget.model.repository.uploadEvaluationImage(picked);
      if (!mounted) return;
      if (!_photos.any((p) => p.url == url) &&
          _photos.length < MyOrderEvaluation.maxImages) {
        setState(() {
          _photos.add((url: url, previewBytes: picked.bytes));
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _error = formatUserError(e, fallback: '上传图片失败，请稍后重试'));
      }
    } finally {
      if (mounted) {
        setState(() => _uploading = false);
      }
    }
  }

  void _removePhoto(int index) {
    if (_submitting || _uploading) return;
    setState(() => _photos.removeAt(index));
  }

  Future<void> _submit() async {
    if (!_canSubmit) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    final result = await widget.model.submitEvaluation(
      lineId: widget.line.id,
      score: _score,
      content: _contentController.text,
      imageUrls: [for (final p in _photos) p.url],
      anonymous: _anonymous,
    );
    if (!mounted) return;
    if (result.evaluation != null) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _submitting = false;
      _error = result.error ?? '提交评价失败，请稍后重试';
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final photoCacheWidth = (76 * MediaQuery.devicePixelRatioOf(context))
        .ceil()
        .clamp(152, 320);
    final busy = _uploading || _submitting;
    return PopScope(
      canPop: _allowPop || (!_isDirty && !busy),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || busy) return;
        if (_isDirty) {
          _confirmDiscard();
        }
      },
      child: Padding(
        padding: EdgeInsets.only(bottom: viewInsets.bottom),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '评价商品',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.line.productTitle,
                      style: theme.textTheme.titleSmall,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (widget.line.skuName.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        widget.line.skuName,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Text('评分', style: theme.textTheme.titleSmall),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Row(
                      children: [
                        for (var star = 1; star <= 5; star++)
                          IconButton(
                            key: ValueKey('evaluation-star-$star'),
                            tooltip: '$star 星',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints.tightFor(
                              width: 38,
                              height: 38,
                            ),
                            onPressed: _submitting
                                ? null
                                : () => setState(() => _score = star),
                            icon: Icon(
                              star <= _score
                                  ? Icons.star_rounded
                                  : Icons.star_border_rounded,
                              size: 30,
                              color: star <= _score
                                  ? Colors.amber.shade700
                                  : scheme.outline,
                            ),
                          ),
                      ],
                    ),
                  ),
                  Text(
                    _score == 0 ? '请选择评分' : _scoreLabels[_score],
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('evaluation-content-field'),
                controller: _contentController,
                enabled: !_submitting,
                maxLines: 4,
                maxLength: MyOrderEvaluation.maxContentLength,
                decoration: InputDecoration(
                  labelText: '评价内容（选填）',
                  hintText: '分享你的使用体验，帮助其他小伙伴参考',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              if (widget.imagePicker != null) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text('晒图（选填）', style: theme.textTheme.titleSmall),
                    const Spacer(),
                    Text(
                      '${_photos.length}/${MyOrderEvaluation.maxImages}',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (var i = 0; i < _photos.length; i++)
                      SizedBox(
                        width: 76,
                        height: 76,
                        child: Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Positioned.fill(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child:
                                    _photos[i].previewBytes != null &&
                                        _photos[i].previewBytes!.isNotEmpty
                                    ? Image.memory(
                                        _photos[i].previewBytes!,
                                        fit: BoxFit.cover,
                                        cacheWidth: photoCacheWidth,
                                        errorBuilder: (_, _, _) => ColoredBox(
                                          color: scheme.surfaceContainerHighest,
                                          child: Icon(
                                            Icons.image_outlined,
                                            color: scheme.onSurfaceVariant,
                                          ),
                                        ),
                                      )
                                    : widget.images != null
                                    ? MediaImage(
                                        source: _photos[i].url,
                                        cache: widget.images!,
                                        fit: BoxFit.cover,
                                        decodeWidth: 200,
                                      )
                                    : ColoredBox(
                                        color: scheme.surfaceContainerHighest,
                                        child: Icon(
                                          Icons.image_outlined,
                                          color: scheme.onSurfaceVariant,
                                        ),
                                      ),
                              ),
                            ),
                            if (!_submitting && !_uploading)
                              Positioned(
                                top: -6,
                                right: -6,
                                child: Material(
                                  color: scheme.errorContainer,
                                  shape: const CircleBorder(),
                                  child: InkWell(
                                    customBorder: const CircleBorder(),
                                    onTap: () => _removePhoto(i),
                                    child: Padding(
                                      padding: const EdgeInsets.all(4),
                                      child: Icon(
                                        Icons.close,
                                        size: 14,
                                        color: scheme.onErrorContainer,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    if (_photos.length < MyOrderEvaluation.maxImages)
                      InkWell(
                        key: const ValueKey('evaluation-add-photo'),
                        onTap: (_uploading || _submitting)
                            ? null
                            : _pickAndUploadImage,
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          width: 76,
                          height: 76,
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHighest.withValues(
                              alpha: 0.6,
                            ),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: scheme.outlineVariant),
                          ),
                          child: _uploading
                              ? const Center(
                                  child: SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2.5,
                                    ),
                                  ),
                                )
                              : Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(
                                      Icons.add_photo_alternate_outlined,
                                      color: scheme.primary,
                                      size: 22,
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '添加图片',
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(color: scheme.primary),
                                    ),
                                  ],
                                ),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                key: const ValueKey('evaluation-anonymous-switch'),
                contentPadding: EdgeInsets.zero,
                title: const Text('匿名评价'),
                subtitle: const Text('公开评价时不显示你的昵称与头像'),
                value: _anonymous,
                onChanged: _submitting
                    ? null
                    : (v) => setState(() {
                        _anonymous = v;
                        _dirty = _isDirty;
                      }),
              ),
              if (_error != null) ...[
                const SizedBox(height: 6),
                Text(
                  _error!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.error,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '评价提交后不可修改',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _submitting
                        ? null
                        : () => Navigator.of(context).pop(false),
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    key: const ValueKey('evaluation-submit-button'),
                    onPressed: _canSubmit ? _submit : null,
                    child: _submitting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('提交评价'),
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
