import 'dart:async';
import 'package:eypa/data/demo/demo_repositories.dart';
import 'package:eypa/domain/models/literature.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/domain/repositories/literature_repository.dart';

Resource literatureBook({
  bool single = false,
  bool empty = false,
  String intro = '<p>这是作品简介。</p>',
}) => Resource(
  id: 9,
  title: '章节示例作品',
  cover: '',
  author: '本地作者',
  authorId: 7,
  avatar: '',
  kind: ResourceKind.article,
  body: intro,
  publicUrl: Uri.parse('https://next.example/literature/9'),
  literature: Literature(
    wordCount: 200,
    readingMinutes: 1,
    chapters: [
      if (!empty)
        const LiteratureChapterSummary(
          id: 11,
          position: 0,
          title: '第一章',
          wordCount: 100,
        ),
      if (!empty && !single)
        const LiteratureChapterSummary(
          id: 12,
          position: 1,
          title: '第二章',
          wordCount: 100,
        ),
    ],
  ),
);

LiteratureChapter literatureChapter(
  int id, {
  String? body,
  int articleId = 9,
}) => LiteratureChapter(
  id: id,
  articleId: articleId,
  position: id == 11 ? 0 : 1,
  title: id == 11 ? '第一章' : '第二章',
  body: body ?? '<p>${id == 11 ? '第一章的独立正文。' : '第二章的独立正文。'}</p>',
  wordCount: 100,
  previousId: id == 12 ? 11 : null,
  nextId: id == 11 ? 12 : null,
);

class LiteratureFixture implements LiteratureRepository {
  final reads = <int>[];
  final progressFetches = <int>[];
  final progressSaves = <LiteratureReadingProgress>[];
  LiteratureReadingProgress? savedProgress;
  Future<LiteratureChapter> Function(int articleId, int chapterId)? handler;
  Future<LiteratureReadingProgress?> Function(int articleId)? fetchHandler;
  Future<LiteratureReadingProgress> Function(
    LiteratureReadingProgress progress,
  )?
  saveHandler;

  @override
  Future<LiteratureChapter> readChapter(int articleId, int chapterId) {
    reads.add(chapterId);
    return handler?.call(articleId, chapterId) ??
        Future.value(literatureChapter(chapterId));
  }

  @override
  Future<LiteratureReadingProgress?> fetchReadingProgress(int articleId) {
    progressFetches.add(articleId);
    if (fetchHandler != null) return fetchHandler!(articleId);
    final current = savedProgress;
    return Future.value(current?.articleId == articleId ? current : null);
  }

  @override
  Future<LiteratureReadingProgress> saveReadingProgress(
    LiteratureReadingProgress progress,
  ) {
    progressSaves.add(progress);
    if (saveHandler != null) return saveHandler!(progress);
    savedProgress = progress;
    return Future.value(progress);
  }

  @override
  void clear() {}
}

class LiteratureResources extends DemoResourceRepository {
  LiteratureResources(this.book);
  final Resource book;
  @override
  Future<Resource> detail(int id) async => book;
  @override
  Future<List<Resource>> related(Resource resource) async => [];
}
