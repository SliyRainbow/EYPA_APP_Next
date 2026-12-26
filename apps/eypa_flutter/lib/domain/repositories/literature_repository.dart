import '../models/literature.dart';

abstract interface class LiteratureRepository {
  Future<LiteratureChapter> readChapter(int articleId, int chapterId);
  void clear();
}
