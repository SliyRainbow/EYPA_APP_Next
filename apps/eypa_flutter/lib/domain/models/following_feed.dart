import 'community_post.dart';
import 'page_slice.dart';
import 'resource.dart';

enum FollowingFeedSource {
  all('全部'),
  content('作品'),
  forumTopic('帖子');

  const FollowingFeedSource(this.label);
  final String label;
}

sealed class FollowingFeedItem {
  const FollowingFeedItem({required this.publishedAt});

  final String publishedAt;

  String get key;
  int get authorId;
}

final class FollowingContentItem extends FollowingFeedItem {
  const FollowingContentItem({
    required this.content,
    required super.publishedAt,
    this.liked = false,
  });

  final Resource content;
  final bool liked;

  @override
  String get key => 'content:${content.id}';

  @override
  int get authorId => content.authorId;
}

final class FollowingForumTopicItem extends FollowingFeedItem {
  FollowingForumTopicItem({
    required this.topic,
    required super.publishedAt,
    this.excerpt = '',
    Iterable<String> images = const [],
    this.previewWithheld = false,
    this.viewAccess = 'PUBLIC',
    this.favorited = false,
  }) : images = List.unmodifiable(images);

  final CommunityPost topic;
  final String excerpt;
  final List<String> images;
  final bool previewWithheld;
  final String viewAccess;
  final bool favorited;

  @override
  String get key => 'topic:${topic.id}';

  @override
  int get authorId => topic.authorId;
}

class FollowingFeedPage extends PageSlice<FollowingFeedItem> {
  FollowingFeedPage(
    super.items,
    super.hasMore, {
    required this.followingAnyone,
    this.nextCursor,
  });

  final bool followingAnyone;
  final String? nextCursor;
}

class SuggestedCreator {
  const SuggestedCreator({
    required this.id,
    required this.displayName,
    this.avatarUrl = '',
    this.bio = '',
    this.level = 0,
    this.works = 0,
    this.likes = 0,
    this.following = false,
  });

  final int id;
  final String displayName;
  final String avatarUrl;
  final String bio;
  final int level;
  final int works;
  final int likes;
  final bool following;

  SuggestedCreator copyWith({bool? following}) => SuggestedCreator(
    id: id,
    displayName: displayName,
    avatarUrl: avatarUrl,
    bio: bio,
    level: level,
    works: works,
    likes: likes,
    following: following ?? this.following,
  );
}
