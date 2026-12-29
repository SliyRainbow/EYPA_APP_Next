import 'package:flutter/material.dart';
import '../../core/auth/session.dart';
import '../../core/media/media_image_cache.dart';
import '../../core/utils/error_formatter.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/media_image.dart';
import '../../design_system/components/state_panel.dart';
import '../../domain/models/commerce.dart';
import '../../domain/repositories/commerce_repository.dart';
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
    this.demo = false,
  });

  final CommerceRepository repository;
  final Session session;
  final MediaImageCache images;
  final VoidCallback onLogin;
  final Future<void> Function(List<int>) onCheckoutCart;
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

  Future<void> _change(CartItem item, [int? quantity]) async {
    final message = await model.change(item, quantity: quantity);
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
          ? const Center(child: CircularProgressIndicator())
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
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Card(
                      shape: AppTheme.cardShapeOf(scheme, radius: 16),
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: [
                            Checkbox(
                              value: checked,
                              onChanged: !item.available
                                  ? null
                                  : (v) => model.select(item, v == true),
                            ),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: SizedBox.square(
                                dimension: 64,
                                child: item.coverUrl.isEmpty
                                    ? ColoredBox(
                                        color: scheme.surfaceContainerHighest,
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
                                crossAxisAlignment: CrossAxisAlignment.start,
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
                                            color: scheme.onSurfaceVariant,
                                          ),
                                    ),
                                  const SizedBox(height: 4),
                                  Text(
                                    !item.available
                                        ? (item.unavailableReason.isNotEmpty
                                              ? item.unavailableReason
                                              : '暂不可购买')
                                        : [
                                            if (item.priceAmount != null)
                                              '¥${item.priceAmount}',
                                            if (item.pricePoints != null)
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
                            if (item.available)
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    onPressed: model.busy || item.quantity <= 1
                                        ? null
                                        : () =>
                                              _change(item, item.quantity - 1),
                                    icon: const Icon(Icons.remove, size: 16),
                                  ),
                                  Text('${item.quantity}'),
                                  IconButton(
                                    visualDensity: VisualDensity.compact,
                                    onPressed:
                                        model.busy ||
                                            item.quantity >= item.maxQuantity
                                        ? null
                                        : () =>
                                              _change(item, item.quantity + 1),
                                    icon: const Icon(Icons.add, size: 16),
                                  ),
                                ],
                              ),
                            IconButton(
                              tooltip: '删除',
                              onPressed: model.busy
                                  ? null
                                  : () => _change(item),
                              icon: const Icon(Icons.delete_outline, size: 20),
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
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton(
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
  });

  final CommerceRepository repository;
  final Session session;
  final List<({int skuId, int quantity})>? items;
  final List<int>? cartItemIds;
  final ValueChanged<List<CheckoutReceipt>> onOrderCreated;
  final VoidCallback? onReviewOrders;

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
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => ListenableBuilder(
        listenable: model,
        builder: (_, child) => model.invalid
            ? const SafeArea(child: Text('登录状态已改变，请关闭后重新结算'))
            : _AddressEditorSheet(model: model),
      ),
    );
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
          ? const Center(child: CircularProgressIndicator())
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

class _AddressEditorSheet extends StatefulWidget {
  const _AddressEditorSheet({required this.model});
  final CheckoutViewModel model;

  @override
  State<_AddressEditorSheet> createState() => _AddressEditorSheetState();
}

class _AddressEditorSheetState extends State<_AddressEditorSheet> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _province = TextEditingController();
  final _city = TextEditingController();
  final _district = TextEditingController();
  final _detail = TextEditingController();
  bool _makeDefault = true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _province.dispose();
    _city.dispose();
    _district.dispose();
    _detail.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_name.text.trim().isEmpty ||
        _phone.text.trim().isEmpty ||
        _province.text.trim().isEmpty ||
        _city.text.trim().isEmpty ||
        _detail.text.trim().isEmpty) {
      setState(() => _error = '请填写完整的收件人、联系电话、省市与详细地址');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final created = await widget.model.add(
        ShippingAddressDraft(
          receiverName: _name.text,
          receiverPhone: _phone.text,
          province: _province.text,
          city: _city.text,
          district: _district.text,
          detail: _detail.text,
          makeDefault: _makeDefault,
        ),
      );
      if (mounted && created != null) Navigator.pop(context);
    } catch (exception) {
      if (mounted) {
        setState(() {
          _error = formatUserError(exception, fallback: '保存收货地址失败，请稍后重试');
          _saving = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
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
            Text('新增收货地址', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: '收货人姓名'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: '手机号码'),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _province,
                    decoration: const InputDecoration(labelText: '省份/直辖市'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _city,
                    decoration: const InputDecoration(labelText: '城市'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _district,
                    decoration: const InputDecoration(labelText: '区/县'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _detail,
              minLines: 2,
              maxLines: 3,
              decoration: const InputDecoration(labelText: '详细街道门牌地址'),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('设为默认收货地址'),
              value: _makeDefault,
              onChanged: (v) => setState(() => _makeDefault = v),
            ),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const SizedBox(height: 10),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: const Text('保存地址'),
            ),
          ],
        ),
      ),
    );
  }
}
