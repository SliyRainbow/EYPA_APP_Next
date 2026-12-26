import '../../core/network/api_client.dart';
import '../../domain/models/literature.dart';
import '../../domain/repositories/literature_repository.dart';
import 'next_client.dart';
import 'next_literature_mapper.dart';

/// Only coalesce active reads. Chapter bodies never enter the resource cache.
class NextLiteratureRepository implements LiteratureRepository {
  NextLiteratureRepository(this.client);
  final NextClient client;
  final _pending = <String, Future<LiteratureChapter>>{};
  int _epoch = 0;
  @override
  Future<LiteratureChapter> readChapter(int articleId, int chapterId) {
    if (articleId <= 0 || chapterId <= 0) {
      return Future.error(const ApiException('请选择有效的章节'));
    }
    final key = '${client.session.generation}:$_epoch:$articleId:$chapterId';
    final existing = _pending[key];
    if (existing != null) return existing;
    if (_pending.length >= 4) {
      return Future.error(const ApiException('章节正在加载，请稍后重试'));
    }
    late final Future<LiteratureChapter> request;
    request = _read(articleId, chapterId, _epoch).whenComplete(() {
      if (identical(_pending[key], request)) _pending.remove(key);
    });
    return _pending[key] = request;
  }

  Future<LiteratureChapter> _read(
    int articleId,
    int chapterId,
    int epoch,
  ) async {
    final value = await client.request(
      'GET',
      '/api/v1/content/articles/$articleId/chapters/$chapterId',
    );
    if (epoch != _epoch) throw const ApiException('登录状态已改变');
    return decodeLiteratureChapter(jsonObject(value), articleId, chapterId);
  }

  @override
  void clear() => _epoch++;
}
