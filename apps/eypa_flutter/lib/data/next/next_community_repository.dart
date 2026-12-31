import 'dart:convert';
import 'package:html/parser.dart' as html;
import '../../core/network/api_client.dart';
import '../../domain/models/comment.dart';
import '../../domain/models/community_post.dart';
import '../../domain/models/page_slice.dart';
import '../../domain/models/user_center.dart';
import '../../domain/repositories/community_repository.dart';
import 'next_client.dart';
import 'next_enum_codec.dart';
import 'next_cursor_pager.dart';
import 'next_html_images.dart';
import 'next_media_uploader.dart';
import 'next_response.dart';
import 'next_smilies.dart';

class NextCommunityRepository implements CommunityRepository {
  NextCommunityRepository(
    this.client, {
    String Function(String rawHtml)? editablePlainText,
  }) : _parseEditableText = editablePlainText ?? parseEditablePlainText,
       _uploader = NextMediaUploader(client);

  final NextClient client;
  final NextMediaUploader _uploader;
  final String Function(String rawHtml) _parseEditableText;
  final _cursor = NextCursorPager<CommunityPost>();

  static const int maxTopicImages = 6;

  static final _brTagPattern = RegExp(r'<br\s*/?>', caseSensitive: false);
  static final _paragraphBreakPattern = RegExp(
    r'</p>\s*<p[^>]*>',
    caseSensitive: false,
  );

  static String parseEditablePlainText(String rawHtml) =>
      _editablePlainText(rawHtml);

  static List<String> parseEditableImages(String rawHtml) {
    if (rawHtml.trim().isEmpty || !rawHtml.toLowerCase().contains('<img')) {
      return const [];
    }
    final fragment = html.parseFragment(rawHtml);
    nextReplaceHtmlSmileyImages(fragment);
    return extractNextHtmlImageUrls(fragment);
  }

  static List<CommentMention> parseEditableMentions(String rawHtml) {
    if (rawHtml.trim().isEmpty || !rawHtml.contains('data-mention')) {
      return const [];
    }
    final fragment = html.parseFragment(rawHtml);
    final mentions = <CommentMention>[];
    for (final el in fragment.querySelectorAll('span[data-mention]')) {
      final id =
          int.tryParse((el.attributes['data-mention'] ?? '').trim()) ?? 0;
      final rawName = el.text.trim();
      final name = rawName.startsWith('@')
          ? rawName.substring(1).trim()
          : rawName;
      if (id > 0 && name.isNotEmpty) {
        mentions.add(CommentMention(id: id, name: name));
      }
    }
    return List.unmodifiable(mentions);
  }

  static String _editablePlainText(String rawHtml) {
    if (rawHtml.trim().isEmpty) return '';
    final normalized = rawHtml
        .replaceAll(_brTagPattern, '\n')
        .replaceAll(_paragraphBreakPattern, '\n\n');
    final fragment = html.parseFragment(normalized);
    nextReplaceHtmlSmileyImages(fragment);
    return (fragment.text ?? '').trim();
  }

  static List<String> _validateTopicImages(List<String> images) {
    if (images.length > maxTopicImages) {
      throw const ApiException('最多上传 6 张图片');
    }
    final valid = <String>[];
    for (final raw in images) {
      final url = raw.trim();
      if (url.isEmpty) continue;
      if (!isSafeNextImageUrl(url)) {
        throw const ApiException('包含无效的图片地址');
      }
      valid.add(url);
    }
    return valid;
  }

  static String _escapeParagraphText(String text) => const HtmlEscape(
    HtmlEscapeMode.element,
  ).convert(text).replaceAll('\n', '<br>');

