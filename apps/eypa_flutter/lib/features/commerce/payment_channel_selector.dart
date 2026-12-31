import 'package:flutter/material.dart';
import '../../domain/models/commerce.dart';

/// Shared online payment channel selector rendered as a wrap of choice chips.
class PaymentChannelSelector extends StatelessWidget {
  const PaymentChannelSelector({
    super.key,
    required this.channels,
    required this.selectedChannel,
    required this.onSelected,
    this.enabled = true,
  });

  final List<OnlinePaymentChannel> channels;
  final OnlinePaymentChannel? selectedChannel;
  final ValueChanged<OnlinePaymentChannel> onSelected;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final channel in channels)
          ChoiceChip(
            label: Text(channel.label),
            selected: selectedChannel == channel,
            onSelected: enabled ? (_) => onSelected(channel) : null,
          ),
      ],
    );
  }
}
