import 'message_content.dart';
import 'resource.dart';

enum CommentSort { recent, popular }

class UserProfileComment {
  const UserProfileComment({
    required this.id,
    required this.content,
    required this.createdAt,
    required this.articleId,
    required this.articleTitle,
    this.articleKind = ResourceKind.article,
    this.articleCover = '',
    this.articleSummary = '',
    this.articleAuthorName = '',
    this.likeCount = 0,
    this.replyToUser = '',
    this.replyExcerpt = '',
  });

  final int id;
  final String content;
  final String createdAt;
  final int articleId;
  final String articleTitle;
  final ResourceKind articleKind;
  final String articleCover;
  final String articleSummary;
  final String articleAuthorName;
  final int likeCount;
  final String replyToUser;
  final String replyExcerpt;

  Resource toResourceSummary() => Resource(
    id: articleId,
    title: articleTitle,
    cover: articleCover,
    author: articleAuthorName,
    authorId: 0,
    avatar: '',
    kind: articleKind,
    excerpt: articleSummary,
  );
}

class Comment {
  Comment(
    this.id,
    this.author,
    this.avatar,
    this.text,
    this.date, {
    this.authorId = 0,
    this.authorLevel,
    this.authorGuest = false,
    this.parentId = 0,
    this.rawText = '',
    this.likes = 0,
    this.isLiked = false,
    this.isSticky = false,
    this.isHighlighted = false,
    this.isAccepted = false,
    this.pending = false,
    this.floorNo,
    this.replyTo = '',
    this.editedAt = '',
    this.remainingReplies = 0,
    Iterable<MessagePart> parts = const [],
    Iterable<String> images = const [],
    Iterable<Comment> children = const [],
  }) : parts = List.unmodifiable(parts),
       images = List.unmodifiable(images),
       children = List.unmodifiable(children);

  final int id, authorId, parentId, likes, remainingReplies;
  final int? floorNo, authorLevel;
  final String author, avatar, text, date, rawText, replyTo, editedAt;
  final bool isLiked, isSticky, isHighlighted, isAccepted, pending, authorGuest;
  final List<MessagePart> parts;
  final List<String> images;
  final List<Comment> children;
}

/// A user explicitly picked from the `@mention` picker for a comment draft.
class CommentMention {
  const CommentMention({required this.id, required this.name});

  final int id;
  final String name;
}

/// A matched `@name` span inside a comment text corresponding to a [CommentMention].
class CommentMentionClaim {
  const CommentMentionClaim({
    required this.start,
    required this.end,
    required this.id,
    required this.name,
  });

  final int start;
  final int end;
  final int id;
  final String name;
}

/// Claims each [CommentMention] against the first unclaimed `@name` occurrence
/// in [text], sorted by start offset. Mentions whose `@name` was removed from
/// [text] are dropped.
List<CommentMentionClaim> claimCommentMentions(
  String text,
  Iterable<CommentMention> mentions,
) {
  if (text.isEmpty) return const [];
  final claims = <CommentMentionClaim>[];
  for (final mention in mentions) {
    final name = mention.name.trim();
    if (mention.id <= 0 || name.isEmpty) continue;
    final token = '@$name';
    var from = 0;
    while (true) {
      final start = text.indexOf(token, from);
      if (start < 0) break;
      final end = start + token.length;
      final overlaps = claims.any(
        (claim) => start < claim.end && claim.start < end,
      );
      if (!overlaps) {
        claims.add(
          CommentMentionClaim(
            start: start,
            end: end,
            id: mention.id,
            name: name,
          ),
        );
        break;
      }
      from = start + 1;
    }
  }
  claims.sort((left, right) => left.start.compareTo(right.start));
  return List.unmodifiable(claims);
}

/// Resolves deduplicated positive user IDs whose `@name` still appears in
/// [text], capped at [maxCount] (matching backend `@Size(max = 10)`).
List<int> resolveMentionUserIds(
  String text,
  Iterable<CommentMention> mentions, {
  int maxCount = 10,
}) {
  final claims = claimCommentMentions(text, mentions);
  if (claims.isEmpty || maxCount <= 0) return const [];
  final seen = <int>{};
  final ids = <int>[];
  for (final claim in claims) {
    if (seen.add(claim.id)) {
      ids.add(claim.id);
      if (ids.length >= maxCount) break;
    }
  }
  return List.unmodifiable(ids);
}
