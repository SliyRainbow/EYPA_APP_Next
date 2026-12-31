import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/auth/session.dart';
import '../../core/utils/error_formatter.dart';
import '../../domain/models/commerce.dart';
import '../../domain/repositories/commerce_repository.dart';

typedef StorefrontContactSellerCallback =
    void Function(int userId, String name, String avatar);

typedef OrderContactShopCallback =
    FutureOr<void> Function(ShopContactTarget target);

/// Shared offer badge pill for shipping and spend-discount highlights.
class StorefrontOfferPill extends StatelessWidget {
  const StorefrontOfferPill({
    super.key,
    required this.text,
    this.icon,
    this.highlight = false,
    this.padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    this.borderRadius = 7,
    this.iconSize = 13,
    this.iconSpacing = 4,
  });

  final String text;
  final IconData? icon;
  final bool highlight;
  final EdgeInsetsGeometry padding;
  final double borderRadius;
  final double iconSize;
  final double iconSpacing;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final foreground = highlight
        ? scheme.onPrimaryContainer
        : scheme.onSurfaceVariant;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: highlight
            ? scheme.primaryContainer.withValues(alpha: 0.72)
            : scheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: iconSize, color: foreground),
            SizedBox(width: iconSpacing),
          ],
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: foreground,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shared seller-contact flow with demo guard, login redirect, target lookup,
/// fallback label resolution, and error snackbar reporting.
Future<void> contactStorefrontSeller({
  required BuildContext context,
  required bool contacting,
  required bool demo,
  required bool isLoggedIn,
  required Future<ShopContactTarget?> Function() loadContact,
  StorefrontContactSellerCallback? onContactSeller,
  VoidCallback? onLogin,
  String Function(ShopContactTarget target)? resolveLabel,
}) async {
  if (onContactSeller == null || contacting) return;
  if (demo) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('离线演示不执行账号操作')));
    return;
  }
  if (!isLoggedIn) {
    onLogin?.call();
    return;
  }
  try {
    final target = await loadContact();
    if (!context.mounted || target == null) return;
    final label = resolveLabel != null
        ? resolveLabel(target)
        : target.displayName;
    onContactSeller(target.userId, label, target.avatarUrl);
  } catch (exception) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(formatUserError(exception, fallback: '联系客服失败，请稍后重试')),
      ),
    );
  }
}

/// Shared order and after-sale shop-contact flow with demo guard, login check,
/// session-generation staleness checks, self-shop rejection, busy-state
/// management, and error snackbar reporting.
Future<void> contactOrderShop({
  required BuildContext context,
  required CommerceRepository repository,
  required Session session,
  required int merchantId,
  int? orderId,
  required bool demo,
  required bool contacting,
  required ValueChanged<bool> onContactingChanged,
  OrderContactShopCallback? onContactShop,
}) async {
  if (onContactShop == null || contacting || merchantId <= 0) return;
  void showSnack(String message) {
    if (!context.mounted || message.isEmpty) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  if (demo) {
    showSnack('离线演示不执行账号操作');
    return;
  }
  if (!session.isLoggedIn) {
    showSnack('请先登录');
    return;
  }
  final generation = session.generation;
  onContactingChanged(true);
  try {
    final target = await repository.shopContact(merchantId, orderId: orderId);
    if (!context.mounted || generation != session.generation) return;
    if (target == null) {
      showSnack('暂无法联系该店铺');
      return;
    }
    if (session.profile?.id == target.userId) {
      showSnack('不能联系自己的店铺');
      return;
    }
    await onContactShop(target);
  } catch (exception) {
    if (!context.mounted || generation != session.generation) return;
    showSnack(formatUserError(exception, fallback: '联系店铺失败，请稍后重试'));
  } finally {
    if (context.mounted) onContactingChanged(false);
  }
}
