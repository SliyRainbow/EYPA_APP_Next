import '../../core/auth/session.dart';
import '../../core/auth/session_view_model.dart';
import '../../core/network/api_client.dart';
import '../../domain/models/literature.dart';
import '../../domain/models/resource.dart';
import '../../domain/repositories/literature_repository.dart';

class LiteratureReaderViewModel extends SessionViewModel {
  LiteratureReaderViewModel(
    this.repository,
    this.book,
    this.chapterId,
    Session session,
  ) : super(session);
  final LiteratureRepository repository;
  final Resource book;
  int chapterId;
  LiteratureChapter? chapter;
  bool loading = false, identityInvalid = false;
  String? error;
  Future<void>? _pending;
  Future<void> load([int? id]) {
    if (disposed || identityInvalid) return Future.value();
    final selected = id ?? chapterId;
    if (loading && selected == chapterId) return _pending ?? Future.value();
    if (selected == chapter?.id && error == null) return Future.value();
    chapterId = selected;
    chapter = null;
    error = null;
    loading = true;
    final request = ++revision;
    notifyListeners();
    return _pending = _load(request, selected);
  }

  Future<void> _load(int request, int selected) async {
    try {
      final value = await repository.readChapter(book.id, selected);
      if (disposed || request != revision) return;
      if (value.id != selected || value.articleId != book.id) {
        throw const ApiException('章节正文响应无效');
      }
      chapter = value;
    } catch (exception) {
      if (!disposed && request == revision) error = exception.toString();
    } finally {
      if (!disposed && request == revision) {
        loading = false;
        _pending = null;
        notifyListeners();
      }
    }
  }

  @override
  void onIdentityChanged() {
    identityInvalid = true;
    chapter = null;
    loading = false;
    _pending = null;
    error = '登录状态已改变，请返回作品后重新打开章节';
  }

  @override
  void dispose() {
    chapter = null;
    _pending = null;
    super.dispose();
  }
}
