import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html;
import '../../core/network/api_client.dart';
import '../../domain/models/comment.dart';
import '../../domain/models/message_content.dart';
import '../../domain/models/page_slice.dart';
import '../../domain/models/resource.dart';
import '../../domain/models/user_center.dart';
import '../../domain/repositories/comment_repository.dart';
import 'next_client.dart';
import 'next_cursor_pager.dart';
import 'next_html_images.dart';
import 'next_media_uploader.dart';
import 'next_response.dart';
import 'next_smilies.dart';
import 'next_smiley_catalog.dart';

class NextCommentRepository implements CommentRepository, CommentCapabilities {
  NextCommentRepository(this.client, {this.forum = false})
    : _uploader = NextMediaUploader(client);
  final NextClient client;
  final NextMediaUploader _uploader;
  final bool forum;
  static const int maxCommentImages = 6;
  static const int maxMentionCount = 10;
  static final _imgTagPattern = RegExp(r'<img', caseSensitive: false);
  static final _brTagPattern = RegExp(r'<br', caseSensitive: false);
  final _cursor = NextCursorPager<Comment>();
  final _childCursor = NextCursorPager<Comment>();
  final _initialChildCursors = <String, String>{};
  final _comments = <int, (int, Comment)>{};
  int _generation = -1;

  @override
  bool get canEdit => true;
  @override
  bool get canDelete => true;
  @override
  bool get canPin => !forum;
  @override
  bool get canFilterByAuthor => forum;
  @override
  List<SmileyCategory> get smileyCategories => nextSmileyCategories;

  String _base(int id) => forum
      ? '/api/v1/forum/topics/$id/replies'
      : '/api/v1/interaction/articles/$id/comments';

  void _checkGeneration() {
    if (_generation == client.session.generation) return;
    _generation = client.session.generation;
    _comments.clear();
    _initialChildCursors.clear();
    _cursor.clear();
    _childCursor.clear();
  }

  /// Extracts readable plain text and safe non-smiley `<img>` URLs while
  /// preserving catalogued `/smilies/{cat}/{file}` image tags as `[g=分类/文件]`
  /// shortcodes so inline smileys render identically to web.
  @visibleForTesting
  static ({String text, List<String> images}) extractCommentContent(
    dynamic rawHtml,
  ) {
    final source = rawHtml == null
        ? ''
        : (rawHtml is String ? rawHtml : '$rawHtml');
    if (source.isEmpty) return (text: '', images: const <String>[]);
    var needsHtmlParse = false;
    var hasLessThan = false;
    for (var i = 0; i < source.length; i++) {
      final codeUnit = source.codeUnitAt(i);
      if (codeUnit == 0x3C) {
        // '<'
        needsHtmlParse = true;
        hasLessThan = true;
        break;
      }
      if (codeUnit == 0x26 || // '&'
          codeUnit == 0x0D || // '\r'
          codeUnit == 0x00) {
        needsHtmlParse = true;
      }
    }
    if (!needsHtmlParse) {
      return (text: source.trim(), images: const <String>[]);
    }
    final fragment = html.parseFragment(source);
    if (!hasLessThan) {
      return (text: (fragment.text ?? '').trim(), images: const <String>[]);
    }
    if (source.contains('/smilies/')) {
      nextReplaceHtmlSmileyImages(fragment);
    }
    final images = _imgTagPattern.hasMatch(source)
        ? extractNextHtmlImageUrls(fragment)
        : const <String>[];
    if (_brTagPattern.hasMatch(source)) {
      for (final br in fragment.querySelectorAll('br')) {
        br.replaceWith(dom.Text('\n'));
      }
    }
    return (text: (fragment.text ?? '').trim(), images: images);
  }