  static String _serializeParagraphBlock(
    String source,
    int blockStart,
    int blockEnd,
    List<CommentMentionClaim> claims,
  ) {
    final buffer = StringBuffer('<p>');
    var cursor = blockStart;
    for (final claim in claims) {
      if (claim.start < blockStart || claim.end > blockEnd) continue;
      if (claim.start < cursor) continue;
      buffer.write(_escapeParagraphText(source.substring(cursor, claim.start)));
      buffer.write(
        '<span data-mention="${claim.id}">@${_escapeParagraphText(claim.name)}</span>',
      );
      cursor = claim.end;
    }
    buffer.write(_escapeParagraphText(source.substring(cursor, blockEnd)));
    buffer.write('</p>');
    return buffer.toString();
  }

  static String _paragraphsToHtml(
    String rawBody, {
    List<String> images = const [],
    List<CommentMention> mentions = const [],
  }) {
    final trimmed = rawBody.trim();
    final textBuffer = StringBuffer();
    if (trimmed.isNotEmpty) {
      final claims = claimCommentMentions(trimmed, mentions);
      var blockStart = 0;
      for (final match in RegExp(r'\n{2,}').allMatches(trimmed)) {
        textBuffer.write(
          _serializeParagraphBlock(trimmed, blockStart, match.start, claims),
        );
        blockStart = match.end;
      }
      textBuffer.write(
        _serializeParagraphBlock(trimmed, blockStart, trimmed.length, claims),
      );
    }
    final imageHtml = serializeNextHtmlImageTags(images);
    return '${textBuffer.toString()}$imageHtml';
  }

  ForumPoll? _decodePoll(dynamic raw) {
    if (raw is! Map) return null;
    final map = jsonObject(raw);
    final rawId = map['id'];
    final id = rawId == null ? 0 : (int.tryParse('$rawId') ?? 0);
    if (id <= 0) return null;
    final options = <ForumPollOption>[];
    for (final opt in objects(map['options'] ?? const [])) {
      final optId = int.tryParse('${opt['id']}') ?? 0;
      if (optId <= 0) continue;
      options.add(
        ForumPollOption(
          id: optId,
          label: plainText(opt['label']).trim(),
          voteCount: number(opt['voteCount']),
        ),
      );
    }
    final votedIds = <int>[];
    if (map['votedOptionIds'] is List) {
      for (final item in map['votedOptionIds'] as List) {
        final parsed = int.tryParse('$item');
        if (parsed != null && parsed > 0) votedIds.add(parsed);
      }
    }
    return ForumPoll(
      id: id,
      kind: decodeForumPollKind('${map['kind'] ?? 'SINGLE'}'),
      endAt: nextTimestamp(map['endAt']),
      ended: map['ended'] == true,
      voterCount: number(map['voterCount']),
      options: options,
      votedOptionIds: votedIds,
    );
  }

