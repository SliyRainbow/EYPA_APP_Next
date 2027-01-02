import '../../domain/models/user_profile.dart';
import '../../domain/repositories/profile_repository.dart';

Future<List<UserProfile>> searchMentionCandidates(
  ProfileRepository? profiles,
  String query, {
  required bool Function() isCancelled,
  int limit = 8,
}) async {
  final trimmed = query.trim();
  if (isCancelled() || profiles == null || trimmed.isEmpty || limit <= 0) {
    return const [];
  }
  final slice = await profiles.searchUsers(1, trimmed);
  if (isCancelled()) return const [];
  return List.unmodifiable(slice.items.take(limit));
}
