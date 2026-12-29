import '../../core/network/api_client.dart';
import '../../domain/models/literature.dart';
import 'next_response.dart';
import 'next_smilies.dart';

Literature decodeLiterature(JsonMap value) {
  final seen = <int>{};
  final chapters =
      objects(value['chapters'] ?? []).map((chapter) {
        final id = identifier(chapter['id']),
            position = number(chapter['position']);
        if (!seen.add(id) || position < 0) throw const ApiException('章节目录响应无效');
        return LiteratureChapterSummary(
          id: id,
          position: position,
          title: plainText(chapter['title']),
          wordCount: number(chapter['wordCount']).clamp(0, 0x7fffffff),
          publishedAt: '${chapter['publishedAt'] ?? ''}',
        );
      }).toList()..sort((a, b) {
        final order = a.position.compareTo(b.position);
        return order == 0 ? a.id.compareTo(b.id) : order;
      });
  return Literature(
    wordCount: number(value['wordCount']).clamp(0, 0x7fffffff),
    readingMinutes: number(value['readingMinutes']).clamp(0, 0x7fffffff),
    chapters: chapters,
  );
}

LiteratureChapter decodeLiteratureChapter(
  JsonMap value,
  int articleId,
  int chapterId,
) {
  final id = identifier(value['id']), owner = identifier(value['articleId']);
  final body = value['bodyHtml'];
  final previous = value['previousChapterId'] == null
      ? null
      : identifier(value['previousChapterId']);
  final next = value['nextChapterId'] == null
      ? null
      : identifier(value['nextChapterId']);
  if (id != chapterId ||
      owner != articleId ||
      body is! String ||
      previous == id ||
      next == id ||
      number(value['position']) < 0) {
    throw const ApiException('章节正文响应无效');
  }
  return LiteratureChapter(
    id: id,
    articleId: owner,
    position: number(value['position']),
    title: plainText(value['title']),
    body: nextExpandHtmlSmilies(body),
    wordCount: number(value['wordCount']).clamp(0, 0x7fffffff),
    publishedAt: '${value['publishedAt'] ?? ''}',
    updatedAt: '${value['updatedAt'] ?? ''}',
    previousId: previous,
    nextId: next,
  );
}

LiteratureReadingProgress decodeLiteratureReadingProgress(
  JsonMap value,
  int articleId,
) {
  final owner = identifier(value['articleId']);
  final chapterId = identifier(value['chapterId']);
  final rawRatio = value['scrollRatio'];
  final rawUpdatedAt = value['updatedAt'];
  final updatedAt = rawUpdatedAt is String
      ? DateTime.tryParse(rawUpdatedAt)?.toUtc()
      : null;
  if (owner != articleId || rawRatio is! num || updatedAt == null) {
    throw const ApiException('阅读进度响应无效');
  }
  return LiteratureReadingProgress(
    articleId: owner,
    chapterId: chapterId,
    scrollRatio: clampReadingScrollRatio(rawRatio.toDouble()),
    updatedAt: updatedAt,
  );
}
