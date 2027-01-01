import 'package:flutter/material.dart';
import '../../domain/models/commerce.dart';

/// Maps an [AfterSaleStatus] to the display badge color for the given
/// [ColorScheme].
Color afterSaleStatusColor(AfterSaleStatus status, ColorScheme scheme) =>
    switch (status) {
      AfterSaleStatus.rejected => scheme.error,
      AfterSaleStatus.escalated => scheme.tertiary,
      AfterSaleStatus.refunded => Colors.green.shade700,
      AfterSaleStatus.withdrawn ||
      AfterSaleStatus.closed => scheme.onSurfaceVariant,
      AfterSaleStatus.requested ||
      AfterSaleStatus.awaitingReturn ||
      AfterSaleStatus.returnShipped ||
      AfterSaleStatus.refunding ||
      AfterSaleStatus.unknown => scheme.primary,
    };
