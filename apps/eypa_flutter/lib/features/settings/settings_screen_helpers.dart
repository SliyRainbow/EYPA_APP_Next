import 'package:flutter/material.dart';
import '../../core/auth/session.dart';
import '../../core/utils/error_formatter.dart';
import '../../design_system/app_theme.dart';

/// Shared rounded section card used across settings screens.
class SettingsSectionCard extends StatelessWidget {
  const SettingsSectionCard({
    super.key,
    required this.child,
    this.radius = 20,
    this.clipBehavior,
  });

  final Widget child;
  final double radius;
  final Clip? clipBehavior;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: AppTheme.cardShadowOf(scheme),
      ),
      child: Card(
        clipBehavior: clipBehavior,
        shape: AppTheme.cardShapeOf(scheme, radius: radius),
        child: child,
      ),
    );
  }
}

/// Runs an optimistic setting update guarded by [session.generation] and
/// [BuildContext.mounted], rolling back to [previous] and showing a SnackBar
/// if [persist] fails.
Future<void> runOptimisticSettingUpdate<T>({
  required BuildContext context,
  required Session session,
  required void Function(VoidCallback fn) updateState,
  required T previous,
  required T next,
  required void Function(T value) assignValue,
  required void Function(bool saving) assignSaving,
  required Future<T> Function() persist,
  required String errorFallback,
}) async {
  final owner = session.generation;
  updateState(() {
    assignValue(next);
    assignSaving(true);
  });
  try {
    final saved = await persist();
    if (!context.mounted || owner != session.generation) return;
    updateState(() => assignValue(saved));
  } catch (exception) {
    if (!context.mounted || owner != session.generation) return;
    updateState(() => assignValue(previous));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(formatUserError(exception, fallback: errorFallback)),
      ),
    );
  } finally {
    if (context.mounted && owner == session.generation) {
      updateState(() => assignSaving(false));
    }
  }
}

/// Runs a per-item async mutation guarded by [session.generation] and
/// [BuildContext.mounted], tracking busy item IDs and showing SnackBar feedback.
Future<void> runSessionGuardedItemAction<T>({
  required BuildContext context,
  required Session session,
  required void Function(VoidCallback fn) updateState,
  required T itemId,
  required Set<T> Function() readBusyIds,
  required void Function(Set<T> next) assignBusyIds,
  required Future<void> Function() action,
  required VoidCallback onSuccessState,
  required String successMessage,
  required String errorFallback,
}) async {
  if (readBusyIds().contains(itemId)) return;
  final owner = session.generation;
  updateState(() => assignBusyIds({...readBusyIds(), itemId}));
  try {
    await action();
    if (!context.mounted || owner != session.generation) return;
    updateState(onSuccessState);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(successMessage)));
  } catch (exception) {
    if (!context.mounted || owner != session.generation) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(formatUserError(exception, fallback: errorFallback)),
      ),
    );
  } finally {
    if (context.mounted && owner == session.generation) {
      updateState(() => assignBusyIds({...readBusyIds()}..remove(itemId)));
    }
  }
}
