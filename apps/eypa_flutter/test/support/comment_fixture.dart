import 'dart:async';
import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/domain/models/comment.dart';
import 'package:eypa/domain/models/page_slice.dart';

/// In-memory comments for UI/interaction checks, never a production adapter.
class CommentFixture extends DemoCommentRepository {
  final submissions = <({int postId, int parentId, String text})>[];
  final edits = <({int id, String text})>[];
  bool fail = false, failRefresh = false;
  Completer<Comment>? pending;
  final sample = Comment(
    90,
    '社区伙伴',
    'asset:assets/demo/avatar.webp',
    '这一段的画面和配乐很搭，感谢整理！',
    '刚刚',
    authorId: 2,
    likes: 12,
    children: [
      Comment(
        91,
        'EYPA 用户',
        '',
        '我也很喜欢这里的配色。',
        '刚刚',
        authorId: 1,
        parentId: 90,
        rawText: '我也很喜欢这里的配色。',
      ),
    ],
  );

  @override
  Future<PageSlice<Comment>> page(
    int id,
    int page, {
    CommentSort sort = CommentSort.recent,
    bool authorOnly = false,
  }) async {
    if (failRefresh) throw const ApiException('评论列表暂时不可用');
    return PageSlice(page == 1 ? [sample] : [], false);
  }

  Future<Comment> _result(String text) async {
    if (pending != null) return pending!.future;
    if (fail) throw const ApiException('发送失败，请重试');
    return Comment(100, 'EYPA 用户', '', text, '刚刚', authorId: 1, rawText: text);
  }

  final submittedMentionIds = <List<int>>[];

  @override
  Future<Comment> submit(
    int postId,
    String content, {
    int parentId = 0,
    List<String> images = const [],
    List<int> mentionUserIds = const [],
    List<CommentMention> mentions = const [],
  }) {
    submissions.add((postId: postId, parentId: parentId, text: content));
    submittedMentionIds.add(List<int>.from(mentionUserIds));
    return _result(content);
  }

  @override
  Future<Comment> edit(int commentId, String content) {
    edits.add((id: commentId, text: content));
    return _result(content);
  }
}