  CommunityPost _decode(JsonMap value) {
    final author = objectOrEmpty(value['author']);
    final tags = <String>[];
    var topicSubject = '';
    for (final rawList in [value['labels'], value['tags']]) {
      if (rawList is! List) continue;
      for (final entry in rawList) {
        if (entry is Map) {
          final kind = '${entry['kind'] ?? ''}'.toUpperCase();
          final name = plainText(entry['name']).trim();
          if (name.isEmpty) continue;
          if (kind == 'TOPIC' && topicSubject.isEmpty) {
            topicSubject = name;
          } else if (!tags.contains(name)) {
            tags.add(name);
          }
        } else {
          final name = plainText(entry).trim();
          if (name.isNotEmpty && !tags.contains(name)) tags.add(name);
        }
      }
    }
    final rawLevel = author['level'];
    final parsedLevel = rawLevel == null ? null : int.tryParse('$rawLevel');
    final rawAccepted = value['acceptedReplyId'];
    final acceptedReplyId = rawAccepted == null
        ? null
        : int.tryParse('$rawAccepted');
    final rawVersion = value['version'];
    final version = rawVersion == null ? null : int.tryParse('$rawVersion');
    final rawHtml =
        '${value['contentHtml'] ?? value['content'] ?? value['excerpt'] ?? ''}';
    String? cachedEditableText;
    final resolveEditableText = rawHtml.trim().isEmpty
        ? null
        : () => cachedEditableText ??= _parseEditableText(rawHtml);
    List<String>? cachedEditableImages;
    final resolveEditableImages = rawHtml.trim().isEmpty
        ? null
        : () => cachedEditableImages ??= parseEditableImages(rawHtml);
    List<CommentMention>? cachedEditableMentions;
    final resolveEditableMentions = rawHtml.trim().isEmpty
        ? null
        : () => cachedEditableMentions ??= parseEditableMentions(rawHtml);
    return CommunityPost(
      id: identifier(value['id']),
      title: plainText(value['title']),
      author: plainText(
        author['displayName'] ?? value['authorNickname'] ?? '用户',
      ),
      authorId: number(author['id'] ?? value['authorId']),
      authorLevel: parsedLevel != null && parsedLevel > 0 ? parsedLevel : null,
      avatar: '${author['avatarUrl'] ?? value['authorAvatar'] ?? ''}',
      body: nextExpandHtmlSmilies(rawHtml),
      editableText: '',
      resolveEditableText: resolveEditableText,
      resolveEditableImages: resolveEditableImages,
      resolveEditableMentions: resolveEditableMentions,
      plate: plainText(value['boardName']),
      boardSlug: '${value['boardSlug'] ?? ''}',
      topicSubject: topicSubject,
      type: '${value['type'] ?? 'DISCUSSION'}',
      solved: value['solved'] == true,
      acceptedReplyId: acceptedReplyId != null && acceptedReplyId > 0
          ? acceptedReplyId
          : null,
      version: version,
      poll: _decodePoll(value['poll']),
      date: nextTimestamp(value['createdAt'] ?? value['lastReplyAt']),
      lastActive: value['lastReplyAt'] == null
          ? ''
          : nextTimestamp(value['lastReplyAt']),
      cover: '${value['coverImage'] ?? ''}',
      replies: number(value['replyCount']),
      views: number(value['viewCount']),
      favorites: number(value['favoriteCount']),
      isFavorited: value['favorited'] == true,
      score: number(value['scoreTotal']),
      vote: _vote(number(value['myScore'])),
      canReply: value['locked'] != true,
      isSticky: value['pinnedScope'] != null && value['pinnedScope'] != 'NONE',
      isFeatured: value['featured'] == true,
      tags: tags,
    );
  }

  CommunityVote _vote(int score) => score == 0
      ? CommunityVote.none
      : score > 0
      ? CommunityVote.up
      : CommunityVote.down;

  @override
  Future<List<ForumBoard>> boards() async {
    final list = objects(await client.request('GET', '/api/v1/forum/boards'));
    return List.unmodifiable([
      for (final item in list)
        ForumBoard(
          id: identifier(item['id']),
          slug: '${item['slug'] ?? ''}',
          name: plainText(item['name']),
          description: plainText(item['description']),
          categoryName: plainText(item['categoryName']),
          icon: '${item['icon'] ?? ''}',
          topicCount: number(item['topicCount']),
          replyCount: number(item['replyCount']),
          followCount: number(item['followCount']),
          followed: item['followed'] == true,
          canPost:
              item['canPost'] != false &&
              '${item['postAccess'] ?? 'SIGNIN'}' != 'MODERATOR',
        ),
    ]);
  }

  @override
  Future<List<ForumHighlight>> highlights() async {
    final rows = objects(
      await client.request('GET', '/api/v1/forum/highlights'),
    );
    return List.unmodifiable([
      for (final row in rows)
        if ((int.tryParse('${row['topicId']}') ?? 0) > 0 &&
            plainText(row['title']).trim().isNotEmpty)
          ForumHighlight(
            topicId: int.parse('${row['topicId']}'),
            title: plainText(row['title']).trim(),
            coverImage: '${row['coverImage'] ?? ''}'.trim(),
            boardName: plainText(row['boardName']).trim(),
            recommendation: plainText(row['recommendation']).trim(),
          ),
    ]);
  }

