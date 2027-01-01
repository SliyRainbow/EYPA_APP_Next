import 'package:flutter/material.dart';

import '../../core/auth/session.dart';
import '../../core/utils/snackbar_utils.dart';
import '../../design_system/app_theme.dart';
import '../../design_system/components/shimmer_skeleton.dart';
import '../../design_system/components/state_panel.dart';
import '../../domain/models/commerce.dart';
import '../../domain/repositories/commerce_repository.dart';
import 'address_book_view_model.dart';
import 'address_editor_sheet.dart';

class AddressBookScreen extends StatefulWidget {
  const AddressBookScreen({
    super.key,
    required this.repository,
    required this.session,
    required this.onLogin,
    this.demo = false,
  });

  final CommerceRepository repository;
  final Session session;
  final VoidCallback onLogin;
  final bool demo;

  @override
  State<AddressBookScreen> createState() => _AddressBookScreenState();
}

class _AddressBookScreenState extends State<AddressBookScreen> {
  late final AddressBookViewModel model;

  @override
  void initState() {
    super.initState();
    model = AddressBookViewModel(
      widget.repository,
      widget.session,
      demo: widget.demo,
    )..addListener(_changed);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    model.dispose();
    super.dispose();
  }

  Future<void> _openEditor({ShippingAddress? initial}) async {
    if (model.busy) return;
    final saved = await showModalBottomSheet<ShippingAddress>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => AddressEditorSheet(
        initial: initial,
        defaultMakeDefault: model.addresses.isEmpty,
        onSave: (draft) => model.save(draft, addressId: initial?.id),
      ),
    );
    if (saved != null && mounted) {
      showAppSnackBar(
        context,
        initial == null ? '收货地址已新增' : '收货地址已更新',
        replaceCurrent: true,
      );
    }
  }

  Future<void> _markDefault(ShippingAddress address) async {
    final message = await model.markDefault(address.id);
    if (!mounted) return;
    if (message != null) {
      showAppSnackBar(context, message, replaceCurrent: true);
    } else {
      showAppSnackBar(context, '已设为默认收货地址', replaceCurrent: true);
    }
  }

  Future<void> _confirmDelete(ShippingAddress address) async {
    if (model.busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final scheme = Theme.of(dialogContext).colorScheme;
        return AlertDialog(
          title: const Text('删除收货地址'),
          content: Text(
            '确定要删除「${address.receiverName} · ${address.receiverPhone}」的收货地址吗？',
          ),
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
              child: const Text('删除'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    final message = await model.delete(address.id);
    if (!mounted) return;
    if (message != null) {
      showAppSnackBar(context, message, replaceCurrent: true);
    } else {
      showAppSnackBar(context, '收货地址已删除', replaceCurrent: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (!widget.session.isLoggedIn || widget.demo) {
      return Scaffold(
        appBar: AppBar(title: const Text('收货地址')),
        body: StatePanel(
          message: widget.demo ? '离线演示不包含收货地址管理' : '登录后管理收货地址',
          icon: Icons.location_on_outlined,
          actionLabel: '登录',
          action: widget.demo ? null : widget.onLogin,
        ),
      );
    }

    final showBottomAddButton =
        !model.loading && model.error == null && model.addresses.isNotEmpty;

    return Scaffold(
      appBar: AppBar(title: const Text('收货地址')),
      body: model.loading
          ? Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: ShimmerSweep(
                  child: ListView.separated(
                    physics: const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                    itemCount: 3,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (_, _) =>
                        const OrderCardSkeleton(bodyLines: 2),
                  ),
                ),
              ),
            )
          : model.error != null
          ? StatePanel(message: model.error!, action: model.load)
          : model.addresses.isEmpty
          ? StatePanel(
              message: '暂无收货地址',
              icon: Icons.location_on_outlined,
              actionLabel: '新增收货地址',
              action: () => _openEditor(),
            )
          : RefreshIndicator(
              onRefresh: model.load,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                    itemCount: model.addresses.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (_, index) {
                      final address = model.addresses[index];
                      return _AddressCard(
                        address: address,
                        disabled: model.busy,
                        isBusyItem:
                            model.busy && model.busyAddressId == address.id,
                        onMarkDefault: () => _markDefault(address),
                        onEdit: () => _openEditor(initial: address),
                        onDelete: () => _confirmDelete(address),
                      );
                    },
                  ),
                ),
              ),
            ),
      bottomNavigationBar: !showBottomAddButton
          ? null
          : DecoratedBox(
              decoration: BoxDecoration(
                color: AppTheme.cardColorOf(scheme),
                boxShadow: AppTheme.cardShadowOf(scheme),
              ),
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                  child: Center(
                    heightFactor: 1,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 760),
                      child: SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: FilledButton.icon(
                          onPressed: model.busy ? null : () => _openEditor(),
                          icon: const Icon(Icons.add, size: 20),
                          label: const Text('新增收货地址'),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

class _AddressCard extends StatelessWidget {
  const _AddressCard({
    required this.address,
    required this.disabled,
    required this.isBusyItem,
    required this.onMarkDefault,
    required this.onEdit,
    required this.onDelete,
  });

  final ShippingAddress address;
  final bool disabled;
  final bool isBusyItem;
  final VoidCallback onMarkDefault;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final compactStyle = TextButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      minimumSize: const Size(0, 36),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: AppTheme.cardShadowOf(scheme),
      ),
      child: Card(
        margin: EdgeInsets.zero,
        color: AppTheme.cardColorOf(scheme),
        shape: AppTheme.cardShapeOf(scheme, radius: 16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    '${address.receiverName} · ${address.receiverPhone}',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface,
                    ),
                  ),
                  if (address.defaultAddress)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '默认',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                address.fullAddress,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.45,
                ),
              ),
              Divider(
                height: 24,
                thickness: 1,
                color: scheme.secondaryContainer,
              ),
              Row(
                children: [
                  if (address.defaultAddress)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.check_circle,
                          size: 20,
                          color: scheme.primary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '默认地址',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: scheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    )
                  else
                    TextButton.icon(
                      style: compactStyle.copyWith(
                        foregroundColor: WidgetStatePropertyAll(
                          scheme.onSurfaceVariant,
                        ),
                      ),
                      onPressed: disabled ? null : onMarkDefault,
                      icon: isBusyItem
                          ? SizedBox.square(
                              dimension: 16,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: scheme.primary,
                              ),
                            )
                          : const Icon(Icons.radio_button_unchecked, size: 20),
                      label: const Text('设为默认'),
                    ),
                  const Spacer(),
                  TextButton.icon(
                    style: compactStyle.copyWith(
                      foregroundColor: WidgetStatePropertyAll(
                        scheme.onSurfaceVariant,
                      ),
                    ),
                    onPressed: disabled ? null : onEdit,
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('编辑'),
                  ),
                  const SizedBox(width: 4),
                  TextButton.icon(
                    style: compactStyle.copyWith(
                      foregroundColor: WidgetStatePropertyAll(scheme.error),
                    ),
                    onPressed: disabled ? null : onDelete,
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: const Text('删除'),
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