  Comment _decode(JsonMap value, int postId, {int parent = 0}) {
    final author = objectOrEmpty(value['author']);
    final masked =
        value['contentMasked'] == true || value['authorBanned'] == true;
    final id = identifier(value['id']);
    final rawHtmlOrText = forum
        ? value['contentHtml']
        : ((value['contentHtml'] is String &&
                  (value['contentHtml'] as String).trim().isNotEmpty)
              ? value['contentHtml']
              : value['content']);
    final extracted = masked
        ? (text: '此内容不可查看', images: const <String>[])
        : extractCommentContent(rawHtmlOrText);
    final content = extracted.text;
    final parts = masked ? const <MessagePart>[] : nextMessageParts(content);
    final rawFloor = value['floorNo'];
    final floorNo = rawFloor == null ? null : int.tryParse('$rawFloor');
    final rawLevel = forum ? author['level'] : value['authorLevel'];
    final parsedLevel = rawLevel == null ? null : int.tryParse('$rawLevel');
    final decodedChildren = objects(value['children'] ?? [])
        .map((child) => _decode(child, postId, parent: id))
        .toList(growable: false);
    if (parent == 0 && decodedChildren.isNotEmpty) {
      _initialChildCursors['${client.session.generation}:$postId:$id'] =
          '${decodedChildren.last.id}';
      while (_initialChildCursors.length > 256) {
        _initialChildCursors.remove(_initialChildCursors.keys.first);
      }
    }
    final comment = Comment(
      id,
      plainText(forum ? author['displayName'] : value['author']),
      '${forum ? author['avatarUrl'] ?? '' : value['avatarUrl'] ?? ''}',
      content,
      nextTimestamp(value['createdAt']),
      authorId: number(forum ? author['id'] : value['userId']),
      authorLevel: parsedLevel != null && parsedLevel > 0 ? parsedLevel : null,
      authorGuest: value['authorGuest'] == true,
      parentId: parent,
      rawText: content,
      floorNo: floorNo != null && floorNo > 0 ? floorNo : null,
      isSticky: value['pinned'] == true,
      isHighlighted: value['highlighted'] == true,
      isAccepted: value['accepted'] == true,
      pending: value['pending'] == true,
      replyTo: plainText(value['replyToUserName'] ?? value['replyToUser']),
      editedAt: nextTimestamp(value['editedAt']),
      remainingReplies:
          (number(value['childCount'] ?? value['replyCount']) -
                  decodedChildren.length)
              .clamp(0, 0x7fffffff),
      likes: number(forum ? value['likeCount'] : value['likes']),
      isLiked: value['liked'] == true,
      parts: parts,
      images: extracted.images,
      children: decodedChildren,
    );
    _comments[id] = (postId, comment);
    while (_comments.length > 400) {
      _comments.remove(_comments.keys.first);
    }
    return comment;
  }

  @override
  Future<PageSlice<Comment>> page(
    int id,
    int page, {
    CommentSort sort = CommentSort.recent,
    bool authorOnly = false,
  }) {
    _checkGeneration();
    final owner = client.session.generation;
    if (authorOnly && !forum) {
      return Future.error(const ApiException('作品评论暂不支持只看作者'));
    }
    return _cursor.page(
      '${client.session.generation}:$id:$sort:$authorOnly',
      page,
      (cursor) async => jsonObject(
        await client.request(
          'GET',
          _base(id),
          query: {
            'size': '20',
            'sort': sort == CommentSort.popular
                ? 'hot'
                : forum
                ? 'desc'
                : 'latest',
            'cursor': ?cursor,
            if (authorOnly) 'authorOnly': 'true',
          },
        ),
      ),
      (value) {
        if (owner != client.session.generation) {
          throw const ApiException('登录状态已改变');
        }
        return _decode(value, id);
      },
    );
  }

  @override
  Future<PageSlice<Comment>> childReplies(int postId, int parentId, int page) {
    _checkGeneration();
    final owner = client.session.generation;
    final scopeKey = '$owner:$postId:$parentId';
    final subPath = forum ? 'children' : 'replies';
    return _childCursor.page(
      scopeKey,
      page,
      (cursor) async {
        final effectiveCursor = cursor ?? _initialChildCursors[scopeKey];
        return jsonObject(
          await client.request(
            'GET',
            '${_base(postId)}/$parentId/$subPath',
            query: {'size': '20', 'cursor': ?effectiveCursor},
          ),
        );
      },
      (value) {
        if (owner != client.session.generation) {
          throw const ApiException('登录状态已改变');
        }
        return _decode(value, postId, parent: parentId);
      },
    );
  }

