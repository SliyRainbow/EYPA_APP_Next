import '../models/comment.dart';
import '../models/message_content.dart';
import '../models/page_slice.dart';
import '../models/resource.dart';
import '../models/user_center.dart';

abstract interface class CommentRepository {
  Future<PageSlice<Comment>> page(
    int id,
    int page, {
    CommentSort sort = CommentSort.recent,
    bool authorOnly = false,
  });
  Future<PageSlice<Comment>> childReplies(int postId, int parentId, int page);
  Future<Comment?> commentThread(int postId, int commentId);
  Future<PageSlice<UserProfileComment>> userComments(int userId, int page);
  Future<Comment> submit(
    int postId,
    String content, {
    int parentId = 0,
    List<String> images = const [],
    List<int> mentionUserIds = const [],
    List<CommentMention> mentions = const [],
  });
  Future<String> uploadCommentImage(UploadableImage image);
  Future<Comment> edit(int commentId, String content);
  Future<void> delete(int commentId);
  Future<LikeState> toggleLike(int commentId);
  Future<bool> toggleSticky(int commentId);
}

abstract interface class CommentCapabilities {
  bool get canEdit;
  bool get canDelete;
  bool get canPin;
  bool get canFilterByAuthor;
  List<SmileyCategory> get smileyCategories;
}