  @override
  Future<List<ForumSubject>> subjects({String query = ''}) async {
    final trimmed = query.trim();
    final rows = objects(
      await client.request(
        'GET',
        '/api/v1/forum/subjects',
        query: {'size': '8', if (trimmed.isNotEmpty) 'query': trimmed},
      ),
    );
    return List.unmodifiable([
      for (final row in rows)
        if ((int.tryParse('${row['id']}') ?? 0) > 0 &&
            plainText(row['name']).trim().isNotEmpty)
          ForumSubject(
            id: int.parse('${row['id']}'),
            name: plainText(row['name']).trim(),
            postCount: number(row['postCount']),
            pinned: row['pinned'] == true,
          ),
    ]);
  }

  @override
  Future<ForumBoardFollowState> setBoardFollowing(
    String slug,
    bool follow,
  ) async {
    final safeSlug = Uri.encodeComponent(slug.trim());
    final result = jsonObject(
      await client.request(
        follow ? 'PUT' : 'DELETE',
        '/api/v1/forum/boards/$safeSlug/follow',
        requireLogin: true,
      ),
    );
    return ForumBoardFollowState(
      followed: result['followed'] == true,
      count: number(result['count']),
    );
  }

  @override
  Future<PageSlice<CommunityPost>> page(
    int page, {
    CommunityFeed feed = CommunityFeed.latest,
    CommunitySort? sort,
    String? boardSlug,
    int? subjectId,
  }) {
    final normalizedBoard = boardSlug?.trim() ?? '';
    final resolvedSort =
        sort?.wireValue ??
        (feed == CommunityFeed.popular ? 'hot' : 'latest-reply');
    final resolvedFilter = switch (feed) {
      CommunityFeed.featured => 'featured',
      CommunityFeed.question => 'question',
      CommunityFeed.poll => 'poll',
      CommunityFeed.latest || CommunityFeed.popular => null,
    };
    final cacheKey =
        '${client.session.generation}:$feed:$resolvedSort:$normalizedBoard:${subjectId ?? ''}';
    return _cursor.page(cacheKey, page, (cursor) async {
      final result = jsonObject(
        await client.request(
          'GET',
          '/api/v1/forum/topics',
          query: {
            'size': '20',
            'sort': resolvedSort,
            'filter': ?resolvedFilter,
            if (normalizedBoard.isNotEmpty) 'board': normalizedBoard,
            if (subjectId != null && subjectId > 0) 'subject': '$subjectId',
            'cursor': ?cursor,
          },
        ),
      );
      return {
        ...result,
        'items': [
          if (cursor == null) ...(result['pinned'] as List? ?? []),
          ...(result['items'] as List? ?? []),
        ],
      };
    }, _decode);
  }

  @override
  Future<PageSlice<CommunityPost>> searchTopics(int page, String query) async =>
      numberedPage(
        await client.request(
          'GET',
          '/api/v1/search/result',
          query: {
            'keyword': query.trim(),
            'type': 'TOPIC',
            'page': '$page',
            'size': '20',
          },
        ),
        _decode,
      );

  @override
  Future<PageSlice<CommunityPost>> userTopics(int userId, int page) =>
      _cursor.page(
        '${client.session.generation}:user:$userId:topics',
        page,
        (cursor) async => jsonObject(
          await client.request(
            'GET',
            '/api/v1/forum/users/$userId/topics',
            query: {'size': '20', 'cursor': ?cursor},
          ),
        ),
        _decode,
      );

  @override
  Future<PageSlice<CommunityPost>> favoriteTopics(int page) => _cursor.page(
    '${client.session.generation}:favorites:topics',
    page,
    (cursor) async => jsonObject(
      await client.request(
        'GET',
        '/api/v1/forum/topics/favorites',
        requireLogin: true,
        query: {'size': '20', 'cursor': ?cursor},
      ),
    ),
    (item) => _decode(item).copyWith(
      favorite: CommunityFavoriteState(true, number(item['favoriteCount'])),
    ),
  );

