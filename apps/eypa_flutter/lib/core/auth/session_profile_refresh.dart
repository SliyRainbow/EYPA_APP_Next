import 'package:flutter/foundation.dart';
import '../../domain/models/user_profile.dart';
import '../../domain/repositories/profile_repository.dart';
import 'session.dart';

/// Best-effort profile refresh to keep session balances and points in sync.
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
