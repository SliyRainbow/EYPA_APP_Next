import 'dart:async';
import 'package:flutter/widgets.dart';
import '../../core/auth/session.dart';
import '../../domain/models/commerce.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/repositories/commerce_repository.dart';
import '../../domain/repositories/profile_repository.dart';
import '../../platform/oauth/oauth_launcher.dart';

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

/// Best-effort profile refresh after payment or wallet settlement.
Future<UserProfile?> refreshSessionProfile({
  required ProfileRepository? profiles,
  required Session session,
  required bool Function() isValid,
  ValueChanged<UserProfile>? onSynced,
}) async {
  if (profiles == null) return null;
  try {
    final refreshed = await profiles.getMyProfile();
    if (!isValid()) return null;
    session.syncProfile(refreshed);
    onSynced?.call(refreshed);
    return refreshed;
  } catch (_) {
    /* Profile balance refresh is best-effort. */
    return null;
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
