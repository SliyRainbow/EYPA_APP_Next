import '../models/literature.dart';

abstract interface class LiteratureRepository {
  Future<LiteratureChapter> readChapter(int articleId, int chapterId);
  Future<LiteratureReadingProgress?> fetchReadingProgress(int articleId);
  Future<LiteratureReadingProgress> saveReadingProgress(
    LiteratureReadingProgress progress,
  );
  void clear();
}
