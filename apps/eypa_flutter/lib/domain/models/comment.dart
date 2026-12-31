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
