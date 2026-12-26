import 'package:eypa/core/network/api_client.dart';
import 'package:eypa/domain/models/literature.dart';
import 'package:eypa/domain/models/resource.dart';
import 'package:eypa/domain/repositories/resource_repository.dart';
import 'package:eypa/domain/repositories/literature_repository.dart';

Future<({Resource book, LiteratureChapter chapter})> publicLiterature(
  ResourceRepository resources,
  LiteratureRepository literature,
) async {
  final page = await resources.page(1, category: ResourceKind.article.index);
  for (final summary in page.items.take(5)) {
    try {
      final book = await resources.detail(summary.id);
      final entries = book.literature?.chapters;
      if (entries == null || entries.isEmpty) continue;
      final chapter = await literature.readChapter(book.id, entries.first.id);
      if (chapter.body.trim().isNotEmpty) return (book: book, chapter: chapter);
    } on ApiException catch (error) {
      if (error.statusCode != 403 && error.statusCode != 404) rethrow;
    }
  }
  throw const ApiException('NEXT 当前未提供可验证的公开文学正文');
}
