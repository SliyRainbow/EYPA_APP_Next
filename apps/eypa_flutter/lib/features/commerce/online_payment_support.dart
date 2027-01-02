import 'dart:async';
import 'package:flutter/widgets.dart';
import '../../domain/models/commerce.dart';
import '../../domain/repositories/commerce_repository.dart';
import '../../platform/oauth/oauth_launcher.dart';

export '../../core/auth/session_profile_refresh.dart'
    show refreshSessionProfile;

typedef OnlinePaymentChannelsResult = ({
  List<OnlinePaymentChannel> channels,
  OnlinePaymentChannel? selectedChannel,
});

/// Composable lifecycle and deep-link return observer for online payment flows.
class OnlinePaymentReturnObserver with WidgetsBindingObserver {
  OnlinePaymentReturnObserver({
    OAuthLauncher? oauth,
    required this.onResume,
    required this.onCallback,
    WidgetsBinding? binding,
  }) : _binding = binding ?? WidgetsBinding.instance {
    _binding.addObserver(this);
    _paymentCallbackSub = oauth?.paymentCallbacks.listen(_handleCallback);
  }

  final WidgetsBinding _binding;
  final VoidCallback onResume;
  final ValueChanged<Uri> onCallback;
  StreamSubscription<Uri>? _paymentCallbackSub;
  bool _disposed = false;

  void _handleCallback(Uri uri) {
    if (_disposed) return;
    onCallback(uri);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed || state != AppLifecycleState.resumed) return;
    onResume();
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _binding.removeObserver(this);
    unawaited(_paymentCallbackSub?.cancel());
    _paymentCallbackSub = null;
  }
}

/// Loads available online payment channels and resolves the active selection.
Future<OnlinePaymentChannelsResult> loadOnlinePaymentChannels(
  CommerceRepository repository, {
  OnlinePaymentChannel? currentSelection,
}) async {
  final channels = await repository.paymentChannels();
  final OnlinePaymentChannel? selectedChannel;
  if (channels.isEmpty) {
    selectedChannel = null;
  } else if (currentSelection != null && channels.contains(currentSelection)) {
    selectedChannel = currentSelection;
  } else {
    selectedChannel = channels.first;
  }
  return (channels: channels, selectedChannel: selectedChannel);
}

/// Returns whether a payment return callback [uri] matches [expectedPayNo].
/// Callbacks that omit the `payNo` query parameter match by default so callers
/// still re-sync the active recharge.
bool matchesPaymentCallbackPayNo(Uri uri, String expectedPayNo) {
  final callbackPayNo = uri.queryParameters['payNo'];
  return callbackPayNo == null || callbackPayNo == expectedPayNo;
}
