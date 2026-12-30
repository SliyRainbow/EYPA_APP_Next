import 'package:flutter/material.dart';
import '../../core/auth/session.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/utils/formatters.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/media_image.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/state_panel.dart';
import '../../domain/models/commerce.dart';
import '../../domain/repositories/commerce_repository.dart';
import 'address_book_screen.dart';
import 'address_editor_sheet.dart';
import 'cart_view_model.dart';
import 'checkout_view_model.dart';

class CartScreen extends StatefulWidget {
  const CartScreen({
    super.key,
    required this.repository,
    required this.session,
    required this.images,
    required this.onLogin,
    required this.onCheckoutCart,
    this.onCheckout,
    this.onOpenProduct,
    this.demo = false,
  });

  final CommerceRepository repository;
  final Session session;
  final MediaImageCache images;
  final VoidCallback onLogin;
  final Future<void> Function(List<int>) onCheckoutCart;
  final Future<void> Function(
    List<int> cartItemIds,
    List<CheckoutItemDisplay> displayItems,
  )?
  onCheckout;
  final ValueChanged<StorefrontProduct>? onOpenProduct;
  final bool demo;

  @override
  State<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends State<CartScreen> {
  late final CartViewModel model;
  @override
  void initState() {
    super.initState();
    model = CartViewModel(widget.repository, widget.session, demo: widget.demo)
      ..addListener(_changed);
  }

  void _changed() => setState(() {});
  @override
  void dispose() {
    model.dispose();
    super.dispose();
  }

  Future<void> _changeQuantity(CartItem item, int quantity) async {
    final message = await model.change(item, quantity: quantity);
    if (mounted && message != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _restore(CartItem item) async {
    final message = await model.restoreItem(item);
    if (mounted && message != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _remove(CartItem item) async {
    final canRestore = item.available && item.skuId > 0 && item.quantity > 0;
    if (!canRestore) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) {
          final scheme = Theme.of(dialogContext).colorScheme;
          return AlertDialog(
            title: const Text('移除商品'),
            content: Text('确定将「${item.productTitle}」从购物车中移除吗？移除后无法撤销。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('取消'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: scheme.error,
                  foregroundColor: scheme.onError,
                ),
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('移除'),
              ),
            ],
          );
        },
      );
      if (confirmed != true || !mounted) return;
    }

    final message = await model.change(item);
    if (!mounted) return;
    if (message != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
      return;
    }
    if (canRestore) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text('已移除「${item.productTitle}」'),
            action: SnackBarAction(
              label: '撤销',
              onPressed: () => _restore(item),
            ),
          ),
        );
    }
  }

  void _openProduct(CartItem item) {
    final productId = item.productId;
    final callback = widget.onOpenProduct;
    if (productId == null || productId <= 0 || callback == null) return;
    callback(
      StorefrontProduct(
        id: productId,
        title: item.productTitle,
        coverUrl: item.coverUrl,
        merchantId: item.merchantId ?? 0,
        merchantName: item.merchantName,
        minPriceAmount: item.priceAmount,
        minPricePoints: item.pricePoints,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (!widget.session.isLoggedIn) {
      return Scaffold(
        appBar: AppBar(title: const Text('购物车')),
        body: StatePanel(
          message: widget.demo ? '离线演示不包含购物车' : '登录后管理购物车商品',
          icon: Icons.shopping_cart_outlined,
          actionLabel: '登录',
          action: widget.demo ? null : widget.onLogin,
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('购物车')),
      body: model.loading
          ? ShimmerSweep(
              child: ListView.separated(
                physics: const NeverScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                itemCount: 4,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (_, _) =>
                    const ProductCardSkeleton(showLeadingCheckbox: true),
              ),
            )
          : model.error != null
          ? StatePanel(message: model.error!, action: model.load)
          : model.items.isEmpty
          ? const StatePanel(
              message: '购物车还是空的，去商城逛逛吧',
              icon: Icons.shopping_cart_outlined,
            )
          : RefreshIndicator(
              onRefresh: model.load,
              child: ListView.builder(
                padding: const EdgeInsets.all(16),
                itemCount: model.items.length,
                itemBuilder: (_, index) {
                  final item = model.items[index];
                  final checked = model.selectedIds.contains(item.itemId);
                  final isBusyItem =
                      model.busy && model.busyItemId == item.itemId;
                  final isUpdatingQty =
                      isBusyItem &&
                      model.busyAction == CartItemAction.updateQuantity;
                  final isRemoving =
                      isBusyItem && model.busyAction == CartItemAction.remove;
                  final canOpenProduct =
                      item.productId != null &&
                      item.productId! > 0 &&
                      widget.onOpenProduct != null;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Card(
                      shape: AppTheme.cardShapeOf(scheme, radius: 16),
                      clipBehavior: Clip.antiAlias,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: [
                            Checkbox(
                              value: checked,
                              onChanged: !item.available || model.busy
                                  ? null
                                  : (v) => model.select(item, v == true),
                            ),
                            Expanded(
                              child: InkWell(
                                borderRadius: BorderRadius.circular(10),
                                onTap: canOpenProduct
                                    ? () => _openProduct(item)
                                    : null,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 2,
                                  ),
                                  child: Row(
                                    children: [
                                      ClipRRect(
                                        borderRadius: BorderRadius.circular(10),
                                        child: SizedBox.square(
                                          dimension: 64,
                                          child: item.coverUrl.isEmpty
                                              ? ColoredBox(
                                                  color: scheme
                                                      .surfaceContainerHighest,
                                                )
                                              : MediaImage(
                                                  source: item.coverUrl,
                                                  cache: widget.images,
                                                ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              item.productTitle,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: theme.textTheme.titleSmall,
                                            ),
                                            if (item.skuName.isNotEmpty)
                                              Text(
                                                item.skuName,
                                                style: theme.textTheme.bodySmall
                                                    ?.copyWith(
                                                      color: scheme
                                                          .onSurfaceVariant,
                                                    ),
                                              ),
                                            const SizedBox(height: 4),
                                            Text(
                                              !item.available
                                                  ? (item
                                                            .unavailableReason
                                                            .isNotEmpty
                                                        ? item.unavailableReason
                                                        : '暂不可购买')
                                                  : [
                                                      if (item.priceAmount !=
                                                          null)
                                                        '¥${item.priceAmount}',
                                                      if (item.pricePoints !=
                                                          null)
                                                        '${item.pricePoints} 积分',
                                                    ].join(' / '),
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                                color: item.available
                                                    ? scheme.primary
                                                    : scheme.error,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            if (item.available)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    onPressed: model.busy || item.quantity <= 1
                                        ? null
                                        : () => _changeQuantity(
                                            item,
                                            item.quantity - 1,
                                          ),
                                    icon: const Icon(Icons.remove, size: 16),
                                  ),
                                  SizedBox(
                                    width: 24,
                                    child: Center(
                                      child: isUpdatingQty
                                          ? const SizedBox.square(
                                              dimension: 16,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                              ),
                                            )
                                          : Text('${item.quantity}'),
                                    ),
                                  ),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    onPressed:
                                        model.busy ||
                                            item.quantity >= item.maxQuantity
                                        ? null
                                        : () => _changeQuantity(
                                            item,
                                            item.quantity + 1,
                                          ),
                                    icon: const Icon(Icons.add, size: 16),
                                  ),
                                ],
                              ),
                            IconButton(
                              tooltip: '删除',
                              onPressed: model.busy
                                  ? null
                                  : () => _remove(item),
                              icon: isRemoving
                                  ? const SizedBox.square(
                                      dimension: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.delete_outline, size: 20),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
      bottomNavigationBar:
          model.items.isEmpty || model.loading || model.error != null
          ? null
          : DecoratedBox(
              decoration: BoxDecoration(
                color: AppTheme.cardColorOf(scheme),
                boxShadow: AppTheme.cardShadowOf(scheme),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 16, 12),
                  child: Row(
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: model.busy || model.availableItems.isEmpty
                            ? null
                            : () => model.toggleSelectAll(!model.allSelected),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Checkbox(
                              value: model.allSelected,
                              onChanged:
                                  model.busy || model.availableItems.isEmpty
                                  ? null
                                  : (v) => model.toggleSelectAll(v == true),
                            ),
                            Text('全选', style: theme.textTheme.bodyMedium),
                            const SizedBox(width: 4),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              '合计',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                            Text(
                              model.selectedSubtotalLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                color: scheme.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      FilledButton(
                        onPressed: model.busy || model.selectedIds.isEmpty
                            ? null
                            : () async {
                                final selectedIds = model.selectedIds.toList(
                                  growable: false,
                                );
                                final onCheckout = widget.onCheckout;
                                if (onCheckout != null) {
                                  final displayItems = [
                                    for (final item in model.items)
                                      if (model.selectedIds.contains(
                                        item.itemId,
                                      ))
                                        CheckoutItemDisplay(
                                          merchantId: item.merchantId ?? 0,
                                          merchantName: item.merchantName,
                                          skuId: item.skuId,
                                          productTitle: item.productTitle,
                                          skuName: item.skuName,
                                          coverImageUrl: item.coverUrl,
                                          quantity: item.quantity,
                                          unitPriceAmount: item.priceAmount,
                                          unitPricePoints: item.pricePoints,
                                        ),
                                  ];
                                  await onCheckout(selectedIds, displayItems);
                                } else {
                                  await widget.onCheckoutCart(selectedIds);
                                }
                                if (mounted) await model.load();
                              },
                        child: Text('去结算 (${model.selectedIds.length})'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({
    super.key,
    required this.repository,
    required this.session,
    this.items,
    this.cartItemIds,
    this.displayItems,
    this.images,
    required this.onOrderCreated,
    this.onReviewOrders,
    this.onManageAddresses,
  });

  final CommerceRepository repository;
  final Session session;
  final List<({int skuId, int quantity})>? items;
  final List<int>? cartItemIds;
  final List<CheckoutItemDisplay>? displayItems;
  final MediaImageCache? images;
  final ValueChanged<List<CheckoutReceipt>> onOrderCreated;
  final VoidCallback? onReviewOrders;
  final Future<void> Function()? onManageAddresses;

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  late final CheckoutViewModel model;
  @override
  void initState() {
    super.initState();
    model = CheckoutViewModel(
      widget.repository,
      widget.session,
      items: widget.items,
      cartItemIds: widget.cartItemIds,
      displayItems: widget.displayItems,
    )..addListener(_changed);
  }

  void _changed() => setState(() {});
  @override
  void dispose() {
    model.dispose();
    super.dispose();
  }

  Future<void> _addNewAddress() async {
    if (!model.editable) return;
    await showModalBottomSheet<ShippingAddress>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => ListenableBuilder(
        listenable: model,
        builder: (_, child) => model.invalid
            ? const SafeArea(child: Text('登录状态已改变，请关闭后重新结算'))
            : AddressEditorSheet(onSave: model.add),
      ),
    );
  }

  Future<void> _manageAddresses() async {
    if (!model.editable) return;
    if (widget.onManageAddresses != null) {
      await widget.onManageAddresses!();
    } else {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => AddressBookScreen(
            repository: widget.repository,
            session: widget.session,
            onLogin: () {},
          ),
        ),
      );
    }
    if (mounted) {
      await model.refreshAddresses();
    }
  }

  Future<void> _submitCheckout() async {
    final results = await model.submit();
    if (mounted &&
        !model.invalid &&
        results != null &&
        ModalRoute.of(context)?.isCurrent == true) {
      widget.onOrderCreated(results);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('确认订单'),
        actions: [
          if (model.uncertain && widget.onReviewOrders != null)
            TextButton(
              onPressed: model.submitting ? null : widget.onReviewOrders,
              child: const Text('我的订单'),
            ),
        ],
      ),
      body: model.loading
          ? ShimmerSweep(
              child: ListView(
                physics: const NeverScrollableScrollPhysics(),
                padding: const EdgeInsets.all(20),
                children: const [
                  DetailSectionSkeleton(lineCount: 2, radius: 16),
                  SizedBox(height: 20),
                  DetailSectionSkeleton(
                    lineCount: 3,
                    showDivider: true,
                    radius: 16,
                  ),
                ],
              ),
            )
          : model.error != null && model.quotes.isEmpty
          ? StatePanel(
              message: model.error!,
              action: model.invalid ? null : model.load,
            )
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('收货地址', style: theme.textTheme.titleMedium),
                    ),
                    TextButton(
                      onPressed: model.editable ? _manageAddresses : null,
                      child: const Text('管理地址'),
                    ),
                    TextButton.icon(
                      onPressed: model.editable ? _addNewAddress : null,
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('新增地址'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (model.addresses.isEmpty)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.location_on_outlined),
                      title: const Text('添加收货地址'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: model.editable ? _addNewAddress : null,
                    ),
                  )
                else
                  for (final addr in model.addresses)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Card(
                        shape: AppTheme.cardShapeOf(scheme, radius: 16),
                        child: ListTile(
                          leading: Icon(
                            model.selectedAddressId == addr.id
                                ? Icons.radio_button_checked
                                : Icons.radio_button_off,
                            color: model.selectedAddressId == addr.id
                                ? scheme.primary
                                : null,
                          ),
                          title: Text(
                            '${addr.receiverName} · ${addr.receiverPhone}',
                          ),
                          subtitle: Text(addr.fullAddress),
                          onTap: !model.editable
                              ? null
                              : () => model.selectAddress(addr.id),
                        ),
                      ),
                    ),
                const SizedBox(height: 20),
                Text('结算明细', style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                for (final group in model.merchantGroups)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _buildMerchantQuoteCard(theme, scheme, group),
                  ),
                if (model.error != null) ...[
                  const SizedBox(height: 10),
                  Text(model.error!, style: TextStyle(color: scheme.error)),
                ],
              ],
            ),
      bottomNavigationBar: model.quotes.isEmpty
          ? null
          : _buildStickyBottomBar(theme, scheme),
    );
  }

  Widget _buildMerchantQuoteCard(
    ThemeData theme,
    ColorScheme scheme,
    CheckoutMerchantGroup group,
  ) {
    final q = group.quote;
    final subtotalText = formatDualCurrency(
      amount: q.goodsAmount,
      points: q.goodsPoints,
      cashPayable: q.cashPayable,
      pointsPayable: q.pointsPayable,
    );
    final shippingText = formatShippingFee(
      amount: q.shippingAmount,
      points: q.shippingPoints,
      cashPayable: q.cashPayable,
      pointsPayable: q.pointsPayable,
    );
    final totalText = formatDualCurrency(
      amount: q.totalAmount,
      points: q.totalPoints,
      cashPayable: q.cashPayable,
      pointsPayable: q.pointsPayable,
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: AppTheme.cardShadowOf(scheme),
      ),
      child: Card(
        shape: AppTheme.cardShapeOf(scheme, radius: 16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.storefront_outlined,
                    size: 18,
                    color: scheme.primary,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      group.merchantName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              if (group.lines.isNotEmpty) ...[
                const SizedBox(height: 12),
                for (var i = 0; i < group.lines.length; i++) ...[
                  if (i > 0) const SizedBox(height: 12),
                  _buildLineRow(theme, scheme, group.lines[i], q),
                ],
              ],
              if (group.freeShippingNotice != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.local_shipping_outlined,
                        size: 16,
                        color: scheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          group.freeShippingNotice!,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: scheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              _buildFeeRow(theme, scheme, '商品小计', subtotalText),
              if (q.cashPayable && isPositiveMoney(q.discountAmount)) ...[
                const SizedBox(height: 6),
                _buildFeeRow(
                  theme,
                  scheme,
                  '满减优惠',
                  '-¥${q.discountAmount}',
                  valueColor: scheme.primary,
                ),
              ],
              const SizedBox(height: 6),
              _buildFeeRow(theme, scheme, '运费', shippingText),
              const Divider(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('应付合计', style: theme.textTheme.titleSmall),
                  Text(
                    totalText,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: scheme.primary,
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
  }

  Widget _buildLineRow(
    ThemeData theme,
    ColorScheme scheme,
    CheckoutDisplayLine line,
    OrderQuote quote,
  ) {
    final hasUnitPrice =
        line.unitPriceAmount != null || line.unitPricePoints != null;
    final unitPriceText = hasUnitPrice
        ? formatDualCurrency(
            amount: line.unitPriceAmount,
            points: line.unitPricePoints ?? 0,
            cashPayable: quote.cashPayable && line.unitPriceAmount != null,
            pointsPayable: quote.pointsPayable && line.unitPricePoints != null,
          )
        : null;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: SizedBox.square(
            dimension: 64,
            child: line.coverImageUrl.isNotEmpty && widget.images != null
                ? MediaImage(source: line.coverImageUrl, cache: widget.images!)
                : ColoredBox(
                    color: scheme.surfaceContainerHighest,
                    child: Icon(
                      Icons.inventory_2_outlined,
                      size: 24,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 64),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        line.productTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    if (unitPriceText != null) ...[
                      const SizedBox(width: 8),
                      Text(
                        unitPriceText,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        line.skuName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '×${line.quantity}',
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
      ],
    );
  }

  Widget _buildFeeRow(
    ThemeData theme,
    ColorScheme scheme,
    String label,
    String value, {
    Color? valueColor,
  }) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
        Text(
          value,
          style: theme.textTheme.bodySmall?.copyWith(
            color: valueColor ?? scheme.onSurface,
            fontWeight: valueColor != null ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
      ],
    );
  }

  Widget _buildStickyBottomBar(ThemeData theme, ColorScheme scheme) {
    final grandTotal = model.combinedGrandTotal;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: AppTheme.cardColorOf(scheme),
        boxShadow: AppTheme.cardShadowOf(scheme),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '合并应付',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      grandTotal.formatted,
                      key: const ValueKey('checkout-grand-total'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              FilledButton(
                onPressed: model.submitting || model.completed
                    ? null
                    : _submitCheckout,
                child: model.submitting
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(model.uncertain ? '按原信息重试' : '提交订单'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
