import '../domain/models/moderation.dart';
import '../domain/models/resource.dart';

sealed class ModerationTarget {
  const ModerationTarget();
}

final class ModerationResourceTarget extends ModerationTarget {
  const ModerationResourceTarget({
    required this.resourceId,
    required this.kind,
    this.commentId,
  });

  final int resourceId;
  final ResourceKind kind;
  final int? commentId;

  @override
  bool operator ==(Object other) =>
      other is ModerationResourceTarget &&
      other.resourceId == resourceId &&
      other.kind == kind &&
      other.commentId == commentId;

  @override
  int get hashCode => Object.hash(resourceId, kind, commentId);

  @override
  String toString() =>
      'ModerationResourceTarget(resourceId: $resourceId, kind: $kind, commentId: $commentId)';
}

final class ModerationCommunityTopicTarget extends ModerationTarget {
  const ModerationCommunityTopicTarget({required this.topicId});

  final int topicId;

  @override
  bool operator ==(Object other) =>
      other is ModerationCommunityTopicTarget && other.topicId == topicId;

  @override
  int get hashCode => topicId.hashCode;

  @override
  String toString() => 'ModerationCommunityTopicTarget(topicId: $topicId)';
}

final class ModerationUserProfileTarget extends ModerationTarget {
  const ModerationUserProfileTarget({required this.userId});

  final int userId;

  @override
  bool operator ==(Object other) =>
      other is ModerationUserProfileTarget && other.userId == userId;

  @override
  int get hashCode => userId.hashCode;

  @override
  String toString() => 'ModerationUserProfileTarget(userId: $userId)';
}

final class ModerationWebFallbackTarget extends ModerationTarget {
  const ModerationWebFallbackTarget({required this.path});

  final String path;

  @override
  bool operator ==(Object other) =>
      other is ModerationWebFallbackTarget && other.path == path;

  @override
  int get hashCode => path.hashCode;

  @override
  String toString() => 'ModerationWebFallbackTarget(path: $path)';
}

/// Validates that [raw] is a single-slash internal path (e.g. `/articles/101`),
/// rejecting empty strings, protocol-relative URLs (`//...`), external URLs,
/// backslashes, and control characters.
bool isValidModerationTargetLink(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty || !trimmed.startsWith('/') || trimmed.startsWith('//')) {
    return false;
  }
  if (trimmed.contains('\\') ||
      trimmed.contains('\r') ||
      trimmed.contains('\n')) {
    return false;
  }
  final uri = Uri.tryParse(trimmed);
  if (uri == null || uri.hasScheme || uri.hasAuthority || uri.host.isNotEmpty) {
    return false;
  }
  return true;
}

/// Parses a [MyModerationReport] into a native or web-fallback target, or
/// returns `null` when the target is missing or has an invalid link.
ModerationTarget? parseModerationReportTarget(MyModerationReport report) {
  if (report.targetMissing) return null;
  return parseModerationTargetLink(
    report.targetLink,
    targetType: report.targetType,
    targetId: report.targetId,
  );
}

/// Parses an internal moderation target path into a [ModerationTarget], or
/// returns `null` if [rawLink] is not a valid single-slash internal path.
ModerationTarget? parseModerationTargetLink(
  String rawLink, {
  String? targetType,
  String? targetId,
}) {
  final trimmed = rawLink.trim();
  if (!isValidModerationTargetLink(trimmed)) {
    return null;
  }
  final uri = Uri.parse(trimmed);
  final segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList(growable: false);

  if (segments.length == 2) {
    final first = segments[0].toLowerCase();
    final id = _parsePositiveInt(segments[1]);
    if (id != null) {
      final resourceKind = switch (first) {
        'video' => ResourceKind.video,
        'music' => ResourceKind.music,
        'gallery' => ResourceKind.gallery,
        'games' => ResourceKind.game,
        'literature' || 'articles' => ResourceKind.article,
        _ => null,
      };
      if (resourceKind != null) {
        final commentId = _resolveCommentId(
          uri.fragment,
          targetType: targetType,
          targetId: targetId,
        );
        return ModerationResourceTarget(
          resourceId: id,
          kind: resourceKind,
          commentId: commentId,
        );
      }
      if (first == 'community') {
        return ModerationCommunityTopicTarget(topicId: id);
      }
      if (first == 'user' || first == 'users') {
        return ModerationUserProfileTarget(userId: id);
      }
    }
  } else if (segments.length == 3 &&
      segments[0].toLowerCase() == 'community' &&
      segments[1].toLowerCase() == 'topic') {
    final id = _parsePositiveInt(segments[2]);
    if (id != null) {
      return ModerationCommunityTopicTarget(topicId: id);
    }
  }

  return ModerationWebFallbackTarget(path: trimmed);
}

/// Resolves a validated internal path against [baseUri] for safe HTTPS
/// same-origin system-browser fallback. Strips fragments so the URI satisfies
/// `OAuthLauncher.parseValidHttpsLaunchUrl`.
Uri? resolveSafeModerationWebUri(Uri baseUri, String internalPath) {
  final trimmed = internalPath.trim();
  if (!isValidModerationTargetLink(trimmed)) return null;
  if (baseUri.scheme != 'https' ||
      baseUri.host.isEmpty ||
      baseUri.userInfo.isNotEmpty) {
    return null;
  }
  final resolved = baseUri.resolve(trimmed).removeFragment();
  if (resolved.scheme != 'https' ||
      resolved.host != baseUri.host ||
      resolved.port != baseUri.port ||
      resolved.userInfo.isNotEmpty ||
      resolved.hasFragment) {
    return null;
  }
  if (resolved.toString().length > 4096) return null;
  return resolved;
}

int? _parsePositiveInt(String? raw) {
  if (raw == null) return null;
  final value = int.tryParse(raw.trim());
  if (value == null || value <= 0) return null;
  return value;
}

int? _resolveCommentId(
  String fragment, {
  String? targetType,
  String? targetId,
}) {
  final match = RegExp(
    r'^comment-(\d+)$',
    caseSensitive: false,
  ).firstMatch(fragment.trim());
  if (match != null) {
    final fromFragment = _parsePositiveInt(match.group(1));
    if (fromFragment != null) return fromFragment;
  }
  if (targetType?.trim().toUpperCase() == 'COMMENT') {
    return _parsePositiveInt(targetId);
  }
  return null;
}
