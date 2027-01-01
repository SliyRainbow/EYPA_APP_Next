import 'package:flutter/foundation.dart';

import '../../core/auth/session.dart';
import '../../core/auth/session_view_model.dart';
import '../../core/utils/error_formatter.dart';
import '../../domain/models/moderation.dart';
import '../../domain/repositories/profile_repository.dart';

class ModerationViewModel extends SessionViewModel {
  ModerationViewModel(this.profiles, Session session) : super(session);

  final ProfileRepository profiles;

  // --- My Reports state ---
  ModerationReportStatus? _reportFilter;
  List<MyModerationReport> _reports = const [];
  int _reportsPage = 0;
  bool _reportsHasMore = false;
  bool _reportsLoading = false;
  bool _reportsLoadingMore = false;
  bool _reportsLoaded = false;
  String? _reportsError;
  int _reportsRequestToken = 0;

  // --- My Sanctions state ---
  List<MySanction> _sanctions = const [];
  bool _sanctionsLoading = false;
  bool _sanctionsLoaded = false;
  String? _sanctionsError;
  Set<String> _appealingIds = const {};
  int _sanctionsRequestToken = 0;

  final ValueNotifier<int> _reportsNotifier = ValueNotifier<int>(0);
  final ValueNotifier<int> _sanctionsNotifier = ValueNotifier<int>(0);

  Listenable get reportsListenable => _reportsNotifier;
  Listenable get sanctionsListenable => _sanctionsNotifier;

  void _notifyReports() {
    if (disposed) return;
    _reportsNotifier.value++;
    notifyListeners();
  }

  void _notifySanctions() {
    if (disposed) return;
    _sanctionsNotifier.value++;
    notifyListeners();
  }

  ModerationReportStatus? get reportFilter => _reportFilter;
  List<MyModerationReport> get reports => _reports;
  bool get reportsHasMore => _reportsHasMore;
  bool get reportsLoading => _reportsLoading;
  bool get reportsLoadingMore => _reportsLoadingMore;
  bool get reportsLoaded => _reportsLoaded;
  String? get reportsError => _reportsError;

  List<MySanction> get sanctions => _sanctions;
  bool get sanctionsLoading => _sanctionsLoading;
  bool get sanctionsLoaded => _sanctionsLoaded;
  String? get sanctionsError => _sanctionsError;
  bool isAppealing(String sanctionId) => _appealingIds.contains(sanctionId);

  Future<void> loadAll() async {
    await Future.wait([loadReports(refresh: true), loadSanctions(force: true)]);
  }

  Future<void> ensureReportsLoaded() async {
    if (!isLoggedIn || _reportsLoaded || _reportsLoading) return;
    await loadReports();
  }

  Future<void> ensureSanctionsLoaded() async {
    if (!isLoggedIn || _sanctionsLoaded || _sanctionsLoading) return;
    await loadSanctions();
  }

  Future<void> selectReportFilter(ModerationReportStatus? status) async {
    if (_reportFilter == status && _reportsLoaded) return;
    _reportFilter = status;
    await loadReports(refresh: true);
  }

  Future<void> loadReports({bool refresh = false}) async {
    if (!isLoggedIn) {
      _resetReports();
      _notifyReports();
      return;
    }
    if (!refresh && (_reportsLoading || _reportsLoadingMore)) return;
    final opRevision = revision;
    final owner = session.generation;
    final token = ++_reportsRequestToken;
    _reportsLoading = true;
    _reportsLoadingMore = false;
    _reportsError = null;
    _notifyReports();
    try {
      final slice = await profiles.myReports(1, status: _reportFilter);
      if (disposed ||
          opRevision != revision ||
          owner != session.generation ||
          token != _reportsRequestToken) {
        return;
      }
      _reports = List.unmodifiable(slice.items);
      _reportsPage = 1;
      _reportsHasMore = slice.hasMore;
      _reportsLoaded = true;
      _reportsLoading = false;
      _notifyReports();
    } catch (exception) {
      if (disposed ||
          opRevision != revision ||
          owner != session.generation ||
          token != _reportsRequestToken) {
        return;
      }
      _reportsError = formatUserError(exception, fallback: '加载举报记录失败，请稍后重试');
      _reportsLoading = false;
      _notifyReports();
    }
  }