  @override
  Future<CommunityPost> detail(int id) async {
    final value = jsonObject(
      await client.request('GET', '/api/v1/forum/topics/$id'),
    );
    if (value['accessible'] != true || value['contentMasked'] == true) {
      throw const ApiException('此帖子当前不可查看', statusCode: 403);
    }
    return _decode(value);
  }

  @override
  Future<CommunityScore> vote(int id, {required bool positive}) async {
    final result = jsonObject(
      await client.request(
        'POST',
        '/api/v1/forum/topics/$id/score',
        body: {'delta': positive ? 1 : -1},
        requireLogin: true,
      ),
    );
    return CommunityScore(
      number(result['total']),
      _vote(number(result['mine'])),
    );
  }

  @override
  Future<CommunityFavoriteState> setTopicFavorite(int id, bool active) async {
    final result = jsonObject(
      await client.request(
        active ? 'PUT' : 'DELETE',
        '/api/v1/me/favorites/topics/$id',
        requireLogin: true,
      ),
    );
    return CommunityFavoriteState(
      result['active'] == true,
      number(result['count']),
    );
  }

  @override
  Future<String> uploadTopicImage(UploadableImage image) async {
    final url = await _uploader.uploadPublicImage(image);
    if (!isSafeNextImageUrl(url)) {
      throw const ApiException('服务器返回了无效的图片地址');
    }
    return url;
  }

  @override
  Future<CommunityPost> createTopic(CreateForumTopic draft) async {
    final title = draft.title.trim();
    if (title.length < 2 || title.length > 120) {
      throw const ApiException('帖子标题需在 2 到 120 个字符之间');
    }
    final rawBody = draft.content.trim();
    final validImages = _validateTopicImages(draft.images);
    if (rawBody.isEmpty && validImages.isEmpty) {
      throw const ApiException('请填写帖子正文内容');
    }
    final paragraphs = _paragraphsToHtml(
      rawBody,
      images: validImages,
      mentions: draft.mentions,
    );
    final cleanTags = draft.tags
        .map((tag) => tag.trim())
        .where((tag) => tag.isNotEmpty && tag.length <= 24)
        .toSet()
        .take(5)
        .toList(growable: false);
    final subject = draft.subject?.trim() ?? '';
    Map<String, dynamic>? pollPayload;
    final poll = draft.poll;
    if (poll != null) {
      final cleanOptions = poll.options
          .map((opt) => opt.trim())
          .where((opt) => opt.isNotEmpty && opt.length <= 64)
          .toList(growable: false);
      if (cleanOptions.length < 2 || cleanOptions.length > 8) {
        throw const ApiException('投票选项数量需在 2 到 8 项之间');
      }
      pollPayload = {
        'kind': poll.kind.wireValue,
        'options': cleanOptions,
        if (poll.durationDays != null && poll.durationDays! > 0)
          'durationDays': poll.durationDays,
      };
    }
    final created = jsonObject(
      await client.request(
        'POST',
        '/api/v1/forum/topics',
        requireLogin: true,
        body: {
          'board': draft.boardSlug.trim(),
          'title': title,
          'content': paragraphs,
          'type': draft.isQuestion ? 'QUESTION' : 'DISCUSSION',
          if (subject.isNotEmpty && subject.length <= 24) 'topic': subject,
          if (cleanTags.isNotEmpty) 'tags': cleanTags,
          'poll': ?pollPayload,
          'draft': false,
        },
      ),
    );
    return _decode(created);
  }