  @override
  Future<Comment?> commentThread(int postId, int commentId) async {
    if (forum || postId <= 0 || commentId <= 0) return null;
    _checkGeneration();
    final owner = client.session.generation;
    final data = await client.request(
      'GET',
      '${_base(postId)}/$commentId/thread',
    );
    if (owner != client.session.generation) {
      throw const ApiException('登录状态已改变');
    }
    final root = _decode(jsonObject(data), postId);
    if (root.children.length > 3) {
      _initialChildCursors['$owner:$postId:${root.id}'] =
          '${root.children[2].id}';
    }
    return root;
  }

  ResourceKind _decodeArticleKind(dynamic rawType) =>
      switch ('${rawType ?? ''}'.trim().toUpperCase()) {
        'VIDEO' => ResourceKind.video,
        'MUSIC' => ResourceKind.music,
        'GALLERY' => ResourceKind.gallery,
        'GAME' => ResourceKind.game,
        'LITERATURE' => ResourceKind.article,
        _ => ResourceKind.article,
      };

  UserProfileComment _decodeUserComment(JsonMap value) {
    final extracted = extractCommentContent(value['content']);
    final rawCover = '${value['articleCover'] ?? ''}'.trim();
    final safeCover = rawCover.isNotEmpty && isSafeNextImageUrl(rawCover)
        ? rawCover
        : '';
    return UserProfileComment(
      id: identifier(value['id']),
      content: extracted.text,
      createdAt: nextTimestamp(value['createTime']),
      articleId: identifier(value['articleId']),
      articleTitle: plainText(value['articleTitle']).trim(),
      articleKind: _decodeArticleKind(value['articleType']),
      articleCover: safeCover,
      articleSummary: plainText(value['articleSummary']).trim(),
      articleAuthorName: plainText(value['articleAuthorName']).trim(),
      likeCount: number(value['likeCount']),
      replyToUser: plainText(value['replyToUser']).trim(),
      replyExcerpt: plainText(value['replyExcerpt']).trim(),
    );
  }

  @override
  Future<PageSlice<UserProfileComment>> userComments(
    int userId,
    int page,
  ) async {
    _checkGeneration();
    final owner = client.session.generation;
    final data = await client.request(
      'GET',
      '/api/v1/interaction/users/$userId/comments',
      query: {'page': '$page', 'size': '20'},
    );
    if (owner != client.session.generation) {
      throw const ApiException('登录状态已改变');
    }
    return numberedPage(data, _decodeUserComment);
  }

  @override
  Future<String> uploadCommentImage(UploadableImage image) async {
    final url = await _uploader.uploadPublicImage(image);
    if (!isSafeNextImageUrl(url)) {
      throw const ApiException('服务器返回了无效的图片地址');
    }
    return url;
  }

  static String _escapeParagraphText(String text) => const HtmlEscape(
    HtmlEscapeMode.element,
  ).convert(text).replaceAll('\n', '<br>');

  static String _serializeParagraphHtml(
    String content,
    List<CommentMentionClaim> claims,
  ) {
    if (claims.isEmpty) {
      return '<p>${_escapeParagraphText(content)}</p>';
    }
    final buffer = StringBuffer('<p>');
    var cursor = 0;
    for (final claim in claims) {
      if (claim.start < cursor) continue;
      buffer.write(
        _escapeParagraphText(content.substring(cursor, claim.start)),
      );
      buffer.write(
        '<span data-mention="${claim.id}">@${_escapeParagraphText(claim.name)}</span>',
      );
      cursor = claim.end;
    }
    buffer.write(_escapeParagraphText(content.substring(cursor)));
    buffer.write('</p>');
    return buffer.toString();
  }

