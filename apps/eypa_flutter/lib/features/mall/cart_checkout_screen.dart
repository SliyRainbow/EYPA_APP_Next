import 'package:flutter/material.dart';
import '../../core/auth/session.dart';
import '../../core/media/media_image_cache.dart';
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
    this.onOpenProduct,
    this.demo = false,
  });

  final CommerceRepository repository;
  final Session session;
  final MediaImageCache images;
  final VoidCallback onLogin;
  final Future<void> Function(List<int>) onCheckoutCart;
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
                                await widget.onCheckoutCart(
                                  model.selectedIds.toList(growable: false),
                                );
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
    required this.onOrderCreated,
    this.onReviewOrders,
    this.onManageAddresses,
  });

  final CommerceRepository repository;
  final Session session;
  final List<({int skuId, int quantity})>? items;
  final List<int>? cartItemIds;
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
                for (final q in model.quotes)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Card(
                      shape: AppTheme.cardShapeOf(scheme, radius: 16),
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '商品小计：¥${q.goodsAmount}${q.goodsPoints > 0 ? ' / ${q.goodsPoints} 积分' : ''}',
                            ),
                            const SizedBox(height: 4),
                            Text('运费：¥${q.shippingAmount}'),
                            if (q.discountAmount != '0.00' &&
                                q.discountAmount != '0')
                              Text('满减优惠：-¥${q.discountAmount}'),
                            const Divider(height: 18),
                            Text(
                              '应付合计：¥${q.totalAmount}${q.totalPoints > 0 ? ' / ${q.totalPoints} 积分' : ''}',
                              style: theme.textTheme.titleSmall?.copyWith(
                                color: scheme.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                if (model.error != null) ...[
                  const SizedBox(height: 10),
                  Text(model.error!, style: TextStyle(color: scheme.error)),
                ],
              ],
            ),
      bottomNavigationBar: model.quotes.isEmpty
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: FilledButton(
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
              ),
            ),
    );
  }
}
