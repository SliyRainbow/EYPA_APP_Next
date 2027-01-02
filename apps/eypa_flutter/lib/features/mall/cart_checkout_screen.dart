import 'package:flutter/material.dart';

import '../../core/auth/session.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/snackbar_utils.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/confirm_dialog.dart';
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
    model = CartViewModel(widget.repository, widget.session, demo: widget.demo);
  }

  @override
  void dispose() {
    model.dispose();
    super.dispose();
  }

  Future<void> _changeQuantity(CartItem item, int quantity) async {
    final message = await model.change(item, quantity: quantity);
    if (mounted && message != null) {
      showAppSnackBar(context, message, replaceCurrent: true);
    }
  }

  Future<void> _restore(CartItem item) async {
    final message = await model.restoreItem(item);
    if (mounted && message != null) {
      showAppSnackBar(context, message, replaceCurrent: true);
    }
  }

  Future<void> _remove(CartItem item) async {
    final canRestore = item.available && item.skuId > 0 && item.quantity > 0;
    if (!canRestore) {
      final confirmed = await showConfirmDialog(
        context,
        title: '移除商品',
        content: '确定将「${item.productTitle}」从购物车中移除吗？移除后无法撤销。',
        confirmLabel: '移除',
        destructive: true,
      );
      if (!confirmed || !mounted) return;
    }

    final message = await model.change(item);
    if (!mounted) return;
    if (message != null) {
      showAppSnackBar(context, message, replaceCurrent: true);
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
    return Scaffold(
      appBar: AppBar(title: const Text('购物车')),
      body: _SelectListenableBuilder<(bool, bool, String?, List<CartItem>)>(
        listenable: model,
        selector: () =>
            (model.isLoggedIn, model.loading, model.error, model.items),
        builder: (context, slice) {
          final (isLoggedIn, loading, error, items) = slice;
          if (!isLoggedIn) {
            return StatePanel(
              message: widget.demo ? '离线演示不包含购物车' : '登录后管理购物车商品',
              icon: Icons.shopping_cart_outlined,
              actionLabel: '登录',
              action: widget.demo ? null : widget.onLogin,
            );
          }
          if (loading) {
            return ShimmerSweep(
              child: ListView.separated(
                physics: const NeverScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                itemCount: 4,
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (_, _) =>
                    const ProductCardSkeleton(showLeadingCheckbox: true),
              ),
            );
          }
          if (error != null) {
            return StatePanel(message: error, action: model.load);
          }
          if (items.isEmpty) {
            return const StatePanel(
              message: '购物车还是空的，去商城逛逛吧',
              icon: Icons.shopping_cart_outlined,
            );
          }
          return RefreshIndicator(
            onRefresh: model.load,
            child: ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: items.length,
              itemBuilder: (_, index) {
                final item = items[index];
                final canOpenProduct =
                    item.productId != null &&
                    item.productId! > 0 &&
                    widget.onOpenProduct != null;
                return Padding(
                  key: ValueKey('cart-item-${item.itemId}'),
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Card(
                    shape: AppTheme.cardShapeOf(scheme, radius: 16),
                    clipBehavior: Clip.antiAlias,
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          _SelectListenableBuilder<(bool, bool)>(
                            listenable: model,
                            selector: () => (
                              model.selectedIds.contains(item.itemId),
                              model.busy,
                            ),
                            builder: (_, state) {
                              final (checked, busy) = state;
                              return Checkbox(
                                value: checked,
                                onChanged: !item.available || busy
                                    ? null
                                    : (v) => model.select(item, v == true),
                              );
                            },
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
                                                    color:
                                                        scheme.onSurfaceVariant,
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
                          _SelectListenableBuilder<(bool, CartItemAction?)>(
                            listenable: model,
                            selector: () => (
                              model.busy,
                              model.busy && model.busyItemId == item.itemId
                                  ? model.busyAction
                                  : null,
                            ),
                            builder: (_, busyState) {
                              final (busy, itemAction) = busyState;
                              final isUpdatingQty =
                                  itemAction == CartItemAction.updateQuantity;
                              final isRemoving =
                                  itemAction == CartItemAction.remove;
                              return Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (item.available)
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          visualDensity: VisualDensity.compact,
                                          onPressed: busy || item.quantity <= 1
                                              ? null
                                              : () => _changeQuantity(
                                                  item,
                                                  item.quantity - 1,
                                                ),
                                          icon: const Icon(
                                            Icons.remove,
                                            size: 16,
                                          ),
                                        ),
                                        SizedBox(
                                          width: 24,
                                          child: Center(
                                            child: isUpdatingQty
                                                ? const SizedBox.square(
                                                    dimension: 16,
                                                    child:
                                                        CircularProgressIndicator(
                                                          strokeWidth: 2,
                                                        ),
                                                  )
                                                : Text('${item.quantity}'),
                                          ),
                                        ),
                                        IconButton(
                                          visualDensity: VisualDensity.compact,
                                          onPressed:
                                              busy ||
                                                  item.quantity >=
                                                      item.maxQuantity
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
                                    onPressed: busy
                                        ? null
                                        : () => _remove(item),
                                    icon: isRemoving
                                        ? const SizedBox.square(
                                            dimension: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : const Icon(
                                            Icons.delete_outline,
                                            size: 20,
                                          ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          );
        },
      ),
      bottomNavigationBar:
          _SelectListenableBuilder<(bool, bool, bool, bool, String, int)>(
            listenable: model,
            selector: () => (
              model.isLoggedIn &&
                  !model.loading &&
                  model.error == null &&
                  model.items.isNotEmpty,
              model.busy,
              model.availableItems.isNotEmpty,
              model.allSelected,
              model.selectedSubtotalLabel,
              model.selectedIds.length,
            ),
            builder: (_, bar) {
              final (
                visible,
                busy,
                hasAvailable,
                allSelected,
                subtotalLabel,
                selectedCount,
              ) = bar;
              if (!visible) return const SizedBox.shrink();
              return DecoratedBox(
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
                          onTap: busy || !hasAvailable
                              ? null
                              : () => model.toggleSelectAll(!allSelected),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Checkbox(
                                value: allSelected,
                                onChanged: busy || !hasAvailable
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
                                subtotalLabel,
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
                          onPressed: busy || selectedCount == 0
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
                          child: Text('去结算 ($selectedCount)'),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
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
    );
  }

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
          _SelectListenableBuilder<(bool, bool)>(
            listenable: model,
            selector: () => (
              model.uncertain && widget.onReviewOrders != null,
              model.submitting,
            ),
            builder: (_, state) {
              final (showReview, submitting) = state;
              if (!showReview) return const SizedBox.shrink();
              return TextButton(
                onPressed: submitting ? null : widget.onReviewOrders,
                child: const Text('我的订单'),
              );
            },
          ),
        ],
      ),
      body: _SelectListenableBuilder<(bool, bool, String?, bool)>(
        listenable: model,
        selector: () => (
          model.loading,
          model.error != null && model.quotes.isEmpty,
          model.quotes.isEmpty ? model.error : null,
          model.invalid,
        ),
        builder: (context, mode) {
          final (loading, emptyError, errorIfEmpty, invalid) = mode;
          if (loading) {
            return ShimmerSweep(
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
            );
          }
          if (emptyError) {
            return StatePanel(
              message: errorIfEmpty!,
              action: invalid ? null : model.load,
            );
          }
          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                sliver: SliverToBoxAdapter(
                  child:
                      _SelectListenableBuilder<
                        (List<ShippingAddress>, int?, bool)
                      >(
                        listenable: model,
                        selector: () => (
                          model.addresses,
                          model.selectedAddressId,
                          model.editable,
                        ),
                        builder: (_, addrState) {
                          final (addresses, selectedAddressId, editable) =
                              addrState;
                          return _buildAddressSection(
                            theme,
                            scheme,
                            addresses: addresses,
                            selectedAddressId: selectedAddressId,
                            editable: editable,
                          );
                        },
                      ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                sliver: SliverToBoxAdapter(
                  child: Text('结算明细', style: theme.textTheme.titleMedium),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                sliver: _SelectListenableBuilder<List<CheckoutMerchantGroup>>(
                  listenable: model,
                  selector: () => model.merchantGroups,
                  builder: (_, groups) => SliverList.builder(
                    itemCount: groups.length,
                    itemBuilder: (_, index) {
                      final group = groups[index];
                      return Padding(
                        key: ValueKey(
                          'checkout-merchant-${group.quote.merchantId}',
                        ),
                        padding: const EdgeInsets.only(bottom: 12),
                        child: _buildMerchantQuoteCard(theme, scheme, group),
                      );
                    },
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                sliver: SliverToBoxAdapter(
                  child: _SelectListenableBuilder<String?>(
                    listenable: model,
                    selector: () => model.error,
                    builder: (_, error) {
                      if (error == null) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(top: 10),
                        child: Text(
                          error,
                          style: TextStyle(color: scheme.error),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ],
          );
        },
      ),
      bottomNavigationBar:
          _SelectListenableBuilder<
            (bool, CheckoutGrandTotal, bool, bool, bool)
          >(
            listenable: model,
            selector: () => (
              model.quotes.isNotEmpty,
              model.combinedGrandTotal,
              model.submitting,
              model.completed,
              model.uncertain,
            ),
            builder: (_, bar) {
              final (hasQuotes, grandTotal, submitting, completed, uncertain) =
                  bar;
              if (!hasQuotes) return const SizedBox.shrink();
              return _buildStickyBottomBar(
                theme,
                scheme,
                grandTotal: grandTotal,
                submitting: submitting,
                completed: completed,
                uncertain: uncertain,
              );
            },
          ),
    );
  }

  Widget _buildAddressSection(
    ThemeData theme,
    ColorScheme scheme, {
    required List<ShippingAddress> addresses,
    required int? selectedAddressId,
    required bool editable,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text('收货地址', style: theme.textTheme.titleMedium)),
            TextButton(
              onPressed: editable ? _manageAddresses : null,
              child: const Text('管理地址'),
            ),
            TextButton.icon(
              onPressed: editable ? _addNewAddress : null,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('新增地址'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (addresses.isEmpty)
          Card(
            child: ListTile(
              leading: const Icon(Icons.location_on_outlined),
              title: const Text('添加收货地址'),
              trailing: const Icon(Icons.chevron_right),
              onTap: editable ? _addNewAddress : null,
            ),
          )
        else
          for (final addr in addresses)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                shape: AppTheme.cardShapeOf(scheme, radius: 16),
                child: ListTile(
                  leading: Icon(
                    selectedAddressId == addr.id
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    color: selectedAddressId == addr.id ? scheme.primary : null,
                  ),
                  title: Text('${addr.receiverName} · ${addr.receiverPhone}'),
                  subtitle: Text(addr.fullAddress),
                  onTap: !editable ? null : () => model.selectAddress(addr.id),
                ),
              ),
            ),
      ],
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

  Widget _buildStickyBottomBar(
    ThemeData theme,
    ColorScheme scheme, {
    required CheckoutGrandTotal grandTotal,
    required bool submitting,
    required bool completed,
    required bool uncertain,
  }) {
    return DecoratedBox(
      key: const ValueKey('checkout-summary-bar'),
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
                onPressed: submitting || completed ? null : _submitCheckout,
                child: submitting
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(uncertain ? '按原信息重试' : '提交订单'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SelectListenableBuilder<T> extends StatefulWidget {
  const _SelectListenableBuilder({
    required this.listenable,
    required this.selector,
    required this.builder,
  });

  final Listenable listenable;
  final T Function() selector;
  final Widget Function(BuildContext context, T value) builder;

  @override
  State<_SelectListenableBuilder<T>> createState() =>
      _SelectListenableBuilderState<T>();
}

class _SelectListenableBuilderState<T>
    extends State<_SelectListenableBuilder<T>> {
  late T _value;

  @override
  void initState() {
    super.initState();
    _value = widget.selector();
    widget.listenable.addListener(_handleChange);
  }

  @override
  void didUpdateWidget(covariant _SelectListenableBuilder<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.listenable != widget.listenable) {
      oldWidget.listenable.removeListener(_handleChange);
      widget.listenable.addListener(_handleChange);
    }
    _value = widget.selector();
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_handleChange);
    super.dispose();
  }

  void _handleChange() {
    final next = widget.selector();
    if (_value != next) {
      setState(() => _value = next);
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _value);
}
