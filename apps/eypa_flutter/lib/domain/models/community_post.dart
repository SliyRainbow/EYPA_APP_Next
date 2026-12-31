import 'comment.dart';

enum CommunityFeed { latest, popular, featured, question, poll }

enum CommunitySort {
  latestReply('最新回复'),
  newest('最新发布'),
  hot('热度优先'),
  score('评分优先');

  const CommunitySort(this.label);
  final String label;
}

class ForumHighlight {
  const ForumHighlight({
    required this.topicId,
    required this.title,
    this.coverImage = '',
    this.boardName = '',
    this.recommendation = '',
  });

  final int topicId;
  final String title;
  final String coverImage;
  final String boardName;
  final String recommendation;
}

class ForumSubject {
  const ForumSubject({
    required this.id,
    required this.name,
    this.postCount = 0,
    this.pinned = false,
  });

  final int id;
  final String name;
  final int postCount;
  final bool pinned;
}

class ForumHighlightReply {
  const ForumHighlightReply({
    required this.id,
    required this.author,
    required this.text,
    this.avatar = '',
    this.authorId = 0,
    this.authorLevel,
    this.floorNo,
    this.likes = 0,
  });

  final int id;
  final int authorId;
  final int? authorLevel;
  final int? floorNo;
  final int likes;
  final String author;
  final String avatar;
  final String text;
}

enum CommunityVote { none, up, down }

enum ForumPollKind {
  single('单选'),
  multiple('多选'),
  pk('PK 对决');

  const ForumPollKind(this.label);
  final String label;
}

class ForumPollOption {
  const ForumPollOption({
    required this.id,
    required this.label,
    this.voteCount = 0,
  });

  final int id;
  final String label;
  final int voteCount;
}

class ForumPoll {
  ForumPoll({
    required this.id,
    required this.kind,
    this.endAt = '',
    this.ended = false,
    this.voterCount = 0,
    Iterable<ForumPollOption> options = const [],
    Iterable<int> votedOptionIds = const [],
  }) : options = List.unmodifiable(options),
       votedOptionIds = List.unmodifiable(votedOptionIds);

  final int id;
  final ForumPollKind kind;
  final String endAt;
  final bool ended;
  final int voterCount;
  final List<ForumPollOption> options;
  final List<int> votedOptionIds;

  bool get hasVoted => votedOptionIds.isNotEmpty;
  int get totalOptionVotes =>
      options.fold<int>(0, (sum, item) => sum + item.voteCount);
}

class ForumPollDraft {
  ForumPollDraft({
    required this.kind,
    required Iterable<String> options,
    this.durationDays,
  }) : options = List.unmodifiable(options);

  final ForumPollKind kind;
  final List<String> options;
  final int? durationDays;
}

class ForumBoardFollowState {
  const ForumBoardFollowState({required this.followed, required this.count});
  final bool followed;
  final int count;
}

class CommunityScore {
  const CommunityScore(this.score, this.vote);
  final int score;
  final CommunityVote vote;
}

class CommunityFavoriteState {
  const CommunityFavoriteState(this.isFavorited, this.count);
  final bool isFavorited;
  final int count;
}

class ForumBoard {
  const ForumBoard({
    required this.id,
    required this.slug,
    required this.name,
    this.description = '',
    this.categoryName = '',
    this.icon = '',
    this.topicCount = 0,
    this.replyCount = 0,
    this.followCount = 0,
    this.followed = false,
    this.canPost = true,
  });

  final int id;
  final String slug;
  final String name;
  final String description;
  final String categoryName;
  final String icon;
  final int topicCount;
  final int replyCount;
  final int followCount;
  final bool followed;
  final bool canPost;

  ForumBoard copyWith({bool? followed, int? followCount}) => ForumBoard(
    id: id,
    slug: slug,
    name: name,
    description: description,
    categoryName: categoryName,
    icon: icon,
    topicCount: topicCount,
    replyCount: replyCount,
    followCount: followCount ?? this.followCount,
    followed: followed ?? this.followed,
    canPost: canPost,
  );
}

class CreateForumTopic {
  CreateForumTopic({
    required this.boardSlug,
    required this.title,
    required this.content,
    this.isQuestion = false,
    this.subject,
    this.poll,
    Iterable<String> tags = const [],
    Iterable<String> images = const [],
    Iterable<CommentMention> mentions = const [],
  }) : tags = List.unmodifiable(tags),
       images = List.unmodifiable(images),
       mentions = List.unmodifiable(mentions);