  static List<int> _normalizeMentionUserIds(
    List<int> explicitIds,
    List<CommentMentionClaim> claims,
  ) {
    final source = explicitIds.isNotEmpty
        ? explicitIds
        : [for (final claim in claims) claim.id];
    if (source.isEmpty) return const [];
    final seen = <int>{};
    final result = <int>[];
    for (final id in source) {
      if (id > 0 && seen.add(id)) {
        result.add(id);
        if (result.length >= maxMentionCount) break;
      }
    }
    return List.unmodifiable(result);
  }

  @override
  Future<Comment> submit(
    int postId,
    String content, {
    int parentId = 0,
    List<String> images = const [],
    List<int> mentionUserIds = const [],
    List<CommentMention> mentions = const [],
  }) async {
    _checkGeneration();
    final owner = client.session.generation;
    if (images.length > maxCommentImages) {
      throw const ApiException('单条评论最多上传 6 张图片');
    }
    final validImages = <String>[];
    for (final raw in images) {
      final url = raw.trim();
      if (url.isEmpty) continue;
      if (!isSafeNextImageUrl(url)) {
        throw const ApiException('包含无效的图片地址');
      }
      validImages.add(url);
    }
    final trimmed = content.trim();
    if (trimmed.isEmpty && validImages.isEmpty) {
      throw const ApiException('请填写评论内容');
    }
    final claims = trimmed.isEmpty
        ? const <CommentMentionClaim>[]
        : claimCommentMentions(content, mentions);
    final effectiveMentionIds = _normalizeMentionUserIds(
      mentionUserIds,
      claims,
    );
    final htmlBuffer = StringBuffer();
    if (trimmed.isNotEmpty) {
      htmlBuffer.write(_serializeParagraphHtml(content, claims));
    }
    htmlBuffer.write(serializeNextHtmlImageTags(validImages));
    final target = parentId > 0 ? _comments[parentId]?.$2 : null;
    final rootParentId = target != null && target.parentId > 0
        ? target.parentId
        : parentId;
    final replyToUserId =
        target != null && !target.authorGuest && target.authorId > 0
        ? target.authorId
        : null;
    final data = await client.request(
      'POST',
      _base(postId),
      requireLogin: true,
      body: {
        'content': htmlBuffer.toString(),
        if (rootParentId > 0)
          (forum ? 'parentReplyId' : 'parentId'): '$rootParentId',
        if (rootParentId > 0 && replyToUserId != null)
          'replyToUserId': '$replyToUserId',
        if (effectiveMentionIds.isNotEmpty)
          'mentionUserIds': effectiveMentionIds,
      },
    );
    if (owner != client.session.generation) {
      throw const ApiException('登录状态已改变');
    }
    _cursor.clear();
    _childCursor.clear();
    return _decode(jsonObject(data), postId, parent: rootParentId);
  }

  @override
  Future<Comment> edit(int commentId, String content) async {
    final owner = client.session.generation;
    final entry = _entry(commentId);
    final htmlBuffer = StringBuffer();
    if (content.trim().isNotEmpty) {
      final safeText = const HtmlEscape(
        HtmlEscapeMode.element,
      ).convert(content).replaceAll('\n', '<br>');
      htmlBuffer.write('<p>$safeText</p>');
    }
    htmlBuffer.write(serializeNextHtmlImageTags(entry.$2.images));
    final data = await client.request(
      'PATCH',
      '${_base(entry.$1)}/$commentId',
      requireLogin: true,
      body: {'content': htmlBuffer.toString()},
    );
    if (owner != client.session.generation) {
      throw const ApiException('登录状态已改变');
    }
    _cursor.clear();
    _childCursor.clear();
    return _decode(jsonObject(data), entry.$1, parent: entry.$2.parentId);
  }