  @override
  Future<CommunityPost> updateTopic(int id, UpdateForumTopic patch) async {
    final title = patch.title?.trim();
    if (title != null && (title.length < 2 || title.length > 120)) {
      throw const ApiException('帖子标题需在 2 到 120 个字符之间');
    }
    final content = patch.content?.trim();
    final validImages = patch.images == null
        ? null
        : _validateTopicImages(patch.images!);
    final hasContentUpdate = content != null || validImages != null;
    if (hasContentUpdate &&
        (content == null || content.isEmpty) &&
        (validImages == null || validImages.isEmpty)) {
      throw const ApiException('请填写帖子正文内容');
    }
    final cleanTags = patch.tags
        ?.map((tag) => tag.trim())
        .where((tag) => tag.isNotEmpty && tag.length <= 24)
        .toSet()
        .take(5)
        .toList(growable: false);
    final subject = patch.subject?.trim();
    final updated = jsonObject(
      await client.request(
        'PUT',
        '/api/v1/forum/topics/$id',
        requireLogin: true,
        body: {
          'title': ?title,
          if (hasContentUpdate)
            'content': _paragraphsToHtml(
              content ?? '',
              images: validImages ?? const [],
              mentions: patch.mentions ?? const [],
            ),
          'topic': ?subject,
          'tags': ?cleanTags,
          'version': ?patch.version,
        },
      ),
    );
    return _decode(updated);
  }

  @override
  Future<void> deleteTopic(int id) async {
    await client.request(
      'DELETE',
      '/api/v1/forum/topics/$id',
      requireLogin: true,
    );
  }

  @override
  Future<ForumPoll> votePoll(int topicId, List<int> optionIds) async {
    if (optionIds.isEmpty) {
      throw const ApiException('请至少选择一个投票项');
    }
    final result = await client.request(
      'POST',
      '/api/v1/forum/topics/$topicId/poll/votes',
      requireLogin: true,
      body: {'optionIds': optionIds},
    );
    final decoded = _decodePoll(result);
    if (decoded == null) throw const ApiException('投票状态解析失败');
    return decoded;
  }

  @override
  Future<List<ForumHighlightReply>> highlightedReplies(int topicId) async {
    final raw = jsonObject(
      await client.request(
        'GET',
        '/api/v1/forum/topics/$topicId/replies',
        query: {'size': '1', 'sort': 'desc'},
      ),
    );
    final rows = objects(raw['highlighted'] ?? const []);
    final items = <ForumHighlightReply>[];
    for (final row in rows) {
      if (row['contentMasked'] == true || row['authorBanned'] == true) {
        continue;
      }
      final id = int.tryParse('${row['id']}') ?? 0;
      if (id <= 0) continue;
      final author = objectOrEmpty(row['author']);
      final text = _editablePlainText('${row['contentHtml'] ?? ''}');
      if (text.isEmpty) continue;
      final rawLevel = author['level'];
      final parsedLevel = rawLevel == null ? null : int.tryParse('$rawLevel');
      final rawFloor = row['floorNo'];
      final parsedFloor = rawFloor == null ? null : int.tryParse('$rawFloor');
      items.add(
        ForumHighlightReply(
          id: id,
          author: plainText(author['displayName'] ?? '用户').trim(),
          avatar: '${author['avatarUrl'] ?? ''}'.trim(),
          authorId: number(author['id']),
          authorLevel: parsedLevel != null && parsedLevel > 0
              ? parsedLevel
              : null,
          floorNo: parsedFloor != null && parsedFloor > 0 ? parsedFloor : null,
          text: text,
          likes: number(row['likeCount']),
        ),
      );
    }
    return List.unmodifiable(items);
  }

  @override
  Future<List<CommunityPost>> relatedTopics(int topicId) async {
    final rows = objects(
      await client.request(
        'GET',
        '/api/v1/forum/topics/$topicId/related',
        query: {'size': '5'},
      ),
    );
    return List.unmodifiable(
      rows.map(_decode).where((item) => item.id != topicId).take(5),
    );
  }

  @override
  Future<void> acceptReply(int topicId, int replyId) async {
    await client.request(
      'POST',
      '/api/v1/forum/topics/$topicId/accept/$replyId',
      requireLogin: true,
    );
  }
}