  final String boardSlug;
  final String title;
  final String content;
  final bool isQuestion;
  final String? subject;
  final ForumPollDraft? poll;
  final List<String> tags;
  final List<String> images;
  final List<CommentMention> mentions;
}

class UpdateForumTopic {
  UpdateForumTopic({
    this.title,
    this.content,
    this.subject,
    Iterable<String>? tags,
    Iterable<String>? images,
    Iterable<CommentMention>? mentions,
    this.version,
  }) : tags = tags == null ? null : List.unmodifiable(tags),
       images = images == null ? null : List.unmodifiable(images),
       mentions = mentions == null ? null : List.unmodifiable(mentions);

  final String? title;
  final String? content;
  final String? subject;
  final List<String>? tags;
  final List<String>? images;
  final List<CommentMention>? mentions;
  final int? version;
}

class CommunityPost {
  const CommunityPost({
    required this.id,
    required this.title,
    required this.author,
    required this.avatar,
    required this.body,
    required this.plate,
    required this.date,
    this.lastActive = '',
    this._editableText = '',
    this._resolveEditableText,
    this._editableImages = const [],
    this._resolveEditableImages,
    this._editableMentions = const [],
    this._resolveEditableMentions,
    this.boardSlug = '',
    this.topicSubject = '',
    this.type = 'DISCUSSION',
    this.solved = false,
    this.acceptedReplyId,
    this.version,
    this.poll,
    this.authorId = 0,
    this.authorLevel,
    this.replies = 0,
    this.cover = '',
    this.views = 0,
    this.favorites = 0,
    this.isFavorited = false,
    this.canReply = true,
    this.score = 0,
    this.vote = CommunityVote.none,
    this.isSticky = false,
    this.isFeatured = false,
    this.tags = const [],
  });

  final int id, authorId, replies, views, score, favorites;
  final int? authorLevel, acceptedReplyId, version;
  final String title, author, avatar, body, _editableText;
  final String Function()? _resolveEditableText;
  final List<String> _editableImages;
  final List<String> Function()? _resolveEditableImages;
  final List<CommentMention> _editableMentions;
  final List<CommentMention> Function()? _resolveEditableMentions;
  final String plate, boardSlug, topicSubject, type, date, lastActive, cover;
  final ForumPoll? poll;
  final bool canReply, isSticky, isFeatured, solved, isFavorited;
  final CommunityVote vote;
  final List<String> tags;

  String get editableText => _resolveEditableText?.call() ?? _editableText;
  List<String> get editableImages =>
      _resolveEditableImages?.call() ?? _editableImages;
  List<CommentMention> get editableMentions =>
      _resolveEditableMentions?.call() ?? _editableMentions;
  bool get isQuestion => type.toUpperCase() == 'QUESTION';

  CommunityPost copyWith({
    CommunityFavoriteState? favorite,
    CommunityScore? scoreState,
    ForumPoll? poll,
    bool? solved,
    int? acceptedReplyId,
  }) => CommunityPost(
    id: id,
    title: title,
    author: author,
    avatar: avatar,
    body: body,
    editableText: _editableText,
    resolveEditableText: _resolveEditableText,
    editableImages: _editableImages,
    resolveEditableImages: _resolveEditableImages,
    editableMentions: _editableMentions,
    resolveEditableMentions: _resolveEditableMentions,
    plate: plate,
    boardSlug: boardSlug,
    topicSubject: topicSubject,
    type: type,
    solved: solved ?? this.solved,
    acceptedReplyId: acceptedReplyId ?? this.acceptedReplyId,
    version: version,
    poll: poll ?? this.poll,
    date: date,
    lastActive: lastActive,
    authorId: authorId,
    authorLevel: authorLevel,
    replies: replies,
    cover: cover,
    views: views,
    favorites: favorite?.count ?? favorites,
    isFavorited: favorite?.isFavorited ?? isFavorited,
    canReply: canReply,
    score: scoreState?.score ?? score,
    vote: scoreState?.vote ?? vote,
    isSticky: isSticky,
    isFeatured: isFeatured,
    tags: tags,
  );
}