  Future<void> loadMoreReports() async {
    if (!isLoggedIn ||
        !_reportsHasMore ||
        _reportsLoading ||
        _reportsLoadingMore) {
      return;
    }
    final opRevision = revision;
    final owner = session.generation;
    final token = _reportsRequestToken;
    final nextPage = _reportsPage + 1;
    _reportsLoadingMore = true;
    _reportsError = null;
    _notifyReports();
    try {
      final slice = await profiles.myReports(nextPage, status: _reportFilter);
      if (disposed ||
          opRevision != revision ||
          owner != session.generation ||
          token != _reportsRequestToken) {
        return;
      }
      final existingIds = _reports.map((item) => item.id).toSet();
      final merged = <MyModerationReport>[
        ..._reports,
        for (final item in slice.items)
          if (existingIds.add(item.id)) item,
      ];
      _reports = List.unmodifiable(merged);
      _reportsPage = nextPage;
      _reportsHasMore = slice.hasMore;
      _reportsLoadingMore = false;
      _notifyReports();
    } catch (exception) {
      if (disposed ||
          opRevision != revision ||
          owner != session.generation ||
          token != _reportsRequestToken) {
        return;
      }
      _reportsError = formatUserError(exception, fallback: '加载更多举报记录失败，请稍后重试');
      _reportsLoadingMore = false;
      _notifyReports();
    }
  }

  Future<void> loadSanctions({bool force = false}) async {
    if (!isLoggedIn) {
      _resetSanctions();
      _notifySanctions();
      return;
    }
    if (_sanctionsLoading && !force) return;
    final opRevision = revision;
    final owner = session.generation;
    final token = ++_sanctionsRequestToken;
    _sanctionsLoading = true;
    _sanctionsError = null;
    _notifySanctions();
    try {
      final fetched = await profiles.mySanctions();
      if (disposed ||
          opRevision != revision ||
          owner != session.generation ||
          token != _sanctionsRequestToken) {
        return;
      }
      _sanctions = List.unmodifiable(fetched);
      _sanctionsLoaded = true;
      _sanctionsLoading = false;
      _notifySanctions();
    } catch (exception) {
      if (disposed ||
          opRevision != revision ||
          owner != session.generation ||
          token != _sanctionsRequestToken) {
        return;
      }
      _sanctionsError = formatUserError(exception, fallback: '加载处罚记录失败，请稍后重试');
      _sanctionsLoading = false;
      _notifySanctions();
    }
  }

  /// Submits a sanction appeal. Returns `null` on success, or an error string.
  Future<String?> submitAppeal(MySanction sanction, String reason) async {
    if (!isLoggedIn) return '请先登录';
    if (sanction.hasPendingAppeal) return '该处罚已有待审核申诉，请耐心等待结果';
    final trimmed = reason.trim();
    if (trimmed.isEmpty) return '请填写申诉理由';
    if (trimmed.length > 500) return '申诉理由不能超过 500 字';
    if (_appealingIds.contains(sanction.id)) return null;

    final opRevision = revision;
    final owner = session.generation;
    _appealingIds = {..._appealingIds, sanction.id};
    _notifySanctions();
    try {
      final created = await profiles.submitSanctionAppeal(
        sanctionId: sanction.id,
        reason: trimmed,
      );
      if (disposed || opRevision != revision || owner != session.generation) {
        return '登录状态已改变';
      }
      _sanctions = List.unmodifiable([
        for (final item in _sanctions)
          if (item.id == sanction.id)
            item.copyWith(
              latestAppealStatus: created.status,
              latestAppeal: created,
            )
          else
            item,
      ]);
      return null;
    } catch (exception) {
      if (disposed || opRevision != revision || owner != session.generation) {
        return '登录状态已改变';
      }
      return formatUserError(exception, fallback: '提交申诉失败，请稍后重试');
    } finally {
      if (!disposed && opRevision == revision && owner == session.generation) {
        _appealingIds = {..._appealingIds}..remove(sanction.id);
        _notifySanctions();
      }
    }
  }

  void _resetReports() {
    _reportsRequestToken++;
    _reports = const [];
    _reportsPage = 0;
    _reportsHasMore = false;
    _reportsLoading = false;
    _reportsLoadingMore = false;
    _reportsLoaded = false;
    _reportsError = null;
  }

  void _resetSanctions() {
    _sanctionsRequestToken++;
    _sanctions = const [];
    _sanctionsLoading = false;
    _sanctionsLoaded = false;
    _sanctionsError = null;
    _appealingIds = const {};
  }

  @override
  void onIdentityChanged() {
    _reportFilter = null;
    _resetReports();
    _resetSanctions();
    if (!disposed) {
      _reportsNotifier.value++;
      _sanctionsNotifier.value++;
    }
  }

  @override
  void dispose() {
    _reportsNotifier.dispose();
    _sanctionsNotifier.dispose();
    super.dispose();
  }
}
