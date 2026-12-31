import '../models/community_post.dart';
import '../models/page_slice.dart';
import '../models/user_center.dart';

abstract interface class CommunityRepository {
  Future<List<ForumBoard>> boards();
  Future<List<ForumHighlight>> highlights();
  Future<List<ForumSubject>> subjects({String query = ''});
  Future<ForumBoardFollowState> setBoardFollowing(String slug, bool follow);
  Future<PageSlice<CommunityPost>> page(
    int page, {
    CommunityFeed feed = CommunityFeed.latest,
    CommunitySort? sort,
    String? boardSlug,
    int? subjectId,
  });
  Future<PageSlice<CommunityPost>> searchTopics(int page, String query);
  Future<PageSlice<CommunityPost>> userTopics(int userId, int page);
  Future<PageSlice<CommunityPost>> favoriteTopics(int page);
  Future<CommunityPost> detail(int id);
  Future<List<ForumHighlightReply>> highlightedReplies(int topicId);
  Future<List<CommunityPost>> relatedTopics(int topicId);
  Future<CommunityScore> vote(int id, {required bool positive});
  Future<CommunityFavoriteState> setTopicFavorite(int id, bool active);
  Future<String> uploadTopicImage(UploadableImage image);
  Future<CommunityPost> createTopic(CreateForumTopic draft);
  Future<CommunityPost> updateTopic(int id, UpdateForumTopic patch);
  Future<void> deleteTopic(int id);
  Future<ForumPoll> votePoll(int topicId, List<int> optionIds);
  Future<void> acceptReply(int topicId, int replyId);
}