  @override
  Future<bool> toggleSticky(int commentId) async {
    if (forum) {
      throw const ApiException('社区回复暂不支持置顶');
    }
    final owner = client.session.generation;
    final entry = _entry(commentId);
    final comment = entry.$2;
    if (comment.parentId != 0) {
      throw const ApiException('仅支持置顶主评论');
    }
    final method = comment.isSticky ? 'DELETE' : 'PUT';
    final data = await client.request(
      method,
      '${_base(entry.$1)}/$commentId/pin',
      requireLogin: true,
    );
    if (owner != client.session.generation) {
      throw const ApiException('登录状态已改变');
    }
    final updated = _decode(jsonObject(data), entry.$1, parent: 0);
    if (updated.isSticky) {
      for (final key in _comments.keys.toList()) {
        if (key == commentId) continue;
        final existing = _comments[key];
        if (existing != null &&
            existing.$1 == entry.$1 &&
            existing.$2.isSticky) {
          final prev = existing.$2;
          _comments[key] = (
            existing.$1,
            Comment(
              prev.id,
              prev.author,
              prev.avatar,
              prev.text,
              prev.date,
              authorId: prev.authorId,
              authorLevel: prev.authorLevel,
              authorGuest: prev.authorGuest,
              parentId: prev.parentId,
              rawText: prev.rawText,
              floorNo: prev.floorNo,
              isSticky: false,
              isHighlighted: prev.isHighlighted,
              isAccepted: prev.isAccepted,
              pending: prev.pending,
              replyTo: prev.replyTo,
              editedAt: prev.editedAt,
              likes: prev.likes,
              isLiked: prev.isLiked,
              parts: prev.parts,
              images: prev.images,
              children: prev.children,
              remainingReplies: prev.remainingReplies,
            ),
          );
        }
      }
    }
    _cursor.clear();
    _childCursor.clear();
    return updated.isSticky;
  }

  (int, Comment) _entry(int id) {
    _checkGeneration();
    final value = _comments[id];
    if (value == null) throw const ApiException('评论已更新，请刷新后重试');
    return value;
  }

  @override
  Future<void> delete(int commentId) async {
    final entry = _entry(commentId);
    await client.request(
      'DELETE',
      '${_base(entry.$1)}/$commentId',
      requireLogin: true,
    );
    _comments.remove(commentId);
    _cursor.clear();
    _childCursor.clear();
  }

  @override
  Future<LikeState> toggleLike(int commentId) async {
    final owner = client.session.generation;
    final entry = _entry(commentId), comment = entry.$2;
    final method = comment.isLiked ? 'DELETE' : 'PUT';
    final path = '${_base(entry.$1)}/$commentId/reactions/like';
    late final LikeState state;
    if (forum) {
      final result = jsonObject(
        await client.request(method, path, requireLogin: true),
      );
      state = LikeState(result['active'] == true, number(result['count']));
    } else {
      await client.request(method, path, requireLogin: true);
      state = LikeState(
        !comment.isLiked,
        (comment.likes + (comment.isLiked ? -1 : 1)).clamp(0, 0x7fffffff),
      );
    }
    if (owner != client.session.generation) {
      throw const ApiException('登录状态已改变');
    }
    _comments[commentId] = (
      entry.$1,
      Comment(
        comment.id,
        comment.author,
        comment.avatar,
        comment.text,
        comment.date,
        authorId: comment.authorId,
        authorLevel: comment.authorLevel,
        authorGuest: comment.authorGuest,
        parentId: comment.parentId,
        rawText: comment.rawText,
        floorNo: comment.floorNo,
        isSticky: comment.isSticky,
        isHighlighted: comment.isHighlighted,
        isAccepted: comment.isAccepted,
        pending: comment.pending,
        replyTo: comment.replyTo,
        editedAt: comment.editedAt,
        likes: state.count,
        isLiked: state.isLiked,
        parts: comment.parts,
        images: comment.images,
        children: comment.children,
        remainingReplies: comment.remainingReplies,
      ),
    );
    return state;
  }
}
